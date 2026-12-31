/// 图片地址瘦身：能走 CDN 处理参数的就直接向服务端要小图 + WebP，
/// 拿不到处理能力的（HF 头像 CDN 等）保持原地址，由客户端按显示尺寸
/// 解码 / 落盘缩放，避免"一张 2000px 原图喂给 34dp 头像"。
///
/// 魔搭的头像与封面都放在阿里云 OSS（resources.modelscope.cn），
/// 它的 `x-oss-process` 支持 `image/resize,w_N/format,webp/quality,q_N`。
/// 实测同一张组织头像：原图 28.5 KB（PNG 512×512）→
/// `w_96 + webp + q80` 后 1.9 KB，体积降到 1/15。
class ImgUrl {
  ImgUrl._();

  /// 支持 x-oss-process 的域名（魔搭资源站 / 通用阿里云 OSS）
  static bool _supportsOss(String url) {
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    if (host.isEmpty) return false;
    if (host == 'resources.modelscope.cn') return true;
    // 魔搭早期域名少一个 r，线上仍在用
    if (host == 'resouces.modelscope.cn') return true;
    if (host.endsWith('.aliyuncs.com')) return true;
    return false;
  }

  /// 按显示宽度取图（单位：物理像素），统一转 WebP。
  ///
  /// [width] 传控件宽度 × devicePixelRatio，再按调用方给的预算封顶；
  /// 已经有处理参数的地址原样返回，避免叠加。
  static String thumb(String url, {required int width, int quality = 82}) {
    if (url.isEmpty) return url;
    if (!_supportsOss(url)) return url;
    if (url.contains('x-oss-process=')) return url;
    final w = width.clamp(16, 4096);
    final proc = 'image/resize,w_$w/format,webp/quality,q_$quality';
    final sep = url.contains('?') ? '&' : '?';
    return '$url${sep}x-oss-process=$proc';
  }

  /// 头像预算：显示尺寸 × dpr，上限 [max]（头像没必要超过 128px）
  static int avatarPx(double size, double dpr, {int max = 128}) =>
      (size * dpr).round().clamp(24, max);

  /// 列表 / 正文图预算：给一个档位，避免 2000px 原图直出
  static int contentPx(int logicalWidth, double dpr, {int max = 1440}) =>
      (logicalWidth * dpr).round().clamp(160, max);
}
