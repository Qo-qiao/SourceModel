import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/img_url.dart';

/// 统一网络图：按控件显示尺寸取图 ——
/// · OSS 图（魔搭头像 / 封面）直接把 `resize + webp` 交给 CDN，下载量按档位缩；
/// · 其它图（HF 头像、README 图）首次拉原图后在本地按预算缩放落盘，
///   之后走磁盘缓存，不再重复下载，也不会把 2000px 原图塞进内存；
/// · 解码宽度（memCacheWidth）与显示尺寸对齐，列表里的小图不再解码成大图。
class NetImage extends StatelessWidget {
  const NetImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.targetWidth,
    this.fallback,
    this.fadeIn = const Duration(milliseconds: 140),
  });

  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;

  /// 物理像素预算；不传则按控件宽度 × dpr 推算
  final int? targetWidth;

  /// 加载中 / 失败时都显示这个，避免出现空白块（头像尤其明显）
  final Widget? fallback;
  final Duration fadeIn;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final logical = width ?? height ?? 160;
    final px = targetWidth ?? ImgUrl.contentPx(logical.round(), dpr);
    final src = ImgUrl.thumb(url, width: px);
    return CachedNetworkImage(
      imageUrl: src,
      cacheKey: '$src#$px',
      width: width,
      height: height,
      fit: fit,
      memCacheWidth: px,
      // 首次下载后在磁盘里存缩放版（列表缩略图 <50KB 量级），下次开 App 秒出
      maxWidthDiskCache: px,
      fadeInDuration: fadeIn,
      placeholder: fallback == null ? null : (_, __) => fallback!,
      errorWidget: fallback == null ? null : (_, __, ___) => fallback!,
    );
  }
}

/// 方形头像：按显示尺寸取图（上限 128px），圆角可配，没图时显示首字母。
class AvatarImg extends StatelessWidget {
  const AvatarImg({
    super.key,
    required this.url,
    required this.size,
    this.radius,
    this.initial,
  });

  final String url;
  final double size;
  final BorderRadius? radius;
  final String? initial;

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final ch = (initial == null || initial!.isEmpty)
        ? '?'
        : initial!.characters.first.toUpperCase();
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      color: th.colorScheme.primaryContainer,
      child: Text(
        ch,
        style: TextStyle(
          fontSize: size * 0.4,
          fontWeight: FontWeight.w700,
          color: th.colorScheme.onPrimaryContainer,
        ),
      ),
    );
    if (url.isEmpty) {
      return ClipRRect(
        borderRadius: radius ?? BorderRadius.circular(size * 0.25),
        child: fallback,
      );
    }
    return ClipRRect(
      borderRadius: radius ?? BorderRadius.circular(size * 0.25),
      child: NetImage(
        url: url,
        width: size,
        height: size,
        targetWidth:
            ImgUrl.avatarPx(size, MediaQuery.devicePixelRatioOf(context)),
        fallback: fallback,
        fadeIn: const Duration(milliseconds: 120),
      ),
    );
  }
}
