import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants.dart';

/// 发布方头像解析（HF）：
/// HF 列表接口不返回头像，官方提供 `GET /api/{organizations|users}/{名称}/avatar`
/// → `{"avatarUrl": "..."}`。这里做三件事：
///   1. 有界并发（同时最多 5 个请求）+ 去重，避免一次列表 30 张卡打爆接口；
///   2. 结果落盘缓存（头像极少变化），下次启动秒开；
///   3. 解析完成后 notifyListeners，卡片自动刷新为真实头像。
///
/// 魔搭不需要走这里：列表条目自带 `Organization.Avatar` / `Avatar` 字段。
class AvatarStore extends ChangeNotifier {
  AvatarStore._();

  static final AvatarStore I = AvatarStore._();

  static const _prefsKey = 'hf_avatar_cache_v1';
  static const _maxConcurrent = 5;

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 4),
    receiveTimeout: const Duration(seconds: 6),
    responseType: ResponseType.plain,
    headers: const {'User-Agent': 'SourceModel/1.3'},
  ));

  final Map<String, String> _cache = {}; // name -> avatarUrl
  final Set<String> _knownMissing = {}; // 确认没有头像的命名空间
  final Set<String> _inflight = {};
  final List<String> _queue = [];
  int _active = 0;

  bool _loaded = false;
  Timer? _saveTimer;

  /// 已解析的头像地址；未知返回 null（调用方回退首字符头像）
  String? urlFor(String author) {
    if (author.isEmpty) return null;
    return _cache[author];
  }

  /// 是否已经尝试过（避免重复请求 / 反复重建）
  bool isResolved(String author) =>
      _cache.containsKey(author) || _knownMissing.contains(author);

  /// 预热磁盘缓存
  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return;
      final data = jsonDecode(raw);
      if (data is Map) {
        for (final e in data.entries) {
          final v = e.value?.toString() ?? '';
          if (v.isNotEmpty) _cache[e.key.toString()] = v;
        }
      }
    } catch (_) {}
  }

  /// 批量预取（列表加载完调用，优先级低于卡片可见时的按需请求）
  Future<void> ensureMany(Iterable<String> authors) async {
    await ensureLoaded();
    for (final a in authors) {
      if (a.isEmpty || isResolved(a) || _inflight.contains(a)) continue;
      if (!_queue.contains(a)) _queue.add(a);
    }
    _pump();
  }

  /// 单个按需请求（卡片渲染时调用；异步返回，不阻塞 build）
  void ensureOne(String author) {
    if (author.isEmpty || isResolved(author) || _inflight.contains(author)) {
      return;
    }
    if (!_queue.contains(author)) _queue.add(author);
    // 放到帧后触发，避免在 build 过程中同步 notify
    scheduleMicrotask(_pump);
  }

  void _pump() {
    while (_active < _maxConcurrent && _queue.isNotEmpty) {
      final name = _queue.removeAt(0);
      if (isResolved(name) || _inflight.contains(name)) continue;
      _inflight.add(name);
      _active++;
      _fetch(name).whenComplete(() {
        _inflight.remove(name);
        _active--;
        _pump();
      });
    }
  }

  Future<void> _fetch(String name) async {
    await ensureLoaded();
    try {
      final url = await _fetchOne('organizations', name) ??
          await _fetchOne('users', name);
      if (url != null && url.isNotEmpty) {
        _cache[name] = url;
        _scheduleSave();
        notifyListeners();
      } else {
        _knownMissing.add(name);
      }
    } catch (_) {
      // 网络失败不记「无头像」，下次再试
    }
  }

  Future<String?> _fetchOne(String kind, String name) async {
    // 国内网络优先走镜像（官方域名常不可达，等超时太久）
    for (final base in Api.hfMirrorPreferred
        ? const [Api.hfMirror]
        : const [Api.hfMirror, Api.hfPrimary]) {
      try {
        final resp = await _dio.get(
          '$base/api/$kind/${Uri.encodeComponent(name)}/avatar',
        );
        if (resp.statusCode != 200) continue;
        final data = jsonDecode(resp.data.toString());
        if (data is Map) {
          final url = (data['avatarUrl'] ?? '').toString().trim();
          if (url.isNotEmpty) return url;
        }
        return null; // 200 但没有头像 → 该类型下没有
      } on DioException catch (e) {
        final code = e.response?.statusCode;
        if (code == 404) return null; // 不是这种账号类型
        // 其他错误换线路再试
      } catch (_) {}
    }
    return null;
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), _flush);
  }

  Future<void> _flush() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_prefsKey, jsonEncode(_cache));
    } catch (_) {}
  }

  Future<void> clearCache() async {
    _cache.clear();
    _knownMissing.clear();
    _queue.clear();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.remove(_prefsKey);
    } catch (_) {}
    notifyListeners();
  }
}
