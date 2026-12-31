/// 展示层数值格式化：体积 / 参数量 / 计数 / 日期。
///
/// 卡片与详情页共用，避免各处各写一套（也避免魔搭的 Unix 秒被当成普通数字
/// 直接贴到卡片上）。
library;

import 'i18n.dart';

const int _k = 1024;

/// 体积（1024 进制）：`1.2 GB` / `214 GB` / `980 KB`。
/// 取值非法或为 0 时返回 [empty]。
String fmtBytes(num? bytes, {String empty = ''}) {
  if (bytes == null) return empty;
  final b = bytes.toDouble();
  if (b.isNaN || b <= 0) return empty;
  const units = ['B', 'KB', 'MB', 'GB', 'TB', 'PB'];
  var v = b;
  var i = 0;
  while (v >= _k && i < units.length - 1) {
    v /= _k;
    i++;
  }
  final text = i == 0
      ? v.round().toString()
      : v.toStringAsFixed(v >= 100 ? 0 : 1);
  return '$text ${units[i]}';
}

/// 参数量（个）：`7.1B` / `230B` / `560M`。
String fmtParamCount(num? n, {String empty = ''}) {
  if (n == null) return empty;
  final v = n.toDouble();
  if (v.isNaN || v <= 0) return empty;
  if (v >= 1e9) return '${_trim(v / 1e9)}B';
  if (v >= 1e6) return '${_trim(v / 1e6)}M';
  if (v >= 1e3) return '${_trim(v / 1e3)}K';
  return v.round().toString();
}

/// 从模型名解析参数量：`Qwen2.5-7B-Instruct` → `7B`，`30B-A3B` → `30B`。
///
/// 只认“数字 + B”且前后不是字母数字的片段，避免把 `bge-base`、`sdxl-base`
/// 这类名字误判；取第一个命中（MoE 模型名里 30B 通常写在 A3B 前面）。
String? paramsFromName(String name) {
  if (name.isEmpty) return null;
  final m = RegExp(r'(?<![a-z0-9])(\d{1,4}(?:\.\d{1,2})?)\s?[bB](?![a-z0-9])')
      .firstMatch(name);
  if (m == null) return null;
  final v = double.tryParse(m.group(1)!);
  if (v == null || v <= 0 || v > 5000) return null;
  return '${_trim(v)}B';
}

/// 下载量 / 点赞数：`1234` → `1.2k`，`372421` → `37.2万`，`1.6亿`。
String fmtCount(dynamic raw) {
  final n = raw is num ? raw.toDouble() : double.tryParse('$raw') ?? 0;
  if (n.isNaN || n <= 0) return '0';
  if (isEn) {
    if (n >= 1e9) return '${_trim(n / 1e9)}B';
    if (n >= 1e6) return '${_trim(n / 1e6)}M';
    if (n >= 1e3) return '${_trim(n / 1e3)}k';
    return n.round().toString();
  }
  if (n >= 1e8) return '${_trim(n / 1e8)}亿';
  if (n >= 1e4) return '${_trim(n / 1e4)}万';
  if (n >= 1e3) return '${_trim(n / 1e3)}k';
  return n.round().toString();
}

/// 日期：兼容 ISO 字符串、Unix 秒、Unix 毫秒，统一输出 `yyyy-MM-dd`。
String fmtDate(dynamic raw) {
  final d = parseTime(raw);
  if (d == null) {
    final s = raw?.toString().trim() ?? '';
    return s.isEmpty ? '' : s.split('T').first;
  }
  return _ymd(d);
}

/// 解析时间：ISO 字符串 / Unix 秒 / Unix 毫秒 → DateTime（失败返回 null）
DateTime? parseTime(dynamic raw) {
  if (raw == null) return null;
  if (raw is num) {
    final v = raw.toInt();
    if (v <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(v > 100000000000 ? v : v * 1000);
  }
  final s = raw.toString().trim();
  if (s.isEmpty) return null;
  if (RegExp(r'^\d{9,13}$').hasMatch(s)) return parseTime(int.parse(s));
  return DateTime.tryParse(s);
}

/// 相对时间：`刚刚` / `23 分钟前` / `5 小时前` / `3 天前`，超过 30 天显示日期。
String fmtAgo(dynamic raw) {
  final d = parseTime(raw);
  if (d == null) return '';
  final diff = DateTime.now().difference(d);
  if (isEn) {
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inHours < 1) return '${diff.inMinutes} min ago';
    if (diff.inDays < 1) return '${diff.inHours}h ago';
    if (diff.inDays < 30) return '${diff.inDays}d ago';
    return _ymd(d);
  }
  if (diff.inMinutes < 1) return '刚刚';
  if (diff.inHours < 1) return '${diff.inMinutes} 分钟前';
  if (diff.inDays < 1) return '${diff.inHours} 小时前';
  if (diff.inDays < 30) return '${diff.inDays} 天前';
  return _ymd(d);
}

String _ymd(DateTime d) {
  String two(int v) => v < 10 ? '0$v' : '$v';
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

/// 去掉小数末尾多余的 0：7.0 → 7，7.10 → 7.1
String _trim(double v) {
  if ((v - v.roundToDouble()).abs() < 0.05) return v.round().toString();
  var s = v.toStringAsFixed(1);
  if (s.endsWith('.0')) s = s.substring(0, s.length - 2);
  return s;
}
