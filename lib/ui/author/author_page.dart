import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app.dart';
import '../../core/constants.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../data/author_api.dart';
import '../../main.dart';
import '../detail/detail_page.dart';
import '../widgets/net_image.dart';

/// 作者（用户/组织）主页：头像 + 名称 + 关注者/成员 + 关注入口 +
/// 模型 / 数据集 / 合集。
///
/// 两站都没有免登录的「关注」接口（App 已移除账号登录），所以这里的关注是
/// 本地关注：一键把作者加进「动态」，之后它的新模型发布会出现在动态流里
/// （等价于动态页右上角「+」手动添加，但不用先搜名字）。
class AuthorPage extends ConsumerStatefulWidget {
  const AuthorPage({
    super.key,
    required this.source,
    required this.owner,
    this.headerName,
    this.headerAvatar,
    this.followers,
    this.members,
    this.about,
    this.site,
  });

  final Source source;
  final String owner;
  final String? headerName;
  final String? headerAvatar;
  final dynamic followers;
  final int? members;
  final String? about;
  final String? site;

  @override
  ConsumerState<AuthorPage> createState() => _AuthorPageState();
}

class _AuthorPageState extends ConsumerState<AuthorPage> {
  late final AuthorApi _api;
  late Future<AuthorBundle> _future;
  String? _name;
  String? _avatar;
  int _tab = 0; // 0 模型 / 1 数据集 / 2 合集

  /// 模型列表排序（两站通用）：主页一次就拉回全量列表，本地排序即可，
  /// 不用为换排序再打一次接口。默认保持原站返回顺序。
  String _sort = 'default';

  List<(String, String)> get _sortOptions => [
        ('default', tr('默认', 'Default')),
        ('downloads', tr('下载量', 'Downloads')),
        ('likes', tr('点赞数', 'Likes')),
        ('updated', tr('最近更新', 'Last updated')),
      ];

  @override
  void initState() {
    super.initState();
    final svc = ref.read(servicesProvider);
    _api = AuthorApi(svc.hfDio, svc.mainDio);
    _name = widget.headerName;
    _avatar = widget.headerAvatar;
    _future = _api.bundle(widget.source, widget.owner);
    // 魔搭组织加载完成后用中文全名更新标题（链接带过来的是英文命名空间）
    if (widget.source == Source.modelscope) {
      _future.then((b) {
        if (!mounted) return;
        final full = (b.org?['FullName'] ?? '').toString().trim();
        if (full.isNotEmpty && full != _name) setState(() => _name = full);
      }, onError: (_) {});
    }
    if (widget.source == Source.hf) _loadHfOwnerInfo();
  }

  Future<void> _loadHfOwnerInfo() async {
    final info = await _api.hfOwnerInfo(widget.owner);
    if (!mounted || info == null) return;
    setState(() {
      if ((info['fullname'] ?? '').isNotEmpty) _name = info['fullname'];
      if ((info['avatar'] ?? '').isNotEmpty) _avatar = info['avatar'];
    });
  }

  void _openSite(String url) =>
      launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

  // ---------- 关注（本地：「动态」里持续跟踪该作者的发布）----------

  void _toggleFollow(String displayName) {
    final store = ref.read(localStoreProvider);
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    if (store.isOrgFollowed(widget.source, widget.owner)) {
      store.unfollowOrg(widget.source, widget.owner);
      messenger.showSnackBar(SnackBar(
        content: Text(tr('已取消关注 $displayName', 'Unfollowed $displayName')),
        action: SnackBarAction(
          label: tr('撤销', 'Undo'),
          onPressed: () {
            store.followOrg(widget.source, widget.owner);
            if (mounted) setState(() {});
          },
        ),
        // 带 action 的 SnackBar 默认常驻，必须显式关闭
        persist: false,
        duration: const Duration(seconds: 3),
      ));
    } else {
      store.followOrg(widget.source, widget.owner);
      messenger.showSnackBar(SnackBar(
        content: Text(tr('已关注 $displayName，新模型会出现在「动态」里',
              'Following $displayName. New models will appear in Feed')),
        duration: const Duration(seconds: 2),
      ));
    }
    setState(() {});
  }

  String get _siteUrl => widget.source == Source.hf
      ? '${Api.hfPrimary}/${widget.owner}'
      : '${Api.modelscope}/organization/${widget.owner}';

  @override
  Widget build(BuildContext context) {
    I18nScope.watch(context);
    final th = Theme.of(context);
    final isMs = widget.source == Source.modelscope;
    final followed =
        ref.watch(localStoreProvider).isOrgFollowed(widget.source, widget.owner);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('${_name ?? widget.owner} 的主页',
                '${_name ?? widget.owner} · Profile'),
            style: const TextStyle(fontSize: 16)),
        actions: [
          IconButton(
            tooltip: tr('在原站打开', 'Open on original site'),
            icon: const Icon(Icons.open_in_new),
            onPressed: () => _openSite(_siteUrl),
          ),
        ],
      ),
      body: FutureBuilder<AuthorBundle>(
        future: _future,
        builder: (context, snap) {
          final bundle = snap.data;
          final o = bundle?.org ?? const <String, dynamic>{};
          final orgName =
              _str(o, 'FullName').isNotEmpty ? _str(o, 'FullName') : _str(o, 'Name');
          // 魔搭组织优先显示中文全名（官网同款），其次调用方传入的名称；
          // HF 仍用 fullname / owner。
          final name = isMs && orgName.isNotEmpty
              ? orgName
              : (_name?.isNotEmpty == true ? _name! : widget.owner);
          final avatarUrl = _avatar?.isNotEmpty == true
              ? _avatar!
              : (isMs ? _str(o, 'Avatar') : '');
          final followers = isMs ? o['FollowerCnt'] : widget.followers;
          final members =
              isMs ? (o['MemberCnt'] as num?)?.toInt() : widget.members;
          final about =
              isMs ? parseOrgDescription(o['Description']) : (widget.about ?? '');
          final site = isMs ? _str(o, 'GithubAddress') : (widget.site ?? '');
          final counts = bundle?.counts;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // ---- 头部：头像 + 名称 + 关注按钮（右侧）----
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  AvatarImg(
                    url: avatarUrl,
                    size: 56,
                    radius: BorderRadius.circular(14),
                    initial: name,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Flexible(
                            child: Text(name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: th.textTheme.titleLarge
                                    ?.copyWith(fontWeight: FontWeight.w700)),
                          ),
                          if (isMs) ...[
                            const SizedBox(width: 6),
                            Icon(Icons.verified,
                                size: 16, color: th.colorScheme.primary),
                          ],
                        ]),
                        const SizedBox(height: 6),
                        Wrap(spacing: 16, children: [
                          if (followers is num && followers > 0)
                            Text(tr('关注者 ${fmtCount(followers)}',
                                'Followers ${fmtCount(followers)}'),
                                style: th.textTheme.bodySmall?.copyWith(
                                    color: th.colorScheme.onSurfaceVariant)),
                          if (members != null && members > 0)
                            Text(tr('成员 $members', 'Members $members'),
                                style: th.textTheme.bodySmall?.copyWith(
                                    color: th.colorScheme.onSurfaceVariant)),
                          Text(widget.source.label,
                              style: th.textTheme.bodySmall?.copyWith(
                                  color: th.colorScheme.onSurfaceVariant)),
                        ]),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _followButton(th, followed, name),
                ],
              ),
              if (!followed)
                Padding(
                  padding: const EdgeInsets.only(top: 8, left: 70),
                  child: Text(tr('关注后新模型发布会自动出现在「动态」',
                      'New model releases will appear in Feed after following'),
                      style: th.textTheme.bodySmall?.copyWith(
                          fontSize: 11,
                          color: th.colorScheme.onSurfaceVariant)),
                ),
              const SizedBox(height: 14),
              // ---- 统计行 ----
              if (counts != null)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _countChip(th, Icons.smart_toy_outlined, tr('模型', 'Models'),
                        counts.models, 0),
                    _countChip(th, Icons.dataset_outlined, tr('数据集', 'Datasets'),
                        counts.datasets, 1),
                    _countChip(th, Icons.collections_bookmark_outlined, tr('合集', 'Collections'),
                        counts.collections, 2),
                  ],
                ),
              if (snap.hasError)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(children: [
                    Expanded(
                      child: Text(tr('账号信息加载失败：${snap.error}',
                          'Failed to load account info: ${snap.error}'),
                          style: th.textTheme.bodySmall
                              ?.copyWith(color: th.colorScheme.error)),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        _future = _api.bundle(widget.source, widget.owner);
                      }),
                      child: Text(tr('重试', 'Retry')),
                    ),
                  ]),
                ),
              const SizedBox(height: 16),
              // ---- 简介 ----
              if ((about).trim().isNotEmpty) ...[
                Text(tr('简介', 'About'),
                    style: th.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                SelectableText(about.trim(), style: th.textTheme.bodyMedium),
                const SizedBox(height: 16),
              ],
              // ---- 官网 ----
              if (site.isNotEmpty) ...[
                Row(children: [
                  Icon(Icons.language,
                      size: 16, color: th.colorScheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Expanded(
                    child: GestureDetector(
                      onTap: () => _openSite(site),
                      child: Text(site,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: th.textTheme.bodyMedium
                              ?.copyWith(color: th.colorScheme.primary)),
                    ),
                  ),
                ]),
                const SizedBox(height: 16),
              ],
              // ---- 分区内容 ----
              if (snap.connectionState != ConnectionState.done &&
                  bundle == null)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                )
              else if (bundle == null)
                const SizedBox.shrink()
              else
                _section(th, bundle),
              const SizedBox(height: 24),
            ],
          );
        },
      ),
    );
  }

  Widget _section(ThemeData th, AuthorBundle b) {
    final children = switch (_tab) {
      0 => _sortedModels(b.models).map((m) => _modelRow(th, m)).toList(),
      1 => b.datasets.map((d) => _datasetRow(th, d)).toList(),
      _ => b.collections.map((c) => _collectionRow(th, c)).toList(),
    };
    final total = switch (_tab) {
      0 => b.counts.models,
      1 => b.counts.datasets,
      _ => b.counts.collections,
    };
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(
                  switch (_tab) {
                    0 => Icons.smart_toy_outlined,
                    1 => Icons.dataset_outlined,
                    _ => Icons.collections_bookmark_outlined,
                  },
                  size: 16,
                  color: th.colorScheme.primary),
              const SizedBox(width: 6),
              Text(
                  switch (_tab) {
                    0 => tr('模型', 'Models'),
                    1 => tr('数据集', 'Datasets'),
                    _ => tr('合集', 'Collections'),
                  },
                  style: th.textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(width: 6),
              Text('$total',
                  style: th.textTheme.bodySmall
                      ?.copyWith(color: th.colorScheme.onSurfaceVariant)),
              const Spacer(),
              if (_tab == 0 && children.isNotEmpty) _sortMenu(th),
              if (children.isNotEmpty)
                TextButton(
                  onPressed: () => _openSite(_siteUrl),
                  style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact),
                  child: Text(tr('原站查看', 'View on site'),
                      style: TextStyle(fontSize: 12)),
                ),
            ]),
            const SizedBox(height: 4),
            if (children.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(tr('暂无内容', 'No content'),
                    style: th.textTheme.bodySmall
                        ?.copyWith(color: th.colorScheme.onSurfaceVariant)),
              )
            else
              ...children,
            if (total > children.length)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(tr('已显示 ${children.length} 项（共 $total 项）',
                        'Showing ${children.length} of $total items'),
                    style: th.textTheme.bodySmall?.copyWith(
                        fontSize: 11,
                        color: th.colorScheme.onSurfaceVariant)),
              ),
          ],
        ),
      ),
    );
  }

  /// 按当前排序返回模型列表（默认直接沿用原站顺序）
  List<AuthorModelItem> _sortedModels(List<AuthorModelItem> src) {
    if (_sort == 'default' || src.length < 2) return src;
    final out = [...src];
    switch (_sort) {
      case 'downloads':
        out.sort((a, b) => b.downloadsCount.compareTo(a.downloadsCount));
        break;
      case 'likes':
        out.sort((a, b) => b.likesCount.compareTo(a.likesCount));
        break;
      case 'updated':
        // 拿不到更新时间的条目统一沉到末尾，不参与前排竞争
        out.sort((a, b) {
          final ta = a.updatedAt, tb = b.updatedAt;
          if (ta == null) return tb == null ? 0 : 1;
          if (tb == null) return -1;
          return tb.compareTo(ta);
        });
        break;
    }
    return out;
  }

  /// 排序入口：当前排序名 + ⌄，点开是悬浮菜单（与浏览页一致的样式）
  Widget _sortMenu(ThemeData th) {
    final active = _sort != 'default';
    final color =
        active ? th.colorScheme.primary : th.colorScheme.onSurfaceVariant;
    String current = _sortOptions.first.$2;
    for (final (v, label) in _sortOptions) {
      if (v == _sort) current = label;
    }
    return PopupMenuButton<String>(
      tooltip: tr('排序', 'Sort'),
      initialValue: _sort,
      onSelected: (v) => setState(() => _sort = v),
      color: th.colorScheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      itemBuilder: (_) => [
        for (final (v, label) in _sortOptions)
          PopupMenuItem<String>(
            value: v,
            height: 42,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight:
                    _sort == v ? FontWeight.w600 : FontWeight.w400,
                color: _sort == v
                    ? th.colorScheme.primary
                    : th.colorScheme.onSurface,
              ),
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.swap_vert, size: 15, color: color),
          const SizedBox(width: 2),
          Text(current,
              style: TextStyle(
                fontSize: 12,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: color,
              )),
          Icon(Icons.keyboard_arrow_down, size: 16, color: color),
        ]),
      ),
    );
  }

  Widget _countChip(ThemeData th, IconData icon, String label, int n, int tab) {
    final active = _tab == tab;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => setState(() => _tab = tab),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: active
              ? th.colorScheme.primaryContainer
              : th.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon,
              size: 14,
              color: active
                  ? th.colorScheme.onPrimaryContainer
                  : th.colorScheme.onSurfaceVariant),
          const SizedBox(width: 5),
          Text('$label $n',
              style: th.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: active
                      ? th.colorScheme.onPrimaryContainer
                      : th.colorScheme.onSurface)),
        ]),
      ),
    );
  }

  /// 头部右侧的紧凑胶囊：未关注直接加进「动态」，已关注可点掉
  Widget _followButton(ThemeData th, bool followed, String name) {
    final textStyle =
        th.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600);
    final button = followed
        ? OutlinedButton.icon(
            onPressed: () => _toggleFollow(name),
            icon: const Icon(Icons.check, size: 14),
            label: Text(tr('已关注', 'Following')),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
              shape: const StadiumBorder(),
              side: BorderSide(color: th.colorScheme.outlineVariant),
              textStyle: textStyle,
            ),
          )
        : FilledButton.icon(
            onPressed: () => _toggleFollow(name),
            icon: const Icon(Icons.person_add_alt_1, size: 14),
            label: Text(tr('关注', 'Follow')),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
              shape: const StadiumBorder(),
              textStyle: textStyle,
            ),
          );
    return Tooltip(
      message: followed
          ? tr('点击取消关注', 'Tap to unfollow')
          : tr('关注后加入「动态」，跟踪新模型发布',
              'Follow to add to Feed and track new releases'),
      child: button,
    );
  }

  Widget _modelRow(ThemeData th, AuthorModelItem m) {
    final meta = [
      '${m.path}/${m.name}',
      if (m.paramsText.isNotEmpty) m.paramsText,
      if (m.sizeText.isNotEmpty) m.sizeText,
      if (m.downloads != null) '⬇ ${m.downloads}',
      if (m.likes != null) '♥ ${m.likes}',
    ].join('  ·  ');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(m.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: th.textTheme.bodyMedium
              ?.copyWith(fontWeight: FontWeight.w600)),
      subtitle: Text(meta,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: th.textTheme.bodySmall
              ?.copyWith(color: th.colorScheme.onSurfaceVariant)),
      trailing: const Icon(Icons.chevron_right, size: 16),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => ModelDetailPage(
              source: widget.source,
              owner: m.path.isEmpty ? widget.owner : m.path,
              name: m.name,
              uri: Uri.parse(widget.source == Source.hf
                  ? '${Api.hfPrimary}/${m.path}/${m.name}'
                  : '${Api.modelscope}/models/${m.path}/${m.name}')))),
    );
  }

  Widget _datasetRow(ThemeData th, AuthorDatasetItem d) => ListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        leading: Icon(Icons.dataset_outlined,
            size: 18, color: th.colorScheme.onSurfaceVariant),
        title: Text(d.title,
            maxLines: 1, overflow: TextOverflow.ellipsis,
            style: th.textTheme.bodyMedium),
        subtitle: Text('${d.namespace}/${d.name}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: th.textTheme.bodySmall
                ?.copyWith(color: th.colorScheme.onSurfaceVariant)),
        trailing: const Icon(Icons.open_in_new, size: 15),
        onTap: () => _openSite(widget.source == Source.hf
            ? '${Api.hfPrimary}/datasets/${d.namespace}/${d.name}'
            : '${Api.modelscope}/datasets/${d.namespace}/${d.name}'),
      );

  Widget _collectionRow(ThemeData th, AuthorCollection c) => ListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        leading: Icon(Icons.collections_bookmark_outlined,
            size: 18, color: th.colorScheme.onSurfaceVariant),
        title: Text(c.title,
            maxLines: 1, overflow: TextOverflow.ellipsis,
            style: th.textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w600)),
        subtitle: Text(
            '${tr('${c.itemCount} 个条目', '${c.itemCount} items')}${(c.description ?? '').isNotEmpty ? ' · ${c.description}' : ''}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: th.textTheme.bodySmall
                ?.copyWith(color: th.colorScheme.onSurfaceVariant)),
        trailing: const Icon(Icons.open_in_new, size: 15),
        onTap: () => _openSite(c.link),
      );
}

/// 安全取 Map 里的字符串值：键缺失或值为 null 时返回空串
String _str(Map m, String key) => (m[key] ?? '').toString();
