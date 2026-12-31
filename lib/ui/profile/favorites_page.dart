import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/i18n.dart';
import '../../core/store/local_store.dart';
import '../../main.dart';
import '../detail/detail_page.dart';
import '../widgets/net_image.dart';

/// 「收藏」页：收藏内容管理 + 下载记录管理。
///
/// 两个分组都支持搜索、单条删除与多选批量删除（长按或右上角进入选择模式）；
/// 收藏分组额外支持本地分类（一项可归多类）、备注编辑、左滑移除。
/// 点击条目进入模型详情页，备注 / 分类走行尾的编辑按钮。
class FavoritesPage extends ConsumerStatefulWidget {
  const FavoritesPage({super.key});

  @override
  ConsumerState<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends ConsumerState<FavoritesPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;
  final _searchCtl = TextEditingController();
  final _noteCtl = TextEditingController();
  String _search = '';
  String? _activeCat;

  bool _selectMode = false;
  final Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 2, vsync: this)
      ..addListener(() {
        if (_tab.indexIsChanging) return;
        if (_selectMode || _selected.isNotEmpty) {
          setState(() {
            _selectMode = false;
            _selected.clear();
          });
        } else {
          setState(() {}); // 切分组后重建列表
        }
      });
  }

  @override
  void dispose() {
    _tab.dispose();
    _searchCtl.dispose();
    _noteCtl.dispose();
    super.dispose();
  }

  bool get _isFavTab => _tab.index == 0;

  List<FavoriteItem> _favoritesOf(LocalStore store) => store.favorites
      .where((f) =>
          (_activeCat == null || f.categories.contains(_activeCat)) &&
          (_search.isEmpty ||
              f.title.contains(_search) ||
              f.note.contains(_search) || // 备注参与搜索
              f.subtitle.contains(_search)))
      .toList();

  List<DownloadRecord> _downloadsOf(LocalStore store) => store.downloads
      .where((d) =>
          _search.isEmpty ||
          d.fileName.contains(_search) ||
          d.source.contains(_search) ||
          d.itemId.contains(_search) ||
          d.remoteUrl.contains(_search))
      .toList();

  void _exitSelect() => setState(() {
        _selectMode = false;
        _selected.clear();
      });

  void _toggleSelect(String key) => setState(() {
        if (!_selected.remove(key)) _selected.add(key);
      });

  @override
  Widget build(BuildContext context) {
    I18nScope.watch(context);
    final store = ref.watch(localStoreProvider);
    final th = Theme.of(context);
    final favs = _favoritesOf(store);
    final dls = _downloadsOf(store);
    final visible = _isFavTab ? favs.map((e) => e.key) : dls.map((e) => e.key);
    final total = _isFavTab ? favs.length : dls.length;
    final allSelected =
        total > 0 && visible.every((k) => _selected.contains(k));

    return Scaffold(
      appBar: AppBar(
        leading: _selectMode
            ? IconButton(
                tooltip: tr('退出选择', 'Exit selection'),
                icon: const Icon(Icons.close),
                onPressed: _exitSelect,
              )
            : null,
        title: Text(_selectMode
            ? tr('已选 ${_selected.length} 项', '${_selected.length} selected')
            : tr('收藏', 'Saved')),
        actions: _selectMode
            ? [
                IconButton(
                  tooltip: allSelected
                      ? tr('取消全选', 'Deselect all')
                      : tr('全选', 'Select all'),
                  icon: Icon(allSelected
                      ? Icons.deselect
                      : Icons.select_all),
                  onPressed: total == 0
                      ? null
                      : () => setState(() {
                            if (allSelected) {
                              _selected.clear();
                            } else {
                              _selected.addAll(visible);
                            }
                          }),
                ),
                IconButton(
                  tooltip: tr('删除所选', 'Delete selected'),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: _selected.isEmpty ? null : _deleteSelected,
                ),
              ]
            : [
                if (_isFavTab)
                  IconButton(
                    tooltip: tr('新建分类', 'New category'),
                    icon: const Icon(Icons.create_new_folder_outlined),
                    onPressed: () => _newCategory(context),
                  ),
                IconButton(
                  tooltip: tr('多选', 'Multi-select'),
                  icon: const Icon(Icons.checklist),
                  onPressed: total == 0
                      ? null
                      : () => setState(() => _selectMode = true),
                ),
              ],
        bottom: _selectMode
            ? null
            : TabBar(
                controller: _tab,
                tabs: [
                  Tab(text: tr('收藏 ${store.favorites.length}',
                      'Saved ${store.favorites.length}')),
                  Tab(text: tr('下载记录 ${store.downloads.length}',
                      'Downloads ${store.downloads.length}')),
                ],
              ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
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
                        prefixIcon: const Icon(Icons.search, size: 18),
                        prefixIconConstraints:
                            const BoxConstraints(minWidth: 34, minHeight: 34),
                        hintText: _isFavTab
                            ? tr('搜索收藏 / 备注', 'Search saved / notes')
                            : tr('搜索文件名 / 来源', 'Search filename / source'),
                        hintStyle: const TextStyle(fontSize: 13),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(20)),
                        contentPadding: const EdgeInsets.symmetric(
                            vertical: 6, horizontal: 8),
                      ),
                      onChanged: (v) => setState(() => _search = v),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(tr('共 $total 项', '$total items'), style: th.textTheme.bodySmall),
              ],
            ),
          ),
          // 分类筛选（仅收藏分组；选择模式下隐藏，避免误触）
          if (_isFavTab && !_selectMode)
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    // Center：胶囊在 44 高的轨道里上下居中，勾选图标不会顶到边上
                    child: Center(
                      child: ChoiceChip(
                        label: Text(tr('全部', 'All')),
                        selected: _activeCat == null,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onSelected: (_) => setState(() => _activeCat = null),
                      ),
                    ),
                  ),
                  for (final c in store.categoryDefs.keys)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Center(
                            child: ChoiceChip(
                                label: Text(c),
                                selected: _activeCat == c,
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                onSelected: (_) =>
                                    setState(() => _activeCat = c)),
                          ),
                          GestureDetector(
                            onTap: () => _delCategory(c),
                            child: const Padding(
                              padding: EdgeInsets.only(left: 2, right: 6),
                              child: Icon(Icons.close, size: 14),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          const Divider(height: 8),
          Expanded(
            child: _isFavTab ? _favList(th, store, favs) : _dlList(th, dls),
          ),
        ],
      ),
    );
  }

  // ---------------- 收藏列表 ----------------

  Widget _favList(ThemeData th, LocalStore store, List<FavoriteItem> items) {
    if (items.isEmpty) {
      return _empty(
          th, tr('暂无收藏，去浏览页点 ♥ 收藏', 'No saved items yet. Tap ♥ on the Browse page to save.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final f = items[i];
        final checked = _selected.contains(f.key);
        final tile = Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: _selectMode
                ? Checkbox(
                    value: checked,
                    onChanged: (_) => _toggleSelect(f.key),
                  )
                : (f.imageUrl != null
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: NetImage(
                            url: f.imageUrl!,
                            width: 48,
                            height: 48,
                            targetWidth: 96,
                            fallback:
                                const SizedBox(width: 48, height: 48)),
                      )
                    : const Icon(Icons.bookmark_outline)),
            title: Text(f.title,
                maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
                '${f.subtitle}\n${f.categories.isEmpty ? tr('未分类', 'Uncategorized') : f.categories.join(' / ')}'
                '${f.note.isEmpty ? '' : '\n${tr('备注：', 'Note: ')}${f.note}'}',
                maxLines: 4,
                overflow: TextOverflow.ellipsis),
            isThreeLine: true,
            trailing: _selectMode
                ? null
                : Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                      tooltip: tr('备注 / 分类', 'Note / Categories'),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.edit_note, size: 22),
                      onPressed: () => _editItem(context, f),
                    ),
                    const Icon(Icons.chevron_right, size: 16),
                  ]),
            onTap: _selectMode
                ? () => _toggleSelect(f.key)
                : () => _openDetail(f),
            onLongPress: _selectMode
                ? null
                : () => setState(() {
                      _selectMode = true;
                      _selected.add(f.key);
                    }),
          ),
        );
        if (_selectMode) return tile;
        return Dismissible(
          key: ValueKey('fav-${f.key}'),
          direction: DismissDirection.endToStart,
          background: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 20),
            color: Theme.of(context).colorScheme.errorContainer,
            child: Icon(Icons.delete,
                color: Theme.of(context).colorScheme.onErrorContainer),
          ),
          onDismissed: (_) => store.removeFavorite(f.key),
          child: tile,
        );
      },
    );
  }

  // ---------------- 下载记录列表 ----------------

  Widget _dlList(ThemeData th, List<DownloadRecord> items) {
    if (items.isEmpty) return _empty(th, tr('暂无下载记录', 'No download records yet'));
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final d = items[i];
        final checked = _selected.contains(d.key);
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: _selectMode
                ? Checkbox(
                    value: checked,
                    onChanged: (_) => _toggleSelect(d.key),
                  )
                : Icon(d.type == 'video'
                    ? Icons.movie_outlined
                    : Icons.image_outlined),
            title: Text(d.fileName,
                maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
                '${d.source} · ${d.type == 'video' ? tr('视频', 'Video') : tr('图片', 'Image')} · ${_stateLabel(d.state)}'
                '${d.sizeBytes != null ? ' · ${_fmtBytes(d.sizeBytes!)}' : ''}\n'
                '${tr('保存于', 'Saved at')} ${DateTime.fromMillisecondsSinceEpoch(d.savedAt).toString().split('.').first}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis),
            isThreeLine: true,
            trailing: _selectMode
                ? null
                : IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _confirmDel(d),
                  ),
            onTap: _selectMode ? () => _toggleSelect(d.key) : null,
            onLongPress: _selectMode
                ? null
                : () => setState(() {
                      _selectMode = true;
                      _selected.add(d.key);
                    }),
          ),
        );
      },
    );
  }

  Widget _empty(ThemeData th, String text) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.inbox_outlined,
                size: 30, color: th.colorScheme.outline),
            const SizedBox(height: 10),
            Text(text, style: th.textTheme.bodySmall),
          ],
        ),
      );

  String _stateLabel(String state) => switch (state) {
        'saved' => tr('已保存', 'Saved'),
        'missing' => tr('文件缺失', 'File missing'),
        'failed' => tr('失败', 'Failed'),
        _ => state,
      };

  String _fmtBytes(int b) {
    if (b >= 1 << 30) return '${(b / (1 << 30)).toStringAsFixed(1)} GB';
    if (b >= 1 << 20) return '${(b / (1 << 20)).toStringAsFixed(1)} MB';
    if (b >= 1 << 10) return '${(b / (1 << 10)).toStringAsFixed(0)} KB';
    return '$b B';
  }

  // ---------------- 删除 ----------------

  Future<void> _deleteSelected() async {
    final store = ref.read(localStoreProvider);
    final n = _selected.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(tr('删除 $n 项', 'Delete $n items')),
        content: Text(_isFavTab
            ? tr('确定删除选中的 $n 条收藏吗？删除后不可恢复。',
                'Delete the $n selected saved items? This cannot be undone.')
            : tr('确定删除选中的 $n 条下载记录吗？\n（仅删除记录，不影响已保存的文件）',
                'Delete the $n selected download records?\n(Only the records are removed; saved files are kept.)')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('取消', 'Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('删除', 'Delete'))),
        ],
      ),
    );
    if (ok != true) return;
    final keys = _selected.toList();
    if (_isFavTab) {
      store.removeFavorites(keys);
    } else {
      store.removeDownloads(keys);
    }
    if (!mounted) return;
    setState(() {
      _selected.clear();
      _selectMode = false;
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr('已删除 $n 项', 'Deleted $n items'))));
  }

  void _confirmDel(DownloadRecord d) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(tr('删除记录', 'Delete record')),
        content: Text(tr(
            '确定删除「${d.fileName}」的下载记录吗？\n（仅删除记录，不影响已保存的文件）',
            'Delete the download record for "${d.fileName}"?\n(Only the record is removed; the saved file is kept.)')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: Text(tr('取消', 'Cancel'))),
          FilledButton(
              onPressed: () {
                LocalStore.I.removeDownload(d.key);
                Navigator.pop(context);
              },
              child: Text(tr('删除', 'Delete'))),
        ],
      ),
    );
  }

  // ---------------- 分类 ----------------

  void _newCategory(BuildContext context) {
    final ctl = TextEditingController();
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(tr('新建分类', 'New category')),
        content: TextField(
            controller: ctl,
            autofocus: true,
            decoration: InputDecoration(hintText: tr('分类名', 'Category name'))),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: Text(tr('取消', 'Cancel'))),
          FilledButton(
              onPressed: () {
                LocalStore.I.addCategory(ctl.text.trim());
                Navigator.pop(context);
              },
              child: Text(tr('创建', 'Create'))),
        ],
      ),
    );
  }

  void _delCategory(String name) {
    // 删分类不删收藏
    LocalStore.I.removeCategory(name);
    if (_activeCat == name) _activeCat = null;
    setState(() {});
  }

  // ---------------- 备注 / 分类编辑 ----------------

  /// 打开该收藏对应的模型详情页：收藏时 itemId 存的就是 owner/name
  void _openDetail(FavoriteItem f) {
    final source = f.source == 'modelscope' ? Source.modelscope : Source.hf;
    final segs = f.itemId.split('/');
    final owner = segs.length > 1 ? segs.first : '';
    final name = segs.length > 1 ? segs.skip(1).join('/') : f.itemId;
    final fallback = source == Source.hf
        ? '${Api.hfPrimary}/${f.itemId}'
        : '${Api.modelscope}/models/${f.itemId}';
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ModelDetailPage(
        source: source,
        owner: owner,
        name: name,
        uri: Uri.parse(f.link ?? fallback),
      ),
    ));
  }

  void _editItem(BuildContext context, FavoriteItem f) {
    final store = LocalStore.I;
    final th = Theme.of(context);
    _noteCtl.text = f.note;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: StatefulBuilder(
          builder: (context, setSheet) => Container(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(f.title,
                    style: th.textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: 12),
                Text(tr('备注（自动保存）', 'Note (auto-saved)'), style: th.textTheme.bodySmall),
                TextField(
                  controller: _noteCtl,
                  maxLines: 3,
                  maxLength: 2000,
                  decoration: InputDecoration(
                      hintText: tr('记录用处、来源或参数要点…',
                          'Usage, source, or key parameters…')),
                  onChanged: (v) => store.updateNote(f.key, v),
                ),
                const SizedBox(height: 12),
                Text(tr('分类（一项可归多类）', 'Categories (multiple allowed)'),
                    style: th.textTheme.bodySmall),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final c in store.categoryDefs.keys)
                      FilterChip(
                        label: Text(c),
                        selected: f.categories.contains(c),
                        onSelected: (_) {
                          store.toggleCategory(f.key, c);
                          setSheet(() {});
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonal(
                      onPressed: () => Navigator.pop(context),
                      child: Text(tr('完成', 'Done'))),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
