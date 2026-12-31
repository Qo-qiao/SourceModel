/// 应用自身信息（版本号的唯一出处）。
///
/// pubspec.yaml 的 `version: x.y.z+n` 是打包用的真源，这里的常量只负责
/// 「界面上显示什么」。两者必须一致 —— `test/app_version_test.dart`
/// 会读 pubspec 校验，改版本号时漏改这里会直接测试失败。
class AppMeta {
  static const String name = 'Source Model';
  static const String version = '1.4.3';
  static const int build = 18;

  /// 带 v 前缀的展示文案，如 `v1.3.1`
  static const String display = 'v$version';
}

/// 全局常量：各资源站官方 API（唯一内容源，零服务端）
class Api {
  // Hugging Face 官方线路
  static const String hfPrimary = 'https://huggingface.co';
  // hf-mirror：备用线路，路径与参数完全不变，仅换 baseURL。
  static const String hfMirror = 'https://hf-mirror.com';

  // 魔搭（国内直连，独立内容源，不参与 HF 故障转移链）
  static const String modelscope = 'https://modelscope.cn';

  // 对外展示 / 分享的站点地址（官网规范写法带 www）。
  // 只用于分享与「打开原站」，不参与数据请求，避免影响 API 线路与镜像切换。
  static const String hfSite = 'https://www.huggingface.co';
  static const String modelscopeSite = 'https://www.modelscope.cn';

  /// 用户设置：优先使用 hf-mirror（设置页开关，由 LocalStore 同步到这里，
  /// 数据层直接读，避免每个 API 调用都向下传参数）。
  static bool hfMirrorPreferred = false;

  /// 运行期探测：官方线路已确认不可达（任一模块降级成功后置位），
  /// 后续请求直接走镜像，省掉逐个超时的等待。重启即复位。
  static bool hfAutoMirror = false;

  /// 当前 HF 基地址：开关打开或官方已判定不可达时走镜像，
  /// 否则官方优先、失败自动切镜像
  static String get hfBase =>
      (hfMirrorPreferred || hfAutoMirror) ? hfMirror : hfPrimary;
}

/// 链接白名单（www 写法与裸域名等价，分享出去的链接也要能站内打开）
class LinkWhitelist {
  static const Set<String> hosts = {
    'huggingface.co',
    'www.huggingface.co',
    'hf.co',
    'hf-mirror.com',
    'modelscope.cn',
    'www.modelscope.cn',
  };

  static bool isAllowed(Uri uri) =>
      uri.isScheme('https') && hosts.contains(uri.host.toLowerCase());
}

/// 内容源枚举
enum Source { modelscope, hf }

extension SourceX on Source {
  String get label => switch (this) {
        Source.modelscope => 'ModelScope',
        Source.hf => 'HuggingFace',
      };

  /// 卡片角标（Hugging/魔搭）
  String get badge => switch (this) {
        Source.modelscope => '魔搭',
        Source.hf => 'Hugging',
      };

  /// 英文界面下的角标（品牌名不翻译，仅去掉中文简称）
  String get badgeEn => switch (this) {
        Source.modelscope => 'ModelScope',
        Source.hf => 'Hugging',
      };
}
