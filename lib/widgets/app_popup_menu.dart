import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_button_styles.dart';
import '../theme/app_motion.dart';
import '../theme/app_overlay_theme.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import 'app_micro_interactions.dart';
import 'pressable_scale.dart';

class AppMenuEntry<T> {
  const AppMenuEntry({
    required this.value,
    required this.label,
    this.icon,
    this.selected = false,
    this.dividerBefore = false,
  });
  final T value;
  final String label;
  final IconData? icon;
  final bool selected;
  final bool dividerBefore;
}

class AppPopupMenuButton<T> extends StatefulWidget {
  const AppPopupMenuButton({
    super.key,
    required this.colors,
    required this.tooltip,
    required this.icon,
    required this.entries,
    required this.onSelected,
    this.enabled = true,
    this.menuRightInset,
  });
  final ReaderThemeColors colors;
  final String tooltip;
  final Widget icon;
  final List<AppMenuEntry<T>> entries;
  final ValueChanged<T> onSelected;
  final bool enabled;

  /// Distance from the screen's right edge to the menu's right edge. Leave it
  /// null to trail the button. Setting it lines the menu up with the content
  /// column underneath instead of with the icon that opened it.
  final double? menuRightInset;

  @override
  State<AppPopupMenuButton<T>> createState() => _AppPopupMenuButtonState<T>();
}

class _AppPopupMenuButtonState<T> extends State<AppPopupMenuButton<T>> {
  Future<void> _openMenu() async {
    final button = context.findRenderObject();
    final navigator = Navigator.of(context);
    final overlay = navigator.overlay?.context.findRenderObject();
    if (button is! RenderBox || overlay is! RenderBox) return;
    if (!button.attached || !overlay.attached) return;
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.selectionClick();

    final anchorRect = Rect.fromPoints(
      button.localToGlobal(Offset.zero, ancestor: overlay),
      button.localToGlobal(
        button.size.bottomRight(Offset.zero),
        ancestor: overlay,
      ),
    );
    final reduced = MediaQuery.disableAnimationsOf(context);
    final selected = await navigator.push<T>(
      _AppPopoverMenuRoute<T>(
        anchorRect: anchorRect,
        menuRightInset: widget.menuRightInset,
        colors: widget.colors,
        entries: widget.entries,
        capturedThemes: InheritedTheme.capture(
          from: context,
          to: navigator.context,
        ),
        barrierLabel: MaterialLocalizations.of(context).menuDismissLabel,
        reduced: reduced,
      ),
    );
    if (!mounted || selected == null) return;
    widget.onSelected(selected);
  }

  @override
  Widget build(BuildContext context) => AppOverlayTheme(
    colors: widget.colors,
    child: IconButton(
      tooltip: widget.tooltip,
      onPressed: widget.enabled && widget.entries.isNotEmpty ? _openMenu : null,
      icon: widget.icon,
      style: AppButtonStyles.iconOverride(
        widget.colors,
        minimumSize: const Size(44, 44),
      ),
    ),
  );
}

/// Origin-aware spring popover menu replacing Material's linear clip reveal.
///
/// Scales cleanly from the anchor corner (`0.90 → 1.0`) with subtle Y-lift,
/// staggered rows, hairline rim, layered elevation, and tactile press bounce.
class _AppPopoverMenuRoute<T> extends PopupRoute<T> {
  _AppPopoverMenuRoute({
    required this.anchorRect,
    required this.menuRightInset,
    required this.colors,
    required this.entries,
    required this.capturedThemes,
    required this.barrierLabel,
    required this.reduced,
  });

  final Rect anchorRect;
  final double? menuRightInset;
  final ReaderThemeColors colors;
  final List<AppMenuEntry<T>> entries;
  final CapturedThemes capturedThemes;
  @override
  final String barrierLabel;
  final bool reduced;

  @override
  Color? get barrierColor => Colors.transparent;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration =>
      reduced ? Duration.zero : const Duration(milliseconds: 280);

  @override
  Duration get reverseTransitionDuration =>
      reduced ? Duration.zero : const Duration(milliseconds: 165);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final mq = MediaQuery.of(context);
    final screen = mq.size;
    final pad = mq.padding;
    final alignRight =
        menuRightInset != null || anchorRect.center.dx >= screen.width * 0.45;
    final openBelow = anchorRect.bottom + 180 <= screen.height - pad.bottom ||
        anchorRect.top < screen.height * 0.45;
    final scaleOrigin = Alignment(
      alignRight ? 1.0 : -1.0,
      openBelow ? -1.0 : 1.0,
    );

    final menuCard = _PopoverMenuSurface<T>(
      colors: colors,
      entries: entries,
      onSelect: (value) {
        HapticFeedback.selectionClick();
        Navigator.of(context).pop(value);
      },
    );

    return capturedThemes.wrap(
      AppOverlayTheme(
        colors: colors,
        child: CustomSingleChildLayout(
          delegate: _PopoverLayoutDelegate(
            anchorRect: anchorRect,
            menuRightInset: menuRightInset,
            padding: pad,
            alignRight: alignRight,
            openBelow: openBelow,
          ),
          child: AnimatedBuilder(
            animation: animation,
            child: menuCard,
            builder: (context, child) {
              if (reduced) return child ?? const SizedBox.shrink();
              final isReversing = animation.status == AnimationStatus.reverse;
              final progress = isReversing
                  ? Curves.easeInCubic.transform(animation.value)
                  : AppSpringCurve.bouncy.transform(animation.value);
              final opacity = isReversing
                  ? animation.value.clamp(0.0, 1.0)
                  : (animation.value / 0.42).clamp(0.0, 1.0);
              final scale = isReversing
                  ? 0.94 + 0.06 * progress
                  : 0.90 + 0.10 * progress;
              final dy = (openBelow ? -6.0 : 6.0) * (1.0 - progress.clamp(0.0, 1.2));
              return Opacity(
                opacity: opacity,
                child: Transform.translate(
                  offset: Offset(0, dy),
                  child: Transform.scale(
                    scale: scale.clamp(0.86, 1.06),
                    alignment: scaleOrigin,
                    child: child,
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

class _PopoverLayoutDelegate extends SingleChildLayoutDelegate {
  const _PopoverLayoutDelegate({
    required this.anchorRect,
    required this.menuRightInset,
    required this.padding,
    required this.alignRight,
    required this.openBelow,
  });

  final Rect anchorRect;
  final double? menuRightInset;
  final EdgeInsets padding;
  final bool alignRight;
  final bool openBelow;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final maxHeight = math.max(
      140.0,
      constraints.maxHeight - padding.vertical - 24.0,
    );
    return BoxConstraints(
      minWidth: 184,
      maxWidth: math.min(284.0, constraints.maxWidth - 24.0),
      maxHeight: maxHeight,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final minX = padding.left + 12.0;
    final maxX = math.max(minX, size.width - padding.right - 12.0 - childSize.width);
    double x;
    if (menuRightInset != null) {
      x = size.width - menuRightInset! - childSize.width;
    } else if (alignRight) {
      x = anchorRect.right - childSize.width;
    } else {
      x = anchorRect.left;
    }
    x = x.clamp(minX, maxX);

    final minY = padding.top + 8.0;
    final maxY = math.max(minY, size.height - padding.bottom - 12.0 - childSize.height);
    double y = openBelow
        ? anchorRect.bottom + 6.0
        : anchorRect.top - childSize.height - 6.0;
    y = y.clamp(minY, maxY);
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(covariant _PopoverLayoutDelegate oldDelegate) =>
      oldDelegate.anchorRect != anchorRect ||
      oldDelegate.menuRightInset != menuRightInset ||
      oldDelegate.padding != padding ||
      oldDelegate.alignRight != alignRight ||
      oldDelegate.openBelow != openBelow;
}

class _PopoverMenuSurface<T> extends StatelessWidget {
  const _PopoverMenuSurface({
    required this.colors,
    required this.entries,
    required this.onSelect,
  });

  final ReaderThemeColors colors;
  final List<AppMenuEntry<T>> entries;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    final dark = AppOverlayTheme.isDark(colors);
    final rimColor = dark
        ? Colors.white.withValues(alpha: 0.12)
        : colors.border.withValues(alpha: 0.92);
    final surface = dark
        ? Color.alphaBlend(
            Colors.white.withValues(alpha: 0.045),
            colors.headerBg,
          )
        : colors.headerBg;
    final hasAnyLeading = entries.any(
      (entry) => entry.selected || entry.icon != null,
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.lg + 2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.48 : 0.14),
            blurRadius: 24,
            spreadRadius: -4,
            offset: const Offset(0, 10),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.28 : 0.06),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg + 2),
          side: BorderSide(color: rimColor, width: 0.9),
        ),
        clipBehavior: Clip.antiAlias,
        child: IntrinsicWidth(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < entries.length; i++) ...[
                  if (entries[i].dividerBefore)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      child: Divider(
                        height: 1,
                        thickness: 0.9,
                        color: colors.border.withValues(alpha: 0.8),
                      ),
                    ),
                  StaggeredEntrance(
                    index: i,
                    stepDelay: const Duration(milliseconds: 14),
                    slideY: 5.0,
                    child: _PopoverMenuItem<T>(
                      entry: entries[i],
                      colors: colors,
                      showLeadingSlot: hasAnyLeading,
                      onTap: () => onSelect(entries[i].value),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PopoverMenuItem<T> extends StatefulWidget {
  const _PopoverMenuItem({
    required this.entry,
    required this.colors,
    required this.showLeadingSlot,
    required this.onTap,
  });

  final AppMenuEntry<T> entry;
  final ReaderThemeColors colors;
  final bool showLeadingSlot;
  final VoidCallback onTap;

  @override
  State<_PopoverMenuItem<T>> createState() => _PopoverMenuItemState<T>();
}

class _PopoverMenuItemState<T> extends State<_PopoverMenuItem<T>> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final colors = widget.colors;
    final dark = AppOverlayTheme.isDark(colors);
    final bg = _pressed
        ? colors.accent.withValues(alpha: dark ? 0.18 : 0.12)
        : (entry.selected
              ? colors.accent.withValues(alpha: dark ? 0.14 : 0.09)
              : Colors.transparent);

    return Semantics(
      button: true,
      selected: entry.selected,
      label: entry.label,
      child: PressableScale(
        pressedScale: 0.96,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: AppMotion.quick,
            curve: AppMotion.controlCurve,
            constraints: const BoxConstraints(minHeight: 46),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.showLeadingSlot)
                  SizedBox(
                    width: 28,
                    child: entry.selected
                        ? Icon(
                            Icons.check_rounded,
                            size: 19,
                            color: colors.accent,
                          )
                        : entry.icon != null
                        ? Icon(entry.icon, size: 19, color: colors.secondary)
                        : null,
                  ),
                Flexible(
                  child: Text(
                    entry.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: entry.selected ? colors.accent : colors.text,
                      fontSize: 14,
                      height: 1.4,
                      fontWeight: entry.selected
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
