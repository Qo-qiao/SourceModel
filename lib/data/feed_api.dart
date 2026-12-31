import 'package:dio/dio.dart';

import '../core/constants.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import 'org_directory.dart';
import 'tag_labels.dart';

/// 一条「发布」里的单个模型
class FeedModel {
  final String id; // owner/name
  final String name;
  final DateTime? time;
  final String sizeText; // 体积（魔搭有，HF 列表没有 → 空串）
  final String paramsText; // 参数量（名字解析）
  final List<String> tags;

  FeedModel({
    required this.id,
    required this.name,
    this.time,
    this.sizeText = '',
    this.paramsText = '',
    this.tags = const [],
  });

  String get owner => id.contains('/') ? id.split('/').first : '';
}

/// 一家企业 / 组织最近发布的模型（同一组织聚合为一条动态）
class OrgRelease {
  final Source source;
  final String owner;
  /// 展示名：魔搭组织优先使用中文全名（Organization.FullName），
  /// 为空时回退 [owner]；[owner] 始终作为筛选/关注用的稳定标识。
  final String displayName;
  final String? avatar;
  final DateTime? time; // 该组织最新模型的发布时间
  final List<FeedModel> models; // 最新在前

  OrgRelease({
    required this.source,
    required this.owner,
    this.displayName = '',
    this.avatar,
    this.time,
    required this.models,
  });

  String get label => displayName.isNotEmpty ? displayName : owner;

  /// 同一组织在两个源都发布时合并为一条：保留较新的发布信息，
  /// 模型按名称去重后补足（最多 3 个），避免动态里出现两条 Qwen。
  OrgRelease merge(OrgRelease other) {
    final base = (other.time?.millisecondsSinceEpoch ?? 0) >
            (time?.millisecondsSinceEpoch ?? 0)
        ? other
        : this;
    final alt = identical(base, this) ? other : this;
    final names = base.models.map((m) => m.name).toSet();
    final models = [
      ...base.models,
      ...alt.models.where((m) => !names.contains(m.name)),
    ].take(3).toList();
    return OrgRelease(
      source: base.source,
      owner: base.owner,
      displayName: base.displayName.isNotEmpty ? base.displayName : alt.displayName,
      avatar: base.avatar ?? alt.avatar,
      time: base.time,
      models: models,
    );
  }
}

class FeedResult {
  final List<OrgRelease> releases;
  final bool hfFailed;
  final bool msFailed;

  FeedResult(this.releases,
      {this.hfFailed = false, this.msFailed = false});
}

/// 「动态」数据源：企业 / 组织的新模型发布。
///
/// 两站都没有免登录的「组织列表」接口，所以先用各自的「热门 / 推荐」列表
/// 反推候选组织，再逐个组织取最近发布的模型：
///
/// · HF：`/api/models?sort=likes` 取热门模型 → 命名的 namespace 用
///   [OrgDirectory] 判定组织（结果落盘缓存）→ 对组织取
///   `/api/models?author=X&sort=createdAt`。
/// · 魔搭：`PUT /api/v1/models`（SortBy=Default，推荐位以官方组织为主）→
///   条目自带 `Organization.Id > 0` 即组织 → 对组织取
///   `PUT /api/v1/models`（Path=X，SortBy=GmtCreated）。
///
/// 结果在内存里缓存 10 分钟，避免每次切 Tab 都重新扫一遍。
class FeedApi {
  FeedApi(this._hfDio, this._msDio, this._orgs);

  final Dio _hfDio;
  final Dio _msDio;
  final OrgDirectory _orgs;

  static const Duration _ttl = Duration(minutes: 10);
  // 自动发现的机构数：两站都没有免登录的组织列表接口，只能从热门模型反推，
  // 多给一些名额让首屏尽量全（不足的部分由用户手动添加补齐）
  static const int _hfOrgLimit = 16;
  static const int _msOrgLimit = 16;
  static const int _modelsPerOrg = 3;

  FeedResult? _cache;
  DateTime? _cachedAt;
  Future<FeedResult>? _inflight;

  Future<FeedResult> fetch({bool force = false}) async {
    final cached = _cache;
    if (!force &&
        cached != null &&
        _cachedAt != null &&
        DateTime.now().difference(_cachedAt!) < _ttl) {
      return cached;
    }
    // 并发调用（Tab 初始化 + 用户下拉刷新）复用同一次请求
    final running = _inflight;
    if (running != null) return running;
    final future = _load();
    _inflight = future;
    try {
      final r = await future;
      _cache = r;
      _cachedAt = DateTime.now();
      return r;
    } finally {
      _inflight = null;
    }
  }

  /// 指定机构的最新发布（动态页「手动添加」用）：
  /// 名称不存在 / 网络失败统一返回 null，由界面提示用户。
  Future<OrgRelease?> latest(Source source, String owner) async {
    final name = owner.trim();
    if (name.isEmpty) return null;
    try {
      if (source == Source.hf) return await _hfLatest(name);
      return await _msLatest(name, null);
    } catch (_) {
      return null;
    }
  }

  Future<FeedResult> _load() async {
    final results = await Future.wait<(List<OrgRelease>, bool)>([
      _guard(_hfReleases),
      _guard(_msReleases),
    ]);
    final merged = <String, OrgRelease>{};
    for (final r in [...results[0].$1, ...results[1].$1]) {
      final key = r.owner.toLowerCase();
      final cur = merged[key];
      merged[key] = cur == null ? r : cur.merge(r);
    }
    final all = merged.values.toList()
      ..sort((a, b) => (b.time?.millisecondsSinceEpoch ?? 0)
          .compareTo(a.time?.millisecondsSinceEpoch ?? 0));
    return FeedResult(
      all,
      hfFailed: results[0].$2,
      msFailed: results[1].$2,
    );
  }

  Future<(List<OrgRelease>, bool)> _guard(
      Future<List<OrgRelease>> Function() run) async {
    try {
      return (await run(), false);
    } catch (_) {
      return (<OrgRelease>[], true);
    }
  }

  // ---------- HF ----------

  /// HF 通用 GET：官方不可达时自动换备用线路（与浏览页一致的容灾）
  Future<dynamic> _hfGet(String path, Map<String, dynamic> query) async {
    Future<dynamic> call(String base) async {
      final resp = await _hfDio.get('$base$path', queryParameters: query);
      return resp.data;
    }

    try {
      return await call(Api.hfBase);
    } on DioException catch (e) {
      if (Api.hfMirrorPreferred) rethrow;
      final code = e.response?.statusCode;
      final networkIssue = e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout ||
          e.type == DioExceptionType.unknown ||
          (code != null && code >= 500);
      if (!networkIssue) rethrow;
      final data = await call(Api.hfMirror);
      Api.hfAutoMirror = true; // 官方不通：后续请求直接走镜像
      return data;
    }
  }

  Future<List<OrgRelease>> _hfReleases() async {
    final data = await _hfGet('/api/models', {
      'sort': 'likes',
      'direction': '-1',
      'limit': 40,
    });
    final list = (data as List).whereType<Map>();
    final owners = <String>[];
    for (final m in list) {
      final id = (m['id'] ?? m['modelId'] ?? '').toString();
      final owner = id.contains('/') ? id.split('/').first : '';
      if (owner.isEmpty || owners.contains(owner)) continue;
      owners.add(owner);
      if (owners.length >= 40) break;
    }
    if (owners.isEmpty) return const [];
    await _orgs.resolveAll(owners);
    final orgs =
        owners.where((o) => _orgs.verdict(o) == true).take(_hfOrgLimit).toList();
    final out = <OrgRelease>[];
    await _forEachLimited<String>(orgs, 4, (ns) async {
      final r = await _hfLatest(ns);
      if (r != null) out.add(r);
    });
    return out;
  }

  Future<OrgRelease?> _hfLatest(String owner) async {
    final data = await _hfGet('/api/models', {
      'author': owner,
      'sort': 'createdAt',
      'direction': '-1',
      'limit': _modelsPerOrg,
    });
    final items = (data as List).whereType<Map>().toList();
    if (items.isEmpty) return null;
    final models = items.map<FeedModel>((m) {
      final id = (m['id'] ?? m['modelId'] ?? '').toString();
      final name = id.contains('/') ? id.split('/').last : id;
      final tags = <String>[];
      if (m['pipeline_tag'] != null) {
        tags.add(isEn
            ? m['pipeline_tag'].toString()
            : localizeTag(m['pipeline_tag'].toString()));
      }
      if (m['library_name'] != null) tags.add(m['library_name'].toString());
      num? params;
      final st = m['safetensors'];
      if (st is Map && st['parameters'] is Map) {
        num sum = 0;
        (st['parameters'] as Map).forEach((_, v) {
          if (v is num) sum += v;
        });
        if (sum > 0) params = sum;
      }
      return FeedModel(
        id: id,
        name: name,
        time: parseTime(m['createdAt']),
        paramsText: params != null ? fmtParamCount(params) : '',
        tags: tags,
      );
    }).toList();
    return OrgRelease(
      source: Source.hf,
      owner: owner,
      displayName: owner,
      time: models.first.time,
      models: models,
    );
  }

  // ---------- 魔搭 ----------

  Future<List<OrgRelease>> _msReleases() async {
    final resp = await _msDio.put('${Api.modelscope}/api/v1/models',
        data: {
          'PageSize': 60,
          'PageNumber': 1,
          'SortBy': 'Default',
        });
    final items = _msItems(resp.data);
    final orgs = <String, Map<String, dynamic>>{}; // owner -> Organization
    for (final m in items) {
      final org = m['Organization'];
      final id = org is Map ? org['Id'] : null;
      final owner = (m['Path'] ?? '').toString();
      if (owner.isEmpty) continue;
      if (id is num && id > 0) {
        orgs.putIfAbsent(owner, () => Map<String, dynamic>.from(org as Map));
        if (orgs.length >= _msOrgLimit) break;
      }
    }
    final out = <OrgRelease>[];
    await _forEachLimited<String>(orgs.keys.toList(), 4, (owner) async {
      final r = await _msLatest(owner, orgs[owner]);
      if (r != null) out.add(r);
    });
    return out;
  }

  Future<OrgRelease?> _msLatest(
      String owner, Map<String, dynamic>? org) async {
    final resp = await _msDio.put('${Api.modelscope}/api/v1/models',
        data: {
          'PageSize': _modelsPerOrg,
          'PageNumber': 1,
          'SortBy': 'GmtCreated',
          'Path': owner,
        });
    final items = _msItems(resp.data);
    if (items.isEmpty) return null;
    // 手动添加的组织没有预先拿到的 Organization 对象，从首条模型里取
    final orgMap = org ??
        (items.first['Organization'] is Map
            ? Map<String, dynamic>.from(items.first['Organization'] as Map)
            : null);
    final models = items.map<FeedModel>((m) {
      final name = (m['Name'] ?? '').toString();
      final tags = <String>[];
      final tasks = m['Tasks'];
      if (tasks is List) {
        for (final t in tasks.take(2)) {
          final text = t is Map
              ? (isEn
                  ? ((t['Name'] ?? t['ChineseName'] ?? '').toString().trim())
                  : ((t['ChineseName'] ?? '').toString().trim().isNotEmpty
                      ? t['ChineseName'].toString().trim()
                      : localizeTag((t['Name'] ?? '').toString())))
              : (isEn ? t.toString() : localizeTag(t.toString()));
          if (text.isNotEmpty && !tags.contains(text)) tags.add(text);
        }
      }
      final storage = m['StorageSize'];
      return FeedModel(
        id: '$owner/$name',
        name: name,
        time: parseTime(m['CreatedTime'] ?? m['LastUpdatedTime']),
        sizeText: storage is num ? fmtBytes(storage) : '',
        paramsText: paramsFromName(name) ?? '',
        tags: tags,
      );
    }).toList();
    return OrgRelease(
      source: Source.modelscope,
      owner: owner,
      displayName: (orgMap?['FullName'] ?? '').toString().trim(),
      avatar: _msAvatar(orgMap),
      time: models.first.time,
      models: models,
    );
  }

  List<Map<String, dynamic>> _msItems(dynamic data) {
    if (data is! Map) return const [];
    final d = data['Data'];
    if (d is! Map) return const [];
    final list = d['Models'];
    if (list is! List) return const [];
    return list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  static const _defaultAvatarMarks = [
    'O1CN01yhHrHg1Pdl3UKPhGc',
    'default_avatar',
    'defaultAvatar',
  ];

  String? _msAvatar(Map<String, dynamic>? org) {
    final url = (org?['Avatar'] ?? '').toString().trim();
    if (url.isEmpty) return null;
    for (final mark in _defaultAvatarMarks) {
      if (url.contains(mark)) return null;
    }
    return url;
  }

  /// 有界并发执行（避免一次打几十个请求）
  Future<void> _forEachLimited<T>(
      List<T> items, int limit, Future<void> Function(T) run) async {
    for (var i = 0; i < items.length; i += limit) {
      await Future.wait(items.skip(i).take(limit).map(run));
    }
  }
}
