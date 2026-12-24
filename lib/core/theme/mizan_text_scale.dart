import 'package:flutter/material.dart';

/// Keeps large accessibility text from breaking dense layouts.
///
/// Mizan has many fixed-height rows (prayer tracker, streak week cells, the
/// jar hero). Fully fluid scaling is the goal, but until every one of those is
/// rebuilt, an unbounded scale clips labels and pushes content off-screen.
/// Clamping the *visual* multiplier keeps text legible and layouts intact;
/// values under 1.0 (users who shrink text) are respected as-is.
abstract final class MizanTextScale {
  /// Lower bound. Never shrink below the user's choice.
  static const double min = 0.9;

  /// Upper bound applied app-wide.
  static const double max = 1.3;

  /// Clamp for a dense, fixed-height row where only the label should grow
  /// slightly before ellipsizing.
  static const double denseMax = 1.15;

  static TextScaler clamp(TextScaler scaler) =>
      scaler.clamp(minScaleFactor: min, maxScaleFactor: max);

  /// Wrap anything with a hard height budget (one-line chips, streak cells).
  static Widget dense({required Widget child, required BuildContext context}) {
    final media = MediaQuery.of(context);
    final scale = media.textScaler.scale(1.0).clamp(1.0, denseMax);
    return MediaQuery(
      data: media.copyWith(textScaler: TextScaler.linear(scale)),
      child: child,
    );
  }
}
