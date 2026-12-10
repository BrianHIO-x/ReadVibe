import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../theme/app_motion.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import 'pressable_scale.dart';

/// Vertical rolling odometer text for numbers and compact live readouts.
///
/// Whenever [text] changes, digits or tokens roll smoothly vertically in the
/// direction of [direction] (`+1` upward for increases, `-1` downward for
/// decreases) using spring physics and tabular numerals so surrounding layouts
/// never jitter horizontally.
class AnimatedRollingText extends StatefulWidget {
  const AnimatedRollingText(
    this.text, {
    super.key,
    required this.style,
    this.numericValue,
    this.textAlign = TextAlign.start,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
  });

  final String text;
  final TextStyle style;

  /// Optional numeric hint used to decide roll direction automatically
  /// (increasing rolls upward, decreasing rolls downward).
  final num? numericValue;
  final TextAlign textAlign;
  final int maxLines;
  final TextOverflow overflow;

  @override
  State<AnimatedRollingText> createState() => _AnimatedRollingTextState();
}

class _AnimatedRollingTextState extends State<AnimatedRollingText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late String _currentText;
  String? _previousText;
  num? _lastNumeric;
  int _direction = 1;

  @override
  void initState() {
    super.initState();
    _currentText = widget.text;
    _lastNumeric = widget.numericValue ?? _extractFirstNumber(widget.text);
    _controller = AnimationController.unbounded(vsync: this, value: 1.0)
      ..addStatusListener(_handleStatus);
  }

  static num? _extractFirstNumber(String value) {
    final match = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(value);
    if (match == null) return null;
    return num.tryParse(match.group(0)!);
  }

  @override
  void didUpdateWidget(covariant AnimatedRollingText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text == _currentText) return;
    final nextNum = widget.numericValue ?? _extractFirstNumber(widget.text);
    final prevNum = _lastNumeric;
    if (nextNum != null && prevNum != null && nextNum != prevNum) {
      _direction = nextNum > prevNum ? 1 : -1;
    } else {
      _direction = widget.text.compareTo(_currentText) >= 0 ? 1 : -1;
    }
    _previousText = _currentText;
    _currentText = widget.text;
    _lastNumeric = nextNum;

    if (MediaQuery.disableAnimationsOf(context)) {
      _previousText = null;
      _controller.value = 1.0;
      return;
    }
    _controller.value = 0.0;
    _controller.animateWith(
      SpringSimulation(AppSpring.fluid, 0.0, 1.0, 0.0),
    );
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _previousText != null && mounted) {
      setState(() => _previousText = null);
    }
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
    final effectiveStyle = widget.style.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    if (_previousText == null) {
      return Text(
        _currentText,
        textAlign: widget.textAlign,
        maxLines: widget.maxLines,
        overflow: widget.overflow,
        style: effectiveStyle,
      );
    }

    final fontSize = effectiveStyle.fontSize ?? 14.0;
    final travel = fontSize * 0.92;
    final alignment = switch (widget.textAlign) {
      TextAlign.center => Alignment.center,
      TextAlign.right || TextAlign.end => Alignment.centerRight,
      _ => Alignment.centerLeft,
    };

    return ClipRect(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final p = _controller.value;
          final clamped = p.clamp(0.0, 1.0);
          final outOpacity = (1.0 - clamped * 1.25).clamp(0.0, 1.0);
          final inOpacity = (clamped * 1.15).clamp(0.0, 1.0);
          return Stack(
            alignment: alignment,
            children: [
              if (_previousText case final prev?)
                Positioned.fill(
                  child: Align(
                    alignment: alignment,
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: outOpacity,
                        child: Transform.translate(
                          offset: Offset(0, -_direction * travel * clamped),
                          child: Text(
                            prev,
                            textAlign: widget.textAlign,
                            maxLines: widget.maxLines,
                            overflow: widget.overflow,
                            style: effectiveStyle,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              Opacity(
                opacity: inOpacity,
                child: Transform.translate(
                  offset: Offset(0, _direction * travel * (1.0 - p)),
                  child: Text(
                    _currentText,
                    textAlign: widget.textAlign,
                    maxLines: widget.maxLines,
                    overflow: widget.overflow,
                    style: effectiveStyle,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Convenience widget for rolling an integer counter with optional [prefix]
/// and [suffix] (e.g. `'已选 '` + `3` + `' 本'`), keeping the prefix/suffix rock
/// steady while only the digits roll vertically!
class AnimatedRollingNumber extends StatelessWidget {
  const AnimatedRollingNumber({
    super.key,
    required this.value,
    required this.style,
    this.prefix = '',
    this.suffix = '',
  });

  final int value;
  final TextStyle style;
  final String prefix;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    final tabularStyle = style.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        if (prefix.isNotEmpty) Text(prefix, style: tabularStyle),
        AnimatedRollingText(
          '$value',
          numericValue: value,
          style: tabularStyle,
          textAlign: TextAlign.center,
        ),
        if (suffix.isNotEmpty) Text(suffix, style: tabularStyle),
      ],
    );
  }
}

/// Spring-driven checkmark badge that scales smoothly in and draws its check
/// stroke on selection (inspired by tactile multi-select UI craft).
class AnimatedCheckBadge extends StatefulWidget {
  const AnimatedCheckBadge({
    super.key,
    required this.checked,
    required this.activeColor,
    required this.checkColor,
    this.uncheckedFill,
    this.uncheckedBorderColor,
    this.size = 22.0,
  });

  final bool checked;
  final Color activeColor;
  final Color checkColor;
  final Color? uncheckedFill;
  final Color? uncheckedBorderColor;
  final double size;

  @override
  State<AnimatedCheckBadge> createState() => _AnimatedCheckBadgeState();
}

class _AnimatedCheckBadgeState extends State<AnimatedCheckBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController.unbounded(
      vsync: this,
      value: widget.checked ? 1.0 : 0.0,
    );
  }

  @override
  void didUpdateWidget(covariant AnimatedCheckBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.checked == widget.checked) return;
    final target = widget.checked ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = target;
      return;
    }
    _controller.animateWith(
      SpringSimulation(
        widget.checked ? AppSpring.bouncy : AppSpring.snappy,
        _controller.value,
        target,
        _controller.velocity,
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final uncheckedFill =
        widget.uncheckedFill ?? Colors.black.withValues(alpha: 0.34);
    final uncheckedBorder =
        widget.uncheckedBorderColor ?? Colors.white.withValues(alpha: 0.92);

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final raw = _controller.value;
        final t = raw.clamp(0.0, 1.0);
        // Subtle elastic bump when checking.
        final scale = 1.0 + math.max(0.0, raw - 1.0) * 0.55;
        final fillColor = Color.lerp(uncheckedFill, widget.activeColor, t)!;
        final borderColor = Color.lerp(uncheckedBorder, widget.activeColor, t)!;
        return Transform.scale(
          scale: scale.clamp(0.85, 1.18),
          child: SizedBox.square(
            dimension: widget.size,
            child: CustomPaint(
              painter: _CheckBadgePainter(
                progress: t,
                fillColor: fillColor,
                borderColor: borderColor,
                checkColor: widget.checkColor,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CheckBadgePainter extends CustomPainter {
  const _CheckBadgePainter({
    required this.progress,
    required this.fillColor,
    required this.borderColor,
    required this.checkColor,
  });

  final double progress;
  final Color fillColor;
  final Color borderColor;
  final Color checkColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 1.0;

    final fillPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, radius, fillPaint);

    final borderPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    canvas.drawCircle(center, radius, borderPaint);

    if (progress <= 0.08) return;
    final drawT = ((progress - 0.08) / 0.92).clamp(0.0, 1.0);
    final p1 = Offset(size.width * 0.28, size.height * 0.52);
    final p2 = Offset(size.width * 0.44, size.height * 0.67);
    final p3 = Offset(size.width * 0.73, size.height * 0.36);

    final path = Path()..moveTo(p1.dx, p1.dy);
    if (drawT <= 0.42) {
      final seg = drawT / 0.42;
      path.lineTo(
        p1.dx + (p2.dx - p1.dx) * seg,
        p1.dy + (p2.dy - p1.dy) * seg,
      );
    } else {
      path.lineTo(p2.dx, p2.dy);
      final seg = (drawT - 0.42) / 0.58;
      path.lineTo(
        p2.dx + (p3.dx - p2.dx) * seg,
        p2.dy + (p3.dy - p2.dy) * seg,
      );
    }

    final checkPaint = Paint()
      ..color = checkColor.withValues(alpha: drawT.clamp(0.0, 1.0))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, checkPaint);
  }

  @override
  bool shouldRepaint(covariant _CheckBadgePainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.fillColor != fillColor ||
      oldDelegate.borderColor != borderColor ||
      oldDelegate.checkColor != checkColor;
}

/// Morphing icon button that transitions smoothly into a spring-popped check
/// state upon tap (`copy_rounded` → `check_rounded`), then gracefully returns.
class AppCopyMorphIconButton extends StatefulWidget {
  const AppCopyMorphIconButton({
    super.key,
    required this.onCopy,
    required this.color,
    required this.successColor,
    this.tooltip = '复制',
    this.icon = Icons.copy_rounded,
    this.iconSize = 17,
    this.constraints = const BoxConstraints(minWidth: 32, minHeight: 32),
    this.padding = const EdgeInsets.symmetric(horizontal: 6),
  });

  final VoidCallback onCopy;
  final Color color;
  final Color successColor;
  final String tooltip;
  final IconData icon;
  final double iconSize;
  final BoxConstraints constraints;
  final EdgeInsetsGeometry padding;

  @override
  State<AppCopyMorphIconButton> createState() => _AppCopyMorphIconButtonState();
}

class _AppCopyMorphIconButtonState extends State<AppCopyMorphIconButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pop;
  Timer? _resetTimer;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _pop = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  void _trigger() {
    HapticFeedback.selectionClick();
    widget.onCopy();
    _resetTimer?.cancel();
    setState(() => _copied = true);
    if (!MediaQuery.disableAnimationsOf(context)) {
      _pop.value = 1.0;
      _pop.animateWith(SpringSimulation(AppSpring.bouncy, 1.0, 0.0, 0.0));
    }
    _resetTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  void dispose() {
    _resetTimer?.cancel();
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return IconButton(
      onPressed: _trigger,
      tooltip: _copied ? '已复制' : widget.tooltip,
      visualDensity: VisualDensity.compact,
      padding: widget.padding,
      constraints: widget.constraints,
      icon: AnimatedBuilder(
        animation: _pop,
        builder: (context, child) {
          final scale = 1.0 + 0.22 * _pop.value.clamp(-0.2, 1.0);
          return Transform.scale(scale: scale, child: child);
        },
        child: AnimatedSwitcher(
          duration: reduced ? Duration.zero : const Duration(milliseconds: 180),
          switchInCurve: AppMotion.controlCurve,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.65, end: 1.0).animate(animation),
              child: child,
            ),
          ),
          child: Icon(
            _copied ? Icons.check_rounded : widget.icon,
            key: ValueKey<bool>(_copied),
            size: widget.iconSize,
            color: _copied ? widget.successColor : widget.color,
          ),
        ),
      ),
    );
  }
}

/// Inline morphing Copy pill (`复制` → `✓ 已复制`) with spring width/color
/// transition inspired by Yanis Lebzar's code-snippet & API-key copy micro-UX.
class AppCopyMorphButton extends StatefulWidget {
  const AppCopyMorphButton({
    super.key,
    required this.label,
    this.copiedLabel = '已复制',
    required this.colors,
    required this.onCopy,
    this.icon = Icons.copy_rounded,
  });

  final String label;
  final String copiedLabel;
  final ReaderThemeColors colors;
  final Future<void> Function() onCopy;
  final IconData icon;

  @override
  State<AppCopyMorphButton> createState() => _AppCopyMorphButtonState();
}

class _AppCopyMorphButtonState extends State<AppCopyMorphButton> {
  Timer? _resetTimer;
  bool _copied = false;

  Future<void> _handleTap() async {
    HapticFeedback.selectionClick();
    await widget.onCopy();
    if (!mounted) return;
    _resetTimer?.cancel();
    setState(() => _copied = true);
    _resetTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final dark = colors.background.computeLuminance() < 0.35;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final duration = reduced ? Duration.zero : AppMotion.normal;
    final fill = _copied
        ? colors.accent
        : colors.accent.withValues(alpha: dark ? 0.16 : 0.10);
    final fg = _copied
        ? (dark ? colors.background : Colors.white)
        : colors.accent;

    return PressableScale(
      pressedScale: 0.94,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _handleTap,
        child: AnimatedContainer(
          duration: duration,
          curve: AppMotion.controlCurve,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7.5),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(AppRadius.pill),
            border: Border.all(
              color: _copied
                  ? colors.accent
                  : colors.accent.withValues(alpha: 0.28),
              width: 0.9,
            ),
          ),
          child: AnimatedSize(
            duration: duration,
            curve: AppMotion.controlCurve,
            child: AnimatedSwitcher(
              duration: reduced
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              switchInCurve: AppMotion.controlCurve,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.22),
                    end: Offset.zero,
                  ).animate(anim),
                  child: child,
                ),
              ),
              child: Row(
                key: ValueKey<bool>(_copied),
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _copied ? Icons.check_rounded : widget.icon,
                    size: 16,
                    color: fg,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _copied ? widget.copiedLabel : widget.label,
                    style: TextStyle(
                      color: fg,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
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

/// Spring-popped stateful icon switcher (ideal for bookmark / note / lock
/// toggles that should visually celebrate state activation).
class AnimatedPopIcon extends StatefulWidget {
  const AnimatedPopIcon({
    super.key,
    required this.active,
    required this.activeIcon,
    required this.inactiveIcon,
    required this.activeColor,
    required this.inactiveColor,
    this.size = 24,
  });

  final bool active;
  final IconData activeIcon;
  final IconData inactiveIcon;
  final Color activeColor;
  final Color inactiveColor;
  final double size;

  @override
  State<AnimatedPopIcon> createState() => _AnimatedPopIconState();
}

class _AnimatedPopIconState extends State<AnimatedPopIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pop;

  @override
  void initState() {
    super.initState();
    _pop = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  @override
  void didUpdateWidget(covariant AnimatedPopIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active &&
        !MediaQuery.disableAnimationsOf(context)) {
      _pop.value = widget.active ? 1.0 : -0.45;
      _pop.animateWith(
        SpringSimulation(AppSpring.bouncy, _pop.value, 0.0, 0.0),
      );
    }
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: _pop,
      builder: (context, child) {
        final v = _pop.value;
        final scale = (1.0 + v * 0.24).clamp(0.80, 1.32);
        final angle = v * 0.10;
        return Transform.rotate(
          angle: angle,
          child: Transform.scale(scale: scale, child: child),
        );
      },
      child: AnimatedSwitcher(
        duration: reduced ? Duration.zero : const Duration(milliseconds: 170),
        switchInCurve: AppMotion.controlCurve,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.72, end: 1.0).animate(anim),
            child: child,
          ),
        ),
        child: Icon(
          widget.active ? widget.activeIcon : widget.inactiveIcon,
          key: ValueKey<bool>(widget.active),
          size: widget.size,
          color: widget.active ? widget.activeColor : widget.inactiveColor,
        ),
      ),
    );
  }
}

/// Lightweight one-shot staggered entrance for sheet action rows, menu items,
/// and search hits. Caps stagger delay at index 7 so long lists stay instant.
class StaggeredEntrance extends StatefulWidget {
  const StaggeredEntrance({
    super.key,
    required this.index,
    required this.child,
    this.stepDelay = const Duration(milliseconds: 18),
    this.slideY = 10.0,
  });

  final int index;
  final Widget child;
  final Duration stepDelay;
  final double slideY;

  @override
  State<StaggeredEntrance> createState() => _StaggeredEntranceState();
}

class _StaggeredEntranceState extends State<StaggeredEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _delayTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
    final cappedIndex = widget.index.clamp(0, 7);
    final delay = widget.stepDelay * cappedIndex;
    if (delay == Duration.zero) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (MediaQuery.disableAnimationsOf(context)) {
          _controller.value = 1.0;
        } else {
          _controller.forward();
        }
      });
    } else {
      _delayTimer = Timer(delay, () {
        if (!mounted) return;
        if (MediaQuery.disableAnimationsOf(context)) {
          _controller.value = 1.0;
        } else {
          _controller.forward();
        }
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final t = AppMotion.controlCurve.transform(_controller.value);
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, widget.slideY * (1.0 - t)),
            child: child,
          ),
        );
      },
    );
  }
}

/// Combined smooth height + opacity + subtle vertical slide reveal container.
class AppReveal extends StatelessWidget {
  const AppReveal({
    super.key,
    required this.visible,
    required this.child,
    this.duration = AppMotion.normal,
    this.alignment = Alignment.topCenter,
  });

  final bool visible;
  final Widget child;
  final Duration duration;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final effectiveDuration = reduced ? Duration.zero : duration;
    return AnimatedSize(
      duration: effectiveDuration,
      curve: AppMotion.controlCurve,
      alignment: alignment,
      child: AnimatedSwitcher(
        duration: effectiveDuration,
        switchInCurve: AppMotion.controlCurve,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (inner, anim) => FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, -0.08),
              end: Offset.zero,
            ).animate(anim),
            child: inner,
          ),
        ),
        child: visible
            ? KeyedSubtree(key: const ValueKey<bool>(true), child: child)
            : const SizedBox.shrink(key: ValueKey<bool>(false)),
      ),
    );
  }
}
