import 'constants.dart';
import 'i18n.dart';

/// 解析结果实体
sealed class PlatformEntity {
  final Uri uri;
  PlatformEntity(this.uri);

  /// 界面提示用的短名称（搜索框「识别到 …，回车直达」）
  String get label;
}

class ModelEntity extends PlatformEntity {
  final Source source; // hf / modelscope
  final String owner;
  final String name;
  ModelEntity(this.source, this.owner, this.name, Uri uri) : super(uri);

  @override
  String get label => tr('$owner/$name（${source.label}）', '$owner/$name (${source.label})');
}

/// 作者 / 企业组织主页（`huggingface.co/Qwen`、`modelscope.cn/organization/qwen`）
class AuthorEntity extends PlatformEntity {
  final Source source;
  final String owner;
  AuthorEntity(this.source, this.owner, Uri uri) : super(uri);

  @override
  String get label => tr('$owner（${source.label} · 主页）', '$owner (${source.label} · Profile)');
}

/// 降级浏览器：PLAN §5.5「无法解析/404 一律降级，绝不空白页」
class BrowserEntity extends PlatformEntity {
  final String reason;
  BrowserEntity(Uri uri, this.reason) : super(uri);

  @override
  String get label => tr('站外链接', 'External link');
}

/// 纯函数解析器：UrlResolver.parse(url) → PlatformEntity，零网络请求。
///
/// 支持：模型详情页、作者 / 组织主页（两站各自的路径写法）。
/// 其余路径（数据集、Spaces、文档、定价…）一律降级到浏览器页。
class UrlResolver {
  /// 站点保留路径：这些不是作者名，出现即不按主页解析
  static const Set<String> _reserved = {
    'models', 'datasets', 'spaces', 'papers', 'docs', 'blog', 'tasks',
    'pricing', 'login', 'join', 'settings', 'search', 'organizations',
    'organization', 'profile', 'users', 'new', 'about', 'terms', 'privacy',
    'api', 'collections', 'posts', 'learn', 'courses', 'changelog',
    'security', 'brand', 'support', 'apply', 'edu', 'enterprise', 'chat',
    'inference', 'trending', 'my', 'notifications', 'billing', 'logout',
    'signup', 'register', 'help', 'contact', 'developer', 'market', 'studios',
  };

  static PlatformEntity parse(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return BrowserEntity(Uri(), tr('空链接', 'Empty link'));
    Uri uri;
    try {
      uri = trimmed.startsWith('http') ? Uri.parse(trimmed) : Uri.parse('https://$trimmed');
    } catch (_) {
      return BrowserEntity(Uri(), tr('无法解析的链接', 'Unparseable link'));
    }
    // 安全：仅 https、拒绝 user@host、拒绝 >2048 字符、白名单 host
    if (trimmed.length > 2048) return BrowserEntity(uri, tr('链接过长', 'Link too long'));
    if (uri.userInfo.isNotEmpty) return BrowserEntity(uri, tr('不支持的链接格式', 'Unsupported link format'));
    if (!LinkWhitelist.isAllowed(uri)) return BrowserEntity(uri, tr('不在白名单域名内', 'Domain not in whitelist'));

    // 分享出去的链接带 www（www.huggingface.co / www.modelscope.cn），
    // 解析时统一去掉前缀，与裸域名写法完全等价
    final rawHost = uri.host.toLowerCase();
    final host = rawHost.startsWith('www.') ? rawHost.substring(4) : rawHost;
    final isHfMirror = host == 'hf-mirror.com'; // 镜像链接按 HF 处理
    final segs =
        uri.pathSegments.where((s) => s.isNotEmpty).map((s) => s.trim()).toList();

    // ---- Hugging Face ----
    if (host == 'huggingface.co' || host == 'hf.co' || isHfMirror) {
      if (segs.isEmpty) return BrowserEntity(uri, tr('HF 首页', 'HF home page'));
      final head = segs[0].toLowerCase();
      // /organizations/{名称} 与 /{名称} 等价（组织 / 个人主页）
      if (head == 'organizations' || head == 'organization') {
        if (segs.length >= 2) return AuthorEntity(Source.hf, segs[1], uri);
        return BrowserEntity(uri, tr('HF 组织列表页暂不支持站内打开', 'HF organizations page cannot open in-app yet'));
      }
      if (head == 'users' && segs.length >= 2) {
        return AuthorEntity(Source.hf, segs[1], uri);
      }
      if (!_reserved.contains(head)) {
        if (segs.length >= 2) return ModelEntity(Source.hf, segs[0], segs[1], uri);
        // 单段路径 = 作者 / 组织主页
        return AuthorEntity(Source.hf, segs[0], uri);
      }
      return BrowserEntity(uri, tr('HF 该路径暂不支持站内打开', 'This HF path cannot open in-app yet'));
    }

    // ---- 魔搭 ----
    if (host == 'modelscope.cn') {
      // /models/{owner}/{name}
      final i = segs.indexOf('models');
      if (i >= 0 && segs.length >= i + 3) {
        return ModelEntity(Source.modelscope, segs[i + 1], segs[i + 2], uri);
      }
      // 只有 /models/{owner}：作者主页的另一种写法
      if (i >= 0 && segs.length == i + 2 && !_reserved.contains(segs[i + 1].toLowerCase())) {
        return AuthorEntity(Source.modelscope, segs[i + 1], uri);
      }
      // /organization/{owner}、/profile/{owner}、/users/{owner}
      for (final key in const ['organization', 'organizations', 'profile', 'users']) {
        final k = segs.indexOf(key);
        if (k >= 0 && segs.length >= k + 2) {
          return AuthorEntity(Source.modelscope, segs[k + 1], uri);
        }
      }
      return BrowserEntity(uri, tr('魔搭该路径暂不支持站内打开', 'This ModelScope path cannot open in-app yet'));
    }
    return BrowserEntity(uri, tr('不支持的域名', 'Unsupported domain'));
  }

  /// 搜索框输入是否为站内链接（模型 / 主页）；否则按关键词检索
  static PlatformEntity? linkOf(String input) {
    final e = parse(input);
    return e is ModelEntity || e is AuthorEntity ? e : null;
  }
}
