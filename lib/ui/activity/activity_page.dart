import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../core/constants.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/url_resolver.dart';
import '../../data/avatar_store.dart';
import '../../data/feed_api.dart';
import '../../data/tag_labels.dart';
import '../../main.dart';
import '../author/author_page.dart';
import '../detail/detail_page.dart';
import '../widgets/net_image.dart';

/// 「动态」Tab：企业 / 组织的新模型发布。
///
/// 一条动态 = 一个机构 + 它最新的若干个模型，按发布时间倒序。
/// 两站都没有免登录的「组织列表」接口，自动发现的机构必然不全，所以：
/// · 顶部搜索框：按机构名 / 模型名过滤，搜不到时可一键加入动态；
/// · 「+」：手动添加机构（名称或主页链接，自动识别来源）；
/// · 卡片左滑 / 长按：把不想看的机构从动态里移除（可撤销）。
class ActivityPage extends ConsumerStatefulWidget {
  const ActivityPage({super.key});

  @override
  ConsumerState<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends ConsumerState<ActivityPage> {
  FeedResult? _result;
  bool _loading = true;
  String? _error;
  Source? _filter; // null = 全部

  final _searchCtl = TextEditingController();
  String _query = '';

  /// 手动添加 / 关注的机构（owner.toLowerCase() → 最新发布）
  final Map<String, OrgRelease> _manual = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  Future<void> _load({bool force = false}) async {
    setState(() {
      _loading = _result == null;
      _error = null;
    });
    final svc = ref.read(servicesProvider);
    try {
      final r = await svc.feed.fetch(force: force);
      await _loadFollowed(svc);
      // HF 头像走按需解析（有磁盘缓存，第二次基本不请求）
      final hfOwners = <String>{
        ...r.releases.where((e) => e.source == Source.hf).map((e) => e.owner),
        ..._manual.values
            .where((e) => e.source == Source.hf)
            .map((e) => e.owner),
      }.toList();
      if (hfOwners.isNotEmpty) AvatarStore.I.ensureMany(hfOwners);
      if (!mounted) return;
      setState(() {
        _result = r;
        _loading = false;
        _error = _allReleases.isEmpty
            ? tr('暂时没有获取到组织发布动态', 'No organization releases available yet')
            : null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = tr('动态加载失败，请检查网络后重试',
            'Failed to load Feed. Check your network and retry.');
      });
    }
  }

  /// 拉取手动关注的机构（有界并发，失败只影响该条）
  Future<void> _loadFollowed(AppServices svc) async {
    final store = ref.read(localStoreProvider);
    final targets = <(Source, String)>[];
    for (final key in store.orgFollows) {
      final i = key.indexOf('|');
      if (i <= 0) continue;
      final owner = key.substring(i + 1).trim();
      if (owner.isEmpty || store.isOrgHidden(owner)) continue;
      final name = key.substring(0, i);
      final source = Source.values.firstWhere((e) => e.name == name,
          orElse: () => Source.hf);
      targets.add((source, owner));
    }
    // 已取消关注的机构不再保留旧数据
    final valid = targets.map((t) => t.$2.toLowerCase()).toSet();
    _manual.removeWhere((k, _) => !valid.contains(k));
    for (var i = 0; i < targets.length; i += 4) {
      final batch = targets.skip(i).take(4).toList();
      await Future.wait(batch.map((t) async {
        final r = await svc.feed.latest(t.$1, t.$2);
        if (r != null) _manual[t.$2.toLowerCase()] = r;
      }));
    }
  }

  /// 作者页「关注」是直接写进 orgFollows 的，动态页不用等用户下拉刷新：
  /// 新关注的机构补一条动态，取消关注的立刻从列表里消失。
  Future<void> _syncFollows() async {
    final store = ref.read(localStoreProvider);
    final targets = <(Source, String)>[];
    for (final key in store.orgFollows) {
      final i = key.indexOf('|');
      if (i <= 0) continue;
      final owner = key.substring(i + 1).trim();
      if (owner.isEmpty || store.isOrgHidden(owner)) continue;
      final source = Source.values.firstWhere((e) => e.name == key.substring(0, i),
          orElse: () => Source.hf);
      targets.add((source, owner));
    }
    final valid = targets.map((t) => t.$2.toLowerCase()).toSet();
    final stale = _manual.keys.where((k) => !valid.contains(k)).toList();
    final missing = targets
        .where((t) => !_manual.containsKey(t.$2.toLowerCase()))
        .toList();
    if (stale.isEmpty && missing.isEmpty) return;
    for (final k in stale) {
      _manual.remove(k);
    }
    if (missing.isEmpty) {
      if (mounted) setState(() {});
      return;
    }
    final svc = ref.read(servicesProvider);
    for (var i = 0; i < missing.length; i += 4) {
      final batch = missing.skip(i).take(4).toList();
      await Future.wait(batch.map((t) async {
        final r = await svc.feed.latest(t.$1, t.$2);
        if (r != null) _manual[t.$2.toLowerCase()] = r;
      }));
    }
    final newHf = missing
        .where((t) => t.$1 == Source.hf && _manual.containsKey(t.$2.toLowerCase()))
        .map((t) => t.$2)
        .toList();
    if (newHf.isNotEmpty) AvatarStore.I.ensureMany(newHf);
    if (mounted) setState(() {});
  }

  /// 自动发现 + 手动关注合并（按机构名去重），并过滤已移除的
  List<OrgRelease> get _allReleases {
    final store = ref.read(localStoreProvider);
    final map = <String, OrgRelease>{};
    for (final r in _result?.releases ?? const <OrgRelease>[]) {
      map[r.owner.toLowerCase()] = r;
    }
    for (final e in _manual.entries) {
      map.putIfAbsent(e.key, () => e.value);
    }
    final out = map.values
        .where((r) => !store.isOrgHidden(r.owner))
        .toList()
      ..sort((a, b) => (b.time?.millisecondsSinceEpoch ?? 0)
          .compareTo(a.time?.millisecondsSinceEpoch ?? 0));
    return out;
  }

  bool _matchQuery(OrgRelease r) {
    if (_query.isEmpty) return true;
    final q = _query.toLowerCase();
    if (r.owner.toLowerCase().contains(q)) return true;
    return r.models.any((m) => m.name.toLowerCase().contains(q));
  }

  List<OrgRelease> get _visible {
    final all = _allReleases;
    return all.where((e) {
      if (_filter != null && e.source != _filter) return false;
      return _matchQuery(e);
    }).toList();
  }

  // ---------- 移除 / 撤销 ----------

  void _removeOrg(OrgRelease r) {
    final store = ref.read(localStoreProvider);
    store.hideOrg(r.owner);
    _manual.remove(r.owner.toLowerCase());
    setState(() {});
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(tr('已从动态移除 ${r.label}', 'Removed ${r.label} from Feed')),
        action: SnackBarAction(
          label: tr('撤销', 'Undo'),
          onPressed: () {
            store.restoreOrg(r.owner);
            setState(() {});
          },
        ),
        // 带 action 的 SnackBar 默认 persist=true（超时也不消失），必须显式关掉
        persist: false,
        duration: const Duration(seconds: 3),
      ));
  }

  Future<void> _showOrgMenu(OrgRelease r) async {
    final act = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        I18nScope.watch(ctx);
        return SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.open_in_new),
            title: Text(tr('打开 ${r.label} 的主页', 'Open ${r.label} profile')),
            onTap: () => Navigator.pop(ctx, 'open'),
          ),
          ListTile(
            leading: const Icon(Icons.visibility_off_outlined),
            title: Text(tr('不再关注（从动态移除）', 'Unfollow (remove from Feed)')),
            onTap: () => Navigator.pop(ctx, 'remove'),
          ),
        ]),
        );
      },
    );
    if (!mounted || act == null) return;
    if (act == 'open') _openAuthor(r);
    if (act == 'remove') _removeOrg(r);
  }

  // ---------- 添加机构 ----------

  Future<void> _showAddDialog() async {
    final ctl = TextEditingController();
    var source = _filter ?? Source.hf;
    String? err;
    var busy = false;
    var ownerPreview = '';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSt) {
        I18nScope.watch(ctx);
        // 输入框内容变化：若像站内链接，自动识别来源与机构名
        void onTextChanged(String v) {
          final link = UrlResolver.linkOf(v);
          if (link is ModelEntity) {
            source = link.source;
            ownerPreview = link.owner;
          } else if (link is AuthorEntity) {
            source = link.source;
            ownerPreview = link.owner;
          } else {
            ownerPreview = v.trim();
          }
          setSt(() => err = null);
        }

        Future<void> submit() async {
          final raw = ctl.text.trim();
          if (raw.isEmpty) {
            setSt(() => err = tr('请输入机构名称或主页链接',
                'Enter an organization name or profile link'));
            return;
          }
          var owner = raw;
          var src = source;
          final link = UrlResolver.linkOf(raw);
          if (link is AuthorEntity) {
            owner = link.owner;
            src = link.source;
          } else if (link is ModelEntity) {
            owner = link.owner;
            src = link.source;
          }
          // 名称里不该带路径分隔符
          if (owner.contains('/')) owner = owner.split('/').first;
          if (owner.isEmpty) {
            setSt(() => err = tr('请检查机构名称', 'Please check the organization name'));
            return;
          }
          setSt(() {
            busy = true;
            err = null;
          });
          final r = await ref.read(servicesProvider).feed.latest(src, owner);
          if (!ctx.mounted) return;
          if (r == null) {
            setSt(() {
              busy = false;
              err = tr(
                  '在 ${src.label} 没找到「$owner」，请检查名称后重试',
                  '"$owner" was not found on ${src.label}. Check the name and retry');
            });
            return;
          }
          ref.read(localStoreProvider).followOrg(src, owner);
          _manual[owner.toLowerCase()] = r;
          if (mounted) setState(() {});
          Navigator.pop(ctx);
          if (mounted) {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(SnackBar(
                  content: Text(tr(
                      '已添加 ${r.owner}，发布新模型会出现在动态里',
                      'Added ${r.owner}; new model releases will appear in Feed')),
                  duration: const Duration(seconds: 2)));
          }
        }

        return AlertDialog(
          title: Text(tr('添加机构到动态', 'Add organization to Feed')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                children: [
                  for (final s in const [Source.modelscope, Source.hf])
                    ChoiceChip(
                      label: Text(s == Source.hf
                          ? 'Hugging'
                          : tr('魔搭', 'ModelScope')),
                      selected: source == s,
                      onSelected: (_) => setSt(() => source = s),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctl,
                autofocus: true,
                enabled: !busy,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: tr('机构名称，如 Qwen / deepseek-ai',
                      'Organization name, e.g. Qwen / deepseek-ai'),
                  prefixIcon: const Icon(Icons.link, size: 18),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                onChanged: onTextChanged,
                onSubmitted: (_) => submit(),
              ),
              const SizedBox(height: 8),
              Text(
                ownerPreview.isNotEmpty && ownerPreview != ctl.text.trim()
                    ? tr('识别到机构：$ownerPreview（${source.label}）',
                        'Detected organization: $ownerPreview (${source.label})')
                    : tr('也可以直接粘贴主页链接，自动识别来源与机构名',
                        'Or paste a profile link to auto-detect the source and organization name'),
                style: TextStyle(
                    fontSize: 11.5,
                    color: err != null
                        ? Theme.of(ctx).colorScheme.error
                        : Theme.of(ctx).colorScheme.onSurfaceVariant),
              ),
              if (err != null) ...[
                const SizedBox(height: 6),
                Text(err!,
                    style: TextStyle(
                        fontSize: 12, color: Theme.of(ctx).colorScheme.error)),
              ],
            ],
          ),
          actions: [
            TextButton(
                onPressed: busy ? null : () => Navigator.pop(ctx),
                child: Text(tr('取消', 'Cancel'))),
            FilledButton(
              onPressed: busy ? null : submit,
              child: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(tr('添加', 'Add')),
            ),
          ],
        );
      }),
    );
    // 对话框有退场动画：等它彻底移除后再销毁控制器，避免用到已释放的对象
    Future.delayed(const Duration(milliseconds: 400), ctl.dispose);
  }

  /// 搜索无结果时：把关键词当成机构名一键加入
  Future<void> _addFromQuery() async {
    final raw = _query.trim();
    if (raw.isEmpty) return;
    final link = UrlResolver.linkOf(raw);
    final owner = link is AuthorEntity
        ? link.owner
        : (link is ModelEntity ? link.owner : raw.split('/').first);
    final src = link is AuthorEntity
        ? link.source
        : (link is ModelEntity ? link.source : (_filter ?? Source.hf));
    final r = await ref.read(servicesProvider).feed.latest(src, owner);
    if (!mounted) return;
    if (r == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('在 ${src.label} 没找到「$owner」',
              '"$owner" was not found on ${src.label}')),
          duration: const Duration(seconds: 2)));
      return;
    }
    ref.read(localStoreProvider).followOrg(src, owner);
    _manual[owner.toLowerCase()] = r;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    I18nScope.watch(context);
    final th = Theme.of(context);
    ref.watch(localStoreProvider); // 关注 / 移除变化时刷新列表
    // 作者页点了「关注」→ 这里立即补上这条动态（不必手动刷新）
    ref.listen(localStoreProvider, (_, __) => _syncFollows());
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('动态', 'Feed')),
        actions: [
          IconButton(
            tooltip: tr('刷新', 'Refresh'),
            onPressed: _loading ? null : () => _load(force: true),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 14),
              Text(tr('正在汇总各企业 / 组织的最新发布…',
                      'Aggregating the latest releases from companies / organizations…'),
                  style: const TextStyle(fontSize: 12)),
            ]))
          : RefreshIndicator(
              onRefresh: () => _load(force: true),
              child: ListenableBuilder(
                listenable: AvatarStore.I,
                builder: (_, __) => _buildBody(th),
              ),
            ),
    );
  }

  Widget _buildBody(ThemeData th) {
    final list = _visible;
    final store = ref.read(localStoreProvider);
    final failed = _result != null &&
        (_result!.hfFailed || _result!.msFailed) &&
        _result!.releases.isNotEmpty;
    final counts = _allReleases.where(_matchQuery).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      children: [
        _searchRow(th),
        const SizedBox(height: 8),
        _filterRow(th, counts),
        if (failed)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 4),
            child: Text(
              _result!.hfFailed && _result!.msFailed
                  ? tr('两站均不可达，请检查网络', 'Both sites are unreachable. Check your network')
                  : (_result!.hfFailed
                      ? tr('Hugging 暂时不可达，当前仅显示魔搭发布',
                          'Hugging Face is temporarily unreachable; showing ModelScope releases only')
                      : tr('魔搭暂时不可达，当前仅显示 Hugging 发布',
                          'ModelScope is temporarily unreachable; showing Hugging Face releases only')),
              style: th.textTheme.bodySmall
                  ?.copyWith(color: th.colorScheme.onSurfaceVariant),
            ),
          ),
        if (list.isEmpty)
          _emptyState(th, hasAny: _allReleases.isNotEmpty)
        else
          ...list.map((e) => _swipeableCard(th, e)),
        if (list.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(tr('长按卡片可移除 · 下拉刷新',
                    'Long-press a card to remove · Pull to refresh'),
                textAlign: TextAlign.center,
                style: th.textTheme.bodySmall
                    ?.copyWith(color: th.colorScheme.onSurfaceVariant)),
          ),
        if (store.hiddenOrgCount > 0)
          Center(
            child: TextButton.icon(
              onPressed: () async {
                for (final key in store.orgHidden.toList()) {
                  store.restoreOrg(key);
                }
                setState(() {});
                await _load(force: true);
              },
              icon: const Icon(Icons.restore, size: 16),
              label: Text(tr('恢复已移除的 ${store.hiddenOrgCount} 个机构',
                      'Restore ${store.hiddenOrgCount} removed organizations'),
                  style: const TextStyle(fontSize: 12)),
            ),
          ),
      ],
    );
  }

  Widget _searchRow(ThemeData th) {
    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 40,
            child: TextField(
              controller: _searchCtl,
              textAlignVertical: TextAlignVertical.center,
              style: const TextStyle(fontSize: 13.5),
              decoration: InputDecoration(
                isDense: true,
                hintText: tr('搜索机构或模型', 'Search organizations or models'),
                hintStyle: const TextStyle(fontSize: 13.5),
                prefixIcon: const Icon(Icons.search, size: 18),
                prefixIconConstraints:
                    const BoxConstraints(minWidth: 34, minHeight: 34),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close, size: 16),
                        onPressed: () {
                          _searchCtl.clear();
                          setState(() => _query = '');
                        }),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20)),
                contentPadding:
                    const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
              ),
              onChanged: (v) => setState(() => _query = v.trim()),
            ),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filledTonal(
          tooltip: tr('添加机构', 'Add organization'),
          onPressed: _showAddDialog,
          icon: const Icon(Icons.add, size: 20),
        ),
      ],
    );
  }

  Widget _filterRow(ThemeData th, List<OrgRelease> counts) {
    Widget chip(String label, Source? value) {
      final active = _filter == value;
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: active,
          visualDensity: VisualDensity.compact,
          onSelected: (_) => setState(() => _filter = value),
        ),
      );
    }

    final ms = counts.where((e) => e.source == Source.modelscope).length;
    final hf = counts.where((e) => e.source == Source.hf).length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        chip(tr('全部', 'All'), null),
        chip(tr('魔搭', 'ModelScope') + ' $ms', Source.modelscope),
        chip('Hugging $hf', Source.hf),
      ]),
    );
  }

  Widget _emptyState(ThemeData th, {required bool hasAny}) {
    if (hasAny) {
      // 有动态，但被来源筛选 / 搜索挡住了
      return Padding(
        padding: const EdgeInsets.only(top: 60),
        child: Column(children: [
          const Icon(Icons.filter_alt_off_outlined, size: 40),
          const SizedBox(height: 12),
          Text(
              _query.isEmpty
                  ? tr('当前来源下暂无动态', 'No feed items for this source')
                  : tr('没有匹配「$_query」的机构',
                      'No organizations matching "$_query"'),
              textAlign: TextAlign.center, style: th.textTheme.bodyMedium),
          const SizedBox(height: 12),
          FilledButton.tonal(
            onPressed: () => setState(() {
              _filter = null;
              if (_query.isNotEmpty) {
                _searchCtl.clear();
                _query = '';
              }
            }),
            child: Text(_query.isEmpty
                ? tr('查看全部来源', 'View all sources')
                : tr('清除筛选条件', 'Clear filters')),
          ),
        ]),
      );
    }
    if (_query.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 60),
        child: Column(children: [
          const Icon(Icons.search_off, size: 40),
          const SizedBox(height: 12),
          Text(tr('没有匹配「$_query」的机构',
                  'No organizations matching "$_query"'),
              textAlign: TextAlign.center, style: th.textTheme.bodyMedium),
          const SizedBox(height: 6),
          Text(tr('自动发现的机构不全，可以手动加入',
                  'Auto-discovered organizations may be incomplete; add one manually'),
              style: th.textTheme.bodySmall
                  ?.copyWith(color: th.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            onPressed: _addFromQuery,
            icon: const Icon(Icons.add, size: 16),
            label: Text(tr('把「$_query」加入动态', 'Add "$_query" to Feed')),
          ),
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 80),
      child: Column(children: [
        const Icon(Icons.bolt_outlined, size: 44),
        const SizedBox(height: 12),
        Text(_error ?? tr('暂无动态', 'No feed items'), textAlign: TextAlign.center),
        const SizedBox(height: 12),
        FilledButton.tonal(
          onPressed: () => _load(force: true),
          child: Text(tr('重试', 'Retry')),
        ),
      ]),
    );
  }

  /// 卡片：长按弹出移除 / 打开主页菜单（已按需求取消左滑移除）
  Widget _swipeableCard(ThemeData th, OrgRelease r) {
    return GestureDetector(
      onLongPress: () => _showOrgMenu(r),
      child: _releaseCard(th, r),
    );
  }

  Widget _releaseCard(ThemeData th, OrgRelease r) {
    final name = r.label;
    final isMs = r.source == Source.modelscope;
    final avatar = r.avatar ?? (isMs ? null : AvatarStore.I.urlFor(r.owner));
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _openAuthor(r),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  _avatar(th, avatar, name, isMs),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Flexible(
                            child: Text(name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: th.textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700)),
                          ),
                          const SizedBox(width: 6),
                          _srcTag(th, isMs),
                        ]),
                        const SizedBox(height: 2),
                        Text(
                          tr('发布 ${r.models.length} 个新模型 · ${fmtAgo(r.time)}',
                              '${r.models.length} new models · ${fmtAgo(r.time)}'),
                          style: th.textTheme.bodySmall?.copyWith(
                              color: th.colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right,
                      size: 18, color: th.colorScheme.onSurfaceVariant),
                ]),
              ),
            ),
            const Divider(height: 14),
            ...r.models.map((m) => _modelRow(th, r, m)),
          ],
        ),
      ),
    );
  }

  Widget _modelRow(ThemeData th, OrgRelease r, FeedModel m) {
    final meta = [
      if (m.paramsText.isNotEmpty) m.paramsText,
      if (m.sizeText.isNotEmpty) m.sizeText,
      if (m.tags.isNotEmpty) localizeTag(m.tags.first),
    ].join(' · ');
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _openModel(r, m),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 7),
        child: Row(children: [
          Icon(Icons.view_in_ar_outlined,
              size: 16, color: th.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(m.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: th.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600)),
                if (meta.isNotEmpty)
                  Text(meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: th.textTheme.bodySmall?.copyWith(
                          color: th.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
          Text(fmtAgo(m.time),
              style: th.textTheme.labelSmall
                  ?.copyWith(color: th.colorScheme.onSurfaceVariant)),
        ]),
      ),
    );
  }

  Widget _avatar(ThemeData th, String? url, String name, bool isMs) => AvatarImg(
        url: url ?? '',
        size: 34,
        radius: BorderRadius.circular(17),
        initial: name,
      );

  Widget _srcTag(ThemeData th, bool isMs) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: isMs
              ? th.colorScheme.secondaryContainer
              : th.colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(isMs ? tr('魔搭', 'ModelScope') : 'Hugging',
            style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: isMs
                    ? th.colorScheme.onSecondaryContainer
                    : th.colorScheme.onPrimaryContainer)),
      );

  void _openAuthor(OrgRelease r) {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => AuthorPage(
              source: r.source,
              owner: r.owner,
              headerName: r.label,
              headerAvatar: r.avatar,            )));
  }

  void _openModel(OrgRelease r, FeedModel m) {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ModelDetailPage(
              source: r.source,
              owner: r.owner,
              name: m.name,
              uri: Uri.parse(r.source == Source.hf
                  ? '${Api.hfPrimary}/${m.id}'
                  : '${Api.modelscope}/models/${m.id}'),
            )));
  }
}
