import 'package:dio/dio.dart';

import '../core/i18n.dart';

/// GitHub Releases 上的最新版本信息。
class ReleaseInfo {
  const ReleaseInfo({
    required this.tag,
    required this.version,
    required this.notes,
    required this.published,
    required this.pageUrl,
    required this.apkUrl,
  });

  final String tag; // 原始 tag，如 v1.3.5
  final String version; // 去掉 v 的版本号，如 1.3.5
  final String notes; // Release 正文（更新内容）
  final String published; // ISO 发布时间
  final String pageUrl; // Release 页面
  final String apkUrl; // APK 资产地址；没有上传 APK 时为空

  bool get hasApk => apkUrl.isNotEmpty;
}

const String updateReleasesUrl =
    'https://github.com/Qo-qiao/SourceModel/releases';
const String _latestUrl =
    'https://github.com/Qo-qiao/SourceModel/releases/latest';
const String _repoReleases =
    'https://github.com/Qo-qiao/SourceModel/releases';
const String _apiUrl =
    'https://api.github.com/repos/Qo-qiao/SourceModel/releases/latest';
const String _userAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';

/// 读取 GitHub Releases 最新版本。
/// 优先解析用户指定的 Releases 网页（api.github.com 在部分网络下不可达），
/// 网页解析失败时再尝试 GitHub API。全部失败时抛错，由调用方提示。
Future<ReleaseInfo?> fetchLatestRelease(Dio dio) async {
  try {
    final fromHtml = await _fetchFromHtml(dio);
    if (fromHtml != null) return fromHtml;
  } catch (_) {
    // 继续尝试 API
  }
  return _fetchFromApi(dio);
}

Future<ReleaseInfo?> _fetchFromHtml(Dio dio) async {
  final resp = await dio.get(
    _latestUrl,
    options: Options(
      responseType: ResponseType.plain,
      followRedirects: true,
      headers: {'User-Agent': _userAgent, 'Accept': 'text/html'},
      validateStatus: (s) => s != null && s < 400,
    ),
  );
  final html = resp.data?.toString() ?? '';
  if (html.isEmpty) return null;

  var tag = '';
  final uriMatch =
      RegExp(r'/releases/tag/([^/?#]+)').firstMatch(resp.realUri.toString());
  if (uriMatch != null) {
    tag = Uri.decodeComponent(uriMatch.group(1)!);
  }
  if (tag.isEmpty) {
    final htmlMatch =
        RegExp(r'/releases/tag/([^"/?#]+)').firstMatch(html);
    if (htmlMatch != null) tag = Uri.decodeComponent(htmlMatch.group(1)!);
  }
  if (tag.isEmpty) return null;

  final version = tag.replaceFirst(RegExp(r'^[vV]'), '');
  final published = _firstDateTime(html);
  var apkUrl = '';
  try {
    final assets = await dio.get(
      '$_repoReleases/expanded_assets/$tag',
      options: Options(
        responseType: ResponseType.plain,
        headers: {'User-Agent': _userAgent, 'Accept': 'text/html'},
        validateStatus: (s) => s != null && s < 400,
      ),
    );
    final match = RegExp(r'href="([^"]*/releases/download/[^"]+\.apk)"')
        .firstMatch(assets.data?.toString() ?? '');
    if (match != null) {
      final href = match.group(1)!.replaceAll('&amp;', '&');
      apkUrl = href.startsWith('http') ? href : 'https://github.com$href';
    }
  } catch (_) {
    // 没取到资产不影响展示更新内容，界面会退化为「前往下载」
  }

  return ReleaseInfo(
    tag: tag,
    version: version,
    notes: _extractReleaseNotes(html),
    published: published,
    pageUrl: '$_repoReleases/tag/$tag',
    apkUrl: apkUrl,
  );
}

Future<ReleaseInfo?> _fetchFromApi(Dio dio) async {
  final resp = await dio.get(
    _apiUrl,
    queryParameters: {'t': DateTime.now().millisecondsSinceEpoch},
    options: Options(headers: {
      'User-Agent': 'SourceModel-Android',
      'Accept': 'application/vnd.github+json',
    }),
  );
  final data = resp.data;
  if (data is! Map) throw Exception(tr('版本接口返回格式异常', 'Unexpected response format from version API'));
  final tag = (data['tag_name'] ?? '').toString().trim();
  final version = tag.replaceFirst(RegExp(r'^[vV]'), '');
  if (version.isEmpty) return null;

  final assets = (data['assets'] as List?) ?? const [];
  var apkUrl = '';
  for (final a in assets) {
    if (a is Map &&
        a['name'].toString().toLowerCase().endsWith('.apk') &&
        a['browser_download_url'] != null) {
      apkUrl = a['browser_download_url'].toString();
      break;
    }
  }
  return ReleaseInfo(
    tag: tag,
    version: version,
    notes: (data['body'] ?? '').toString().trim(),
    published: (data['published_at'] ?? '').toString(),
    pageUrl: (data['html_url'] ?? updateReleasesUrl).toString(),
    apkUrl: apkUrl,
  );
}

/// 从 Releases 页面提取发布时间
String _firstDateTime(String html) {
  final m = RegExp(r'<relative-time[^>]*datetime="([^"]+)"').firstMatch(html) ??
      RegExp(r'<local-time[^>]*datetime="([^"]+)"').firstMatch(html);
  return m?.group(1) ?? '';
}

/// 从 Releases 页面提取 `markdown-body` 内的更新内容并转为纯文本
String _extractReleaseNotes(String html) {
  final idx = html.indexOf('markdown-body');
  if (idx < 0) return '';
  final openEnd = html.indexOf('>', idx);
  if (openEnd < 0) return '';

  var depth = 1;
  var i = openEnd + 1;
  var end = html.length;
  while (i < html.length) {
    final nextOpen = html.indexOf('<div', i);
    final nextClose = html.indexOf('</div>', i);
    if (nextClose < 0) break;
    if (nextOpen != -1 && nextOpen < nextClose) {
      depth++;
      i = nextOpen + 4;
    } else {
      depth--;
      if (depth == 0) {
        end = nextClose;
        break;
      }
      i = nextClose + 6;
    }
  }
  return _htmlToText(html.substring(openEnd + 1, end));
}

String _htmlToText(String html) {
  var s = html
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</p\s*>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<li[^>]*>', caseSensitive: false), '• ')
      .replaceAll(RegExp(r'</li\s*>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), '');
  s = s
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&#x27;', "'")
      .replaceAll('&amp;', '&');
  s = s.replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return s.trim();
}

/// 语义化版本比较：1.3.5 > 1.3.4；无法解析的部分按 0 处理。
bool isNewerVersion(String remote, String current) {
  List<int> parse(String v) {
    final parts = v.split(RegExp(r'[.+-]'));
    return List.generate(3, (i) {
      if (i >= parts.length) return 0;
      return int.tryParse(parts[i].replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    });
  }

  final a = parse(remote);
  final b = parse(current);
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  return false;
}
