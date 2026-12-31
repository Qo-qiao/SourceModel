import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../core/constants.dart';
import '../../core/i18n.dart';
import '../../core/url_resolver.dart';
import '../../data/avatar_store.dart';
import '../../data/client_filters.dart';
import '../../main.dart';
import '../author/author_page.dart';
import '../detail/detail_page.dart';
import '../widgets/waterfall.dart';
import 'filter_panel.dart';

/// 「浏览」页（PLAN §4.8/§4.9）：
/// 顶部筛选快捷图标（搜索框左侧，点击弹出侧边抽屉）+
/// 源文字标签（ModelScope | HuggingFace，选中加粗+底部短横线）+
/// 排序快捷折叠 + 统一瀑布流 + 下滑后右下角返回顶部悬浮按钮
class BrowsePage extends ConsumerStatefulWidget {
  const BrowsePage({super.key});

  @override
  ConsumerState<BrowsePage> createState() => _BrowsePageState();
}

class _BrowsePageState extends ConsumerState<BrowsePage> {
  // 扁平双源：魔搭 | HuggingFace
  Source _source = Source.hf;

  final _searchCtl = TextEditingController();
  Timer? _debounce;

  final _scrollCtl = ScrollController();
  bool _showTopBtn = false;

  List<dynamic> _items = [];
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;
  String? _loadMoreError; // 加载更多失败原因（尾部重试按钮显示）
  int _page = 1;
  int _serverSkip = 0; // HF 服务端偏移（客户端过滤后与展示条数解耦）
  bool _hasMore = true;
  String? _scanHint; // 魔搭客户端筛选时的扫描进度提示
  bool _msMoreAfterScan = true; // 多页扫描结束时服务端是否还有下一页
  int _lastScanned = 0; // 最近一次魔搭筛选扫描了多少条模型
  String _loadedQuery = ''; // 当前列表是按哪个关键词拉回来的（清空后判断要不要重载）

  // 筛选（参数透传，§4.5；切源清空）
  final Map<String, String> _filters = {};

  final _scaffoldKey = GlobalKey<ScaffoldState>(); // 打开筛选侧边抽屉

  // 排序：点标签行右侧的「当前排序 ⌄」弹出悬浮菜单（参考 civitai，不再展开成 chip 行）
  static const double _sortMenuWidth = 180;
  static const double _sortItemHeight = 44;
  final _sortTriggerKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    // 启动默认内容源（设置页可切换，默认 ModelScope 综合排序 / HF 热度）
    final defaultSource = ref.read(localStoreProvider).defaultSource;
    _source = defaultSource == 'modelscope' ? Source.modelscope : Source.hf;
    _scrollCtl.addListener(_onScroll);
    _reload();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scrollCtl.dispose();
    _searchCtl.dispose();
    super.dispose();
  }

  void _onScroll() {
    final show = _scrollCtl.hasClients &&
        _scrollCtl.offset > 1.5 * _scrollCtl.position.viewportDimension;
    if (show != _showTopBtn) setState(() => _showTopBtn = show);
    if (_scrollCtl.position.pixels >=
        _scrollCtl.position.maxScrollExtent - 600) {
      _loadMore();
    }
  }

  void _scrollToTop() {
    if (!_scrollCtl.hasClients) return;
    _scrollCtl.animateTo(0,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOutCubic); // easeOutCubic（§4.10）
  }

  String get _searchPlaceholder => switch (_source) {
        Source.hf => tr('搜索 Hugging Face 模型，或粘贴链接',
            'Search Hugging Face models, or paste a link'),
        Source.modelscope => tr('搜索 ModelScope 模型，或粘贴链接',
            'Search ModelScope models, or paste a link'),
      };

  // ---------- 搜索框链接读取（参考 civitai：粘贴直达）----------

  /// 搜索框内容被识别为站内链接（模型 / 组织主页）时的解析结果，否则 null
  PlatformEntity? get _linkInput => UrlResolver.linkOf(_searchCtl.text);

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text(text), duration: const Duration(seconds: 2)));
  }

  /// 打开识别到的链接：模型 → 详情页，作者 / 组织 → 主页，其余降级浏览器页
  Future<void> _openLink(PlatformEntity e) async {
    FocusScope.of(context).unfocus();
    // 链接不是关键词：先清空搜索框，避免把 URL 当检索词带去下一次请求
    if (_searchCtl.text.isNotEmpty) {
      _searchCtl.clear();
      setState(() {});
      // 之前是按关键词筛的列表：清空后回到全部结果
      if (_loadedQuery.isNotEmpty) _reload();
    }
    switch (e) {
      case ModelEntity(:final source, :final owner, :final name):
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => ModelDetailPage(
              source: source, owner: owner, name: name, uri: e.uri),
        ));
      case AuthorEntity(:final source, :final owner):
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => AuthorPage(
              source: source, owner: owner, headerName: owner),
        ));
      case BrowserEntity(:final reason):
        _toast(reason);
    }
  }

  /// 搜索框右侧粘贴按钮：剪贴板是站内链接就直接直达，否则当关键词检索
  Future<void> _pasteAndGo() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = (data?.text ?? '').trim();
    if (text.isEmpty) {
      _toast(tr('剪贴板里没有文本', 'No text in clipboard'));
      return;
    }
    _searchCtl.text = text;
    setState(() {});
    final link = _linkInput;
    if (link != null) {
      await _openLink(link);
      return;
    }
    ref.read(localStoreProvider).recordSearch(text);
    _reload();
  }

  // ---------- 排序悬浮菜单 ----------

  /// 当前源的排序选项（与筛选面板保持一致）
  List<(String, String)> get _sortOptions {
    if (_source == Source.hf) {
      return [
        ('trendingScore', tr('热度', 'Trending')),
        ('downloads', tr('下载量', 'Downloads')),
        ('likes', tr('点赞数', 'Likes')),
        ('lastModified', tr('最近更新', 'Last updated')),
        ('created', tr('创建时间', 'Created')),
      ];
    }
    return [
      ('Default', tr('综合排序', 'Relevance')),
      ('GmtModified', tr('最近更新', 'Last updated')),
      ('DownloadsCount', tr('下载量', 'Downloads')),
      ('StarsCount', tr('Star 数', 'Stars')),
    ];
  }

  /// 当前排序显示名（未选择时取该源默认值的第一项）
  String get _sortLabel {
    final cur = _filters['sort'] ?? _sortOptions.first.$1;
    for (final (v, label) in _sortOptions) {
      if (v == cur) return label;
    }
    return tr('排序', 'Sort');
  }

  /// 弹出排序菜单（悬浮在触发项下方；放不下则翻到上方）。
  ///
  /// 用 showMenu + 浮层绝对坐标定位：锚点局部坐标叠加会偏下，
  /// 这里直接按触发项的全局矩形算上下左右（参考 civitai 浏览页）。
  Future<void> _showSortMenu() async {
    final box =
        _sortTriggerKey.currentContext?.findRenderObject() as RenderBox?;
    final overlayBox =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (box == null || overlayBox == null) return;
    final origin = box.localToGlobal(Offset.zero, ancestor: overlayBox);
    final size = overlayBox.size;

    var left = origin.dx + box.size.width - _sortMenuWidth;
    if (left + _sortMenuWidth > size.width - 8) {
      left = size.width - 8 - _sortMenuWidth;
    }
    if (left < 8) left = 8;

    final menuH = _sortOptions.length * _sortItemHeight + 12;
    var top = origin.dy + box.size.height + 4;
    if (top + menuH > size.height - 8) {
      final above = origin.dy - menuH - 4;
      top = above >= 8 ? above : (size.height - 8 - menuH);
      if (top < 8) top = 8;
    }

    final picked = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
          left, top, size.width - left - _sortMenuWidth, size.height - top),
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      elevation: 8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      items: [
        for (final (v, label) in _sortOptions) _sortMenuItem(v, label),
      ],
    );
    if (picked != null) _applySort(picked);
  }

  /// 排序浮层里的单项：选中项浅主题色底 + 主题色粗体
  PopupMenuItem<String> _sortMenuItem(String value, String label) {
    final cs = Theme.of(context).colorScheme;
    final selected = (_filters['sort'] ?? _sortOptions.first.$1) == value;
    return PopupMenuItem<String>(
      value: value,
      height: _sortItemHeight,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Container(
        height: 38,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: selected ? cs.primary.withValues(alpha: 0.16) : null,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? cs.primary : cs.onSurface,
          ),
        ),
      ),
    );
  }

  void _applySort(String value) {
    setState(() {
      if (value.isEmpty) {
        _filters.remove('sort'); // 恢复默认排序
      } else {
        _filters['sort'] = value;
      }
      _page = 1;
    });
    _reload();
    _scrollToTop();
  }

  // ---------- 数据 ----------

  Future<void> _reload() async {
    _debounce?.cancel();
    _loadedQuery = _searchCtl.text.trim();
    setState(() {
      _loading = true;
      _error = null;
      _page = 1;
      _serverSkip = 0;
      _hasMore = true;
    });
    try {
      final svc = ref.read(servicesProvider);
      List<dynamic> items;
      switch (_source) {
        case Source.hf:
          // 大页量拉取：任务/格式筛选含客户端过滤（镜像端点不支持格式参数）
          items = await svc.hf.fetchModels(
            search: _searchCtl.text,
            pipelineTag: _filters['pipeline_tag'] ?? '',
            filters: _hfFilters,
            sort: _filters['sort'] ?? 'trendingScore',
            limit: 100,
          );
        case Source.modelscope:
          // 魔搭接口不接受筛选参数（实测 Tasks/Filter/Criterion 全被忽略），
          // 只能本地过滤。为了不让「筛出来的结果」与站点实际差太远，
          // 有筛选条件时连续多页扫描，命中足够多再停。
          items = _hasActiveFilter
              ? await _scanModelScope(svc)
              : await svc.ms.fetchModels(
                  search: _searchCtl.text,
                  sortBy: _filters['sort'] ?? 'Default',
                  pageSize: 100,
                );
      }
      final rawLen = items.length;
      items = await _applyFilters(items);
      // HF 备用线路轻提示（§4.8：不点名域名）
      final notice = svc.consumeHfNotice();
      if (notice != null && mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(notice), duration: const Duration(seconds: 2)));
      }
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
        _hasMore = (_source == Source.modelscope && _hasActiveFilter)
            ? _msMoreAfterScan
            : rawLen >= 15;
        _scanHint = null;
      });
      // HF 列表不带头像，后台补全（有缓存，失败不影响列表）
      if (_source == Source.hf) {
        AvatarStore.I
            .ensureMany(items.map((e) => (e.author as String)).toSet());
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _errText(e);
      });
    }
  }

  String _errText(Object e) {
    if (e is DioException) {
      final code = e.response?.statusCode;
      return tr(
          '请求失败${code != null ? '（HTTP $code）' : ''}：${e.type.name}',
          'Request failed${code != null ? ' (HTTP $code)' : ''}: ${e.type.name}');
    }
    return e.toString();
  }

  /// 客户端筛选：委托 client_filters.matchCardFilters（可单测）
  bool _matchFilters(dynamic card) => matchCardFilters(
        _filters,
        card,
        orgByAuthor: ref.read(servicesProvider).orgs.snapshot,
      );

  /// HF 服务端 filter 参数：格式 / 协议 / 语种 / 其他特性（§4.5 参数透传）。
  /// 这些字段可多选，而 HF 的多个 filter 之间是 AND（同时满足），
  /// 多选语义是「满足任一」—— 所以同一字段选了多个值时不下发该字段，
  /// 交给 [matchCardFilters] 在本地按 OR 过滤。
  List<String> get _hfFilters {
    final out = <String>[];
    String single(String key) {
      final vs = (_filters[key] ?? '')
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      return vs.length == 1 ? vs.first : '';
    }

    final lib = single('library');
    if (lib.isNotEmpty) out.add(lib);
    final lic = single('license');
    if (lic.isNotEmpty) out.add('license:$lic');
    final lang = single('language');
    if (lang.isNotEmpty) out.add(lang);
    final other = single('other');
    if (other.isNotEmpty) out.add(other);
    return out;
  }

  /// 发布方=仅企业/组织时，HF 需先把本页作者的归属解析出来（带本地缓存）；
  /// 魔搭条目自带 Organization 字段，无需请求。
  Future<List<dynamic>> _applyFilters(List<dynamic> items) async {
    if (_filters['org'] == 'org' && _source == Source.hf) {
      await ref.read(servicesProvider).orgs.resolveAll(
            items.map((e) => (e as dynamic).author as String),
          );
    }
    return items.where(_matchFilters).toList();
  }

  /// 是否启用了「筛选」（排序不算）
  bool get _hasActiveFilter => _filters.entries
      .any((e) => e.key != 'sort' && e.key != '_search' && e.value.trim().isNotEmpty);

  /// 魔搭多页扫描：接口不支持服务端筛选，只能逐页拉取后本地过滤。
  /// 命中数达到 [target] 或扫到 [maxPages] 页即停止，避免无谓流量。
  Future<List<dynamic>> _scanModelScope(dynamic svc) async {
    const pageSize = 100;
    const maxPages = 14;
    const target = 24;
    final out = <dynamic>[];
    var page = 1;
    var scanned = 0;
    var full = true;
    while (page <= maxPages) {
      final batch = (await svc.ms.fetchModels(
        search: _searchCtl.text,
        sortBy: _filters['sort'] ?? 'Default',
        pageNumber: page,
        pageSize: pageSize,
      )) as List<dynamic>;
      scanned += batch.length;
      full = batch.length >= pageSize;
      out.addAll(batch.where(_matchFilters));
      _page = page;
      if (mounted) {
        setState(() => _scanHint = tr(
            '正在筛选：已扫描 $scanned 个模型，命中 ${out.length} 个',
            'Filtering: scanned $scanned models, ${out.length} matched'));
      }
      if (!full || out.length >= target) break;
      page++;
    }
    if (mounted) setState(() => _scanHint = null);
    _msMoreAfterScan = full;
    _lastScanned = scanned;
    return out;
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final svc = ref.read(servicesProvider);
      List<dynamic> more;
      switch (_source) {
        case Source.hf:
          more = await svc.hf.fetchModels(
            search: _searchCtl.text,
            pipelineTag: _filters['pipeline_tag'] ?? '',
            filters: _hfFilters,
            sort: _filters['sort'] ?? 'trendingScore',
            skip: _serverSkip,
            limit: 100,
          );
          _serverSkip += 100;
        case Source.modelscope:
          more = await svc.ms.fetchModels(
            search: _searchCtl.text,
            sortBy: _filters['sort'] ?? 'Default',
            pageNumber: _page + 1,
            pageSize: 100,
          );
          setState(() => _page++);
      }
      final rawLen = more.length;
      // 去重：服务端重叠返回时按 itemId 过滤；整页重复则判定无更多
      final seen = _items.map((e) => (e.itemId as String)).toSet();
      final dedup = more.where((c) => !seen.contains(c.itemId)).toList();
      more = await _applyFilters(dedup);
      if (!mounted) return;
      setState(() {
        _items = [..._items, ...more];
        _loadingMore = false;
        _loadMoreError = null; // 成功后清除错误
        _hasMore = rawLen >= 10;
      });
    } catch (e) {
      // HTTP 400：翻到超出总页数时官方返回 400，属正常结尾 → 静默停止
      if (e is DioException && e.response?.statusCode == 400) {
        if (mounted) {
          setState(() {
            _loadingMore = false;
            _loadMoreError = null;
            _hasMore = false;
          });
        }
        return;
      }
      // 其他失败：尾部显示原因 + 点击重试（保留 _hasMore）
      if (mounted) {
        setState(() {
          _loadingMore = false;
          _loadMoreError = tr(
              '加载更多失败：${_errText(e)}，点击重试',
              'Failed to load more: ${_errText(e)}. Tap to retry');
        });
      }
    }
  }

  // ---------- 切换 ----------

  void _switchSource(Source s) {
    if (_source == s) return;
    setState(() {
      _source = s;
      _filters.clear(); // 切源清空筛选（§4.8）
      _searchCtl.clear();
      _page = 1;
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(tr('已切换到 ${s.label}，筛选条件已重置',
            'Switched to ${s.label}. Filters were reset')),
        duration: const Duration(milliseconds: 1200)));
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    I18nScope.watch(context);
    final store = ref.watch(localStoreProvider);
    final th = Theme.of(context);

    return Scaffold(
      key: _scaffoldKey,
      // 筛选侧边抽屉（参考抖音侧边栏样式，从左侧滑入）
      drawer: FilterDrawer(
        source: _source,
        initial: Map.of(_filters),
        hotSearches: store.topSearches(10),
        onApply: (f) {
          // 热词点选 → 写入搜索框并按搜索词刷新
          final q = (f.remove('_search') ?? '').trim();
          if (q.isNotEmpty) _searchCtl.text = q;
          setState(() => _filters
            ..clear()
            ..addAll(f));
          _reload();
          _scrollToTop();
        },
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // ---- 顶部浏览栏（§4.9）----
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  // 筛选快捷图标（搜索框左侧）：有生效条件时带小圆点（§4.9）
                  Stack(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.tune),
                        onPressed: () =>
                            _scaffoldKey.currentState?.openDrawer(),
                      ),
                      if (_filters.isNotEmpty)
                        Positioned(
                          right: 10, top: 10,
                          child: Container(
                            width: 8, height: 8,
                            decoration: BoxDecoration(
                              color: th.colorScheme.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    // 搜索栏压到 40dp，和动态页保持一致
                    child: SizedBox(
                      height: 40,
                      child: TextField(
                        controller: _searchCtl,
                        textAlignVertical: TextAlignVertical.center,
                        style: const TextStyle(fontSize: 13.5),
                        decoration: InputDecoration(
                          hintText: _searchPlaceholder,
                          prefixIcon: const Icon(Icons.search, size: 18),
                          prefixIconConstraints:
                              const BoxConstraints(minWidth: 34, minHeight: 34),
                          // 有内容时：识别为链接 → 直达按钮；否则清空按钮；
                          // 空内容 → 粘贴按钮（剪贴板是站内链接就直接打开）
                          suffixIcon: _linkInput != null
                              ? IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: tr('打开链接', 'Open link'),
                                  icon: Icon(Icons.arrow_forward,
                                      size: 18, color: th.colorScheme.primary),
                                  onPressed: () => _openLink(_linkInput!))
                              : _searchCtl.text.isNotEmpty
                                  ? IconButton(
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(Icons.close, size: 16),
                                      onPressed: () {
                                        _searchCtl.clear();
                                        _reload();
                                      })
                                  : IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip:                                           tr('粘贴站内链接直达', 'Paste a site link to open'),
                                      icon: const Icon(Icons.content_paste_go,
                                          size: 17),
                                      onPressed: _pasteAndGo),
                          suffixIconConstraints:
                              const BoxConstraints(minWidth: 34, minHeight: 34),
                        ),
                        onChanged: (v) {
                          setState(() {});
                          // 防抖 300ms（§4.9）：不逐字符请求
                          _debounce?.cancel();
                          _debounce =
                              Timer(const Duration(milliseconds: 300), () {
                            if (v.isEmpty) _reload();
                          });
                        },
                        onSubmitted: (v) {
                          // 站内链接直达：网址不进检索接口
                          final link = _linkInput;
                          if (link != null) {
                            _openLink(link);
                            return;
                          }
                          // 记录搜索频率（筛选面板热词按此动态调整）
                          ref.read(localStoreProvider).recordSearch(v);
                          _reload();
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // ---- 链接识别提示条：粘贴站内链接后出现，点击直接进入 ----
            if (_linkInput != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _openLink(_linkInput!),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                    child: Row(children: [
                      Icon(Icons.link,
                          size: 15, color: th.colorScheme.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          tr('识别到 ${_linkInput!.label}，点击直达',
                              'Detected ${_linkInput!.label} — tap to open'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: th.colorScheme.primary),
                        ),
                      ),
                      Icon(Icons.arrow_forward,
                          size: 14, color: th.colorScheme.primary),
                    ]),
                  ),
                ),
              ),
            const SizedBox(height: 8),
            // ---- 源文字标签（选中加粗+底部短横线）+ 排序（悬浮菜单）----
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(left: 12),
                      children: [
                        _tab(_source == Source.modelscope, 'ModelScope',
                            () => _switchSource(Source.modelscope)),
                        _tab(_source == Source.hf, 'HuggingFace',
                            () => _switchSource(Source.hf)),
                      ],
                    ),
                  ),
                ),
                // 排序：当前排序名 + ⌄，点开是悬浮菜单（图 4 的浮动样式）
                Builder(builder: (ctx) {
                  final active = _filters.containsKey('sort');
                  final color = active
                      ? th.colorScheme.primary
                      : th.colorScheme.onSurfaceVariant;
                  return InkWell(
                    key: _sortTriggerKey,
                    borderRadius: BorderRadius.circular(16),
                    onTap: _showSortMenu,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _sortLabel,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight:
                                  active ? FontWeight.w600 : FontWeight.w500,
                              color: color,
                            ),
                          ),
                          const SizedBox(width: 1),
                          Icon(Icons.keyboard_arrow_down,
                              size: 17, color: color),
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(width: 8),
              ],
            ),
            // ---- 魔搭筛选说明条：接口不支持服务端筛选，结果基于已扫描的模型 ----
            if (_source == Source.modelscope &&
                _hasActiveFilter &&
                _lastScanned > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Row(
                  children: [
                    Icon(Icons.info_outline,
                        size: 13, color: th.colorScheme.onSurfaceVariant),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        tr('魔搭接口不支持服务端筛选：已按当前排序扫描 $_lastScanned 个模型后本地筛选',
                            'ModelScope API has no server-side filtering: scanned $_lastScanned models in the current sort order and filtered locally'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: th.textTheme.bodySmall?.copyWith(
                            fontSize: 11,
                            color: th.colorScheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
            // ---- 排序改为悬浮菜单后，列表直接从这里开始 ----
            const Divider(height: 1),
            // ---- 瀑布流 ----
            Expanded(
              child: Stack(
                children: [
                  if (_loading)
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(),
                          // 组织识别 / 多页扫描都要等一会儿，给一句进度说明
                          if (_scanHint != null ||
                              (_source == Source.hf &&
                                  _filters['org'] == 'org')) ...[
                            const SizedBox(height: 12),
                            Text(
                                _scanHint ??
                                    tr('正在识别发布方（企业 / 组织）…',
                                        'Identifying publishers (companies / organizations)…'),
                                textAlign: TextAlign.center,
                                style: th.textTheme.bodySmall),
                          ],
                        ],
                      ),
                    )
                  else if (_error != null)
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          FilledButton.tonal(onPressed: _reload, child: Text(tr('重试', 'Retry'))),
                        ],
                      ),
                    )
                  else
                    UnifiedWaterfall(
                      cards: _items,
                      columns: 1,
                      controller: _scrollCtl,
                      isLoadingMore: _loadingMore,
                      onRefresh: _reload,
                      onLoadMore: _loadMore,
                      emptyText: tr('站点返回为空', 'The site returned no results'),
                      trailing: [
                        if (_loadMoreError != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 24),
                            child: Center(
                              child: OutlinedButton.icon(
                                onPressed: _loadMore,
                                icon: const Icon(Icons.refresh, size: 16),
                                label: Text(_loadMoreError!,
                                    style: const TextStyle(fontSize: 12)),
                              ),
                            ),
                          ),
                      ],
                    ),
                  // 返回顶部悬浮按钮（§4.10）
                  // 注意：Positioned 必须是 Stack 直接子级，AnimatedOpacity 放在内层，
                  // 否则上滑 1.5 屏触发显示时布局抛异常 → 列表变灰卡死
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: AnimatedOpacity(
                      opacity: _showTopBtn ? 1 : 0,
                      duration: const Duration(milliseconds: 180),
                      child: _showTopBtn
                          ? Semantics(
                              label: tr('返回顶部', 'Back to top'),
                              child: FloatingActionButton.small(
                                heroTag: 'browse-top',
                                onPressed: _scrollToTop,
                                child: const Icon(Icons.arrow_upward),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 顶部文字标签（参考样式）：
  /// 选中 — 加粗、字号略大、底部主题色短横线；未选中 — 常规灰字。
  Widget _tab(bool active, String label, VoidCallback onTap) {
    final th = Theme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: active ? 15 : 14,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: active
                    ? th.colorScheme.onSurface
                    : th.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            // 短下划线：选中显示主题色，未选中透明占位保持高度一致
            Container(
              width: 18,
              height: 2.5,
              decoration: BoxDecoration(
                color: active ? th.colorScheme.primary : Colors.transparent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
