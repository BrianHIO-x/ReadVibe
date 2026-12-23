import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'app_overlay_theme.dart';
import 'app_theme.dart';

/// Restful low-saturation botanical paper palette (**护眼豆沙绿**).
///
/// Verified against WCAG 2.1:
/// - Primary ink `#202E23` on `#E7EFE4` / `#DDE8D9`: 12.10:1 / 11.26:1 (AAA)
/// - Secondary ink `#516254` on `#E7EFE4` / `#DDE8D9`: 5.54:1 / 5.15:1 (AA+)
/// - Accent `#2F6F4E` on `#E7EFE4` / `#DDE8D9`: 5.10:1 / 4.74:1 (AA)
/// - On-accent `#FFFFFF` on `#2F6F4E`: 5.99:1 (AA)
const ReaderThemeColors kSageReaderColors = ReaderThemeColors(
  background: Color(0xFFE7EFE4),
  text: Color(0xFF202E23),
  secondary: Color(0xFF516254),
  headerBg: Color(0xFFDDE8D9),
  border: Color(0xFFC5D5C0),
  accent: Color(0xFF2F6F4E),
);

/// Calm low-glare night slate palette (**深海墨蓝**).
///
/// Verified against WCAG 2.1:
/// - Primary ink `#D8E1EC` on `#121923` / `#182230`: 13.37:1 / 12.14:1 (AAA)
/// - Secondary ink `#8E9EB3` on `#121923` / `#182230`: 6.47:1 / 5.87:1 (AA+)
/// - Accent `#6FA8DC` on `#121923` / `#182230`: 6.99:1 / 6.34:1 (AA+)
/// - On-accent `#121923` on `#6FA8DC`: 6.99:1 (AA+)
const ReaderThemeColors kMidnightReaderColors = ReaderThemeColors(
  background: Color(0xFF121923),
  text: Color(0xFFD8E1EC),
  secondary: Color(0xFF8E9EB3),
  headerBg: Color(0xFF182230),
  border: Color(0xFF28364A),
  accent: Color(0xFF6FA8DC),
);

/// Named eye-care reader palette metadata ready to wire into theme pickers.
class ReaderComfortPalettePreset {
  const ReaderComfortPalettePreset({
    required this.id,
    required this.label,
    required this.fullName,
    required this.description,
    required this.colors,
  });

  final String id;
  final String label;
  final String fullName;
  final String description;
  final ReaderThemeColors colors;
}

/// Curated pure-visual comfort paper palettes for long-form reading.
const List<ReaderComfortPalettePreset> kReaderComfortPalettePresets =
    <ReaderComfortPalettePreset>[
      ReaderComfortPalettePreset(
        id: 'sage',
        label: '豆沙绿',
        fullName: '护眼豆沙绿',
        description: '低饱和柔绿纸面，适合长时间日间护眼阅读',
        colors: kSageReaderColors,
      ),
      ReaderComfortPalettePreset(
        id: 'midnight',
        label: '墨蓝',
        fullName: '深海墨蓝',
        description: '低眩光深蓝夜幕，柔和承托夜间长文阅读',
        colors: kMidnightReaderColors,
      ),
    ];

/// Computes the WCAG 2.1 contrast ratio (`1.0` to `21.0`) between [foreground]
/// and [background]. Translucent foregrounds are alpha-blended onto
/// [background] before luminance evaluation.
double wcagContrastRatio(Color foreground, Color background) {
  final effectiveFg = foreground.a < 1.0
      ? Color.alphaBlend(foreground, background)
      : foreground;
  final l1 = effectiveFg.computeLuminance();
  final l2 = background.computeLuminance();
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

/// Returns true when [foreground] over [background] satisfies WCAG 2.1 AA
/// (`>= 4.5:1` for normal text, `>= 3.0:1` for large text).
bool meetsWcagAa(
  Color foreground,
  Color background, {
  bool largeText = false,
}) => wcagContrastRatio(foreground, background) >= (largeText ? 3.0 : 4.5);

/// Returns true when [foreground] over [background] satisfies WCAG 2.1 AAA
/// (`>= 7.0:1` for normal text, `>= 4.5:1` for large text).
bool meetsWcagAaa(
  Color foreground,
  Color background, {
  bool largeText = false,
}) => wcagContrastRatio(foreground, background) >= (largeText ? 4.5 : 7.0);

/// Structured contrast audit for a [ReaderThemeColors] palette across both the
/// primary reading canvas (`background`) and elevated chrome (`headerBg`).
class ReaderPaletteContrastReport {
  const ReaderPaletteContrastReport({
    required this.textOnBackground,
    required this.textOnHeader,
    required this.secondaryOnBackground,
    required this.secondaryOnHeader,
    required this.accentOnBackground,
    required this.accentOnHeader,
    required this.onAccentOnAccent,
  });

  final double textOnBackground;
  final double textOnHeader;
  final double secondaryOnBackground;
  final double secondaryOnHeader;
  final double accentOnBackground;
  final double accentOnHeader;
  final double onAccentOnAccent;

  bool get passesPrimaryAaa => textOnBackground >= 7.0 && textOnHeader >= 7.0;

  bool get passesSecondaryComfort =>
      secondaryOnBackground >= 4.6 && secondaryOnHeader >= 4.6;

  bool get passesAccentAa =>
      accentOnBackground >= 4.5 &&
      accentOnHeader >= 4.5 &&
      onAccentOnAccent >= 4.5;

  bool get passesAllWcagAa =>
      passesPrimaryAaa && passesSecondaryComfort && passesAccentAa;
}

/// Audits every foreground/background surface pairing of [colors].
ReaderPaletteContrastReport auditReaderPaletteContrast(
  ReaderThemeColors colors,
) {
  final onAccent = AppOverlayTheme.onAccent(colors);
  return ReaderPaletteContrastReport(
    textOnBackground: wcagContrastRatio(colors.text, colors.background),
    textOnHeader: wcagContrastRatio(colors.text, colors.headerBg),
    secondaryOnBackground: wcagContrastRatio(
      colors.secondary,
      colors.background,
    ),
    secondaryOnHeader: wcagContrastRatio(colors.secondary, colors.headerBg),
    accentOnBackground: wcagContrastRatio(colors.accent, colors.background),
    accentOnHeader: wcagContrastRatio(colors.accent, colors.headerBg),
    onAccentOnAccent: wcagContrastRatio(onAccent, colors.accent),
  );
}
