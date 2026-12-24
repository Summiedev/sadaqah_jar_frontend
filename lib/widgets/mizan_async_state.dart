import 'package:flutter/material.dart';

import '../core/animations.dart';
import '../core/theme/design_tokens.dart';
import '../core/theme/theme_extensions.dart';
import 'arabesque_motif.dart';
import 'package:sadaqah_jar/core/theme/mizan_fonts.dart';

/// Reusable, theme-aware states for network-backed screens.
class MizanLoadingState extends StatelessWidget {
  const MizanLoadingState({this.label, super.key});

  final String? label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(MizanSpacing.xxxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: colors.primary),
            if (label != null) ...[
              const SizedBox(height: MizanSpacing.md),
              Text(
                label!,
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.textSecondary),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A list-shaped loading placeholder.
///
/// A bare spinner on a bronze paper app looks like a generic app waiting. These
/// skeletons mirror the real row rhythm, so the screen feels like it is
/// *filling* rather than *blocked*, and the layout never jumps when data lands.
class MizanSkeletonList extends StatelessWidget {
  const MizanSkeletonList({
    super.key,
    this.itemCount = 5,
    this.itemHeight = 88,
    this.padding = MizanSpacing.screen,
    this.label,
  });

  final int itemCount;
  final double itemHeight;
  final EdgeInsets padding;

  /// Announced to screen readers instead of the decorative shapes.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      label: label ?? 'Loading',
      child: ListView.separated(
        padding: padding,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: itemCount,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          return CardEntrance(
            index: index,
            child: Container(
              height: itemHeight,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.surfaceElevated,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: colors.borderSubtle),
              ),
              child: Row(
                children: [
                  ShimmerLoading(
                    width: 52,
                    height: itemHeight - 28,
                    radius: 12,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        ShimmerLoading(
                          width: double.infinity,
                          height: 13,
                          radius: 6,
                        ),
                        const SizedBox(height: 8),
                        ShimmerLoading(
                          width: 140,
                          height: 10,
                          radius: 5,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class MizanErrorState extends StatelessWidget {  const MizanErrorState({
    required this.message,
    required this.onRetry,
    this.title = 'Something went wrong',
    this.icon = Icons.cloud_off_rounded,
    super.key,
  });

  final String title;
  final String message;
  final VoidCallback onRetry;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Center(
      child: SingleChildScrollView(
        padding: MizanSpacing.screen,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: colors.primary),
            const SizedBox(height: MizanSpacing.lg),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textPrimary,
                fontFamily: MizanFonts.serif,
                fontSize: 19,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: MizanSpacing.sm),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textSecondary,
                height: 1.45,
              ),
            ),
            const SizedBox(height: MizanSpacing.lg),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

class MizanEmptyState extends StatelessWidget {
  const MizanEmptyState({
    required this.title,
    required this.message,
    this.icon = Icons.inbox_outlined,
    this.action,
    this.prompt,
    this.motif = true,
    super.key,
  });

  final String title;
  final String message;
  final IconData icon;
  final Widget? action;

  /// Optional one-line nudge shown in italics under the message, e.g.
  /// "Start with one act today".
  final String? prompt;

  /// Draw the arabesque line motif instead of the circled icon. This is the
  /// default look for empty states; pass false for plain informational states.
  final bool motif;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Center(
      child: SingleChildScrollView(
        padding: MizanSpacing.screen,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (motif)
              ArabesqueMotif(
                size: 104,
                color: colors.primary,
                animate: MizanMotion.enabled(context),
              )
            else
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 32, color: colors.primary),
              ),
            const SizedBox(height: MizanSpacing.lg),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textPrimary,
                fontFamily: MizanFonts.serif,
                fontSize: 19,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: MizanSpacing.sm),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textSecondary, height: 1.45),
            ),
            if (prompt != null) ...[
              const SizedBox(height: MizanSpacing.md),
              Text(
                prompt!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.primary,
                  fontFamily: MizanFonts.serif,
                  fontStyle: FontStyle.italic,
                  fontSize: 15,
                  height: 1.4,
                ),
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: MizanSpacing.lg),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
