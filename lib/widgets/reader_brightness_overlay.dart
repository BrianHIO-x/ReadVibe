import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/app_motion.dart';
import '../theme/app_overlay_theme.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';

/// Zero-saveLayer, zero-blur night eye-comfort overlay wrapping the reader stack.
///
/// Pre-composites the optional **Extra-Dim dark scrim** (`extraDimLevel`
/// `0.0..0.65`, ideal for pitch-black late-night reading below Android's hardware
/// brightness floor) and **Warm Amber Night Filter** (`warmEyeShield`
/// `0.0..0.45`, gentle `#FF9A3C` tint at `0..0.16` alpha) into a single
/// `IgnorePointer` + `ColoredBox` pass without reparenting [child].
class ReaderEyeShieldOverlay extends StatelessWidget {
  const ReaderEyeShieldOverlay({
    super.key,
    required this.child,
    this.extraDimLevel = 0.0,
    this.warmEyeShield = 0.0,
  });

  static const double maxExtraDimLevel = 0.65;
  static const double maxWarmEyeShield = 0.45;
  static const double maxWarmAmberAlpha = 0.16;
  static const Color warmAmberTint = Color(0xFFFF9A3C);

  final Widget child;
  final double extraDimLevel;
  final double warmEyeShield;

  /// Computes the exact single-pass Porter-Duff `srcOver` color equivalent to
  /// applying the warm amber tint followed by the black extra-dim scrim.
  ///
  /// Returns `null` when both filters are effectively inactive.
  static Color? computeOverlayColor({
    required double extraDimLevel,
    required double warmEyeShield,
  }) {
    final dimAlpha = extraDimLevel.isFinite
        ? extraDimLevel.clamp(0.0, maxExtraDimLevel).toDouble()
        : 0.0;
    final warmInput = warmEyeShield.isFinite
        ? warmEyeShield.clamp(0.0, maxWarmEyeShield).toDouble()
        : 0.0;
    final warmAlpha = (warmInput / maxWarmEyeShield) * maxWarmAmberAlpha;

    if (dimAlpha <= 0.001 && warmAlpha <= 0.001) return null;
    if (warmAlpha <= 0.001) {
      return Colors.black.withValues(alpha: dimAlpha);
    }
    if (dimAlpha <= 0.001) {
      return warmAmberTint.withValues(alpha: warmAlpha);
    }

    // Exact srcOver composition of black(dimAlpha) over warmAmber(warmAlpha):
    // outA = dimAlpha + warmAlpha * (1 - dimAlpha)
    // outRGB = warmAmberRGB * (warmAlpha * (1 - dimAlpha)) / outA
    final warmWeight = warmAlpha * (1.0 - dimAlpha);
    final outAlpha = (dimAlpha + warmWeight).clamp(0.0, 1.0);
    if (outAlpha <= 0.001) return null;
    final rgbScale = warmWeight / outAlpha;
    return Color.from(
      alpha: outAlpha,
      red: warmAmberTint.r * rgbScale,
      green: warmAmberTint.g * rgbScale,
      blue: warmAmberTint.b * rgbScale,
    );
  }

  @override
  Widget build(BuildContext context) {
    final overlayColor = computeOverlayColor(
      extraDimLevel: extraDimLevel,
      warmEyeShield: warmEyeShield,
    );
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        if (overlayColor != null)
          Positioned.fill(
            child: IgnorePointer(
              child: ColoredBox(color: overlayColor),
            ),
          ),
      ],
    );
  }
}

/// Sleek transient vertical brightness indicator pill displayed while dragging
/// the reader's left edge to adjust screen brightness.
///
/// Fades smoothly by scaling element paint alphas directly (zero saveLayer,
/// zero blur) and auto-hides after [autoHideDuration] (default `900ms`).
class ReaderBrightnessHud extends StatefulWidget {
  const ReaderBrightnessHud({
    super.key,
    required this.colors,
    required this.brightness,
    required this.visible,
    this.isDragging = false,
    this.isSystemAuto = false,
    this.autoHideDuration = const Duration(milliseconds: 900),
    this.onAutoHide,
  });

  final ReaderThemeColors colors;

  /// Normalized brightness level in `0.0..1.0`.
  final double brightness;

  /// Whether brightness feedback is requested on screen.
  final bool visible;

  /// While `true`, keeps the pill visible and defers the auto-hide countdown
  /// until the finger lifts.
  final bool isDragging;

  /// Displays `'自动'` instead of a percentage when restored to system auto.
  final bool isSystemAuto;
  final Duration autoHideDuration;
  final VoidCallback? onAutoHide;

  @override
  State<ReaderBrightnessHud> createState() => _ReaderBrightnessHudState();
}

class _ReaderBrightnessHudState extends State<ReaderBrightnessHud>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fadeController;
  Timer? _autoHideTimer;
  bool _fadedOut = false;

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
      vsync: this,
      duration: AppMotion.fast,
      reverseDuration: AppMotion.normal,
      value: widget.visible ? 1.0 : 0.0,
    );
    if (widget.visible && !widget.isDragging) {
      _scheduleAutoHide();
    }
  }

  @override
  void didUpdateWidget(covariant ReaderBrightnessHud oldWidget) {
    super.didUpdateWidget(oldWidget);
    final reduced = MediaQuery.disableAnimationsOf(context);

    if (!widget.visible) {
      _autoHideTimer?.cancel();
      _autoHideTimer = null;
      _fadedOut = false;
      if (reduced) {
        _fadeController.value = 0.0;
      } else {
        _fadeController.reverse();
      }
      return;
    }

    final brightnessChanged =
        (oldWidget.brightness - widget.brightness).abs() > 1e-4 ||
        oldWidget.isSystemAuto != widget.isSystemAuto;
    final becameVisible = !oldWidget.visible && widget.visible;
    final dragStateChanged = oldWidget.isDragging != widget.isDragging;

    if (becameVisible || brightnessChanged || widget.isDragging) {
      _fadedOut = false;
      if (reduced) {
        _fadeController.value = 1.0;
      } else {
        _fadeController.forward();
      }
    }

    if (widget.isDragging) {
      _autoHideTimer?.cancel();
      _autoHideTimer = null;
    } else if (becameVisible ||
        brightnessChanged ||
        (dragStateChanged && !widget.isDragging)) {
      _scheduleAutoHide();
    }
  }

  void _scheduleAutoHide() {
    _autoHideTimer?.cancel();
    if (widget.autoHideDuration <= Duration.zero) return;
    _autoHideTimer = Timer(widget.autoHideDuration, () {
      _autoHideTimer = null;
      if (!mounted || !widget.visible || widget.isDragging) return;
      _fadedOut = true;
      if (MediaQuery.disableAnimationsOf(context)) {
        _fadeController.value = 0.0;
      } else {
        _fadeController.reverse();
      }
      widget.onAutoHide?.call();
    });
  }

  @override
  void dispose() {
    _autoHideTimer?.cancel();
    _autoHideTimer = null;
    _fadeController.dispose();
    super.dispose();
  }

  IconData _sunIcon(double level) {
    if (level < 0.34) return Icons.brightness_low_rounded;
    if (level < 0.67) return Icons.brightness_medium_rounded;
    return Icons.brightness_high_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final isDark = AppOverlayTheme.isDark(colors);
    final isBlack = colors.background.toARGB32() == 0xFF000000;
    final level = widget.brightness.isFinite
        ? widget.brightness.clamp(0.0, 1.0).toDouble()
        : 0.5;
    final percentText = widget.isSystemAuto
        ? '自动'
        : '${(level * 100).round()}%';

    final baseSurface = isBlack
        ? colors.headerBg
        : (isDark
              ? Color.alphaBlend(
                  Colors.white.withValues(alpha: 0.06),
                  colors.headerBg,
                )
              : colors.headerBg);
    final baseRim = isDark
        ? Colors.white.withValues(alpha: isBlack ? 0.16 : 0.13)
        : colors.border.withValues(alpha: 0.95);
    final baseTrack = Color.alphaBlend(
      colors.text.withValues(alpha: isDark ? 0.14 : 0.09),
      baseSurface,
    );

    return AnimatedBuilder(
      animation: _fadeController,
      builder: (context, _) {
        final t = AppMotion.standard.transform(_fadeController.value);
        if (t <= 0.001 && (!widget.visible || _fadedOut)) {
          return const SizedBox.shrink();
        }
        final scale = 0.94 + 0.06 * t;
        final surfaceColor = baseSurface.withValues(alpha: baseSurface.a * t);
        final rimColor = baseRim.withValues(alpha: baseRim.a * t);
        final trackColor = baseTrack.withValues(alpha: baseTrack.a * t);
        final accentColor = colors.accent.withValues(alpha: colors.accent.a * t);
        final textColor = colors.text.withValues(alpha: colors.text.a * t);
        final shadowColor = Colors.black.withValues(
          alpha: (isBlack ? 0.50 : (isDark ? 0.38 : 0.14)) * t,
        );

        return IgnorePointer(
          child: Semantics(
            liveRegion: true,
            label: widget.isSystemAuto ? '屏幕亮度 自动' : '屏幕亮度 $percentText',
            excludeSemantics: true,
            child: Transform.scale(
              scale: scale,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 52, maxWidth: 68),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: surfaceColor,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    border: Border.all(color: rimColor, width: 0.95),
                    boxShadow: [
                      BoxShadow(
                        color: shadowColor,
                        blurRadius: 18,
                        spreadRadius: -4,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 12,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(_sunIcon(level), size: 18, color: accentColor),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: 6,
                          height: 108,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: trackColor,
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: FractionallySizedBox(
                                widthFactor: 1.0,
                                heightFactor: level,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: accentColor,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            percentText,
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                              fontSize: 11,
                              height: 1.1,
                              fontWeight: FontWeight.w600,
                              color: textColor,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
