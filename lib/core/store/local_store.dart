import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../constants.dart';

/// 本地数据模型（PLAN §1.1/§4.13：只存"用户自己的整理数据"+ 有 TTL 的浏览缓存；
/// 无 SyncCursor、无 AccountSnapshot、无账号快照表）

class FavoriteItem {
  String source; // modelscope | hf
  String itemId;
  String title;
  String subtitle;
  String? imageUrl;
  String? link;
  Set<String> categories;
  String note;
  int updatedAt;

  FavoriteItem({
    required this.source,
    required this.itemId,
    required this.title,
    this.subtitle = '',
    this.imageUrl,
    this.link,
    Set<String>? categories,
    this.note = '',
    int? updatedAt,
  })  : categories = categories ?? {},
        updatedAt = updatedAt ?? DateTime.now().millisecondsSinceEpoch;

  String get key => '$source|$itemId';

  Map<String, dynamic> toJson() => {
        'source': source,
        'itemId': itemId,
        'title': title,
        'subtitle': subtitle,
        'imageUrl': imageUrl,
        'link': link,
        'categories': categories.toList(),
        'note': note,
        'updatedAt': updatedAt,
      };

  static FavoriteItem fromJson(Map<String, dynamic> j) => FavoriteItem(
        source: j['source'],
        itemId: j['itemId'],
        title: j['title'] ?? '',
        subtitle: j['subtitle'] ?? '',
        imageUrl: j['imageUrl'],
        link: j['link'],
        categories: Set<String>.from(j['categories'] ?? const []),
        note: j['note'] ?? '',
        updatedAt: j['updatedAt'],
      );
}

class DownloadRecord {
  String source;
  String itemId;
  String type; // image | video
  String remoteUrl;
  String? localUri;
  String fileName;
  int? sizeBytes;
  int savedAt;
  String? license;
  String? author;
  String state; // saved | missing | failed

  DownloadRecord({
    required this.source,
    required this.itemId,
    required this.type,
    required this.remoteUrl,
    this.localUri,
    required this.fileName,
    this.sizeBytes,
    int? savedAt,
    this.license,
    this.author,
    this.state = 'saved',
  }) : savedAt = savedAt ?? DateTime.now().millisecondsSinceEpoch;

  String get key => '$source|$itemId|$remoteUrl';

  Map<String, dynamic> toJson() => {
        'source': source,
        'itemId': itemId,
        'type': type,
        'remoteUrl': remoteUrl,
        'localUri': localUri,
        'fileName': fileName,
        'sizeBytes': sizeBytes,
        'savedAt': savedAt,
        'license': license,
        'author': author,
        'state': state,
      };

  static DownloadRecord fromJson(Map<String, dynamic> j) => DownloadRecord(
        source: j['source'],
        itemId: j['itemId'],
        type: j['type'],
        remoteUrl: j['remoteUrl'],
        localUri: j['localUri'],
        fileName: j['fileName'] ?? '',
        sizeBytes: j['sizeBytes'],
        savedAt: j['savedAt'],
        license: j['license'],
        author: j['author'],
        state: j['state'] ?? 'saved',
      );
}

/// 全部本地数据：设置 / 收藏 / 分类 / 备注 / 下载记录
/// 本地库只存用户整理数据 + TTL 浏览缓存；不含任何 Token / 账号快照。
class LocalStore extends ChangeNotifier {
  static final LocalStore I = LocalStore._();

  LocalStore._();

  // ---- 数据 ----
  final List<FavoriteItem> favorites = [];
  final Map<String, Map<String, dynamic>> categoryDefs = {}; // name -> {color, order}
  final List<DownloadRecord> downloads = [];
  String themeMode = 'system'; // system | light | dark
  /// 界面语言：zh（简体中文）| en（English）
  String lang = 'zh';
  String defaultColumns = '2'; // 1 | 2
  /// 启动时默认打开的内容源：hf | modelscope
  String defaultSource = 'hf';
  /// 底部菜单栏：fixed（固定显示）| autoHide（上滑隐藏）
  String navBarMode = 'fixed';
  /// 锁定竖屏（默认开启；关闭后允许横屏）
  bool portraitLock = true;
  /// 启动时自动检查并下载新版本
  bool autoUpdate = false;
  /// 用户偏好：HF 是否走 hf-mirror（国内网络建议开启）
  bool hfMirror = false;
  int unreadBadge = 0;

  // 搜索频率（筛选面板热词 chips 按此动态调整）
  final Map<String, int> searchCounts = {};

  /// 动态页：手动添加关注的组织（key = "source|owner"）。
  /// 两站都没有免登录的「组织列表」接口，自动发现的机构必然不全，
  /// 用户可自行添加，添加后即使自动发现没扫到也一直保留。
  final List<String> orgFollows = [];

  /// 动态页：已从动态里移除的组织（key = "source|owner"），不再展示
  final Set<String> orgHidden = {};

  File? _file;
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final dir = await getApplicationSupportDirectory();
    _file = File('${dir.path}${Platform.pathSeparator}local_store.json');
    if (await _file!.exists()) {
      try {
        final j = jsonDecode(await _file!.readAsString()) as Map<String, dynamic>;
        favorites
          ..clear()
          ..addAll((j['favorites'] as List? ?? [])
              .map((e) => FavoriteItem.fromJson(e)));
        categoryDefs
          ..clear()
          ..addAll(Map<String, Map<String, dynamic>>.from(j['categories'] ?? {}));
        downloads
          ..clear()
          ..addAll((j['downloads'] as List? ?? [])
              .map((e) => DownloadRecord.fromJson(e)));
        themeMode = j['themeMode'] ?? 'system';
        lang = j['lang'] == 'en' ? 'en' : 'zh';
        defaultColumns = j['defaultColumns'] ?? '2';
        defaultSource = j['defaultSource'] == 'modelscope' ? 'modelscope' : 'hf';
        navBarMode = j['navBarMode'] == 'autoHide' ? 'autoHide' : 'fixed';
        // 未记录过时按默认开处理；只有用户明确关掉才留关
        portraitLock = j['portraitLock'] != false;
        autoUpdate = j['autoUpdate'] == true;
        hfMirror = j['hfMirror'] == true;
        searchCounts
          ..clear()
          ..addAll(Map<String, int>.from(j['searchCounts'] ?? {}));
        orgFollows
          ..clear()
          ..addAll((j['orgFollows'] as List? ?? []).map((e) => e.toString()));
        orgHidden
          ..clear()
          ..addAll((j['orgHidden'] as List? ?? []).map((e) => e.toString()));
      } catch (_) {/* 本地文件损坏则重建（收藏/分类/下载记录均以本文件为唯一来源） */}
    }
    Api.hfMirrorPreferred = hfMirror;
    notifyListeners();
  }

  Future<void> _save() async {
    if (_file == null) return;
    final j = {
      'favorites': favorites.map((e) => e.toJson()).toList(),
      'categories': categoryDefs,
      'downloads': downloads.map((e) => e.toJson()).toList(),
      'themeMode': themeMode,
      'lang': lang,
      'defaultColumns': defaultColumns,
      'defaultSource': defaultSource,
      'navBarMode': navBarMode,
      'portraitLock': portraitLock,
      'autoUpdate': autoUpdate,
      'hfMirror': hfMirror,
      'searchCounts': searchCounts,
      'orgFollows': orgFollows,
      'orgHidden': orgHidden.toList(),
    };
    await _file!.writeAsString(jsonEncode(j));
  }

  // ---- 设置（对外提供修改方法，避免外部直接调 notifyListeners）----
  void setColumns(String c) {
    defaultColumns = c;
    _save();
    notifyListeners();
  }

  void setThemeMode(String m) {
    themeMode = m;
    _save();
    notifyListeners();
  }

  /// 切换界面语言：zh | en
  void setLang(String v) {
    final next = v == 'en' ? 'en' : 'zh';
    if (lang == next) return;
    lang = next;
    _save();
    notifyListeners();
  }

  /// 设置启动时默认打开的内容源（hf / modelscope）
  void setDefaultSource(String source) {
    final v = source == 'modelscope' ? 'modelscope' : 'hf';
    if (defaultSource == v) return;
    defaultSource = v;
    _save();
    notifyListeners();
  }

  /// 设置底部菜单栏行为：fixed（固定）/ autoHide（上滑隐藏）
  void setNavBarMode(String mode) {
    final v = mode == 'autoHide' ? 'autoHide' : 'fixed';
    if (navBarMode == v) return;
    navBarMode = v;
    _save();
    notifyListeners();
  }

  /// 设置是否锁定竖屏（屏幕方向由调用方 [applyOrientation] 应用到系统）
  void setPortraitLock(bool lock) {
    if (portraitLock == lock) return;
    portraitLock = lock;
    _save();
    notifyListeners();
  }

  /// 设置启动时是否自动检查并下载新版本
  void setAutoUpdate(bool value) {
    if (autoUpdate == value) return;
    autoUpdate = value;
    _save();
    notifyListeners();
  }

  /// HF 线路偏好：打开后所有 HF 请求直接走 hf-mirror（失败也不再回退官方）
  void setHfMirror(bool enabled) {
    if (hfMirror == enabled) return;
    hfMirror = enabled;
    Api.hfMirrorPreferred = enabled;
    // 关闭时清掉「官方不可达」的运行期标记，重新尝试官方线路
    if (!enabled) Api.hfAutoMirror = false;
    _save();
    notifyListeners();
  }

  // ---- 搜索频率（筛选面板热词来源）----
  void recordSearch(String term) {
    final t = term.trim();
    if (t.isEmpty || t.length > 40) return;
    searchCounts[t] = (searchCounts[t] ?? 0) + 1;
    if (searchCounts.length > 60) {
      // 超限淘汰频次最低的词
      final keys = (searchCounts.keys.toList()
            ..sort((a, b) => searchCounts[a]!.compareTo(searchCounts[b]!)))
          .take(searchCounts.length - 60)
          .toList();
      for (final k in keys) {
        searchCounts.remove(k);
      }
    }
    _save();
  }

  /// 高频搜索词（按频次降序，前 n 个，频次 ≥2 才入选）
  List<String> topSearches(int n) {
    final entries = searchCounts.entries
        .where((e) => e.value >= 2)
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return entries.take(n).map((e) => e.key).toList();
  }

  // ---- 动态页：组织关注 / 移除 ----
  // 关注按「源 + 名称」记录（决定用哪个接口拉数据）；
  // 移除按名称记录（同一机构两站都发布时只留一条动态，移除一次即全部隐藏）。

  static String orgKey(Source source, String owner) =>
      '${source.name}|${owner.trim()}';

  static String _ownerOf(String key) =>
      key.contains('|') ? key.split('|').last.trim().toLowerCase() : key.trim().toLowerCase();

  bool isOrgFollowed(Source source, String owner) {
    final k = orgKey(source, owner).toLowerCase();
    return orgFollows.any((e) => e.toLowerCase() == k);
  }

  bool isOrgHidden(String owner) => orgHidden.contains(owner.trim().toLowerCase());

  /// 手动添加关注（已加入则忽略）
  void followOrg(Source source, String owner) {
    final name = owner.trim();
    if (name.isEmpty || isOrgFollowed(source, name)) return;
    orgFollows.add(orgKey(source, name));
    // 重新关注时解除移除标记
    orgHidden.remove(name.toLowerCase());
    _save();
    notifyListeners();
  }

  void unfollowOrg(Source source, String owner) {
    final k = orgKey(source, owner).toLowerCase();
    final before = orgFollows.length;
    orgFollows.removeWhere((e) => e.toLowerCase() == k);
    if (orgFollows.length == before) return;
    _save();
    notifyListeners();
  }

  /// 从动态里移除某机构（不想关注）
  void hideOrg(String owner) {
    final name = owner.trim();
    if (name.isEmpty) return;
    final key = name.toLowerCase();
    orgHidden.add(key);
    orgFollows.removeWhere((e) => _ownerOf(e) == key);
    _save();
    notifyListeners();
  }

  /// 撤销「移除」（滑动删除后的撤销、或恢复入口）
  void restoreOrg(String owner) {
    final key = owner.trim().toLowerCase();
    if (!orgHidden.remove(key)) return;
    _save();
    notifyListeners();
  }

  /// 已移除的机构数量
  int get hiddenOrgCount => orgHidden.length;

  // ---- 收藏（PLAN §4.3）----
  bool isFavorite(String key) => favorites.any((e) => e.key == key);

  void addFavorite(FavoriteItem item) {
    favorites.removeWhere((e) => e.key == item.key);
    favorites.insert(0, item);
    _save();
    notifyListeners();
  }

  void removeFavorite(String key) {
    favorites.removeWhere((e) => e.key == key);
    _save();
    notifyListeners();
  }

  /// 批量移除收藏（列表多选删除）
  void removeFavorites(Iterable<String> keys) {
    final set = keys.toSet();
    if (set.isEmpty) return;
    favorites.removeWhere((e) => set.contains(e.key));
    _save();
    notifyListeners();
  }

  void updateNote(String key, String note) {
    final f = favorites.where((e) => e.key == key).firstOrNull;
    if (f != null) {
      f.note = note;
      f.updatedAt = DateTime.now().millisecondsSinceEpoch;
      _save();
      notifyListeners();
    }
  }

  void toggleCategory(String key, String cat) {
    final f = favorites.where((e) => e.key == key).firstOrNull;
    if (f != null) {
      f.categories.contains(cat) ? f.categories.remove(cat) : f.categories.add(cat);
      _save();
      notifyListeners();
    }
  }

  // ---- 分类 ----
  void addCategory(String name, {String color = '#4C6EF5'}) {
    if (name.isEmpty || categoryDefs.containsKey(name)) return;
    categoryDefs[name] = {'color': color, 'order': categoryDefs.length};
    _save();
    notifyListeners();
  }

  void removeCategory(String name) {
    // PLAN §4.3：删分类不删收藏
    categoryDefs.remove(name);
    for (final f in favorites) {
      f.categories.remove(name);
    }
    _save();
    notifyListeners();
  }

  // ---- 下载记录（PLAN §4.12）----
  void addDownload(DownloadRecord r) {
    downloads.removeWhere((e) => e.key == r.key);
    downloads.insert(0, r);
    _save();
    notifyListeners();
  }

  void removeDownload(String key) {
    downloads.removeWhere((e) => e.key == key);
    _save();
    notifyListeners();
  }

  /// 批量移除下载记录（列表多选删除）
  void removeDownloads(Iterable<String> keys) {
    final set = keys.toSet();
    if (set.isEmpty) return;
    downloads.removeWhere((e) => set.contains(e.key));
    _save();
    notifyListeners();
  }
}

extension FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
