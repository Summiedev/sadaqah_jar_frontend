import 'package:flutter/material.dart';

/// Single source of truth for Mizan's bundled typefaces.
///
/// Both families ship inside the app so every platform renders the same app:
/// `Georgia` only exists on Apple platforms and `Noto Naskh Arabic` only on
/// some Android builds, which previously made the serif identity disappear on
/// Android and vary on web.
///
/// Prefer these constants (or the theme's text styles) over string literals so
/// swapping a typeface later is a one-line change.
abstract final class MizanFonts {
  /// Warm reading/display serif — headings, numbers, titles.
  static const String serif = 'MizanSerif';

  /// Classical naskh face for Arabic Qur'an, adhkar and du'a text.
  static const String arabic = 'MizanArabic';

  /// Body/UI sans. Left as the platform default (Roboto on Android/web,
  /// SF on iOS) because it carries the best hinting for dense UI text.
  static const String sans = 'Roboto';

  /// Arabic text needs an explicit RTL direction to align correctly when it
  /// sits inside an otherwise LTR card.
  static const TextDirection arabicDirection = TextDirection.rtl;
}
