import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../theme/app_motion.dart';
import '../theme/app_overlay_theme.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';

/// Physics-driven liquid-pill toggle switch supporting BOTH instant taps AND
/// finger-tracked horizontal dragging with velocity-coupled elastic stretch,
/// spring snap-to-state, live track color blending, and crisp haptic clicks.
class AppSwitch extends StatefulWidget {
  const AppSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    required this.colors,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final ReaderThemeColors colors;

  @override
  State<AppSwitch> createState() => _AppSwitchState();
}

class _AppSwitchState extends State<AppSwitch> with TickerProviderStateMixin {
  static const _trackWidth = 50.0;
  static const _trackHeight = 29.0;
  static const _inset = 3.0;
  static const _thumbBase = 23.0;
  static const _travel = _trackWidth - _inset * 2 - _thumbBase;

  late final AnimationController _posController;
  late final AnimationController _pressController;
  bool _dragging = false;
  bool _dragPreviewValue = false;

  @override
  void initState() {
    super.initState();
    _dragPreviewValue = widget.value;
    _posController = AnimationController.unbounded(
      vsync: this,
      value: widget.value ? 1.0 : 0.0,
    );
    _pressController = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  @override
  void didUpdateWidget(covariant AppSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && !_dragging) {
      _animatePosition(widget.value ? 1.0 : 0.0, velocity: 0.0);
    }
  }

  void _animatePosition(double target, {required double velocity}) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _posController.value = target;
      return;
    }
    _posController.animateWith(
      SpringSimulation(AppSpring.bouncy, _posController.value, target, velocity),
    );
  }

  void _animatePress(bool pressed) {
    final target = pressed ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pressController.value = target;
      return;
    }
    _pressController.animateWith(
      SpringSimulation(
        pressed ? AppSpring.snappy : AppSpring.fluid,
        _pressController.value,
        target,
        _pressController.velocity,
      ),
    );
  }

  void _handleDragStart(DragStartDetails _) {
    if (widget.onChanged == null) return;
    _dragging = true;
    _dragPreviewValue = widget.value;
    _posController.stop();
    _animatePress(true);
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (!_dragging || widget.onChanged == null) return;
    final nextPos =
        (_posController.value + details.delta.dx / _travel).clamp(0.0, 1.0);
    _posController.value = nextPos;
    final crossed = nextPos >= 0.5;
    if (crossed != _dragPreviewValue) {
      _dragPreviewValue = crossed;
      HapticFeedback.selectionClick();
    }
  }

  void _handleDragEnd(DragEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    _animatePress(false);
    final vx = (details.primaryVelocity ?? 0.0) / _travel;
    final bool nextValue;
    if (vx.abs() > 2.2) {
      nextValue = vx > 0;
    } else {
      nextValue = _posController.value >= 0.5;
    }
    if (nextValue != widget.value) {
      if (nextValue != _dragPreviewValue) HapticFeedback.selectionClick();
      widget.onChanged?.call(nextValue);
    }
    _animatePosition(nextValue ? 1.0 : 0.0, velocity: vx.clamp(-6.0, 6.0));
  }

  @override
  void dispose() {
    _posController.dispose();
    _pressController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final dark = AppOverlayTheme.isDark(colors);
    final enabled = widget.onChanged != null;
    final reduced = MediaQuery.disableAnimationsOf(context);

    final trackOff = Color.alphaBlend(
      colors.text.withValues(alpha: dark ? 0.18 : 0.13),
      colors.headerBg,
    );
    final borderOff = colors.border.withValues(alpha: dark ? 0.65 : 0.9);
    final thumbOff = dark
        ? Color.alphaBlend(
            Colors.white.withValues(alpha: 0.85),
            colors.headerBg,
          )
        : Colors.white;
    final thumbOn = dark ? colors.background : Colors.white;

    return Semantics(
      toggled: widget.value,
      enabled: enabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => _animatePress(true) : null,
        onTapUp: enabled ? (_) => _animatePress(false) : null,
        onTapCancel: enabled ? () => _animatePress(false) : null,
        onHorizontalDragStart: enabled ? _handleDragStart : null,
        onHorizontalDragUpdate: enabled ? _handleDragUpdate : null,
        onHorizontalDragEnd: enabled ? _handleDragEnd : null,
        onHorizontalDragCancel: enabled
            ? () => _handleDragEnd(DragEndDetails(primaryVelocity: 0))
            : null,
        onTap: enabled
            ? () {
                HapticFeedback.selectionClick();
                widget.onChanged!(!widget.value);
              }
            : null,
        child: AnimatedOpacity(
          opacity: enabled ? 1.0 : 0.45,
          duration: reduced ? Duration.zero : AppMotion.fast,
          child: AnimatedBuilder(
            animation: Listenable.merge([_posController, _pressController]),
            builder: (context, _) {
              final rawPos = _posController.value;
              final pos = rawPos.clamp(0.0, 1.0);
              final press = _pressController.value.clamp(0.0, 1.0);
              final speed = _posController.isAnimating
                  ? _posController.velocity.abs()
                  : 0.0;
              final stretch = reduced
                  ? 0.0
                  : math.max(
                      press * 4.5,
                      (speed * 0.72).clamp(0.0, 5.2),
                    );
              final thumbWidth = _thumbBase + stretch;
              final maxLeft = _trackWidth - _inset * 2 - thumbWidth;
              final left = (pos * maxLeft).clamp(0.0, maxLeft);

              final trackColor = Color.lerp(trackOff, colors.accent, pos)!;
              final borderColor = Color.lerp(borderOff, Colors.transparent, pos)!;
              final thumbColor = Color.lerp(thumbOff, thumbOn, pos)!;
              final glowAlpha = (dark ? 0.30 : 0.22) * pos;

              return SizedBox(
                width: _trackWidth,
                height: _trackHeight,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: trackColor,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: borderColor, width: 0.9),
                    boxShadow: glowAlpha > 0.01
                        ? [
                            BoxShadow(
                              color: colors.accent.withValues(alpha: glowAlpha),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : const <BoxShadow>[],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(_inset),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          left: left,
                          top: 0,
                          bottom: 0,
                          width: thumbWidth,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: thumbColor,
                              borderRadius: BorderRadius.circular(999),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(
                                    alpha: dark ? 0.35 : 0.16,
                                  ),
                                  blurRadius: 5,
                                  offset: const Offset(0, 1.5),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Drop-in replacement for [SwitchListTile.adaptive] pairing [AppSwitch] with
/// soft highlight row feedback and zero Material ink flash.
class AppSwitchTile extends StatefulWidget {
  const AppSwitchTile({
    super.key,
    required this.value,
    required this.onChanged,
    required this.title,
    required this.colors,
    this.subtitle,
    this.secondary,
    this.contentPadding = const EdgeInsets.symmetric(
      horizontal: 16,
      vertical: 11,
    ),
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget title;
  final Widget? subtitle;
  final Widget? secondary;
  final ReaderThemeColors colors;
  final EdgeInsetsGeometry contentPadding;

  @override
  State<AppSwitchTile> createState() => _AppSwitchTileState();
}

class _AppSwitchTileState extends State<AppSwitchTile> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null;
    final colors = widget.colors;
    final dark = AppOverlayTheme.isDark(colors);
    final highlight = _pressed && enabled
        ? colors.accent.withValues(alpha: dark ? 0.10 : 0.06)
        : Colors.transparent;

    return Semantics(
      toggled: widget.value,
      enabled: enabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTap: enabled
            ? () {
                HapticFeedback.selectionClick();
                widget.onChanged!(!widget.value);
              }
            : null,
        child: AnimatedContainer(
          duration: AppMotion.fast,
          curve: AppMotion.controlCurve,
          color: highlight,
          padding: widget.contentPadding,
          child: Row(
            children: [
              if (widget.secondary != null) ...[
                IconTheme.merge(
                  data: IconThemeData(color: colors.secondary, size: 22),
                  child: widget.secondary!,
                ),
                const SizedBox(width: AppSpacing.md),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DefaultTextStyle.merge(
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: enabled
                            ? colors.text
                            : colors.secondary.withValues(alpha: 0.55),
                        height: 1.35,
                      ),
                      child: widget.title,
                    ),
                    if (widget.subtitle != null) ...[
                      const SizedBox(height: 3),
                      DefaultTextStyle.merge(
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.secondary,
                          height: 1.4,
                        ),
                        child: widget.subtitle!,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              ExcludeSemantics(
                child: AppSwitch(
                  value: widget.value,
                  onChanged: widget.onChanged,
                  colors: colors,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
