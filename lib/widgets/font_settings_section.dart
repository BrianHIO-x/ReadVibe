import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/reader_settings.dart';
import '../theme/app_overlay_theme.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import 'app_segmented_control.dart';
import 'pressable_scale.dart';

enum _FontChoiceSlot { system, serif, kaiti, imported }

class FontSettingsSection extends StatelessWidget {
  final ReaderSettings settings;
  final ReaderThemeColors colors;
  final ValueChanged<ReaderSettings> onChange;
  final Future<void> Function() onImportFont;
  final bool prominentHeader;

  const FontSettingsSection({
    super.key,
    required this.settings,
    required this.colors,
    required this.onChange,
    required this.onImportFont,
    this.prominentHeader = false,
  });

  _FontChoiceSlot get _activeSlot {
    if (settings.usesSystemFont) return _FontChoiceSlot.system;
    if (settings.usesBuiltinSerif) return _FontChoiceSlot.serif;
    if (settings.usesBuiltinKaiti) return _FontChoiceSlot.kaiti;
    return _FontChoiceSlot.imported;
  }

  @override
  Widget build(BuildContext context) {
    final importedFontName = settings.importedFontName;
    final hasImported = settings.hasImportedFont;
    final isDark = AppOverlayTheme.isDark(colors);
    final pillFill = Color.alphaBlend(
      colors.accent.withValues(alpha: isDark ? 0.20 : 0.10),
      colors.headerBg,
    );
    final pillBorder = colors.accent.withValues(alpha: isDark ? 0.45 : 0.30);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '字体',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: prominentHeader
                    ? TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: colors.text,
                      )
                    : TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: colors.secondary,
                        letterSpacing: 0.5,
                      ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Semantics(
              button: true,
              excludeSemantics: true,
              label: hasImported ? '更换已导入字体' : '导入本地字体',
              child: PressableScale(
                pressedScale: 0.93,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onImportFont();
                    },
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    overlayColor: const WidgetStatePropertyAll(
                      Colors.transparent,
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4.5,
                      ),
                      decoration: BoxDecoration(
                        color: pillFill,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                        border: Border.all(color: pillBorder, width: 0.85),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            hasImported
                                ? Icons.swap_horiz_rounded
                                : Icons.add_rounded,
                            size: 14,
                            color: colors.accent,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            hasImported ? '更换' : '导入',
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colors.accent,
                              height: 1.15,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs + 2),
        AppSegmentedControl<_FontChoiceSlot>(
          options: [
            const AppSegmentOption(
              value: _FontChoiceSlot.system,
              label: '系统',
            ),
            const AppSegmentOption(
              value: _FontChoiceSlot.serif,
              label: '宋体',
            ),
            const AppSegmentOption(
              value: _FontChoiceSlot.kaiti,
              label: '楷体',
            ),
            AppSegmentOption(
              value: _FontChoiceSlot.imported,
              label: '导入',
              subtitle: importedFontName,
              enabled: hasImported,
            ),
          ],
          value: _activeSlot,
          colors: colors,
          variant: AppSegmentedVariant.accent,
          height: importedFontName != null ? 46 : 38,
          fontSize: 13,
          onChanged: (slot) {
            final nextFamily = switch (slot) {
              _FontChoiceSlot.system => ReaderSettings.systemFontFamily,
              _FontChoiceSlot.serif => ReaderSettings.builtinSerifFamily,
              _FontChoiceSlot.kaiti => ReaderSettings.builtinKaitiFamily,
              _FontChoiceSlot.imported => settings.importedFontFamily,
            };
            onChange(settings.copyWith(fontFamily: nextFamily));
          },
        ),
      ],
    );
  }
}
