import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_view/photo_view.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app.dart';
import '../../core/constants.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/img_url.dart';
import '../../core/store/local_store.dart';
import '../../data/author_api.dart';
import '../../data/downloader.dart';
import '../../data/translator.dart';
import '../../data/unified_card.dart';
import '../../main.dart';
import '../author/author_page.dart';
import '../download/download_page.dart';
import '../widgets/net_image.dart';
import '../widgets/translate_sheet.dart';

/// README 排版：只把引用块（`> [!TIP]` / `[!IMPORTANT]` 这类提示块）的
/// 强调底色去掉，让它跟正文同色；代码块等其余样式沿用 flutter_markdown 默认
MarkdownStyleSheet readmeStyleSheet(ThemeData th) =>
    MarkdownStyleSheet.fromTheme(th).copyWith(
      blockquoteDecoration: const BoxDecoration(),
      blockquotePadding: EdgeInsets.zero,
      blockquote: th.textTheme.bodyMedium,
    );

/// GitHub 提示块标记（`> [!TIP]` 等）在 App 内没有对应的视觉样式，
/// 留着会变成一句莫名其妙的「[!TIP]」，直接摘掉，只保留正文
String stripAlertMarkers(String s) => s.replaceAll(
      RegExp(
        r'^[ \t]*(?:>[ \t]*)*\[!(?:TIP|NOTE|IMPORTANT|WARNING|CAUTION)\][ \t]*\r?\n?',
        multiLine: true,
        caseSensitive: false,
      ),
      '',
    );

/// 卡片 → 详情页入口（PLAN §4.6：点卡片进对应详情页）
class DetailPage extends StatelessWidget {
  const DetailPage({super.key, required this.child});
  final Widget child;

  static Widget forCard(UnifiedCard c) {
    switch (c.source) {
      case 'HF':
        return ModelDetailPage(
            source: Source.hf,
            owner: c.itemId.contains('/') ? c.itemId.split('/').first : '',
            name: c.itemId.contains('/') ? c.itemId.split('/').last : c.itemId,
            uri: Uri.parse(c.link ?? 'https://huggingface.co/${c.itemId}'));
      case '魔搭':
        return ModelDetailPage(
            source: Source.modelscope,
            owner: c.itemId.contains('/') ? c.itemId.split('/').first : '',
            name: c.itemId.contains('/') ? c.itemId.split('/').last : c.itemId,
            uri: Uri.parse(c.link ?? 'https://modelscope.cn/models/${c.itemId}'));
      default:
        return ModelDetailPage(
            source: Source.hf, owner: '', name: c.itemId, uri: Uri.parse(c.link ?? ''));
    }
  }

  @override
  Widget build(BuildContext context) => child;
}

/// 通用模型详情页（PLAN §4.1）：HF / 魔搭
/// 参考样式：模型名 + 标签 chips + 提供方横幅 +
/// 模型介绍（README）| 模型文件（分支+文件树）| 交流反馈（HF 讨论/魔搭引导网页端）三 Tab；
/// 收藏（本地）+ 在原站打开
class ModelDetailPage extends ConsumerStatefulWidget {
  const ModelDetailPage({
    super.key,
    required this.source,
    required this.owner,
    required this.name,
    required this.uri,
  });
  final Source source;
  final String owner, name;
  final Uri uri;

  @override
  ConsumerState<ModelDetailPage> createState() => _ModelDetailPageState();
}

class _ModelDetailPageState extends ConsumerState<ModelDetailPage>
    with SingleTickerProviderStateMixin {
  Map<String, dynamic>? _detail;
  List<String> _gallery = [];
  bool _loading = true;
  String? _error;
  int _galleryIdx = 0;

  // HF/魔搭三 Tab
  TabController? _tabCtl;

  // 模型介绍
  String _readme = '';
  bool _readmeLoading = false;
  String? _readmeError;

  // 模型文件
  String _revision = '';
  String _treePath = '';
  List<Map<String, dynamic>> _files = [];
  bool _filesLoading = false;
  // 下载整个文件夹：整理文件清单期间的占位状态
  bool _folderPreparing = false;

  // 批量下载：选择模式与已选文件路径
  bool _selectMode = false;
  final Set<String> _selectedPaths = {};
  String? _filesError;

  // 交流反馈
  List<Map<String, dynamic>> _discussions = [];
  bool _discLoading = false;
  String? _discError;

  String get _id => widget.owner.isEmpty
      ? widget.name
      : '${widget.owner}/${widget.name}';

  /// 站点上的规范页面地址：分享与「打开原站」都用它，
  /// 避免分享出镜像地址或残缺链接（hf-mirror 只在数据请求时用作备用线路）
  String get _siteUrl => widget.source == Source.hf
      ? '${Api.hfSite}/$_id'
      : '${Api.modelscopeSite}/models/$_id';

  Uri get _siteUri => Uri.parse(_siteUrl);

  /// 跳转到原站（右上角快捷图标 / 底部「去原站」都用它）
  Future<void> _openSite() async {
    final ok =
        await launchUrl(_siteUri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('无法打开系统浏览器', 'Unable to open the system browser'))));
    }
  }

  @override
  void initState() {
    super.initState();
    // ModelScope 无评论接口 → 只保留两个 Tab；HuggingFace 有讨论 API → 三个 Tab
    _tabCtl = TabController(
        length: widget.source == Source.hf ? 3 : 2, vsync: this)
      ..addListener(() {
        if (_tabCtl!.indexIsChanging) return;
        _onTab(_tabCtl!.index);
      });
    _load();
    _loadReadme();
  }

  @override
  void dispose() {
    _tabCtl?.dispose();
    super.dispose();
  }

  void _onTab(int i) {
    setState(() {});
    if (i == 1 && _files.isEmpty && !_filesLoading) _loadFiles();
    if (i == 2 &&
        widget.source == Source.hf &&
        _discussions.isEmpty &&
        !_discLoading &&
        _discError == null) {
      _loadDiscussions();
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final svc = ref.read(servicesProvider);
    try {
      Map<String, dynamic> detail = <String, dynamic>{};
      if (widget.source == Source.hf) {
        final resp = await svc.hfDio.get('${Api.hfBase}/api/models/$_id');
        detail = Map<String, dynamic>.from(resp.data);
        _revision = 'main';
        final siblings = detail['siblings'] as List? ?? const [];
        _gallery = siblings
            .where((s) => '.png' == (s['rfilename'].toString().toLowerCase().substring(
                s['rfilename'].toString().length - 4)))
            .take(6)
            .map((s) => '${Api.hfBase}/$_id/resolve/main/${s['rfilename']}')
            .toList();
      } else if (widget.source == Source.modelscope) {
        final resp = await svc.mainDio.get('${Api.modelscope}/api/v1/models/$_id');
        final d = resp.data['Data'] as Map<String, dynamic>? ?? {};
        detail = Map<String, dynamic>.from(d);
        _revision = (detail['Revision'] ?? 'master').toString(); // 默认分支
        final covers = detail['Covers'] as List?;
        if (covers != null && covers.isNotEmpty) {
          _gallery = covers.take(6).map((e) => e.toString()).toList();
        }
      }
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is DioException
            ? tr('加载失败（HTTP ${e.response?.statusCode}）',
                'Failed to load (HTTP ${e.response?.statusCode})')
            : '$e';
      });
    }
  }

  // ---------- 模型介绍：README ----------

  Future<void> _loadReadme() async {
    if (_readmeLoading || _readme.isNotEmpty) return;
    setState(() {
      _readmeLoading = true;
      _readmeError = null;
    });
    final svc = ref.read(servicesProvider);
    try {
      final String raw;
      if (widget.source == Source.hf) {
        final resp = await svc.hfDio.get<String>(
            '${Api.hfBase}/$_id/raw/main/README.md',
            options: Options(responseType: ResponseType.plain));
        raw = resp.data?.toString() ?? '';
      } else {
        final resp = await svc.mainDio.get<String>(
            '${Api.modelscope}/api/v1/models/$_id/repo',
            queryParameters: {'Revision': _revision, 'FilePath': 'README.md'},
            options: Options(responseType: ResponseType.plain));
        raw = resp.data?.toString() ?? '';
      }
      if (!mounted) return;
      setState(() {
        _readme = raw.trim();
        _readmeLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _readmeLoading = false;
        _readmeError = tr('暂无模型介绍', 'No model card available');
      });
    }
  }

  // ---------- 模型文件：文件树 ----------

  Future<void> _loadFiles() async {
    setState(() {
      _filesLoading = true;
      _filesError = null;
    });
    final svc = ref.read(servicesProvider);
    try {
      final List<Map<String, dynamic>> list;
      if (widget.source == Source.hf) {
        // hf-mirror 只认路径里的目录（/tree/{rev}/{path}），会忽略 query 里的
        // `path` 参数；之前用 ?path= 导致点开文件夹后仍返回根目录（看起来「打不开」）。
        final encoded = _treePath
            .split('/')
            .where((s) => s.isNotEmpty)
            .map(Uri.encodeComponent)
            .join('/');
        final treeUrl =
            '${Api.hfBase}/api/models/$_id/tree/$_revision${encoded.isEmpty ? '' : '/$encoded'}';
        final resp = await svc.hfDio.get(treeUrl,
            queryParameters: {'recursive': 'false', 'expand': 'true'});
        list = (resp.data as List).cast<Map<String, dynamic>>().map((e) {
          final commit = e['lastCommit'];
          return <String, dynamic>{
            'type': e['type'] == 'directory' ? 'directory' : 'file',
            'path': e['path'].toString(),
            'size': e['size'],
            'time': commit is Map ? commit['date'] : null,
          };
        }).toList();
      } else {
        final resp = await svc.mainDio.get(
            '${Api.modelscope}/api/v1/models/$_id/repo/files',
            queryParameters: {'Revision': _revision, 'Root': _treePath});
        final files = ((resp.data['Data']
                    as Map<String, dynamic>?)
                ?['Files'] as List? ?? const [])
            .cast<Map<String, dynamic>>();
        list = files.map((e) {
          final t = e['CommittedDate'] ?? e['LastModifiedTime'];
          return <String, dynamic>{
            'type': e['Type'] == 'tree' ? 'directory' : 'file',
            'path': e['Path'].toString(),
            'size': e['Size'],
            // 目录的 CommittedDate 为 0，不能直接交给 fmtDate（会显示成 "0"）
            'time': (t is num && t > 0) ? t : null,
          };
        }).toList();
      }
      // 目录在前，同类型按路径排序
      list.sort((a, b) {
        final da = a['type'] == 'directory' ? 0 : 1;
        final db = b['type'] == 'directory' ? 0 : 1;
        if (da != db) return da - db;
        return (a['path'] as String).compareTo(b['path'] as String);
      });
      if (!mounted) return;
      setState(() {
        _files = list;
        _filesLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _filesLoading = false;
        _filesError = tr(
            '文件列表加载失败${e is DioException ? '（HTTP ${e.response?.statusCode}）' : ''}',
            'Failed to load file list${e is DioException ? ' (HTTP ${e.response?.statusCode})' : ''}');
      });
    }
  }

  void _openFile(Map<String, dynamic> f) {
    final path = f['path'].toString();
    final raw = widget.source == Source.hf
        ? '${Api.hfBase}/$_id/resolve/$_revision/$path'
        : '${Api.modelscope}/models/$_id/resolve/$_revision/$path';
    launchUrl(Uri.parse(raw), mode: LaunchMode.externalApplication);
  }

  // ---------- 交流反馈 ----------

  Future<void> _loadDiscussions() async {
    setState(() {
      _discLoading = true;
      _discError = null;
    });
    final svc = ref.read(servicesProvider);
    try {
      if (widget.source == Source.hf) {
        final resp = await svc.hfDio
            .get('${Api.hfBase}/api/models/$_id/discussions');
        final list = ((resp.data['discussions'] as List? ?? const []))
            .cast<Map<String, dynamic>>()
            .toList();
        if (!mounted) return;
        setState(() {
          _discussions = list;
          _discLoading = false;
        });
      } else {
        // 魔搭无公开评论 API：引导网页端
        if (!mounted) return;
        setState(() {
          _discussions = const [];
          _discLoading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _discLoading = false;
        _discError = tr('讨论列表加载失败', 'Failed to load discussions');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    I18nScope.watch(context);
    final th = Theme.of(context);
    final store = ref.watch(localStoreProvider);
    final key = '${widget.source.name}|$_id';
    final fav = store.favorites.where((e) => e.key == key).firstOrNull;

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('模型详情页', 'Model Details'),
            style: const TextStyle(fontSize: 16)),
        actions: [
          // 分享：分享模型的原站链接（http/https 可点开）
          IconButton(
            tooltip: tr('分享', 'Share'),
            onPressed: () =>
                Share.share(_siteUrl, subject: widget.name),
            icon: const Icon(Icons.share),
          ),
          IconButton(
            tooltip: tr('收藏', 'Save'),
            onPressed: () {
              if (fav != null) {
                store.removeFavorite(key);
              } else {
                store.addFavorite(FavoriteItem(
                  source: widget.source.name,
                  itemId: _id,
                  title: _id,
                  subtitle: widget.source.label,
                  imageUrl: _gallery.isNotEmpty ? _gallery.first : null,
                  link: _siteUrl,
                ));
                // 首次收藏提示（收藏只在本机，不做云端同步）
                if (store.favorites.length == 1) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text(tr(
                          '已收藏，可在底部「收藏」页分类整理与备注',
                          'Saved. Organize it with categories and notes in the "Saved" tab'))));
                }
              }
            },
            icon: Icon(fav != null ? Icons.favorite : Icons.favorite_border),
          ),
          IconButton(
            tooltip: tr('在原站打开', 'Open on original site'),
            onPressed: _openSite,
            icon: const Icon(Icons.open_in_new),
          ),
        ],
      ),
      // 仅 HF 有讨论 Tab：底部提示条只在 HF 第三个 Tab 显示
      bottomNavigationBar: widget.source == Source.hf &&
              !_loading &&
              _error == null &&
              _tabCtl?.index == 2
          ? SafeArea(
              child: Container(
                color: th.colorScheme.surfaceContainerHighest,
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(tr('参与讨论请先至网页端进行（需登录）',
                              'Join the discussion on the website (login required)'),
                          style: th.textTheme.bodySmall
                              ?.copyWith(color: th.colorScheme.onSurfaceVariant)),
                    ),
                    TextButton(
                      onPressed: _openSite,
                      child: Text(tr('去原站', 'Open site')),
                    ),
                  ],
                ),
              ),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(_error!, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton.tonal(onPressed: _load, child: Text(tr('重试', 'Retry'))),
                ]))
              : _generalBody(th, fav),
    );
  }

  // ================= HF / 魔搭 参考样式三 Tab =================

  Widget _generalBody(ThemeData th, FavoriteItem? fav) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 模型名
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text(widget.name,
              style: th.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700)),
        ),
        // 体量信息：参数量 / 体积 / 下载 / 点赞（拿不到的项不显示）
        _statsBar(th),
        // 标签 chips（任务类型/库/常见标签）
        if (_tagLabels.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Wrap(
              spacing: 6, runSpacing: 4,
              children: _tagLabels.map((t) => _tagChip(th, t)).toList(),
            ),
          ),
        // 提供方横幅：本内容由 {作者} 提供 · 详情
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: _providerBanner(th),
        ),
        // Tab（下划线样式；交流反馈仅 HF，带数量角标）
        TabBar(
          controller: _tabCtl,
          tabs: [
            Tab(text: tr('模型介绍', 'Model Card')),
            Tab(text: tr('模型文件', 'Files')),
            if (widget.source == Source.hf)
              Tab(
                child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(tr('交流反馈', 'Discussions')),
                  if (_discussions.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: th.colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text('${_discussions.length}',
                          style: th.textTheme.bodySmall?.copyWith(
                              color: th.colorScheme.onPrimaryContainer)),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        const Divider(height: 1),
        Expanded(
          child: TabBarView(
            controller: _tabCtl,
            children: [
              _introTab(th, fav),
              _filesTab(th),
              if (widget.source == Source.hf) _discussionsTab(th),
            ],
          ),
        ),
      ],
    );
  }

  /// 体量信息行：参数量 / 体积 / 下载 / 点赞
  Widget _statsBar(ThemeData th) {
    final items = _stats;
    if (items.isEmpty) return const SizedBox.shrink();
    final variant = th.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Wrap(
        spacing: 14,
        runSpacing: 6,
        children: [
          for (final (icon, text) in items)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 13, color: variant),
              const SizedBox(width: 4),
              Text(text,
                  style: th.textTheme.bodySmall?.copyWith(color: variant)),
            ]),
        ],
      ),
    );
  }

  /// 体积 / 参数量：HF 取 safetensors 与 usedStorage 的真值，
  /// 魔搭取 StorageSize；参数量拿不到时按模型名里的 7B / 32B 估算。
  List<(IconData, String)> get _stats {
    final d = _detail;
    if (d == null) return const [];
    final out = <(IconData, String)>[];
    String params = '';
    String size = '';
    num? downloads;
    num? likes;
    if (widget.source == Source.hf) {
      final st = d['safetensors'];
      num? paramCount;
      num? weightBytes;
      String dtype = '';
      if (st is Map) {
        final p = st['parameters'];
        if (p is Map) {
          num sum = 0;
          for (final v in p.values) {
            if (v is num) sum += v;
          }
          if (sum > 0) {
            paramCount = sum;
            dtype = p.keys.map((e) => e.toString()).join('/');
          }
        }
        final total = st['total'];
        if (total is num) weightBytes = total;
      }
      if (paramCount != null) {
        params =
            '${fmtParamCount(paramCount)}${dtype.isEmpty ? '' : (isEn ? ' ($dtype)' : '（$dtype）')}';
      } else {
        final p = paramsFromName(widget.name);
        if (p != null) params = tr('约 $p', '~$p');
      }
      final used = d['usedStorage'];
      size = fmtBytes(weightBytes ?? (used is num ? used : null));
      downloads = d['downloads'] is num ? d['downloads'] as num : null;
      likes = d['likes'] is num ? d['likes'] as num : null;
    } else {
      final p = paramsFromName(widget.name);
      if (p != null) params = tr('约 $p', '~$p');
      final s = d['StorageSize'];
      size = fmtBytes(s is num ? s : null);
      downloads = d['Downloads'] is num ? d['Downloads'] as num : null;
      likes = d['Stars'] is num ? d['Stars'] as num : null;
    }
    if (params.isNotEmpty) {
      out.add((Icons.memory, tr('参数 $params', 'Params $params')));
    }
    final created = fmtDate(widget.source == Source.hf
        ? d['createdAt']
        : (d['CreatedTime'] ?? d['GmtCreated']));
    if (created.isNotEmpty) {
      out.add((Icons.event_outlined, tr('发布于 $created', 'Published $created')));
    }
    if (size.isNotEmpty) out.add((Icons.sd_storage_outlined, size));
    if (downloads != null) {
      out.add((Icons.download_outlined, fmtCount(downloads)));
    }
    if (likes != null) out.add((Icons.favorite_border, fmtCount(likes)));
    return out;
  }

  List<String> get _tagLabels {    final d = _detail;
    if (d == null) return const [];
    final tags = <String>{};
    if (widget.source == Source.hf) {
      if (d['pipeline_tag'] != null) tags.add(d['pipeline_tag'].toString());
      if (d['library_name'] != null) tags.add(d['library_name'].toString());
      if (d['tags'] is List) {
        for (final t in (d['tags'] as List).take(4)) {
          tags.add(t.toString());
          if (tags.length >= 5) break;
        }
      }
    } else {
      final tasks = d['Tasks'] as List? ?? const [];
      for (final t in tasks.take(2)) {
        tags.add((t is Map ? t['Name'] : t).toString());
      }
      if (d['Tags'] is List) {
        for (final t in (d['Tags'] as List).take(4)) {
          final s = t.toString();
          if (s.isEmpty || s.startsWith('task:')) continue;
          tags.add(s.replaceFirst(RegExp('^library:'), ''));
          if (tags.length >= 5) break;
        }
      }
    }
    tags.remove('');
    return tags.toList();
  }

  Widget _tagChip(ThemeData th, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: th.colorScheme.primaryContainer.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(text,
            style: th.textTheme.bodySmall
                ?.copyWith(color: th.colorScheme.primary)),
      );

  Widget _providerBanner(ThemeData th) {
    return AuthorBannerCard(
      source: widget.source,
      owner: widget.owner.isEmpty ? tr('官方', 'Official') : widget.owner,
      avatar: _providerAvatar,
      detail: _detail,
    );
  }

  String? get _providerAvatar {
    final d = _detail;
    if (d == null) return null;
    // 魔搭：优先组织头像（Organization.Avatar），其次模型作者头像
    final org = d['Organization'] as Map<String, dynamic>?;
    final orgAvatar = org?['Avatar']?.toString();
    if (orgAvatar != null && orgAvatar.isNotEmpty) return orgAvatar;
    final avatar = d['Avatar'] ?? d['avatar'];
    if (avatar != null && avatar.toString().isNotEmpty) {
      return avatar.toString();
    }
    return null;
  }

  // ---- Tab 1：模型介绍 ----

  Widget _introTab(ThemeData th, FavoriteItem? fav) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_gallery.isNotEmpty) ...[
          GestureDetector(
            onTap: () => _openViewer(context),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: NetImage(
                  url: _gallery[_galleryIdx],
                  width: double.infinity,
                  height: 220,
                  targetWidth: ImgUrl.contentPx(
                      MediaQuery.sizeOf(context).width.round(),
                      MediaQuery.devicePixelRatioOf(context),
                      max: 1080),
                  fallback: const SizedBox.shrink()),
            ),
          ),
          const SizedBox(height: 8),
          if (_gallery.length > 1)
            SizedBox(
              height: 64,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _gallery.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (_, i) => GestureDetector(
                  onTap: () => setState(() => _galleryIdx = i),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Opacity(
                      opacity: i == _galleryIdx ? 1 : 0.5,
                      child: NetImage(
                          url: _gallery[i],
                          width: 84,
                          height: 64,
                          targetWidth: 168,
                          fallback: const SizedBox(width: 84, height: 64)),
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 12),
        ],
        // 原文 / 译文切换（右对齐胶囊按钮，参考样式）
        if (_readme.isNotEmpty && !_readmeLoading)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Align(
              alignment: Alignment.centerRight,
              child: Container(
                decoration: BoxDecoration(
                  color: th.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                padding: const EdgeInsets.all(3),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  _langToggle(th, tr('原文', 'Original'), !_showTranslated, () {
                    setState(() => _showTranslated = false);
                  }),
                  _langToggle(th, _translating ? tr('译文…', 'Translating…') : tr('译文', 'Translation'), _showTranslated,
                      _translating ? null : () => _translateReadme(th)),
                ]),
              ),
            ),
          ),
        if (_readmeLoading)
          const Padding(
            padding: EdgeInsets.all(40),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_readmeError != null || _readme.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Text(_readmeError ?? tr('暂无模型介绍', 'No model card available'),
                  style: th.textTheme.bodyMedium
                      ?.copyWith(color: th.colorScheme.onSurfaceVariant)),
            ),
          )
        else if (_showTranslated)
          _markdownView(th, _translated ?? '')
        else
          _markdownView(th, _preprocessReadme(_readme)),
        if (fav?.note != null && fav!.note.isNotEmpty) ...[
          const Divider(height: 24),
          Text(tr('我的备注', 'My note'), style: th.textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(fav.note),
        ],
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _langToggle(ThemeData th, String label, bool active, VoidCallback? onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        decoration: BoxDecoration(
          color: active ? th.colorScheme.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(label,
            style: th.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: active
                    ? th.colorScheme.onSurface
                    : th.colorScheme.onSurfaceVariant)),
      ),
    );
  }

  /// Markdown 渲染：图片相对路径已预处理为绝对 URL；图片可点击全屏预览
  Widget _markdownView(ThemeData th, String data) {
    if (data.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text(_transError ?? tr('翻译服务暂不可用，请稍后重试', 'Translation service unavailable, please try again later'),
            style: th.textTheme.bodySmall
                ?.copyWith(color: th.colorScheme.error)),
      );
    }
    // 模型介绍支持自由选择/复制：由 SelectableMarkdownBody 统一包裹 SelectionArea
    return SelectableMarkdownBody(
      data: stripAlertMarkers(data),
      styleSheet: readmeStyleSheet(th),
      imageBuilder: (uri, title, alt) => GestureDetector(
        onTap: () {
          Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => ImageViewerPage(
                  urls: [uri.toString()], initialIndex: 0)));
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: NetImage(
              url: uri.toString(),
              width: double.infinity,
              fit: BoxFit.contain,
              targetWidth: ImgUrl.contentPx(
                  MediaQuery.sizeOf(context).width.round(),
                  MediaQuery.devicePixelRatioOf(context),
                  max: 1080),
              fallback: const SizedBox.shrink()),
        ),
      ),
      onTapLink: (text, href, title) {
        if (href == null || href.isEmpty) return;
        final url = _resolveUrl(href);
        launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      },
    );
  }

  // ---------- README 预处理：banner 图 / 相对路径 ----------

  /// 把 HTML <img> 转 Markdown 图片、<a> 转链接、剥离其余 HTML 标签、相对路径转绝对 URL
  String _preprocessReadme(String raw) {
    var s = raw;
    // 去掉 YAML front-matter
    if (s.startsWith('---')) {
      final end = s.indexOf('\n---', 3);
      if (end != -1) s = s.substring(end + 4);
    }
    // <img src="x"> → ![](x)（banner 图常为 HTML 标签，默认不渲染）
    s = s.replaceAllMapped(
        RegExp(r'<img[^>]*>', caseSensitive: false), (m) {
      final tag = m.group(0)!;
      final src = RegExp(
              r'''src=["']([^"']+)["']''',
              caseSensitive: false)
          .firstMatch(tag)
          ?.group(1) ??
          '';
      if (src.isEmpty) return '';
      return '![](${Uri.encodeFull(src.trim())})';
    });
    // <a href="x">inner</a> → [inner](x)（inner 可能已是 ![](badge)）
    s = s.replaceAllMapped(
        RegExp(
            r'''<a[^>]*href=["']([^"']+)["'][^>]*>([\s\S]*?)</a>''',
            caseSensitive: false),
        (m) => '[${m.group(2)!.trim()}](${m.group(1)})');
    // 剥离剩余 HTML 标签（div/p/center 等，markdown 包不解析）
    s = s.replaceAll(RegExp(r'</?[a-zA-Z][^>]*>'), '');
    // 相对路径图片 → 绝对 URL
    s = s.replaceAllMapped(
        RegExp(r'!\[([^\]]*)\]\(([^)\s]+)[^)]*\)'), (m) {
      final url = m.group(2)!;
      return '![${m.group(1)}](${_resolveUrl(url)})';
    });
    return s.trim();
  }

  /// 相对路径 → 可加载的绝对 URL（仓库 resolve 地址）
  String _resolveUrl(String url) {
    final u = url.trim();
    if (u.startsWith('http://') || u.startsWith('https://')) return u;
    if (u.startsWith('//')) return 'https:$u';
    if (u.startsWith('mailto:')) return u;
    final base = widget.source == Source.hf
        ? '${Api.hfBase}/$_id/resolve/$_revision/'
        : '${Api.modelscope}/models/$_id/resolve/$_revision/';
    final path = u.startsWith('/') ? u.substring(1) : u;
    return Uri.parse('$base${Uri.encodeFull(path).replaceAll('%2F', '/')}').toString();
  }

  // ---------- 原文 / 译文（README 翻译） ----------

  String? _translated;
  bool _translating = false;
  String? _transError;
  bool _showTranslated = false;

  /// 翻译 README：走全局 Translator（多源竞速 + 磁盘缓存 + 分块并发）。
  /// 代码块 / 行内代码 / 公式原样保留；单块失败保留原文不中断整体。
  Future<void> _translateReadme(ThemeData th) async {
    if (_showTranslated) {
      setState(() => _showTranslated = false);
      return;
    }
    if (_translated != null) {
      setState(() => _showTranslated = true);
      return;
    }
    setState(() {
      _translating = true;
      _transError = null;
    });
    try {
      final text = _preprocessReadme(_readme);
      // 命中缓存时几乎立即返回，不再走网络
      final out = await Translator.I.toZhMarkdown(text);
      if (!mounted) return;
      setState(() {
        _translated = out;
        _translating = false;
        _showTranslated = true;
      });
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst('Exception: ', '');
      setState(() {
        _translating = false;
        _showTranslated = false;
        _transError = msg;
      });
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), duration: const Duration(seconds: 3)));
    }
  }

  // ---- Tab 2：模型文件 ----

  Widget _filesTab(ThemeData th) {
    final variant = th.colorScheme.onSurfaceVariant;
    final fileCount =
        _files.where((f) => f['type'] != 'directory').length;
    return Column(
      children: [
        // 分支选择 + 下载操作行
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
          child: Row(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: PopupMenuButton<String>(
                  initialValue: _revision,
                  onSelected: (_) {},
                  itemBuilder: (_) => [
                    PopupMenuItem(value: _revision, child: Text(_revision)),
                  ],
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_revision,
                          style: th.textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600)),
                      const Icon(Icons.arrow_drop_down),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              if (!_selectMode)
                IconButton(
                  tooltip: _treePath.isEmpty
                      ? tr('下载整个仓库', 'Download entire repository')
                      : tr('下载此文件夹（含子目录）', 'Download this folder (incl. subfolders)'),
                  icon: _folderPreparing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.download_for_offline_outlined,
                          size: 21),
                  onPressed:
                      _folderPreparing ? null : () => _downloadFolder(_treePath),
                ),
              if (_selectMode) ...[
                TextButton(
                  onPressed: () {
                    setState(() {
                      if (_selectedPaths.length == fileCount) {
                        _selectedPaths.clear();
                      } else {
                        _selectedPaths
                          ..clear()
                          ..addAll(_files
                              .where((f) => f['type'] != 'directory')
                              .map((f) => f['path'].toString()));
                      }
                    });
                  },
                  child: Text(_selectedPaths.length == fileCount && fileCount > 0
                      ? tr('全不选', 'Deselect all')
                      : tr('全选', 'Select all')),
                ),
                FilledButton.tonal(
                  style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact),
                  onPressed: _selectedPaths.isEmpty
                      ? null
                      : () => _startBatchDownload(),
                  child: Text(tr('下载所选（${_selectedPaths.length}）',
                      'Download selected (${_selectedPaths.length})')),
                ),
                IconButton(
                  tooltip: tr('退出选择', 'Exit selection'),
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => setState(() {
                    _selectMode = false;
                    _selectedPaths.clear();
                  }),
                ),
              ] else
                IconButton(
                  tooltip: tr('批量下载（选择文件）', 'Batch download (select files)'),
                  icon: const Icon(Icons.checklist, size: 20),
                  onPressed: fileCount == 0
                      ? null
                      : () => setState(() => _selectMode = true),
                ),
            ],
          ),
        ),
        const Divider(height: 12),
        Expanded(
          child: _filesLoading
              ? const Center(child: CircularProgressIndicator())
              : _filesError != null
                  ? Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(_filesError!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton.tonal(onPressed: _loadFiles, child: Text(tr('重试', 'Retry'))),
                      ]),
                    )
                  : ListView.builder(
                      itemCount: _files.length + (_treePath.isNotEmpty ? 1 : 0),
                      itemBuilder: (_, i) {
                        if (_treePath.isNotEmpty && i == 0) {
                          return ListTile(
                            leading: const Icon(Icons.arrow_upward),
                            title: Text(tr('返回上级', 'Parent folder')),
                            onTap: () {
                              final parts = _treePath.split('/');
                              setState(() =>
                                  _treePath = parts.length > 1
                                      ? parts.sublist(0, parts.length - 1).join('/')
                                      : '');
                              _loadFiles();
                            },
                          );
                        }
                        final f = _files[_treePath.isNotEmpty ? i - 1 : i];
                        return _fileRow(th, variant, f);
                      },
                    ),
        ),
      ],
    );
  }

  DownloadTask _taskFor(Map<String, dynamic> f) {
    final path = f['path'].toString();
    return DownloadTask(
      source: widget.source.label,
      itemId: _id,
      url: _resolveUrl(path),
      fileName: path.split('/').last,
      sizeBytes: (f['size'] is num) ? (f['size'] as num).toInt() : null,
    );
  }

  void _startBatchDownload() {
    final tasks = <DownloadTask>[];
    for (final f in _files) {
      if (f['type'] == 'directory') continue;
      if (_selectedPaths.contains(f['path'].toString())) {
        tasks.add(_taskFor(f));
      }
    }
    if (tasks.isEmpty) return;
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => DownloadPage(tasks: tasks)));
  }

  /// 下载整个文件夹（含所有子目录）：
  /// 1. 递归拉取仓库文件清单（HF tree?recursive=true / 魔搭 repo/files?Recursive=True）；
  /// 2. 按当前目录前缀过滤，逐一生成下载任务；
  /// 3. 保留原始目录结构，保存到 `Download/SourceModel/<owner>_<name>/<相对路径>`。
  Future<void> _downloadFolder(String folderPath) async {
    if (_folderPreparing) return;
    setState(() => _folderPreparing = true);
    final svc = ref.read(servicesProvider);
    try {
      final files = <Map<String, dynamic>>[];
      if (widget.source == Source.hf) {
        final resp = await svc.hfDio.get(
            '${Api.hfBase}/api/models/$_id/tree/$_revision',
            queryParameters: {'recursive': 'true'});
        for (final e in (resp.data as List)) {
          final m = Map<String, dynamic>.from(e as Map);
          if (m['type'] != 'file') continue;
          final p = m['path'].toString();
          if (folderPath.isNotEmpty && !p.startsWith('$folderPath/')) continue;
          files.add({'path': p, 'size': m['size']});
        }
      } else {
        final resp = await svc.mainDio.get(
            '${Api.modelscope}/api/v1/models/$_id/repo/files',
            queryParameters: {'Revision': _revision, 'Recursive': 'True'});
        final list = ((resp.data['Data'] as Map<String, dynamic>?)?
                ['Files'] as List?) ??
            const [];
        for (final e in list) {
          final m = Map<String, dynamic>.from(e as Map);
          if (m['Type'] == 'tree' || m['Type'] == 'directory') continue;
          final p = (m['Path'] ?? m['Name'] ?? '').toString();
          if (p.isEmpty) continue;
          if (folderPath.isNotEmpty && !p.startsWith('$folderPath/')) continue;
          files.add({'path': p, 'size': m['Size']});
        }
      }
      if (!mounted) return;
      if (files.isEmpty) {
        setState(() => _folderPreparing = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                tr('该文件夹下没有可下载的文件', 'No downloadable files in this folder'))));
        return;
      }
      final repoDir = 'SourceModel/${_id.replaceAll('/', '_')}';
      final tasks = files.map((f) {
        final p = f['path'].toString();
        final slash = p.lastIndexOf('/');
        final relDir = slash > 0 ? p.substring(0, slash) : '';
        return DownloadTask(
          source: widget.source.label,
          itemId: _id,
          url: _resolveUrl(p),
          fileName: p.substring(slash + 1),
          sizeBytes: (f['size'] is num) ? (f['size'] as num).toInt() : null,
          subDir: relDir.isEmpty ? repoDir : '$repoDir/$relDir',
        );
      }).toList();
      setState(() => _folderPreparing = false);
      if (!mounted) return;
      Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => DownloadPage(tasks: tasks)));
    } catch (e) {
      if (!mounted) return;
      setState(() => _folderPreparing = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e is DioException
              ? tr('获取文件列表失败（HTTP ${e.response?.statusCode}）',
                  'Failed to get file list (HTTP ${e.response?.statusCode})')
              : tr('获取文件列表失败：$e', 'Failed to get file list: $e'))));
    }
  }

  Widget _fileRow(ThemeData th, Color variant, Map<String, dynamic> f) {
    final path = f['path'].toString();
    final name = path.split('/').last;
    final isDir = f['type'] == 'directory';
    // 文件大小 + 最近提交时间（魔搭 CommittedDate / HF lastCommit.date）
    final size = _fmtSize(f['size']);
    final time = fmtDate(f['time']);
    final meta = [if (size.isNotEmpty) size, if (time.isNotEmpty) time].join(' · ');
    return ListTile(
      leading: _selectMode && !isDir
          ? Checkbox(
              value: _selectedPaths.contains(path),
              onChanged: (v) => setState(() {
                v == true ? _selectedPaths.add(path) : _selectedPaths.remove(path);
              }),
            )
          : Icon(isDir ? Icons.folder_outlined : Icons.description_outlined,
              size: 20, color: variant),
      title: Text(name,
          maxLines: 1, overflow: TextOverflow.ellipsis,
          style: th.textTheme.bodyMedium),
      subtitle: meta.isEmpty
          ? null
          : Text(meta,
              style: th.textTheme.bodySmall?.copyWith(color: variant)),
      trailing: !isDir && !_selectMode
          ? IconButton(
              tooltip: tr('下载', 'Download'),
              icon: Icon(Icons.download_outlined, size: 20, color: variant),
              onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => DownloadPage(tasks: [_taskFor(f)]))),
            )
          : isDir
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip:                           tr('下载此文件夹（含子目录）', 'Download this folder (incl. subfolders)'),
                      icon: Icon(Icons.download_outlined,
                          size: 20, color: variant),
                      onPressed: _folderPreparing
                          ? null
                          : () => _downloadFolder(path),
                    ),
                    Icon(Icons.chevron_right, size: 18, color: variant),
                  ],
                )
              : null,
      onTap: isDir
          ? () {
              setState(() {
                _treePath = path;
                _selectedPaths.clear();
              });
              _loadFiles();
            }
          : _selectMode
              ? () => setState(() {
                    _selectedPaths.contains(path)
                        ? _selectedPaths.remove(path)
                        : _selectedPaths.add(path);
                  })
              : () => _openFile(f),
    );
  }

  String _fmtSize(dynamic b) {
    final n = (b is num) ? b.toDouble() : null;
    if (n == null || n <= 0) return '';
    if (n >= 1 << 30) return '${(n / (1 << 30)).toStringAsFixed(1)} GB';
    if (n >= 1 << 20) return '${(n / (1 << 20)).toStringAsFixed(1)} MB';
    if (n >= 1 << 10) return '${(n / (1 << 10)).toStringAsFixed(1)} KB';
    return '${n.round()} B';
  }

  // ---- Tab 3：交流反馈 ----

  Widget _discussionsTab(ThemeData th) {
    if (widget.source == Source.modelscope) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.forum_outlined,
                size: 40, color: th.colorScheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(tr('魔搭社区暂未开放评论查询接口',
                    'ModelScope does not provide a public comments API'),
                style: th.textTheme.bodyMedium
                    ?.copyWith(color: th.colorScheme.onSurfaceVariant)),
            Text(tr('参与讨论请前往网页端',
                    'Join the discussion on the website'),
                style: th.textTheme.bodySmall
                    ?.copyWith(color: th.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 16),
            FilledButton.tonal(
              onPressed: _openSite,
              child: Text(tr('打开原站讨论区', 'Open discussion on site')),
            ),
          ],
        ),
      );
    }
    if (_discLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_discError != null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_discError!, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton.tonal(
              onPressed: _loadDiscussions, child: Text(tr('重试', 'Retry'))),
        ]),
      );
    }
    if (_discussions.isEmpty) {
      return Center(
        child: Text(tr('暂无讨论', 'No discussions yet'),
            style: th.textTheme.bodyMedium
                ?.copyWith(color: th.colorScheme.onSurfaceVariant)),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _discussions.length + 1,
      itemBuilder: (_, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(tr('共 ${_discussions.length} 条讨论',
                    '${_discussions.length} discussions'),
                style: th.textTheme.bodySmall
                    ?.copyWith(color: th.colorScheme.onSurfaceVariant)),
          );
        }
        final d = _discussions[i - 1];
        final author =
            ((d['author'] as Map<String, dynamic>?)?['name'] ?? '').toString();
        final date = (d['createdAt'] ?? '').toString().split('T').first;
        final num = d['num']?.toString() ?? '';
        final isPr = d['isPullRequest'] == true;
        final closed = d['status'] == 'closed';
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: num.isNotEmpty
                ? () => launchUrl(
                    Uri.parse('${Api.hfPrimary}/$_id/discussions/$num'),
                    mode: LaunchMode.externalApplication)
                : null,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 12,
                        backgroundColor: th.colorScheme.primaryContainer,
                        child: Text(author.isEmpty
                            ? '?'
                            : author.characters.first.toUpperCase(),
                            style: TextStyle(
                                fontSize: 10,
                                color: th.colorScheme.onPrimaryContainer)),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(author,
                            maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: th.textTheme.bodySmall),
                      ),
                      if (date.isNotEmpty)
                        Text(date,
                            style: th.textTheme.bodySmall
                                ?.copyWith(color: th.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(d['title']?.toString() ?? '',
                      maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: th.textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(isPr ? Icons.call_merge : Icons.chat_bubble_outline,
                          size: 13, color: th.colorScheme.onSurfaceVariant),
                      const SizedBox(width: 4),
                      Text(isPr ? 'Pull Request' : 'Discussion',
                          style: th.textTheme.bodySmall
                              ?.copyWith(color: th.colorScheme.onSurfaceVariant)),
                      const SizedBox(width: 10),
                      Text(closed ? tr('已关闭', 'Closed') : tr('进行中', 'Open'),
                          style: th.textTheme.bodySmall?.copyWith(
                              color: closed
                                  ? th.colorScheme.onSurfaceVariant
                                  : th.colorScheme.primary)),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }


  void _openViewer(BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ImageViewerPage(urls: _gallery, initialIndex: _galleryIdx)));
  }
}

/// 模型介绍 Markdown 正文（支持自由选择复制）：
/// 外层 SelectionArea 允许跨段落、标题、列表连续拖选，长按/选区菜单可直接复制；
/// 内层 MarkdownBody 必须保持 selectable: false，否则每块会变成独立 SelectableText，
/// 选区被限制在单段内，无法自由跨段复制。
///
/// 选区菜单固定为「复制 / 分享 / 全选 / 翻译」四项：
/// 去掉系统注入的 ProcessText 条目（如「系统翻译」）与溢出「更多」，
/// 「翻译」用 App 内置翻译弹层（中英互译）。
class SelectableMarkdownBody extends StatefulWidget {
  const SelectableMarkdownBody({
    super.key,
    required this.data,
    required this.styleSheet,
    this.imageBuilder,
    this.onTapLink,
    this.translator,
  });

  final String data;
  final MarkdownStyleSheet styleSheet;
  final MarkdownImageBuilder? imageBuilder;
  final MarkdownTapLinkCallback? onTapLink;

  /// 选区「翻译」的执行器，默认走内置翻译；测试可注入替身
  final Future<String> Function(String text)? translator;

  @override
  State<SelectableMarkdownBody> createState() => _SelectableMarkdownBodyState();
}

class _SelectableMarkdownBodyState extends State<SelectableMarkdownBody> {
  String _selectedText = '';

  void _openTranslate(SelectableRegionState state) {
    final text = _selectedText.trim();
    if (text.isEmpty) return;
    state.hideToolbar();
    state.clearSelection();
    showSelectionTranslation(context, text, translate: widget.translator);
  }

  Widget _buildContextMenu(BuildContext context, SelectableRegionState state) {
    final defaults = state.contextMenuButtonItems;
    // 只保留框架自带的三项，过滤掉系统 ProcessText 注入项（系统翻译等）
    const keepKinds = [
      ContextMenuButtonKind.copy,
      ContextMenuButtonKind.share,
      ContextMenuButtonKind.selectAll,
    ];
    final items = <ContextMenuButtonItem>[
      for (final kind in keepKinds)
        for (final item in defaults)
          if (item.kind == kind) item,
    ];
    if (_selectedText.trim().isNotEmpty) {
      items.add(ContextMenuButtonItem(
        kind: ContextMenuButtonKind.translate,
        label: tr('翻译', 'Translate'),
        onPressed: () => _openTranslate(state),
      ));
    }
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: state.contextMenuAnchors,
      buttonItems: items,
    );
  }

  @override
  Widget build(BuildContext context) {
    return SelectionArea(
      onSelectionChanged: (content) {
        _selectedText = content?.plainText ?? '';
      },
      contextMenuBuilder: _buildContextMenu,
      child: MarkdownBody(
        data: widget.data,
        selectable: false,
        styleSheet: widget.styleSheet,
        imageBuilder: widget.imageBuilder,
        onTapLink: widget.onTapLink,
      ),
    );
  }
}

/// 全屏图片预览（PLAN §6 MVP：缩放/平移）
class ImageViewerPage extends StatelessWidget {
  const ImageViewerPage({super.key, required this.urls, required this.initialIndex});
  final List<String> urls;
  final int initialIndex;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: PageView.builder(
        controller: PageController(initialPage: initialIndex),
        itemCount: urls.length,
        itemBuilder: (_, i) => PhotoView(
          // 大图查看也按 1440px 取图：OSS 图直接拿缩放版，其它图走磁盘缓存
          imageProvider: CachedNetworkImageProvider(
              ImgUrl.thumb(urls[i], width: 1440, quality: 88)),
          minScale: PhotoViewComputedScale.contained,
          maxScale: PhotoViewComputedScale.covered * 5, // 1x–5x（PLAN §6）
        ),
      ),
    );
  }
}

/// 作者栏卡片（参考样式）：圆角方头像 + 「作者：xxx」 + 模型/数据集/合集数量行，
/// 点击进入作者主页（关注、成员、模型、数据集、合集展示）。
class AuthorBannerCard extends ConsumerStatefulWidget {
  const AuthorBannerCard({
    super.key,
    required this.source,
    required this.owner,
    this.avatar,
    this.detail,
  });
  final Source source;
  final String owner;
  final String? avatar;
  final Map<String, dynamic>? detail;

  @override
  ConsumerState<AuthorBannerCard> createState() => _AuthorBannerCardState();
}

class _AuthorBannerCardState extends ConsumerState<AuthorBannerCard> {
  late final AuthorApi _api;
  AuthorCounts? _counts;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    final svc = ref.read(servicesProvider);
    _api = AuthorApi(svc.hfDio, svc.mainDio);
    _load();
  }

  Future<void> _load() async {
    try {
      final c = await _api.counts(widget.source, widget.owner);
      if (!mounted) return;
      setState(() {
        _counts = c;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  /// 魔搭组织信息（头像/全名/关注者/成员/简介/官网），来自模型详情 Organization 字段
  Map<String, dynamic>? get _msOrg =>
      widget.detail?['Organization'] as Map<String, dynamic>?;

  String get _displayName {
    if (widget.source == Source.modelscope) {
      final org = _msOrg;
      final fullName = org?['FullName']?.toString() ?? '';
      if (fullName.isNotEmpty) return fullName;
      return org?['Name']?.toString().isNotEmpty == true
          ? org!['Name'].toString()
          : widget.owner;
    }
    return widget.owner;
  }

  @override
  Widget build(BuildContext context) {
    I18nScope.watch(context);
    final th = Theme.of(context);
    final variant = th.colorScheme.onSurfaceVariant;
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: () {
          final org = _msOrg;
          final isMsSrc = widget.source == Source.modelscope;
          // 魔搭统一用组织 namespace（org.Name）作为主页查询键，
          // 避免详情页把中文全名当成 Path 传给作者页导致模型列表不全
          final orgKey = isMsSrc
              ? (org?['Name']?.toString().trim() ?? '')
              : '';
          final authorKey =
              orgKey.isNotEmpty ? orgKey : widget.owner;
          final followers = isMsSrc ? (org?['FollowerCnt']) : null;
          final members = isMsSrc ? ((org?['MemberCnt'] as num?)?.toInt()) : null;
          final about = isMsSrc ? parseOrgDescription(org?['Description']) : null;
          final site = isMsSrc ? (org?['GithubAddress']?.toString()) : null;
          Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => AuthorPage(
                    source: widget.source,
                    owner: authorKey,
                    headerName: _displayName,
                    headerAvatar: widget.avatar,
                    followers: followers,
                    members: members,
                    about: about,
                    site: site,
                  )));
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AvatarImg(
                  url: widget.avatar ?? '',
                  size: 44,
                  radius: BorderRadius.circular(12),
                  initial: _displayName,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('作者：$_displayName', 'Author: $_displayName'),
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: th.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(_countsText(),
                        style: th.textTheme.bodySmall?.copyWith(color: variant)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, size: 18, color: variant),
            ],
          ),
        ),
      ),
    );
  }

  String _countsText() {
    if (_loading) return tr('正在获取作者信息…', 'Loading author info…');
    if (_error != null || _counts == null) {
      return tr(
          '查看作者主页（模型 / 数据集${widget.source == Source.hf ? ' / 合集' : ''}）',
          'View author profile (models / datasets${widget.source == Source.hf ? ' / collections' : ''})');
    }
    final c = _counts!;
    final parts = [
      tr('模型 ${c.models}', 'Models ${c.models}'),
      tr('数据集 ${c.datasets}', 'Datasets ${c.datasets}'),
    ];
    if (widget.source == Source.hf) {
      parts.add(tr('合集 ${c.collections}', 'Collections ${c.collections}'));
    }
    return parts.join('  ');
  }
}
