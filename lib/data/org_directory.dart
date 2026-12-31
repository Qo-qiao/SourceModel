import 'dart:collection';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants.dart';

/// 发布方归属识别：企业/组织账号 vs 个人账号。
///
/// - **魔搭**：列表条目自带 `Organization` 对象（个人账号是空壳：`Id=0`、
///   `Name`/`FullName` 为空），条目级即可判定，不产生任何请求（见 client_filters）。
/// - **HF**：官方没有公开的「组织列表」接口（`GET /api/organizations` 需登录），
///   只能按命名空间查 `GET /api/organizations/{ns}/overview`：
///   200 → 组织，404 → 个人。结果落盘缓存（组织属性极少变化），
///   二次浏览同一批作者不再发请求。
///
/// 判定结果只有「组织 / 个人 / 未知」三态；未知（网络失败、超出单批上限）
/// 不会被当成个人，避免把组织模型误杀。
class OrgDirectory {
  OrgDirectory(this._dio, this._baseUrl);

  final Dio _dio;
  final String Function() _baseUrl; // 跟随 HF 主/备线路

  static const String _prefsKey = 'org_dir_cache_v1';

  /// 单批最多查多少个未知名空间（首屏作者去重后通常 40~60 个）
  static const int maxLookupsPerBatch = 60;

  /// 并发度：实测 10 路并发 10 个请求约 1.3s
  static const int concurrency = 10;

  final Map<String, bool> _cache = {};
  Future<void>? _loading;
  bool _dirty = false;

  UnmodifiableMapView<String, bool>? _view;

  /// 已判定结果（true=组织，false=个人）；只读视图，供筛选器逐卡查询
  Map<String, bool> get snapshot => _view ??= UnmodifiableMapView(_cache);

  bool? verdict(String namespace) => _cache[namespace];

  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return;
      final m = jsonDecode(raw);
      if (m is Map) {
        m.forEach((k, v) {
          if (v is bool) _cache[k.toString()] = v;
        });
      }
    } catch (_) {
      // 缓存损坏直接忽略，重新积累
    }
  }

  Future<void> _persist() async {
    if (!_dirty) return;
    _dirty = false;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_prefsKey, jsonEncode(_cache));
    } catch (_) {/* 落盘失败不影响本次浏览 */}
  }

  /// 批量判定：只处理未知的命名空间，单批最多 [maxLookupsPerBatch] 个
  Future<void> resolveAll(Iterable<String> namespaces) async {
    await ensureLoaded();
    final todo = <String>[];
    for (final n in namespaces) {
      final ns = n.trim();
      if (ns.isEmpty || _cache.containsKey(ns) || todo.contains(ns)) continue;
      todo.add(ns);
      if (todo.length >= maxLookupsPerBatch) break;
    }
    if (todo.isEmpty) return;
    for (var i = 0; i < todo.length; i += concurrency) {
      final batch = todo.skip(i).take(concurrency).toList();
      await Future.wait(batch.map(_probeAndCache));
    }
    await _persist();
  }

  Future<void> _probeAndCache(String ns) async {
    final v = await _probe(ns);
    if (v == null) return;
    _cache[ns] = v;
    _dirty = true;
  }

  /// 单个探测：200 且带组织信息 → 组织；4xx → 个人；网络异常 → null（未知）
  Future<bool?> _probe(String ns) async {
    final first = _baseUrl();
    final bases = <String>[
      first,
      if (!Api.hfMirrorPreferred)
        first.contains('hf-mirror') ? Api.hfPrimary : Api.hfMirror,
    ];
    for (var i = 0; i < bases.length; i++) {
      final base = bases[i];
      try {
        final resp = await _dio.get(
          '$base/api/organizations/${Uri.encodeComponent(ns)}/overview',
          options: Options(
            validateStatus: (s) => s != null && s < 500,
            receiveTimeout: const Duration(seconds: 8),
          ),
        );
        if (i > 0) Api.hfAutoMirror = true; // 官方不通、备用可达
        if (resp.statusCode == 200) {
          final d = resp.data;
          // 个别线路会用 200 返回 {"error": ...}，必须确认拿到组织名
          return d is Map && d['error'] == null && (d['name'] ?? '') != '';
        }
        return false; // 404 / 4xx：不是组织
      } on DioException catch (e) {
        // 只有连接类问题才换线路；5xx 是服务端明确答复，本次记为未知即可
        final connIssue = e.type == DioExceptionType.connectionError ||
            e.type == DioExceptionType.connectionTimeout ||
            e.type == DioExceptionType.receiveTimeout ||
            e.type == DioExceptionType.sendTimeout ||
            e.type == DioExceptionType.unknown;
        if (!connIssue) return null;
      } catch (_) {
        // 超时、断网：换另一条线路再试
      }
    }
    return null; // 两条线路都不通：保持未知，不写缓存
  }
}
