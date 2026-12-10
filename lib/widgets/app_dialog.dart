import 'package:flutter/material.dart';

import '../theme/app_button_styles.dart';
import '../theme/app_motion.dart';
import '../theme/app_overlay_theme.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';

Future<T?> showAppDialog<T>({
  required BuildContext context,
  required ReaderThemeColors colors,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = _AppDialogRoute<T>(
    context: context,
    themes: InheritedTheme.capture(from: context, to: navigator.context),
    barrierDismissible: barrierDismissible,
    barrierColor: AppOverlayTheme.barrier(colors),
    animationStyle: AnimationStyle(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 300),
      reverseDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : AppMotion.fast,
      curve: AppMotion.standard,
      reverseCurve: AppMotion.exitOf(AppMotion.standard),
    ),
    builder: (_) => AppOverlayTheme(
      colors: colors,
      child: Builder(builder: builder),
    ),
  );
  final result = await navigator.push(route);
  // Text fields still use their controllers during the reverse transition.
  await route.completed;
  return result;
}

class AppDialog extends StatelessWidget {
  const AppDialog({
    super.key,
    required this.title,
    required this.content,
    this.actions = const [],
  });
  final Widget title;
  final Widget content;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    constraints: const BoxConstraints(minWidth: 280, maxWidth: 440),
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
    clipBehavior: Clip.antiAlias,
    titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
    contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
    actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
    buttonPadding: const EdgeInsets.symmetric(horizontal: 4),
    actionsOverflowButtonSpacing: AppSpacing.sm,
    actionsOverflowAlignment: OverflowBarAlignment.end,
    title: title,
    content: content,
    actions: actions,
  );
}

class AppDestructiveButton extends StatelessWidget {
  const AppDestructiveButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.filled = true,
  });
  final VoidCallback? onPressed;
  final Widget child;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return filled
        ? FilledButton(
            style: AppButtonStyles.destructiveFilled(scheme),
            onPressed: onPressed,
            child: child,
          )
        : TextButton(
            style: AppButtonStyles.destructiveText(scheme),
            onPressed: onPressed,
            child: child,
          );
  }
}

/// A dialog that arrives from 91% scale with a subtle buoyant upward settle
/// using spring physics, and exits cleanly without sluggish reverse easing.
class _AppDialogRoute<T> extends DialogRoute<T> {
  _AppDialogRoute({
    required super.context,
    required super.builder,
    super.themes,
    super.barrierDismissible,
    super.barrierColor,
    super.animationStyle,
  });

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, inner) {
        final isReversing = animation.status == AnimationStatus.reverse;
        final t = isReversing
            ? Curves.easeInCubic.transform(animation.value)
            : AppSpringCurve.bouncy.transform(animation.value);
        final opacity = isReversing
            ? animation.value.clamp(0.0, 1.0)
            : (animation.value / 0.45).clamp(0.0, 1.0);
        final scale = isReversing ? 0.95 + 0.05 * t : 0.91 + 0.09 * t;
        final dy = isReversing ? 6.0 * (1.0 - t) : 12.0 * (1.0 - t.clamp(0.0, 1.2));
        return Opacity(
          opacity: opacity,
          child: Transform.translate(
            offset: Offset(0, dy),
            child: Transform.scale(
              scale: scale.clamp(0.88, 1.05),
              child: inner,
            ),
          ),
        );
      },
    );
  }
}
