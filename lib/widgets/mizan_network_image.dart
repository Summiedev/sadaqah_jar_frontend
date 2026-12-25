import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../core/theme/theme_extensions.dart';

/// A drop-in replacement for `Image.network` that actually caches.
///
/// `Image.network` keeps images only in Flutter's in-memory cache, so every
/// visit to the library or the charity list re-downloads the same cover from
/// R2. This stores them on disk, shows a calm paper-coloured placeholder while
/// loading, and keeps the familiar `errorBuilder` signature so call sites do
/// not need to change shape.
class MizanNetworkImage extends StatelessWidget {
  const MizanNetworkImage(
    this.url, {
    super.key,
    this.width,
    this.height,
    this.fit,
    this.alignment = Alignment.center,
    this.errorBuilder,
    this.placeholderColor,
    this.borderRadius,
  });

  final String url;
  final double? width;
  final double? height;
  final BoxFit? fit;
  final Alignment alignment;

  /// Same signature as `Image.network`, so existing call sites keep working.
  final Widget Function(BuildContext, Object, StackTrace?)? errorBuilder;

  final Color? placeholderColor;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final image = CachedNetworkImage(
      imageUrl: url,
      width: width,
      height: height,
      fit: fit,
      alignment: alignment,
      fadeInDuration: const Duration(milliseconds: 180),
      // Decode at display size: full-resolution book covers were being decoded
      // at their native size for a 60px thumbnail.
      memCacheWidth: width == null || width!.isInfinite
          ? null
          : (width! * MediaQuery.devicePixelRatioOf(context)).round(),
      placeholder:
          (context, _) => Container(
            width: width,
            height: height,
            color: placeholderColor ?? colors.surfaceContainerHigh,
          ),
      errorWidget:
          (context, _, error) =>
              errorBuilder?.call(context, error, null) ??
              Container(
                width: width,
                height: height,
                color: placeholderColor ?? colors.surfaceContainerHigh,
                alignment: Alignment.center,
                child: Icon(
                  Icons.image_not_supported_outlined,
                  size: 18,
                  color: colors.iconSecondary,
                ),
              ),
    );
    if (borderRadius == null) return image;
    return ClipRRect(borderRadius: borderRadius!, child: image);
  }
}
