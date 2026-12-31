import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

/// 轻量文本翻译（英 → 简中），参考 civitai 客户端实现，用于模型介绍 / 说明。
///
/// 三级策略：
///   0) 内存 / 磁盘译文缓存：翻过的内容立即返回（断网也能回看）
///   1) 在线免密钥源，按「上次成功 > 有道 > MyMemory > Google」顺序尝试
///   2) 单源失败进入 2 分钟熔断，避免反复等超时
///
/// 在线源现状（2026-11 实测）：
///   - 有道智云 demo（aidemo.youdao.com/trans）：国内直连、免密钥，主力
///   - MyMemory：国际线路，单次 ≤500 字符，超出自动切块
///   - Google gtx / clients5：境外线路，国内多数不可达，作为末位兜底
///
/// 长文本按 ~900 字符切块，块间并发 3 路 —— 比逐段串行快数倍。
class Translator {
  Translator._();

  static final Translator I = Translator._();

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 8),
    receiveTimeout: const Duration(seconds: 16),
    responseType: ResponseType.plain,
    headers: const {
      'User-Agent':
          'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
    },
  ));

  static const int _chunkLen = 900;
  static const int _myMemoryLimit = 450;
  static const int _maxChunks = 40;
  static const int _maxCache = 1500;
  static const int _parallel = 3;

  final Map<String, String> _cache = {};
  final Map<String, Future<String>> _inflight = {};
  final Map<String, int> _cooldownUntil = {};

  bool _diskLoaded = false;
  File? _cacheFile;
  Timer? _saveTimer;
  String? _lastGood;

  /// 已缓存译文条数
  int get cachedCount => _cache.length;

  static dynamic _json(String s) {
    try {
      return jsonDecode(s);
    } catch (_) {
      return null;
    }
  }

  static bool _isCjk(int r) =>
      (r >= 0x4E00 && r <= 0x9FFF) ||
      (r >= 0x3400 && r <= 0x4DBF) ||
      (r >= 0x3040 && r <= 0x30FF) ||
      (r >= 0xAC00 && r <= 0xD7AF);

  /// 中文字符占比够高就不再翻（避免「翻译」把中文改坏）
  static bool mostlyChinese(String s, {double ratio = 0.35}) {
    if (s.isEmpty) return false;
    var cjk = 0;
    var letters = 0;
    for (final r in s.runes) {
      if (_isCjk(r)) {
        cjk++;
        letters++;
      } else if ((r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A)) {
        letters++;
      }
    }
    if (letters == 0) return true;
    return cjk / letters >= ratio;
  }

  /// 是否包含 CJK 字符（中/日/韩）
  static bool containsCjk(String s) {
    for (final r in s.runes) {
      if (_isCjk(r)) return true;
    }
    return false;
  }

  /// 翻译成中文；同一段文字并发调用只发一次请求。
  Future<String> toZh(String text) => _translateTo(text, 'zh');

  /// 翻译成英文；用于选中的中文片段反向翻译。
  Future<String> toEn(String text) => _translateTo(text, 'en');

  Future<String> _translateTo(String text, String target) async {
    final src = text.trim();
    if (src.isEmpty) return '';
    // 已是目标语言就不再翻译（避免「翻译」把中文改成中文 / 英文改成英文）
    if (target == 'zh' && mostlyChinese(src)) return src;
    if (target == 'en' && !containsCjk(src)) return src;
    // 旧版中文缓存 key 保持原样，保证已有磁盘缓存可复用；英文译文加前缀区分
    final key = target == 'zh' ? _hashKey(src) : '$target:${_hashKey(src)}';
    final hit = _cache[key];
    if (hit != null) return hit;
    final running = _inflight[key];
    if (running != null) return running;

    await _loadDiskCache();
    final diskHit = _cache[key];
    if (diskHit != null) return diskHit;

    final task = _translate(src, target);
    _inflight[key] = task;
    try {
      final out = await task;
      _remember(key, out);
      return out;
    } finally {
      _inflight.remove(key);
    }
  }

  /// 翻译 Markdown：``` 代码块 / 行内代码 / 链接地址 / 公式 原样保留，
  /// 只翻正文；相邻段落按 [_chunkLen] 合并后并发翻译，速度更快。
  Future<String> toZhMarkdown(String markdown) async {
    final parts =
        markdown.split(RegExp(r'(```[\s\S]*?```|`[^`\n]+`|\$\$[\s\S]*?\$\$)'));
    // 先把可翻的分片标记出来，再统一收集文本块
    final blocks = <String>[];
    for (final p in parts) {
      if (p.startsWith('```') ||
          (p.startsWith('`') && p.endsWith('`')) ||
          p.startsWith(r'$$')) {
        continue;
      }
      if (p.trim().isEmpty) continue;
      blocks.addAll(splitChunks(p));
    }
    if (blocks.isEmpty) return markdown;

    final translated = List<String>.filled(blocks.length, '');
    var next = 0;
    Future<void> worker() async {
      while (true) {
        final i = next++;
        if (i >= blocks.length) return;
        try {
          translated[i] = await _one(blocks[i], 'zh');
        } catch (_) {
          translated[i] = blocks[i]; // 单块失败保留原文
        }
      }
    }

    final workers = <Future<void>>[];
    for (var i = 0; i < _parallel && i < blocks.length; i++) {
      workers.add(worker());
    }
    await Future.wait(workers);

    // 按原顺序把译文回填到非代码分片
    var cursor = 0;
    final out = StringBuffer();
    for (final p in parts) {
      final isCode = p.startsWith('```') ||
          (p.startsWith('`') && p.endsWith('`')) ||
          p.startsWith(r'$$');
      if (isCode || p.trim().isEmpty) {
        out.write(p);
        continue;
      }
      final n = splitChunks(p).length;
      out.write(translated.sublist(cursor, cursor + n).join('\n\n'));
      cursor += n;
    }
    return out.toString();
  }

  Future<void> ensureCacheLoaded() => _loadDiskCache();

  Future<void> clearCache() async {
    await _loadDiskCache();
    _cache.clear();
    _saveTimer?.cancel();
    try {
      final f = _cacheFile;
      if (f != null && await f.exists()) await f.delete();
    } catch (_) {}
  }

  Future<void> flushCache() async {
    _saveTimer?.cancel();
    await _flush();
  }

  // ---------------- 缓存 ----------------

  /// FNV-1a 64 位散列（避免引入 crypto 依赖），碰撞概率足够低
  static String _hashKey(String s) {
    var h = 0xcbf29ce484222325;
    for (final b in utf8.encode(s)) {
      h ^= b;
      h = (h * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
    }
    return '${s.length}_${h.toUnsigned(64).toRadixString(16)}';
  }

  void _remember(String key, String value) {
    if (_cache.length >= _maxCache) {
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = value;
    _scheduleSave();
  }

  Future<void> _loadDiskCache() async {
    if (_diskLoaded) return;
    _diskLoaded = true;
    try {
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}/translation_cache.json');
      _cacheFile = f;
      if (!await f.exists()) return;
      final raw = await f.readAsString();
      if (raw.isEmpty) return;
      final data = _json(raw);
      if (data is Map) {
        for (final e in data.entries) {
          final v = e.value?.toString() ?? '';
          if (v.isNotEmpty) _cache[e.key.toString()] = v;
        }
      }
    } catch (_) {}
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 3), _flush);
  }

  Future<void> _flush() async {
    final f = _cacheFile;
    if (f == null || _cache.isEmpty) return;
    try {
      await f.writeAsString(jsonEncode(_cache));
    } catch (_) {}
  }

  // ---------------- 翻译主流程 ----------------

  Future<String> _translate(String src, String target) async {
    final chunks = splitChunks(src);
    final out = List<String>.filled(chunks.length, '');
    var next = 0;
    Future<void> worker() async {
      while (true) {
        final i = next++;
        if (i >= chunks.length) return;
        out[i] = await _one(chunks[i], target);
      }
    }

    final workers = <Future<void>>[];
    for (var i = 0; i < _parallel && i < chunks.length; i++) {
      workers.add(worker());
    }
    await Future.wait(workers);
    return out.where((s) => s.isNotEmpty).join('\n');
  }

  Future<String> _one(String s, String target) async {
    final order = _sourceOrder();
    Object? lastErr;
    for (final name in order) {
      final until = _cooldownUntil[name] ?? 0;
      if (DateTime.now().millisecondsSinceEpoch < until) continue;
      try {
        final out = await _dispatch(name, s, target);
        if (out != null && out.trim().isNotEmpty) {
          _lastGood = name;
          _cooldownUntil.remove(name);
          return out.trim();
        }
        _coolDown(name);
      } catch (e) {
        lastErr = e;
        _coolDown(name);
      }
    }
    throw Exception(lastErr == null
        ? '翻译服务暂时不可用（所有翻译源都连不上，请检查网络 / 代理后重试）'
        : '翻译服务暂时不可用（${_describe(lastErr)}）');
  }

  void _coolDown(String name) {
    _cooldownUntil[name] =
        DateTime.now().millisecondsSinceEpoch + 2 * 60 * 1000;
  }

  List<String> _sourceOrder() {
    const all = ['youdao', 'mymemory', 'google', 'google2'];
    final last = _lastGood;
    if (last == null || !all.contains(last)) return all;
    return [last, ...all.where((e) => e != last)];
  }

  Future<String?> _dispatch(String name, String s, String target) =>
      switch (name) {
        'youdao' => _youdao(s, target),
        'mymemory' => _myMemory(s, target),
        'google' => _googleGtx(s, target),
        _ => _googleClients5(s, target),
      };

  static String _describe(Object e) {
    if (e is DioException) {
      final code = e.response?.statusCode;
      if (code != null) return 'HTTP $code';
      return switch (e.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout =>
          '请求超时',
        _ => '网络不可达',
      };
    }
    final s = e.toString();
    return s.length > 60 ? '${s.substring(0, 60)}…' : s;
  }

  // ---------------- 在线源 ----------------

  /// 有道智云 demo 接口（免密钥，国内直连）
  Future<String?> _youdao(String s, String target) async {
    final r = await _dio.post(
      'https://aidemo.youdao.com/trans',
      data: {
        'q': s,
        'from': 'Auto',
        'to': target == 'en' ? 'en' : 'zh-CHS',
      },
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    final data = _json(r.data.toString());
    if (data is! Map) return null;
    final code = data['errorCode']?.toString() ?? '';
    if (code.isNotEmpty && code != '0') return null;
    final list = data['translation'];
    if (list is List) {
      final t = list.map((e) => e?.toString() ?? '').join('\n').trim();
      if (t.isNotEmpty) return t;
    }
    return null;
  }

  /// MyMemory：单次 ≤500 字符，超长自动切小段
  Future<String?> _myMemory(String s, String target) async {
    if (s.length <= _myMemoryLimit) return _myMemoryOnce(s, target);
    final buf = StringBuffer();
    for (final piece in splitByLimit(s, _myMemoryLimit)) {
      final t = await _myMemoryOnce(piece, target);
      if (t == null) return null;
      if (buf.isNotEmpty) buf.write('\n');
      buf.write(t);
    }
    final out = buf.toString().trim();
    return out.isEmpty ? null : out;
  }

  Future<String?> _myMemoryOnce(String s, String target) async {
    final r = await _dio.get('https://api.mymemory.translated.net/get',
        queryParameters: {
          'q': s,
          'langpair': target == 'en' ? 'zh-CN|en' : 'en|zh-CN',
        });
    final data = _json(r.data.toString());
    final t = data is Map
        ? (data['responseData']?['translatedText'] ?? '').toString().trim()
        : '';
    if (t.isEmpty) return null;
    if (t.contains('MYMEMORY WARNING') ||
        t.contains('QUERY LENGTH LIMIT') ||
        t.contains('PLEASE SELECT TWO DISTINCT LANGUAGES')) {
      return null;
    }
    return t;
  }

  Future<String?> _googleGtx(String s, String target) async {
    final r = await _dio.get(
        'https://translate.googleapis.com/translate_a/single',
        queryParameters: {
          'client': 'gtx',
          'sl': 'auto',
          'tl': target == 'en' ? 'en' : 'zh-CN',
          'dt': 't',
          'q': s,
        });
    final data = _json(r.data.toString());
    if (data is List && data.isNotEmpty && data[0] is List) {
      final out = (data[0] as List)
          .map((e) => (e is List && e.isNotEmpty) ? e[0].toString() : '')
          .join();
      if (out.trim().isNotEmpty) return out.trim();
    }
    return null;
  }

  Future<String?> _googleClients5(String s, String target) async {
    final r = await _dio.get('https://clients5.google.com/translate_a/t',
        queryParameters: {
          'client': 'dict-chrome-ex',
          'sl': 'auto',
          'tl': target == 'en' ? 'en' : 'zh-CN',
          'q': s,
        });
    final data = _json(r.data.toString());
    if (data is List && data.isNotEmpty) {
      if (data.first is String) return data.join();
      if (data.first is List) {
        final out = (data.first as List)
            .map((e) => e is List ? e.first.toString() : e.toString())
            .join();
        if (out.trim().isNotEmpty) return out.trim();
      }
    }
    return null;
  }

  // ---------------- 切块 ----------------

  /// 按段落切块（每块 ≤900 字符）；单段过长时按句末标点再切。
  static List<String> splitChunks(String src) {
    final chunks = <String>[];
    final buf = StringBuffer();
    void flush() {
      final v = buf.toString().trim();
      if (v.isNotEmpty) chunks.add(v);
      buf.clear();
    }

    for (final raw in src.split(RegExp(r'\n+'))) {
      final p = raw.trim();
      if (p.isEmpty) continue;
      if (p.length > _chunkLen) {
        flush();
        var rest = p;
        while (rest.length > _chunkLen) {
          var cut = rest.lastIndexOf(RegExp(r'[.!?。！？；;]\s'), _chunkLen - 1);
          if (cut < 200) cut = _chunkLen - 1;
          chunks.add(rest.substring(0, cut + 1).trim());
          rest = rest.substring(cut + 1).trim();
          if (chunks.length >= _maxChunks) return chunks;
        }
        if (rest.isNotEmpty) chunks.add(rest);
      } else {
        if (buf.length + p.length + 2 > _chunkLen) flush();
        if (buf.isNotEmpty) buf.write('\n');
        buf.write(p);
      }
      if (chunks.length >= _maxChunks) {
        flush();
        return chunks;
      }
    }
    flush();
    return chunks;
  }

  /// 硬切（MyMemory 这类有单次长度上限的源用）
  static List<String> splitByLimit(String s, int limit) {
    if (s.length <= limit) return [s];
    final out = <String>[];
    var rest = s;
    while (rest.length > limit) {
      var cut = rest.lastIndexOf(RegExp(r'[.!?。！？；;,\s]'), limit - 1);
      if (cut < limit ~/ 2) cut = limit - 1;
      out.add(rest.substring(0, cut + 1).trim());
      rest = rest.substring(cut + 1).trim();
    }
    if (rest.isNotEmpty) out.add(rest);
    return out;
  }

  /// 供 UI 展示「本次翻译 N 段」用
  static int estimateChunks(String text) =>
      math.max(1, splitChunks(text).length);
}
