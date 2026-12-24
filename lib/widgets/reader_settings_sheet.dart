import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/reader_settings.dart';
import '../theme/app_motion.dart';
import '../theme/app_overlay_theme.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import 'app_choice_pill.dart';
import 'app_micro_interactions.dart';
import 'app_scrub_slider.dart';
import 'app_segmented_control.dart';
import 'app_sheet.dart';
import 'app_switch.dart';
import 'font_settings_section.dart';
import 'pressable_scale.dart';

/// Compact 3-tab bottom sheet for adjusting reading comfort, ergonomics,
/// and eye-care settings while keeping live book typography visible above.
class ReaderSettingsSheet extends StatefulWidget {
  final ReaderSettings settings;
  final ValueChanged<ReaderSettings> onChange;
  final ReaderThemeColors colors;
  final Future<void> Function() onImportFont;

  /// Whether battery saver is on, which draws curl turns as slides.
  final ValueListenable<bool>? powerSaveMode;

  /// Initial tab index: `0` = 排版, `1` = 翻页, `2` = 护眼.
  final int initialTab;

  /// Current reading brightness override (`0.0..1.0`), or `null` when
  /// following the system brightness.
  final double? brightness;

  /// Invoked when the user adjusts reading brightness or taps `跟随系统` (`null`).
  final ValueChanged<double?>? onBrightnessChanged;

  /// Optional quick trigger for hands-free auto-scroll.
  final VoidCallback? onStartAutoScroll;

  /// Optional active state flag for the hands-free auto-scroll button.
  final bool autoScrollActive;

  /// Optional trigger to open the local non-destructive Text Polish sheet.
  final VoidCallback? onOpenTextPolish;

  /// Active count of text polish features/rules currently enabled for badge display.
  final int activeTextPolishCount;

  const ReaderSettingsSheet({
    super.key,
    required this.settings,
    required this.onChange,
    required this.colors,
    required this.onImportFont,
    this.powerSaveMode,
    this.initialTab = 0,
    this.brightness,
    this.onBrightnessChanged,
    this.onStartAutoScroll,
    this.autoScrollActive = false,
    this.onOpenTextPolish,
    this.activeTextPolishCount = 0,
  });

  static const _fontSizes = <double>[16.0, 18.0, 20.0, 22.0, 24.0];
  static const _lineHeights = <double>[1.4, 1.6, 1.8, 2.0, 2.2];

  static const _readingModes = <ReaderReadingMode>[
    ReaderReadingMode.chapter,
    ReaderReadingMode.simulation,
    ReaderReadingMode.continuous,
  ];

  static const _extraDimSteps = <({double value, String label})>[
    (value: 0.0, label: '关闭'),
    (value: 0.15, label: '15%'),
    (value: 0.30, label: '30%'),
    (value: 0.45, label: '45%'),
    (value: 0.60, label: '60%'),
  ];

  static const _warmShieldSteps = <({double value, String label})>[
    (value: 0.0, label: '关闭'),
    (value: 0.15, label: '微暖'),
    (value: 0.28, label: '柔和'),
    (value: 0.40, label: '深度'),
  ];

  static const _focusRulerHeights = <({double value, String label})>[
    (value: 84.0, label: '窄'),
    (value: 124.0, label: '中'),
    (value: 184.0, label: '宽'),
  ];

  @override
  State<ReaderSettingsSheet> createState() => _ReaderSettingsSheetState();
}

class _ReaderSettingsSheetState extends State<ReaderSettingsSheet> {
  late int _tabIndex;

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTab.clamp(0, 2);
  }

  ReaderSettings get _settings => widget.settings;
  ReaderThemeColors get _colors => widget.colors;

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    final maxHeight = math.min(screenHeight * 0.58, 520.0);
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return AppSheetSurface(
      colors: _colors,
      child: SafeArea(
        top: false,
        bottom: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  0,
                  AppSpacing.lg,
                  AppSpacing.sm,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppSheetDragHandle(
                      colors: _colors,
                      padding: const EdgeInsets.only(top: 10, bottom: 8),
                    ),
                    AppSegmentedControl<int>(
                      options: const [
                        AppSegmentOption<int>(
                          value: 0,
                          icon: Icons.text_fields_rounded,
                          label: '排版',
                        ),
                        AppSegmentOption<int>(
                          value: 1,
                          icon: Icons.touch_app_outlined,
                          label: '翻页',
                        ),
                        AppSegmentOption<int>(
                          value: 2,
                          icon: Icons.visibility_outlined,
                          label: '护眼',
                        ),
                      ],
                      value: _tabIndex,
                      colors: _colors,
                      variant: AppSegmentedVariant.elevated,
                      height: 38,
                      fontSize: 13,
                      onChanged: (next) => setState(() => _tabIndex = next),
                    ),
                  ],
                ),
              ),
              Divider(
                height: 1,
                color: _colors.border.withValues(alpha: 0.65),
              ),
              Flexible(
                child: AppScrollEdgeFade(
                  color: _colors.headerBg,
                  fadeTop: true,
                  fadeBottom: true,
                  topHeight: 16,
                  bottomHeight: 16,
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.md,
                      AppSpacing.lg,
                      AppSpacing.lg + bottomInset,
                    ),
                    child: AppTabTransition(
                      index: _tabIndex,
                      animateSize: false,
                      child: switch (_tabIndex) {
                        0 => KeyedSubtree(
                          key: const ValueKey<int>(0),
                          child: _buildTypographyTab(),
                        ),
                        1 => KeyedSubtree(
                          key: const ValueKey<int>(1),
                          child: _buildPageTurnTab(),
                        ),
                        _ => KeyedSubtree(
                          key: const ValueKey<int>(2),
                          child: _buildEyeCareTab(),
                        ),
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Tab 0: 排版 ──────────────────────────────────────────

  Widget _buildTypographyTab() {
    final activePreset = _settings.matchingPreset;
    final fontSizeInt = _settings.fontSize.round().clamp(14, 30);
    final lineHeightStep = (_settings.lineHeight * 20).round().clamp(26, 48);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLabelRow(
          '舒适预设',
          activePreset?.label ?? '自定义',
          numericValue: activePreset?.index,
        ),
        const SizedBox(height: AppSpacing.xs + 2),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(
            children: [
              for (var i = 0; i < ReadingComfortPreset.values.length; i++) ...[
                if (i > 0) const SizedBox(width: AppSpacing.sm),
                _buildPresetPill(
                  ReadingComfortPreset.values[i],
                  selected: activePreset == ReadingComfortPreset.values[i],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        // ── 字号 ──
        _buildStepperHeaderRow(
          label: '字号',
          valueText: '${_formatFontSize(_settings.fontSize)} pt',
          numericValue: _settings.fontSize,
          decrementTooltip: '减小字号',
          incrementTooltip: '增大字号',
          decrementLabel: 'A-',
          incrementLabel: 'A+',
          canDecrement: fontSizeInt > 14,
          canIncrement: fontSizeInt < 30,
          onDecrement: () => widget.onChange(
            _settings.copyWith(fontSize: (fontSizeInt - 1).toDouble()),
          ),
          onIncrement: () => widget.onChange(
            _settings.copyWith(fontSize: (fontSizeInt + 1).toDouble()),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        _QuickOptionBar<double>(
          options: ReaderSettingsSheet._fontSizes,
          selectedValue: _settings.fontSize,
          isSelected: (option, current) => (option - current).abs() < 0.05,
          labelBuilder: (size) => '${size.toInt()}',
          colors: _colors,
          onSelect: (size) =>
              widget.onChange(_settings.copyWith(fontSize: size)),
        ),
        const SizedBox(height: AppSpacing.md),

        // ── 行高 ──
        _buildStepperHeaderRow(
          label: '行高',
          valueText: '${_formatLineHeight(_settings.lineHeight)}×',
          numericValue: _settings.lineHeight,
          decrementTooltip: '减小行高',
          incrementTooltip: '增大行高',
          canDecrement: lineHeightStep > 26,
          canIncrement: lineHeightStep < 48,
          onDecrement: () => widget.onChange(
            _settings.copyWith(lineHeight: (lineHeightStep - 1) / 20.0),
          ),
          onIncrement: () => widget.onChange(
            _settings.copyWith(lineHeight: (lineHeightStep + 1) / 20.0),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        _QuickOptionBar<double>(
          options: ReaderSettingsSheet._lineHeights,
          selectedValue: _settings.lineHeight,
          isSelected: (option, current) => (option - current).abs() < 0.01,
          labelBuilder: (lh) => lh.toStringAsFixed(1),
          colors: _colors,
          onSelect: (lh) =>
              widget.onChange(_settings.copyWith(lineHeight: lh)),
        ),
        const SizedBox(height: AppSpacing.md),

        // ── 字体 ──
        FontSettingsSection(
          settings: _settings,
          colors: _colors,
          onChange: widget.onChange,
          onImportFont: widget.onImportFont,
        ),
        const SizedBox(height: AppSpacing.md),

        // ── 字重 ──
        _buildLabelRow(
          '字体粗细',
          _settings.fontWeight.label,
          numericValue: _settings.fontWeight.index,
        ),
        const SizedBox(height: AppSpacing.xs),
        _buildSegmentedControl<ReaderFontWeight>(
          options: ReaderFontWeight.values,
          selectedValue: _settings.fontWeight,
          labelBuilder: (weight) => weight.label,
          onSelect: (weight) =>
              widget.onChange(_settings.copyWith(fontWeight: weight)),
        ),
        const SizedBox(height: AppSpacing.md),

        // ── 页边距 ──
        _buildLabelRow(
          '页边距',
          _settings.pageMargin.label,
          numericValue: _settings.pageMargin.index,
        ),
        const SizedBox(height: AppSpacing.xs),
        _buildSegmentedControl<ReaderPageMargin>(
          options: ReaderPageMargin.values,
          selectedValue: _settings.pageMargin,
          labelBuilder: (margin) => margin.label,
          onSelect: (margin) =>
              widget.onChange(_settings.copyWith(pageMargin: margin)),
        ),
        const SizedBox(height: AppSpacing.md),

        // ── 段距 ──
        _buildLabelRow(
          '段落空行',
          _settings.paragraphSpacing.label,
          numericValue: _settings.paragraphSpacing.index,
        ),
        const SizedBox(height: AppSpacing.xs),
        _buildSegmentedControl<ReaderParagraphSpacing>(
          options: const [
            ReaderParagraphSpacing.none,
            ReaderParagraphSpacing.blankLine,
          ],
          selectedValue: _settings.paragraphSpacing,
          labelBuilder: (spacing) => spacing.label,
          onSelect: (spacing) =>
              widget.onChange(_settings.copyWith(paragraphSpacing: spacing)),
        ),
        const SizedBox(height: AppSpacing.md),

        // ── 段首缩进 ──
        _buildLabelRow(
          '段首缩进',
          _settings.paragraphIndent ? '缩进两字' : '顶格',
          numericValue: _settings.paragraphIndent ? 0 : 1,
        ),
        const SizedBox(height: AppSpacing.xs),
        _buildSegmentedControl<bool>(
          options: const [true, false],
          selectedValue: _settings.paragraphIndent,
          labelBuilder: (indent) => indent ? '缩进两字' : '顶格',
          onSelect: (indent) =>
              widget.onChange(_settings.copyWith(paragraphIndent: indent)),
        ),
        const SizedBox(height: AppSpacing.md),

        // ── 对齐方式 ──
        _buildLabelRow(
          '对齐方式',
          _settings.textAlignment.label,
          numericValue: _settings.textAlignment.index,
        ),
        const SizedBox(height: AppSpacing.xs),
        _buildSegmentedControl<ReaderTextAlignment>(
          options: ReaderTextAlignment.values,
          selectedValue: _settings.textAlignment,
          labelBuilder: (alignment) => alignment.label,
          onSelect: (alignment) =>
              widget.onChange(_settings.copyWith(textAlignment: alignment)),
        ),
        if (widget.onOpenTextPolish != null) ...[
          const SizedBox(height: AppSpacing.md),
          _buildTextPolishEntry(),
        ],
      ],
    );
  }

  Widget _buildTextPolishEntry() {
    final activeCount = widget.activeTextPolishCount;
    final isDark = AppOverlayTheme.isDark(_colors);
    return _buildGroupedCard(
      children: [
        Semantics(
          button: true,
          label: activeCount > 0 ? '排版净化，已启用 $activeCount 项' : '排版净化',
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () {
                HapticFeedback.selectionClick();
                widget.onOpenTextPolish!();
              },
              overlayColor: const WidgetStatePropertyAll(Colors.transparent),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.auto_fix_high_rounded,
                      size: 18,
                      color: activeCount > 0
                          ? _colors.accent
                          : _colors.secondary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '排版净化',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _colors.text,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '过滤广告行、规整空行、标点修正与替换词',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _colors.secondary,
                              fontSize: 12,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    if (activeCount > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: _colors.accent.withValues(
                            alpha: isDark ? 0.22 : 0.12,
                          ),
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                        ),
                        child: Text(
                          '已开 $activeCount',
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: _colors.accent,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: _colors.secondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPresetPill(
    ReadingComfortPreset preset, {
    required bool selected,
  }) {
    return AppChoicePill(
      label: preset.label,
      icon: preset.icon,
      selected: selected,
      compact: true,
      pillShape: true,
      colors: _colors,
      onTap: () => widget.onChange(_settings.applyPreset(preset)),
    );
  }

  // ── Tab 1: 翻页 ──────────────────────────────────────────

  Widget _buildPageTurnTab() {
    final hasAutoScroll = widget.onStartAutoScroll != null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLabelRow(
          '阅读模式',
          _settings.readingMode.label,
          numericValue: ReaderSettingsSheet._readingModes.indexOf(
            _settings.readingMode,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        _buildSegmentedControl<ReaderReadingMode>(
          options: ReaderSettingsSheet._readingModes,
          selectedValue: _settings.readingMode,
          labelBuilder: (mode) => mode.label,
          onSelect: (mode) =>
              widget.onChange(_settings.copyWith(readingMode: mode)),
        ),
        const SizedBox(height: AppSpacing.xs),
        _RollingModeDescription(
          mode: _settings.readingMode,
          color: _colors.secondary,
        ),
        AppReveal(
          visible: _settings.readingMode == ReaderReadingMode.simulation,
          duration: AppMotion.control,
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildLabelRow(
                  '翻页效果',
                  _settings.simulationPageTurnEffect.label,
                  numericValue: _settings.simulationPageTurnEffect.index,
                ),
                const SizedBox(height: AppSpacing.xs),
                _buildSegmentedControl<SimulationPageTurnEffect>(
                  options: SimulationPageTurnEffect.values,
                  selectedValue: _settings.simulationPageTurnEffect,
                  labelBuilder: (effect) => effect.label,
                  onSelect: (effect) => widget.onChange(
                    _settings.copyWith(simulationPageTurnEffect: effect),
                  ),
                ),
                _buildPowerSaveNote(),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        // ── 单手翻页手感 ──
        _buildLabelRow(
          '单手翻页',
          _settings.oneHandedTapMode.label,
          numericValue: _settings.oneHandedTapMode.index,
        ),
        const SizedBox(height: AppSpacing.xs),
        _buildSegmentedControl<OneHandedTapMode>(
          options: OneHandedTapMode.values,
          selectedValue: _settings.oneHandedTapMode,
          labelBuilder: (mode) => mode.shortLabel,
          onSelect: (mode) =>
              widget.onChange(_settings.copyWith(oneHandedTapMode: mode)),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          _settings.oneHandedTapMode.description,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            height: 1.3,
            color: _colors.secondary,
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        // ── 屏幕方向 ──
        _buildLabelRow(
          '屏幕方向',
          _settings.orientationMode.label,
          numericValue: _settings.orientationMode.index,
        ),
        const SizedBox(height: AppSpacing.xs),
        _buildSegmentedControl<ReaderOrientationMode>(
          options: ReaderOrientationMode.values,
          selectedValue: _settings.orientationMode,
          labelBuilder: (mode) => mode.label,
          onSelect: (mode) =>
              widget.onChange(_settings.copyWith(orientationMode: mode)),
        ),
        const SizedBox(height: AppSpacing.md),

        // ── 音量键翻页 & 左边缘调亮度 ──
        _buildGroupedCard(
          children: [
            AppSwitchTile(
              colors: _colors,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 8,
              ),
              title: Text(
                '音量键翻页',
                style: TextStyle(
                  color: _colors.text,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                '按音量上下键翻页，单手握持更顺手',
                style: TextStyle(
                  color: _colors.secondary,
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
              value: _settings.volumeKeyPageTurn,
              onChanged: (enabled) => widget.onChange(
                _settings.copyWith(volumeKeyPageTurn: enabled),
              ),
            ),
            Divider(height: 1, color: _colors.border.withValues(alpha: 0.7)),
            AppSwitchTile(
              colors: _colors,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 8,
              ),
              title: Text(
                '左边缘上下滑调亮度',
                style: TextStyle(
                  color: _colors.text,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                '在屏幕左侧边缘上下滑动快速调节屏幕亮度',
                style: TextStyle(
                  color: _colors.secondary,
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
              value: _settings.leftEdgeBrightnessGesture,
              onChanged: (enabled) => widget.onChange(
                _settings.copyWith(leftEdgeBrightnessGesture: enabled),
              ),
            ),
          ],
        ),

        if (hasAutoScroll) ...[
          const SizedBox(height: AppSpacing.md),
          _buildLabelRow('免手阅读', '解放双手'),
          const SizedBox(height: AppSpacing.xs + 2),
          SizedBox(
            width: double.infinity,
            child: _HandsFreeActionButton(
              icon: Icons.play_circle_outline_rounded,
              label: widget.autoScrollActive ? '自动滚屏中' : '开启自动滚屏',
              active: widget.autoScrollActive,
              colors: _colors,
              onTap: widget.onStartAutoScroll!,
            ),
          ),
        ],
      ],
    );
  }

  // ── Tab 2: 护眼 ──────────────────────────────────────────

  Widget _buildEyeCareTab() {
    final brightness = widget.brightness;
    final brightnessPercent = ((brightness ?? 0.5) * 100).round().clamp(1, 100);
    final dimPercent = (_settings.extraDimLevel * 100).round();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── 主题 ──
        _buildLabelRow(
          '主题',
          _settings.theme.label,
          numericValue: _settings.theme.index,
        ),
        const SizedBox(height: AppSpacing.xs + 2),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(
            children: [
              for (var i = 0; i < ReaderThemeMode.values.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                _ThemeSwatchButton(
                  mode: ReaderThemeMode.values[i],
                  selected: _settings.theme == ReaderThemeMode.values[i],
                  colors: _colors,
                  onTap: () => widget.onChange(
                    _settings.copyWith(theme: ReaderThemeMode.values[i]),
                  ),
                ),
              ],
            ],
          ),
        ),

        // ── 阅读亮度（仅提供回调时展示）──
        if (widget.onBrightnessChanged != null) ...[
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: Text(
                  '阅读亮度',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: _colors.secondary,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              AppChoicePill(
                label: '跟随系统',
                selected: brightness == null,
                compact: true,
                pillShape: true,
                colors: _colors,
                onTap: () => widget.onBrightnessChanged!(null),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              Icon(
                Icons.brightness_low_rounded,
                size: 18,
                color: _colors.secondary,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: AppScrubSlider(
                  value: brightnessPercent,
                  min: 1,
                  max: 100,
                  colors: _colors,
                  calloutTitleBuilder: (v) => '$v%',
                  onChanged: (v) => widget.onBrightnessChanged!(v / 100.0),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Icon(
                Icons.brightness_high_rounded,
                size: 18,
                color: _colors.secondary,
              ),
            ],
          ),
        ],
        const SizedBox(height: AppSpacing.md),

        // ── 深夜压暗 ──
        _buildLabelRow(
          '深夜压暗',
          dimPercent <= 0 ? '关闭' : '$dimPercent%',
          numericValue: dimPercent,
        ),
        const SizedBox(height: AppSpacing.xs + 2),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final step in ReaderSettingsSheet._extraDimSteps)
              AppChoicePill(
                label: step.label,
                selected: (_settings.extraDimLevel - step.value).abs() < 0.03,
                compact: true,
                pillShape: true,
                colors: _colors,
                onTap: () => widget.onChange(
                  _settings.copyWith(extraDimLevel: step.value),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),

        // ── 暖光护眼滤镜 ──
        _buildLabelRow(
          '暖光护眼滤镜',
          _warmShieldLabel(_settings.warmEyeShield),
          numericValue: (_settings.warmEyeShield * 100).round(),
        ),
        const SizedBox(height: AppSpacing.xs + 2),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final step in ReaderSettingsSheet._warmShieldSteps)
              AppChoicePill(
                label: step.label,
                selected: (_settings.warmEyeShield - step.value).abs() < 0.03,
                compact: true,
                pillShape: true,
                colors: _colors,
                onTap: () => widget.onChange(
                  _settings.copyWith(warmEyeShield: step.value),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),

        // ── 专注阅读行尺 ──
        _buildGroupedCard(
          children: [
            AppSwitchTile(
              colors: _colors,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 8,
              ),
              title: Text(
                '专注阅读行尺',
                style: TextStyle(
                  color: _colors.text,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                '柔暗上下遮罩高亮当前行，长文阅读不串行',
                style: TextStyle(
                  color: _colors.secondary,
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
              value: _settings.focusRulerEnabled,
              onChanged: (enabled) => widget.onChange(
                _settings.copyWith(focusRulerEnabled: enabled),
              ),
            ),
            AppReveal(
              visible: _settings.focusRulerEnabled,
              duration: AppMotion.control,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Divider(
                    height: 1,
                    color: _colors.border.withValues(alpha: 0.7),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '行尺高度',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: _colors.secondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Wrap(
                          spacing: AppSpacing.xs + 2,
                          runSpacing: AppSpacing.xs,
                          children: [
                            for (final step
                                in ReaderSettingsSheet._focusRulerHeights)
                              AppChoicePill(
                                label: step.label,
                                selected:
                                    (_settings.focusRulerHeight - step.value)
                                        .abs() <
                                    10.0,
                                compact: true,
                                pillShape: true,
                                colors: _colors,
                                onTap: () => widget.onChange(
                                  _settings.copyWith(
                                    focusRulerHeight: step.value,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),

        // ── 底部微状态栏 ──
        _buildGroupedCard(
          children: [
            AppSwitchTile(
              colors: _colors,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 8,
              ),
              title: Text(
                '底部微状态栏',
                style: TextStyle(
                  color: _colors.text,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                '安静显示时间、电量与当前阅读进度',
                style: TextStyle(
                  color: _colors.secondary,
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
              value: _settings.showReadingStatusBar,
              onChanged: (enabled) => widget.onChange(
                _settings.copyWith(showReadingStatusBar: enabled),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),

        // ── 定时护眼歇眼提醒 ──
        _buildLabelRow(
          '定时护眼歇眼提醒',
          _settings.eyeRestReminderMinutes == 0
              ? '关闭'
              : '每 ${_settings.eyeRestReminderMinutes} 分钟',
          numericValue: _settings.eyeRestReminderMinutes,
        ),
        const SizedBox(height: AppSpacing.xs),
        _buildSegmentedControl<int>(
          options: ReaderSettings.eyeRestReminderOptions,
          selectedValue: _settings.eyeRestReminderMinutes,
          labelBuilder: (minutes) => minutes == 0 ? '关闭' : '$minutes分',
          onSelect: (minutes) => widget.onChange(
            _settings.copyWith(eyeRestReminderMinutes: minutes),
          ),
        ),
      ],
    );
  }

  Widget _buildGroupedCard({required List<Widget> children}) {
    final isDark = AppOverlayTheme.isDark(_colors);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          _colors.text.withValues(alpha: isDark ? 0.04 : 0.025),
          _colors.headerBg,
        ),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: _colors.border.withValues(alpha: 0.8)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: children,
        ),
      ),
    );
  }

  Widget _buildPowerSaveNote() {
    final saver = widget.powerSaveMode;
    if (saver == null) return const SizedBox.shrink();
    return ValueListenableBuilder<bool>(
      valueListenable: saver,
      builder: (context, saving, _) {
        if (!saving ||
            _settings.simulationPageTurnEffect !=
                SimulationPageTurnEffect.simulation) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(top: AppSpacing.xs),
          child: Text(
            '系统省电模式开启期间，暂以平滑翻页显示',
            style: TextStyle(
              fontSize: 12,
              height: 1.25,
              color: _colors.secondary,
            ),
          ),
        );
      },
    );
  }

  Widget _buildStepperHeaderRow({
    required String label,
    required String valueText,
    required num numericValue,
    required String decrementTooltip,
    required String incrementTooltip,
    String? decrementLabel,
    String? incrementLabel,
    required bool canDecrement,
    required bool canIncrement,
    required VoidCallback onDecrement,
    required VoidCallback onIncrement,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: _colors.secondary,
              letterSpacing: 0.5,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        _MiniStepButton(
          label: decrementLabel,
          icon: decrementLabel == null ? Icons.remove_rounded : null,
          tooltip: decrementTooltip,
          colors: _colors,
          enabled: canDecrement,
          onTap: onDecrement,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: AnimatedRollingText(
            valueText,
            numericValue: numericValue,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: _colors.accent,
              height: 1.2,
            ),
          ),
        ),
        _MiniStepButton(
          label: incrementLabel,
          icon: incrementLabel == null ? Icons.add_rounded : null,
          tooltip: incrementTooltip,
          colors: _colors,
          enabled: canIncrement,
          onTap: onIncrement,
        ),
      ],
    );
  }

  Widget _buildLabelRow(String text, String value, {num? numericValue}) {
    return Row(
      children: [
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: _colors.secondary,
              letterSpacing: 0.5,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        AnimatedRollingText(
          value,
          numericValue: numericValue,
          textAlign: TextAlign.right,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: _colors.accent,
            height: 1.25,
          ),
        ),
      ],
    );
  }

  Widget _buildSegmentedControl<T>({
    required List<T> options,
    required T selectedValue,
    required String Function(T) labelBuilder,
    required ValueChanged<T> onSelect,
  }) {
    final safeValue = options.contains(selectedValue)
        ? selectedValue
        : options.first;
    return AppSegmentedControl<T>(
      options: [
        for (final option in options)
          AppSegmentOption<T>(value: option, label: labelBuilder(option)),
      ],
      value: safeValue,
      colors: _colors,
      variant: AppSegmentedVariant.accent,
      height: 36,
      fontSize: 13,
      onChanged: onSelect,
    );
  }

  static String _formatFontSize(double size) {
    final rounded = size.roundToDouble();
    return (size - rounded).abs() < 0.05
        ? rounded.toInt().toString()
        : size.toStringAsFixed(1);
  }

  static String _formatLineHeight(double lh) {
    final hundredths = (lh * 100).round();
    if (hundredths % 10 == 0) return lh.toStringAsFixed(1);
    return lh.toStringAsFixed(2);
  }

  static String _warmShieldLabel(double value) {
    if (value <= 0.01) return '关闭';
    if (value <= 0.20) return '微暖';
    if (value <= 0.34) return '柔和';
    return '深度';
  }
}

class _QuickOptionBar<T> extends StatelessWidget {
  const _QuickOptionBar({
    required this.options,
    required this.selectedValue,
    required this.isSelected,
    required this.labelBuilder,
    required this.colors,
    required this.onSelect,
  });

  final List<T> options;
  final T selectedValue;
  final bool Function(T option, T current) isSelected;
  final String Function(T option) labelBuilder;
  final ReaderThemeColors colors;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    final isDark = AppOverlayTheme.isDark(colors);
    final oledBlack = colors.background.computeLuminance() < 0.01;
    final trackColor = oledBlack
        ? const Color(0xFF171514)
        : Color.alphaBlend(
            colors.text.withValues(alpha: isDark ? 0.10 : 0.055),
            colors.headerBg,
          );
    final activeFg = AppOverlayTheme.onAccent(colors);
    final scaler = MediaQuery.textScalerOf(context);
    final minHeight = math.max(36.0, scaler.scale(12.5) * 1.25 + 16.0);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: colors.border.withValues(alpha: isDark ? 0.75 : 0.85),
          width: 0.85,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: SizedBox(
          height: minHeight - 6,
          child: Row(
            children: [
              for (final option in options)
                Expanded(
                  child: _QuickOptionSlot(
                    label: labelBuilder(option),
                    selected: isSelected(option, selectedValue),
                    activeBg: colors.accent,
                    activeFg: activeFg,
                    inactiveFg: colors.text,
                    onTap: () => onSelect(option),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickOptionSlot extends StatelessWidget {
  const _QuickOptionSlot({
    required this.label,
    required this.selected,
    required this.activeBg,
    required this.activeFg,
    required this.inactiveFg,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color activeBg;
  final Color activeFg;
  final Color inactiveFg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: PressableScale(
        pressedScale: 0.94,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            borderRadius: BorderRadius.circular(AppRadius.md - 3),
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            child: AnimatedContainer(
              duration: AppMotion.control,
              curve: AppMotion.controlCurve,
              decoration: BoxDecoration(
                color: selected ? activeBg : Colors.transparent,
                borderRadius: BorderRadius.circular(AppRadius.md - 3),
              ),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? activeFg : inactiveFg,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniStepButton extends StatelessWidget {
  const _MiniStepButton({
    this.label,
    this.icon,
    required this.tooltip,
    required this.colors,
    required this.enabled,
    required this.onTap,
  });

  final String? label;
  final IconData? icon;
  final String tooltip;
  final ReaderThemeColors colors;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = AppOverlayTheme.isDark(colors);
    final fill = Color.alphaBlend(
      colors.text.withValues(alpha: isDark ? 0.08 : 0.045),
      colors.headerBg,
    );
    final fg = enabled ? colors.text : colors.secondary.withValues(alpha: 0.45);

    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        excludeSemantics: true,
        enabled: enabled,
        label: tooltip,
        child: PressableScale(
          enabled: enabled,
          pressedScale: 0.90,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: enabled
                  ? () {
                      HapticFeedback.selectionClick();
                      onTap();
                    }
                  : null,
              borderRadius: BorderRadius.circular(AppRadius.pill),
              overlayColor: const WidgetStatePropertyAll(Colors.transparent),
              child: Container(
                constraints: const BoxConstraints(minWidth: 28, minHeight: 24),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  border: Border.all(
                    color: colors.border.withValues(alpha: 0.85),
                    width: 0.85,
                  ),
                ),
                alignment: Alignment.center,
                child: icon != null
                    ? Icon(icon, size: 14, color: fg)
                    : Text(
                        label ?? '',
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: fg,
                          height: 1.1,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HandsFreeActionButton extends StatelessWidget {
  const _HandsFreeActionButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.colors,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final ReaderThemeColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = AppOverlayTheme.isDark(colors);
    final fill = active
        ? colors.accent
        : Color.alphaBlend(
            colors.accent.withValues(alpha: isDark ? 0.16 : 0.09),
            colors.headerBg,
          );
    final fg = active ? AppOverlayTheme.onAccent(colors) : colors.accent;

    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: PressableScale(
        pressedScale: 0.96,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            borderRadius: BorderRadius.circular(AppRadius.md),
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            child: AnimatedContainer(
              duration: AppMotion.control,
              curve: AppMotion.controlCurve,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(
                  color: active
                      ? colors.accent
                      : colors.accent.withValues(alpha: isDark ? 0.40 : 0.28),
                  width: 0.9,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 17, color: fg),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: fg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ThemeSwatchButton extends StatelessWidget {
  const _ThemeSwatchButton({
    required this.mode,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final ReaderThemeMode mode;
  final bool selected;
  final ReaderThemeColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = AppOverlayTheme.isDark(colors);
    final bgFill = selected
        ? Color.alphaBlend(
            colors.accent.withValues(alpha: isDark ? 0.22 : 0.12),
            colors.headerBg,
          )
        : Color.alphaBlend(
            colors.text.withValues(alpha: isDark ? 0.045 : 0.025),
            colors.headerBg,
          );
    final borderColor = selected ? colors.accent : colors.border;

    return Semantics(
      button: true,
      selected: selected,
      label: '${mode.label}主题',
      child: PressableScale(
        pressedScale: 0.94,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            borderRadius: BorderRadius.circular(AppRadius.md),
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            child: AnimatedContainer(
              duration: AppMotion.control,
              curve: AppMotion.controlCurve,
              constraints: const BoxConstraints(minWidth: 56),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: bgFill,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(
                  color: borderColor,
                  width: selected ? 1.4 : 0.85,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildSwatchDot(),
                  const SizedBox(height: 5),
                  Text(
                    mode.label,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? colors.accent : colors.text,
                      height: 1.15,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSwatchDot() {
    if (mode == ReaderThemeMode.system) {
      return Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: colors.border, width: 1),
          gradient: const LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            stops: [0.5, 0.5],
            colors: [Color(0xFFFAF7F2), Color(0xFF1A1816)],
          ),
        ),
      );
    }
    final preview = AppTheme.readerThemes[mode]!;
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        color: preview.background,
        shape: BoxShape.circle,
        border: Border.all(
          color: mode == ReaderThemeMode.black
              ? const Color(0xFF4A443E)
              : mode == ReaderThemeMode.midnight
              ? const Color(0xFF3E526E)
              : preview.border,
          width: 1,
        ),
      ),
      alignment: Alignment.center,
      child: Container(
        width: 6,
        height: 6,
        decoration: BoxDecoration(
          color: preview.accent,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

/// Rolls the old mode hint out and the new hint in as one continuous strip.
class _RollingModeDescription extends StatefulWidget {
  final ReaderReadingMode mode;
  final Color color;

  const _RollingModeDescription({required this.mode, required this.color});

  @override
  State<_RollingModeDescription> createState() =>
      _RollingModeDescriptionState();
}

class _RollingModeDescriptionState extends State<_RollingModeDescription>
    with SingleTickerProviderStateMixin {
  static const _lineHeight = 18.0;
  late final AnimationController _controller;
  late ReaderReadingMode _currentMode;
  ReaderReadingMode? _previousMode;
  int _direction = 1;

  @override
  void initState() {
    super.initState();
    _currentMode = widget.mode;
    _controller = AnimationController(
      vsync: this,
      duration: AppMotion.control,
      value: 1,
    )..addStatusListener(_handleStatus);
  }

  @override
  void didUpdateWidget(covariant _RollingModeDescription oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.mode == _currentMode) return;
    final oldIndex = ReaderSettingsSheet._readingModes.indexOf(_currentMode);
    final newIndex = ReaderSettingsSheet._readingModes.indexOf(widget.mode);
    _previousMode = _currentMode;
    _currentMode = widget.mode;
    _direction = newIndex >= oldIndex ? 1 : -1;
    _controller.forward(from: 0);
  }

  void _handleStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || _previousMode == null) return;
    setState(() => _previousMode = null);
  }

  @override
  void dispose() {
    _controller
      ..removeStatusListener(_handleStatus)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final scaledHeight = scaler.scale(12) * 1.35 + 3.0;
    final lineHeight = scaledHeight > _lineHeight ? scaledHeight : _lineHeight;
    return SizedBox(
      height: lineHeight,
      width: double.infinity,
      child: ClipRect(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final progress = AppMotion.controlCurve.transform(
              _controller.value,
            );
            return Stack(
              fit: StackFit.expand,
              children: [
                if (_previousMode case final previous?)
                  Transform.translate(
                    offset: Offset(0, -_direction * lineHeight * progress),
                    child: _buildText(previous),
                  ),
                Transform.translate(
                  offset: Offset(0, _direction * lineHeight * (1 - progress)),
                  child: _buildText(_currentMode),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildText(ReaderReadingMode mode) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Text(
        mode.description,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12, height: 1.25, color: widget.color),
      ),
    );
  }
}
