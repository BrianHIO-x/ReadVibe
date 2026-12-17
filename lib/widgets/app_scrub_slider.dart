import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../theme/app_motion.dart';
import '../theme/app_overlay_theme.dart';
import '../theme/app_theme.dart';
import 'app_micro_interactions.dart';

/// Finger-tracked elastic progress scrubber with a spring-animated floating
/// live preview capsule directly above the thumb (inspired by Yanis Lebzar's
/// weather-curve scrubber).
///
/// Resting state is a slim, low-noise 4 dp rail with a tactile 14 dp thumb.
/// On touch/drag, the rail thickens fluidly, the thumb expands under the
/// finger, discrete ticks fire crisp [HapticFeedback.selectionClick] detents,
/// and a floating pill displays live rolling readout + optional subtitle
/// cleanly clamped within viewport bounds.
class AppScrubSlider extends StatefulWidget {
  const AppScrubSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.colors,
    required this.onChanged,
    this.onChangeStart,
    this.onChangeEnd,
    this.calloutTitleBuilder,
    this.calloutSubtitleBuilder,
    this.activeTrackColor,
    this.inactiveTrackColor,
    this.thumbColor,
    this.calloutSurfaceColor,
    this.calloutTextColor,
    this.calloutSecondaryColor,
    this.calloutBorderColor,
    this.enabled = true,
  });

  final int value;
  final int min;
  final int max;
  final ReaderThemeColors colors;
  final ValueChanged<int> onChanged;
  final VoidCallback? onChangeStart;
  final ValueChanged<int>? onChangeEnd;

  /// Primary live text shown inside the floating thumb bubble (e.g. `12 / 148`).
  final String Function(int value)? calloutTitleBuilder;

  /// Optional secondary caption inside the bubble (e.g. chapter title or `%`).
  final String Function(int value)? calloutSubtitleBuilder;

  final Color? activeTrackColor;
  final Color? inactiveTrackColor;
  final Color? thumbColor;
  final Color? calloutSurfaceColor;
  final Color? calloutTextColor;
  final Color? calloutSecondaryColor;
  final Color? calloutBorderColor;
  final bool enabled;

  @override
  State<AppScrubSlider> createState() => _AppScrubSliderState();
}

class _AppScrubSliderState extends State<AppScrubSlider>
    with SingleTickerProviderStateMixin {
  static const _horizontalPad = 10.0;
  static const _hitHeight = 44.0;
  static const _minHapticIntervalMs = 36;
  static const _minHapticTravelDp = 6.0;

  late final AnimationController _activeController;
  final LayerLink _railLink = LayerLink();
  OverlayEntry? _calloutEntry;
  bool _dragging = false;
  bool _horizontalDragActive = false;
  double? _dragFraction;
  int? _dragValue;
  int? _initialValueBeforeDrag;
  double _lastRailWidth = 240.0;
  int _lastHapticMs = 0;
  double _lastHapticDx = double.nan;

  int get _span => math.max(1, widget.max - widget.min);

  double _fractionFor(int v) =>
      ((v - widget.min) / _span).clamp(0.0, 1.0).toDouble();

  int _valueFor(double fraction) =>
      (widget.min + fraction.clamp(0.0, 1.0) * _span)
          .round()
          .clamp(widget.min, widget.max);

  @override
  void initState() {
    super.initState();
    _activeController = AnimationController.unbounded(vsync: this, value: 0.0)
      ..addStatusListener(_handleAnimationStatus);
  }

  void _handleAnimationStatus(AnimationStatus status) {
    if (!_dragging && _activeController.value <= 0.01) {
      _removeCalloutOverlay();
    }
  }

  void _ensureCalloutOverlay() {
    if (widget.calloutTitleBuilder == null) return;
    if (_calloutEntry != null) {
      _calloutEntry!.markNeedsBuild();
      return;
    }
    final overlay =
        Overlay.maybeOf(context, rootOverlay: true) ?? Overlay.maybeOf(context);
    if (overlay == null) return;
    _calloutEntry = OverlayEntry(builder: _buildCalloutOverlay);
    overlay.insert(_calloutEntry!);
  }

  void _removeCalloutOverlay() {
    _calloutEntry?.remove();
    _calloutEntry = null;
  }

  void _setActive(bool active) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _activeController.value = active ? 1.0 : 0.0;
      if (!active) _removeCalloutOverlay();
      return;
    }
    if (active && _activeController.value < 0.08) {
      _activeController.value = 0.08;
    }
    _activeController.animateWith(
      SpringSimulation(
        active ? AppSpring.bouncy : AppSpring.snappy,
        _activeController.value,
        active ? 1.0 : 0.0,
        active ? math.max(2.4, _activeController.velocity) : _activeController.velocity,
      ),
    );
  }

  void _updateFromLocalX(double localDx, double railWidth) {
    final usable = math.max(1.0, railWidth - _horizontalPad * 2);
    final fraction = ((localDx - _horizontalPad) / usable).clamp(0.0, 1.0);
    final nextValue = _valueFor(fraction);
    final prevValue = _dragValue ?? widget.value;
    setState(() {
      _dragFraction = fraction;
      _dragValue = nextValue;
    });
    if (nextValue != prevValue) {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final atEndpoint = nextValue == widget.min || nextValue == widget.max;
      final enoughTime = nowMs - _lastHapticMs >= _minHapticIntervalMs;
      final enoughTravel =
          _lastHapticDx.isNaN ||
          (localDx - _lastHapticDx).abs() >= _minHapticTravelDp;
      if (atEndpoint || (enoughTime && enoughTravel)) {
        _lastHapticMs = nowMs;
        _lastHapticDx = localDx;
        HapticFeedback.selectionClick();
      }
      widget.onChanged(nextValue);
    }
    _calloutEntry?.markNeedsBuild();
  }

  void _handleDown(double localDx, double railWidth) {
    if (!widget.enabled || widget.max <= widget.min) return;
    _lastRailWidth = railWidth;
    if (!_dragging) {
      _dragging = true;
      _initialValueBeforeDrag = widget.value;
      _lastHapticDx = double.nan;
      widget.onChangeStart?.call();
      _ensureCalloutOverlay();
      _setActive(true);
    }
    _updateFromLocalX(localDx, railWidth);
  }

  void _handleMove(double localDx, double railWidth) {
    if (!_dragging) return;
    _lastRailWidth = railWidth;
    _updateFromLocalX(localDx, railWidth);
  }

  void _handleCommitEnd() {
    if (!_dragging) return;
    final committed = _dragValue ?? widget.value;
    setState(() {
      _dragging = false;
      _horizontalDragActive = false;
      _dragFraction = null;
      _dragValue = null;
      _initialValueBeforeDrag = null;
    });
    _setActive(false);
    widget.onChangeEnd?.call(committed);
  }

  void _handleDragCancel() {
    if (!_dragging) return;
    final restored = _initialValueBeforeDrag;
    setState(() {
      _dragging = false;
      _horizontalDragActive = false;
      _dragFraction = null;
      _dragValue = null;
      _initialValueBeforeDrag = null;
    });
    _setActive(false);
    if (restored != null) {
      widget.onChanged(restored);
    }
  }

  void _handleTapCancel() {
    // When a tap turns into a horizontal drag, Flutter calls onTapCancel right
    // before onHorizontalDragStart; wait one microtask so an active drag keeps
    // the callout smoothly alive without flicker.
    Future<void>.microtask(() {
      if (!mounted || _horizontalDragActive || !_dragging) return;
      _handleDragCancel();
    });
  }

  @override
  void dispose() {
    _removeCalloutOverlay();
    _activeController
      ..removeStatusListener(_handleAnimationStatus)
      ..dispose();
    super.dispose();
  }

  Widget _buildCalloutOverlay(BuildContext overlayContext) {
    final colors = widget.colors;
    final isDark = AppOverlayTheme.isDark(colors);
    final surface =
        widget.calloutSurfaceColor ??
        (isDark
            ? Color.alphaBlend(
                Colors.white.withValues(alpha: 0.09),
                colors.headerBg,
              )
            : Color.alphaBlend(
                Colors.white.withValues(alpha: 0.88),
                colors.headerBg,
              ));
    final textColor = widget.calloutTextColor ?? colors.text;
    final secondaryColor = widget.calloutSecondaryColor ?? colors.secondary;
    final borderColor =
        widget.calloutBorderColor ??
        (isDark
            ? Colors.white.withValues(alpha: 0.14)
            : colors.border.withValues(alpha: 0.95));

    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _activeController,
        builder: (context, _) {
          final active = _activeController.value;
          final opacity = (active * 1.35).clamp(0.0, 1.0);
          if (opacity <= 0.005) return const SizedBox.shrink();

          final currentValue = _dragValue ?? widget.value;
          final fraction = _dragFraction ?? _fractionFor(currentValue);
          final title = widget.calloutTitleBuilder?.call(currentValue) ?? '';
          final subtitle = widget.calloutSubtitleBuilder?.call(currentValue);

          final usable = math.max(1.0, _lastRailWidth - _horizontalPad * 2);
          final thumbX = _horizontalPad + usable * fraction;
          const bubbleMaxWidth = 228.0;
          final halfBubble = math.min(_lastRailWidth * 0.48, bubbleMaxWidth / 2);
          final clampedCenterX = thumbX
              .clamp(
                halfBubble,
                math.max(halfBubble, _lastRailWidth - halfBubble),
              )
              .toDouble();
          final scale = (0.86 + 0.14 * active).clamp(0.80, 1.08);
          final liftY = (1.0 - active.clamp(0.0, 1.2)) * 10.0;

          return CompositedTransformFollower(
            link: _railLink,
            showWhenUnlinked: false,
            targetAnchor: Alignment.topLeft,
            followerAnchor: Alignment.bottomCenter,
            offset: Offset(clampedCenterX, -10.0 + liftY),
            child: Opacity(
              opacity: opacity,
              child: Transform.scale(
                scale: scale,
                alignment: Alignment.bottomCenter,
                child: Material(
                  color: Colors.transparent,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 76,
                      maxWidth: bubbleMaxWidth,
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: borderColor, width: 0.9),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: isDark ? 0.42 : 0.14,
                            ),
                            blurRadius: 18,
                            spreadRadius: -3,
                            offset: const Offset(0, 6),
                          ),
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: isDark ? 0.24 : 0.06,
                            ),
                            blurRadius: 4,
                            offset: const Offset(0, 1.5),
                          ),
                        ],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AnimatedRollingText(
                              title,
                              numericValue: currentValue,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: textColor,
                                height: 1.2,
                                decoration: TextDecoration.none,
                              ),
                            ),
                            if (subtitle != null && subtitle.isNotEmpty) ...[
                              const SizedBox(height: 2.5),
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: secondaryColor,
                                  height: 1.2,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final dark = AppOverlayTheme.isDark(colors);
    final activeColor = widget.activeTrackColor ?? colors.accent;
    final inactiveColor =
        widget.inactiveTrackColor ??
        colors.text.withValues(alpha: dark ? 0.16 : 0.12);
    final thumbColor = widget.thumbColor ?? activeColor;
    final interactive = widget.enabled && widget.max > widget.min;
    final displayValue = _dragValue ?? widget.value;
    final fraction = _dragFraction ?? _fractionFor(displayValue);

    return Semantics(
      slider: true,
      enabled: interactive,
      value: widget.calloutTitleBuilder?.call(displayValue) ?? '$displayValue',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 220.0;
          _lastRailWidth = width;
          return CompositedTransformTarget(
            link: _railLink,
            child: Listener(
              onPointerCancel: interactive ? (_) => _handleDragCancel() : null,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragDown: interactive
                    ? (d) => _handleDown(d.localPosition.dx, width)
                    : null,
                onHorizontalDragStart: interactive
                    ? (d) {
                        _horizontalDragActive = true;
                        _handleDown(d.localPosition.dx, width);
                      }
                    : null,
                onHorizontalDragUpdate: interactive
                    ? (d) => _handleMove(d.localPosition.dx, width)
                    : null,
                onHorizontalDragEnd: interactive
                    ? (_) => _handleCommitEnd()
                    : null,
                onHorizontalDragCancel: interactive ? _handleDragCancel : null,
                onTapDown: interactive
                    ? (d) => _handleDown(d.localPosition.dx, width)
                    : null,
                onTapUp: interactive ? (_) => _handleCommitEnd() : null,
                onTapCancel: interactive ? _handleTapCancel : null,
                child: SizedBox(
                  height: _hitHeight,
                  width: width,
                  child: AnimatedBuilder(
                    animation: _activeController,
                    builder: (context, _) {
                      final active = _activeController.value.clamp(0.0, 1.3);
                      return CustomPaint(
                        painter: _ScrubRailPainter(
                          fraction: fraction,
                          active: active,
                          enabled: interactive,
                          horizontalPad: _horizontalPad,
                          activeColor: activeColor,
                          inactiveColor: inactiveColor,
                          thumbColor: thumbColor,
                          isDark: dark,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ScrubRailPainter extends CustomPainter {
  const _ScrubRailPainter({
    required this.fraction,
    required this.active,
    required this.enabled,
    required this.horizontalPad,
    required this.activeColor,
    required this.inactiveColor,
    required this.thumbColor,
    required this.isDark,
  });

  final double fraction;
  final double active;
  final bool enabled;
  final double horizontalPad;
  final Color activeColor;
  final Color inactiveColor;
  final Color thumbColor;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final left = horizontalPad;
    final right = math.max(left + 1.0, size.width - horizontalPad);
    final trackHeight = 3.8 + active.clamp(0.0, 1.0) * 3.0;
    final radius = Radius.circular(trackHeight / 2);

    // Inactive background track
    final bgRect = RRect.fromRectAndRadius(
      Rect.fromLTRB(left, cy - trackHeight / 2, right, cy + trackHeight / 2),
      radius,
    );
    canvas.drawRRect(
      bgRect,
      Paint()..color = inactiveColor.withValues(alpha: enabled ? inactiveColor.a : inactiveColor.a * 0.45),
    );

    // Active filled track
    final thumbX = left + (right - left) * fraction.clamp(0.0, 1.0);
    if (thumbX > left) {
      final activeRect = RRect.fromRectAndRadius(
        Rect.fromLTRB(left, cy - trackHeight / 2, thumbX, cy + trackHeight / 2),
        radius,
      );
      canvas.drawRRect(
        activeRect,
        Paint()..color = activeColor.withValues(alpha: enabled ? 1.0 : 0.45),
      );
    }

    // Soft thumb halo when actively dragging
    final thumbRadius = 6.5 + active * 2.2;
    if (active > 0.02 && enabled) {
      canvas.drawCircle(
        Offset(thumbX, cy),
        thumbRadius + 5.0 * active.clamp(0.0, 1.0),
        Paint()..color = activeColor.withValues(alpha: 0.18 * active.clamp(0.0, 1.0)),
      );
    }

    // Subtle elevation shadow under thumb
    canvas.drawCircle(
      Offset(thumbX, cy + 1.2),
      thumbRadius,
      Paint()
        ..color = Colors.black.withValues(alpha: isDark ? 0.42 : 0.18)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0),
    );

    // Crisp thumb disc
    canvas.drawCircle(
      Offset(thumbX, cy),
      thumbRadius,
      Paint()..color = thumbColor.withValues(alpha: enabled ? 1.0 : 0.5),
    );
    // Subtle specular rim on thumb
    canvas.drawCircle(
      Offset(thumbX, cy),
      thumbRadius - 0.5,
      Paint()
        ..color = Colors.white.withValues(alpha: isDark ? 0.25 : 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
  }

  @override
  bool shouldRepaint(covariant _ScrubRailPainter oldDelegate) =>
      oldDelegate.fraction != fraction ||
      oldDelegate.active != active ||
      oldDelegate.enabled != enabled ||
      oldDelegate.horizontalPad != horizontalPad ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.inactiveColor != inactiveColor ||
      oldDelegate.thumbColor != thumbColor ||
      oldDelegate.isDark != isDark;
}
