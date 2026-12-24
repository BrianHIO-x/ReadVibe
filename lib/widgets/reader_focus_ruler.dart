import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_overlay_theme.dart';
import '../theme/app_theme.dart';

/// Pure-visual, zero-blur, zero-saveLayer horizontal Focus Reading Ruler.
///
/// Softly dims the regions above and below a clear horizontal reading window
/// (`bandHeight`) framed by faint `0.6dp` hairlines, helping eyes stay anchored
/// during long sessions, wide tablets, or large-font layouts.
///
/// Only the delicate right-edge thumb handle (`26×44dp`) receives pointer hits;
/// the shade curtains and reading window are completely non-blocking so text
/// taps, scrolling, page turns, and text selection pass straight through.
class ReaderFocusRulerOverlay extends StatefulWidget {
  const ReaderFocusRulerOverlay({
    super.key,
    required this.colors,
    this.bandHeight = defaultBandHeight,
    this.topInset = 0.0,
    this.bottomInset = 0.0,
    this.rightInset = 0.0,
    this.initialVerticalRatio = defaultVerticalRatio,
    this.verticalRatio,
    this.onVerticalRatioChanged,
    this.enabled = true,
    this.child,
  });

  static const double minBandHeight = 64.0;
  static const double maxBandHeight = 260.0;
  static const double defaultBandHeight = 124.0;
  static const double defaultVerticalRatio = 0.36;
  static const double hairlineThickness = 0.6;
  static const double handleWidth = 26.0;
  static const double handleHeight = 44.0;
  static const double lightCurtainAlpha = 0.14;
  static const double darkCurtainAlpha = 0.28;

  static const ValueKey<String> topCurtainKey = ValueKey<String>(
    'reader-focus-ruler-top-curtain',
  );
  static const ValueKey<String> bottomCurtainKey = ValueKey<String>(
    'reader-focus-ruler-bottom-curtain',
  );
  static const ValueKey<String> topHairlineKey = ValueKey<String>(
    'reader-focus-ruler-top-hairline',
  );
  static const ValueKey<String> bottomHairlineKey = ValueKey<String>(
    'reader-focus-ruler-bottom-hairline',
  );
  static const ValueKey<String> dragHandleKey = ValueKey<String>(
    'reader-focus-ruler-drag-handle',
  );

  final ReaderThemeColors colors;

  /// Height of the crystal-clear horizontal reading band in logical pixels.
  /// Clamped safely into `[minBandHeight, maxBandHeight]` and the viewport.
  final double bandHeight;

  /// Top safe vertical inset in logical pixels (e.g. status bar / cutout).
  final double topInset;

  /// Bottom safe vertical inset in logical pixels (e.g. footer / nav bar).
  final double bottomInset;

  /// Right safe horizontal inset in logical pixels (e.g. landscape cutout).
  final double rightInset;

  /// Initial normalized vertical position (`0.0` = top inset, `1.0` = bottom).
  final double initialVerticalRatio;

  /// Optional externally controlled vertical ratio (`0.0..1.0`). When omitted,
  /// the ruler manages and preserves its own ratio across resizes.
  final double? verticalRatio;

  /// Called whenever the reader slides the focus band vertically.
  final ValueChanged<double>? onVerticalRatioChanged;

  /// When `false`, renders only [child] (or an empty box when standalone).
  final bool enabled;

  /// Optional reading surface wrapped beneath the ruler. When `null`, this
  /// widget acts as a pure transparent overlay layer inside an existing `Stack`.
  final Widget? child;

  /// Adaptive top/bottom veil color: gentle theme-tinted `0.14` alpha on light
  /// papers (`light`/`warm`/`sage`) and `0.28` black scrim on dark/OLED themes
  /// (`dark`/`midnight`/`black`) so true OLED pixels stay unlit.
  static Color computeCurtainColor(ReaderThemeColors colors) {
    final isDark = AppOverlayTheme.isDark(colors);
    if (isDark) {
      return Colors.black.withValues(alpha: darkCurtainAlpha);
    }
    return colors.text.withValues(alpha: lightCurtainAlpha);
  }

  /// Adaptive elevated pill surface color for the right-edge thumb handle.
  static Color computePillSurfaceColor(
    ReaderThemeColors colors, {
    bool isDragging = false,
  }) {
    final isDark = AppOverlayTheme.isDark(colors);
    final isBlack = colors.background.toARGB32() == 0xFF000000;
    if (isBlack) {
      return isDragging ? const Color(0xFF24211E) : const Color(0xFF191715);
    }
    if (isDark) {
      return Color.alphaBlend(
        Colors.white.withValues(alpha: isDragging ? 0.10 : 0.06),
        colors.headerBg,
      );
    }
    return Color.alphaBlend(
      Colors.white.withValues(alpha: isDragging ? 0.65 : 0.45),
      colors.headerBg,
    );
  }

  /// Faint `0.6dp` framing hairline color bordering the clear reading band.
  static Color computeHairlineColor(
    ReaderThemeColors colors, {
    bool isDragging = false,
  }) {
    final isDark = AppOverlayTheme.isDark(colors);
    final alpha = isDragging
        ? (isDark ? 0.56 : 0.48)
        : (isDark ? 0.30 : 0.26);
    return colors.accent.withValues(alpha: alpha);
  }

  /// Pure geometry calculation for testing and layout consistency.
  static ({
    double bandTop,
    double bandBottom,
    double bandHeight,
    double travelRange,
    double handleTop,
    double handleHeight,
  }) computeGeometry({
    required double viewportHeight,
    required double bandHeight,
    required double topInset,
    required double bottomInset,
    required double verticalRatio,
  }) {
    final safeViewport = viewportHeight.isFinite && viewportHeight > 0
        ? viewportHeight
        : 0.0;
    final safeTop = topInset.isFinite
        ? topInset.clamp(0.0, safeViewport).toDouble()
        : 0.0;
    final maxBottom = math.max(0.0, safeViewport - safeTop);
    final safeBottom = bottomInset.isFinite
        ? bottomInset.clamp(0.0, maxBottom).toDouble()
        : 0.0;
    final availableHeight = math.max(0.0, safeViewport - safeTop - safeBottom);
    final requestedBand = bandHeight.isFinite
        ? bandHeight.clamp(minBandHeight, maxBandHeight).toDouble()
        : defaultBandHeight;
    final effectiveBand = math.min(requestedBand, availableHeight);
    final travelRange = math.max(0.0, availableHeight - effectiveBand);
    final clampedRatio = verticalRatio.isFinite
        ? verticalRatio.clamp(0.0, 1.0).toDouble()
        : defaultVerticalRatio;
    final bandTop = safeTop + clampedRatio * travelRange;
    final bandBottom = bandTop + effectiveBand;

    final effectiveHandleHeight = math.min(
      handleHeight,
      math.max(0.0, availableHeight),
    );
    final maxHandleTop = math.max(
      safeTop,
      safeViewport - safeBottom - effectiveHandleHeight,
    );
    final idealHandleTop = bandTop + (effectiveBand - effectiveHandleHeight) / 2;
    final clampedHandleTop = idealHandleTop.clamp(safeTop, maxHandleTop).toDouble();

    return (
      bandTop: bandTop,
      bandBottom: bandBottom,
      bandHeight: effectiveBand,
      travelRange: travelRange,
      handleTop: clampedHandleTop,
      handleHeight: effectiveHandleHeight,
    );
  }

  @override
  State<ReaderFocusRulerOverlay> createState() =>
      _ReaderFocusRulerOverlayState();
}

class _ReaderFocusRulerOverlayState extends State<ReaderFocusRulerOverlay> {
  late double _verticalRatio;
  bool _isDragging = false;

  double _sanitizeRatio(double? value, double fallback) {
    if (value == null || !value.isFinite) return fallback;
    return value.clamp(0.0, 1.0).toDouble();
  }

  @override
  void initState() {
    super.initState();
    _verticalRatio = _sanitizeRatio(
      widget.verticalRatio ?? widget.initialVerticalRatio,
      ReaderFocusRulerOverlay.defaultVerticalRatio,
    );
  }

  @override
  void didUpdateWidget(covariant ReaderFocusRulerOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.verticalRatio != null &&
        widget.verticalRatio != oldWidget.verticalRatio) {
      _verticalRatio = _sanitizeRatio(widget.verticalRatio, _verticalRatio);
    }
  }

  void _updateRatio(double nextRatio) {
    final clamped = nextRatio.clamp(0.0, 1.0).toDouble();
    if ((clamped - _verticalRatio).abs() <= 1e-6) return;
    setState(() => _verticalRatio = clamped);
    widget.onVerticalRatioChanged?.call(clamped);
  }

  void _handleDragStart(DragStartDetails details) {
    HapticFeedback.selectionClick();
    if (!_isDragging) {
      setState(() => _isDragging = true);
    }
  }

  void _handleDragUpdate(DragUpdateDetails details, double travelRange) {
    if (travelRange <= 0.0) return;
    _updateRatio(_verticalRatio + details.delta.dy / travelRange);
  }

  void _handleDragEnd() {
    if (_isDragging && mounted) {
      setState(() => _isDragging = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return widget.child ?? const SizedBox.shrink();
    }

    final colors = widget.colors;
    final isDark = AppOverlayTheme.isDark(colors);
    final isBlack = colors.background.toARGB32() == 0xFF000000;
    final curtainColor = ReaderFocusRulerOverlay.computeCurtainColor(colors);
    final hairlineColor = ReaderFocusRulerOverlay.computeHairlineColor(
      colors,
      isDragging: _isDragging,
    );

    final pillSurface = ReaderFocusRulerOverlay.computePillSurfaceColor(
      colors,
      isDragging: _isDragging,
    );
    final Color pillBorder;
    if (isBlack) {
      pillBorder = Colors.white.withValues(alpha: _isDragging ? 0.24 : 0.16);
    } else if (isDark) {
      pillBorder = Color.alphaBlend(
        Colors.white.withValues(alpha: _isDragging ? 0.18 : 0.10),
        colors.border,
      );
    } else {
      pillBorder = colors.border;
    }

    final accentBarColor = colors.accent;
    final safeRightInset = widget.rightInset.isFinite && widget.rightInset > 0
        ? widget.rightInset
        : 0.0;

    final overlay = LayoutBuilder(
      builder: (context, constraints) {
        final viewportHeight = constraints.maxHeight;
        final viewportWidth = constraints.maxWidth;
        if (!viewportHeight.isFinite ||
            viewportHeight <= 0 ||
            !viewportWidth.isFinite ||
            viewportWidth <= 0) {
          return const SizedBox.shrink();
        }

        final geo = ReaderFocusRulerOverlay.computeGeometry(
          viewportHeight: viewportHeight,
          bandHeight: widget.bandHeight,
          topInset: widget.topInset,
          bottomInset: widget.bottomInset,
          verticalRatio: _verticalRatio,
        );
        final bottomCurtainHeight = math.max(0.0, viewportHeight - geo.bandBottom);
        final topHairlineTop = geo.bandTop
            .clamp(
              0.0,
              math.max(
                0.0,
                viewportHeight - ReaderFocusRulerOverlay.hairlineThickness,
              ),
            )
            .toDouble();
        final bottomHairlineTop = math
            .max(0.0, geo.bandBottom - ReaderFocusRulerOverlay.hairlineThickness)
            .clamp(
              0.0,
              math.max(
                0.0,
                viewportHeight - ReaderFocusRulerOverlay.hairlineThickness,
              ),
            )
            .toDouble();
        final clampedRight = safeRightInset
            .clamp(0.0, math.max(0.0, viewportWidth - ReaderFocusRulerOverlay.handleWidth))
            .toDouble();

        return Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.hardEdge,
          children: [
            if (geo.bandTop > 0)
              Positioned(
                key: ReaderFocusRulerOverlay.topCurtainKey,
                top: 0,
                left: 0,
                right: 0,
                height: geo.bandTop,
                child: IgnorePointer(
                  child: ColoredBox(color: curtainColor),
                ),
              ),
            if (bottomCurtainHeight > 0)
              Positioned(
                key: ReaderFocusRulerOverlay.bottomCurtainKey,
                top: geo.bandBottom,
                left: 0,
                right: 0,
                height: bottomCurtainHeight,
                child: IgnorePointer(
                  child: ColoredBox(color: curtainColor),
                ),
              ),
            if (geo.bandHeight > 0) ...[
              Positioned(
                key: ReaderFocusRulerOverlay.topHairlineKey,
                top: topHairlineTop,
                left: 0,
                right: 0,
                height: ReaderFocusRulerOverlay.hairlineThickness,
                child: IgnorePointer(
                  child: ColoredBox(color: hairlineColor),
                ),
              ),
              Positioned(
                key: ReaderFocusRulerOverlay.bottomHairlineKey,
                top: bottomHairlineTop,
                left: 0,
                right: 0,
                height: ReaderFocusRulerOverlay.hairlineThickness,
                child: IgnorePointer(
                  child: ColoredBox(color: hairlineColor),
                ),
              ),
            ],
            if (geo.handleHeight > 0)
              Positioned(
                top: geo.handleTop,
                right: clampedRight,
                width: ReaderFocusRulerOverlay.handleWidth,
                height: geo.handleHeight,
                child: Semantics(
                  slider: true,
                  label: '专注阅读行尺滑块',
                  value: '${(_verticalRatio * 100).round()}%',
                  increasedValue:
                      '${((_verticalRatio + 0.1).clamp(0.0, 1.0) * 100).round()}%',
                  decreasedValue:
                      '${((_verticalRatio - 0.1).clamp(0.0, 1.0) * 100).round()}%',
                  onIncrease: () => _updateRatio(_verticalRatio + 0.1),
                  onDecrease: () => _updateRatio(_verticalRatio - 0.1),
                  child: GestureDetector(
                    key: ReaderFocusRulerOverlay.dragHandleKey,
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragStart: _handleDragStart,
                    onVerticalDragUpdate: (details) =>
                        _handleDragUpdate(details, geo.travelRange),
                    onVerticalDragEnd: (_) => _handleDragEnd(),
                    onVerticalDragCancel: _handleDragEnd,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: SizedBox(
                          width: _isDragging ? 15 : 13,
                          height: math.min(32.0, geo.handleHeight),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: pillSurface,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: pillBorder,
                                width: 0.8,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(
                                    alpha: isDark ? 0.30 : 0.10,
                                  ),
                                  blurRadius: 6,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Center(
                              child: SizedBox(
                                width: _isDragging ? 3.5 : 2.8,
                                height: math.min(18.0, geo.handleHeight * 0.55),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: accentBarColor,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );

    if (widget.child == null) return overlay;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child!,
        Positioned.fill(child: overlay),
      ],
    );
  }
}
