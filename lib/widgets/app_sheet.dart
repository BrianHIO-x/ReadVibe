import 'package:flutter/material.dart';

import '../theme/app_motion.dart';
import '../theme/app_overlay_theme.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import 'app_micro_interactions.dart';
import 'pressable_scale.dart';

Future<T?> showAppSheet<T>({
  required BuildContext context,
  required ReaderThemeColors colors,
  required WidgetBuilder builder,
  AnimationStyle? sheetAnimationStyle,
  bool isScrollControlled = true,
}) async {
  final navigator = Navigator.of(context);
  final reduced = MediaQuery.disableAnimationsOf(context);
  final route = ModalBottomSheetRoute<T>(
    isScrollControlled: isScrollControlled,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    constraints: const BoxConstraints(maxWidth: 640),
    modalBarrierColor: AppOverlayTheme.barrier(colors),
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    capturedThemes: InheritedTheme.capture(
      from: context,
      to: navigator.context,
    ),
    sheetAnimationStyle: reduced
        ? AnimationStyle.noAnimation
        : _withSheetCurves(
            sheetAnimationStyle ??
                AnimationStyle(
                  duration: AppMotion.sheet,
                  reverseDuration: AppMotion.sheetClose,
                ),
          ),
    builder: (_) => AppOverlayTheme(
      colors: colors,
      child: Builder(builder: builder),
    ),
  );
  final result = await navigator.push(route);
  await route.completed;
  return result;
}

/// Fills in the edge-sheet curves a caller left out. Flutter's default
/// plays the same decelerating curve backwards to close, so a sheet used to
/// leave slowly and then speed off. Closing on the flipped curve makes it
/// leave at once.
AnimationStyle _withSheetCurves(AnimationStyle style) => style.copyWith(
  curve: style.curve ?? AppMotion.sheetCurve,
  reverseCurve: style.reverseCurve ?? AppMotion.exitOf(AppMotion.sheetCurve),
);

/// Centered capsule drag indicator rendered cleanly inside sheet headers or
/// scrollable sheet tops so it never forms an opaque clipping bar over content.
class AppSheetDragHandle extends StatelessWidget {
  const AppSheetDragHandle({
    super.key,
    this.colors,
    this.padding = const EdgeInsets.only(top: 10, bottom: 4),
  });

  final ReaderThemeColors? colors;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final Color color;
    if (colors != null) {
      final palette = colors!;
      final dark = AppOverlayTheme.isDark(palette);
      final oledBlack = palette.background.computeLuminance() < 0.01;
      color = palette.secondary.withValues(
        alpha: dark ? (oledBlack ? 0.50 : 0.44) : 0.34,
      );
    } else {
      color = Theme.of(context).colorScheme.onSurfaceVariant.withValues(
        alpha: Theme.of(context).brightness == Brightness.dark ? 0.44 : 0.32,
      );
    }
    return Padding(
      padding: padding,
      child: Center(
        child: Container(
          width: 38,
          height: 4,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(999),
          ),
        ),
      ),
    );
  }
}

/// Zero-`saveLayer` top/bottom scroll edge fade matching [color] (`headerBg`).
///
/// Replaces harsh flat clipping beneath sheet handles, headers, and bottom
/// safe areas without using expensive `ShaderMask` or `BackdropFilter`.
class AppScrollEdgeFade extends StatelessWidget {
  const AppScrollEdgeFade({
    super.key,
    required this.color,
    required this.child,
    this.fadeTop = true,
    this.fadeBottom = false,
    this.topHeight = 20.0,
    this.bottomHeight = 18.0,
  });

  final Color color;
  final Widget child;
  final bool fadeTop;
  final bool fadeBottom;
  final double topHeight;
  final double bottomHeight;

  @override
  Widget build(BuildContext context) {
    if (!fadeTop && !fadeBottom) return child;
    return Stack(
      children: [
        child,
        if (fadeTop)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: topHeight,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [color, color.withValues(alpha: 0.0)],
                  ),
                ),
              ),
            ),
          ),
        if (fadeBottom)
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: bottomHeight,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [color, color.withValues(alpha: 0.0)],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Edge-to-edge bottom sheet surface extending seamlessly down to the screen
/// bottom underneath the gesture bar, with 28 dp upper corners, subtle top
/// hairline rim, soft elevation shadow, and smooth [AnimatedSize] height morph.
class AppSheetSurface extends StatelessWidget {
  const AppSheetSurface({
    super.key,
    required this.colors,
    required this.child,
    this.animateSize = true,
  });

  final ReaderThemeColors colors;
  final Widget child;
  final bool animateSize;

  @override
  Widget build(BuildContext context) {
    final dark = AppOverlayTheme.isDark(colors);
    final oledBlack = colors.background.computeLuminance() < 0.01;
    final isChromaticLight = !dark && colors.background.computeLuminance() < 0.90;
    final reduced = MediaQuery.disableAnimationsOf(context);
    const radius = BorderRadius.vertical(top: Radius.circular(AppRadius.sheet));
    final rimColor = oledBlack
        ? Color.lerp(colors.border, colors.text, 0.24)!
        : (dark
              ? Color.lerp(colors.border, colors.text, 0.16)!
              : (isChromaticLight
                    ? Color.alphaBlend(
                        colors.text.withValues(alpha: 0.08),
                        colors.border,
                      )
                    : colors.border.withValues(alpha: 0.88)));
    final shadowColor = oledBlack
        ? Colors.black.withValues(alpha: 0.52)
        : (dark
              ? Colors.black.withValues(alpha: 0.38)
              : colors.text.withValues(
                  alpha: isChromaticLight ? 0.12 : 0.09,
                ));

    Widget content = child;
    if (animateSize && !reduced) {
      content = AnimatedSize(
        duration: AppMotion.tabSwitch,
        curve: AppMotion.controlCurve,
        alignment: Alignment.topCenter,
        child: content,
      );
    }

    return AppOverlayTheme(
      colors: colors,
      child: AnimatedContainer(
        duration: reduced ? Duration.zero : AppMotion.normal,
        curve: AppMotion.controlCurve,
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: shadowColor,
              blurRadius: 24,
              offset: const Offset(0, -6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: AnimatedContainer(
            duration: reduced ? Duration.zero : AppMotion.normal,
            curve: AppMotion.controlCurve,
            color: colors.headerBg,
            child: CustomPaint(
              foregroundPainter: _SheetTopRimPainter(
                color: rimColor,
                radius: AppRadius.sheet,
              ),
              child: Material(
                type: MaterialType.transparency,
                surfaceTintColor: Colors.transparent,
                child: content,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SheetTopRimPainter extends CustomPainter {
  const _SheetTopRimPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final r = radius.clamp(0.0, size.width / 2);
    final path = Path()
      ..moveTo(0.4, size.height)
      ..lineTo(0.4, r)
      ..quadraticBezierTo(0.4, 0.4, r, 0.4)
      ..lineTo(size.width - r, 0.4)
      ..quadraticBezierTo(size.width - 0.4, 0.4, size.width - 0.4, r)
      ..lineTo(size.width - 0.4, size.height);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85,
    );
  }

  @override
  bool shouldRepaint(covariant _SheetTopRimPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}

class AppSheetHeader extends StatelessWidget {
  const AppSheetHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.showDragHandle = true,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool showDragHandle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final closeBg = theme.colorScheme.onSurface.withValues(
      alpha: isDark ? 0.10 : 0.055,
    );
    final closeRim = theme.colorScheme.outline.withValues(
      alpha: isDark ? 0.62 : 0.68,
    );
    final closeFg = theme.colorScheme.onSurfaceVariant;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showDragHandle) const AppSheetDragHandle(),
        Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            showDragHandle ? 8 : 16,
            14,
            14,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle!,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
              ?trailing,
              const SizedBox(width: 4),
              Semantics(
                button: true,
                label: '关闭',
                child: Tooltip(
                  message: '关闭',
                  child: PressableScale(
                    pressedScale: 0.88,
                    child: Material(
                      color: closeBg,
                      shape: CircleBorder(
                        side: BorderSide(color: closeRim, width: 0.75),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => Navigator.of(context).pop(),
                        customBorder: const CircleBorder(),
                        overlayColor: const WidgetStatePropertyAll(
                          Colors.transparent,
                        ),
                        child: SizedBox(
                          width: 34,
                          height: 34,
                          child: Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: closeFg,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class AppActionSheet extends StatelessWidget {
  const AppActionSheet({
    super.key,
    required this.colors,
    required this.title,
    this.subtitle,
    required this.children,
  });

  final ReaderThemeColors colors;
  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.82;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: AppSheetSurface(
        colors: colors,
        child: SafeArea(
          top: false,
          bottom: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppSheetHeader(title: title, subtitle: subtitle),
              Divider(
                height: 1,
                color: colors.border.withValues(
                  alpha: AppOverlayTheme.isDark(colors) ? 0.82 : 0.78,
                ),
              ),
              Flexible(
                child: AppScrollEdgeFade(
                  color: colors.headerBg,
                  fadeTop: true,
                  fadeBottom: true,
                  topHeight: 14,
                  bottomHeight: 14,
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      10,
                      8,
                      10,
                      16 + MediaQuery.paddingOf(context).bottom,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < children.length; i++)
                          StaggeredEntrance(
                            index: i,
                            stepDelay: const Duration(milliseconds: 16),
                            slideY: 8.0,
                            child: PressableScale(
                              pressedScale: 0.982,
                              child: children[i],
                            ),
                          ),
                      ],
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
}
