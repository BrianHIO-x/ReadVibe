import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../models/reader_note.dart';
import '../theme/app_motion.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import 'pressable_scale.dart';

/// Custom floating selection toolbar featuring spring origin-aware pop-in,
/// tactile multi-color highlight dots, a physics-driven sliding stroke-style
/// capsule, rich note entry, quote card creation, and utilities.
class ReaderSelectionToolbar extends StatefulWidget {
  const ReaderSelectionToolbar({
    super.key,
    required this.anchors,
    required this.colors,
    required this.activeStyle,
    required this.onStyleChanged,
    required this.onQuickHighlight,
    this.onAddNote,
    this.onQuoteCard,
    required this.onCopy,
    this.onSearchInBook,
    this.onShare,
    this.onSelectAll,
    required this.onTranslate,
    required this.onSearch,
  });

  final TextSelectionToolbarAnchors anchors;
  final ReaderThemeColors colors;
  final NoteStyle activeStyle;
  final ValueChanged<NoteStyle> onStyleChanged;
  final ValueChanged<NoteColor> onQuickHighlight;
  final VoidCallback? onAddNote;
  final VoidCallback? onQuoteCard;
  final VoidCallback onCopy;
  final VoidCallback? onSearchInBook;
  final VoidCallback? onShare;
  final VoidCallback? onSelectAll;
  final VoidCallback onTranslate;
  final VoidCallback onSearch;

  @override
  State<ReaderSelectionToolbar> createState() => _ReaderSelectionToolbarState();
}

class _ReaderSelectionToolbarState extends State<ReaderSelectionToolbar>
    with TickerProviderStateMixin {
  late final AnimationController _entryController;
  late final AnimationController _stylePillController;

  @override
  void initState() {
    super.initState();
    _entryController = AnimationController.unbounded(vsync: this, value: 0.0);
    _stylePillController = AnimationController.unbounded(
      vsync: this,
      value: widget.activeStyle.index.toDouble(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        _entryController.value = 1.0;
      } else {
        _entryController.animateWith(
          SpringSimulation(AppSpring.bouncy, 0.0, 1.0, 0.0),
        );
      }
    });
  }

  @override
  void didUpdateWidget(covariant ReaderSelectionToolbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeStyle != widget.activeStyle) {
      final target = widget.activeStyle.index.toDouble();
      if (MediaQuery.disableAnimationsOf(context)) {
        _stylePillController.value = target;
      } else {
        _stylePillController.animateWith(
          SpringSimulation(
            AppSpring.bouncy,
            _stylePillController.value,
            target,
            _stylePillController.velocity,
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _entryController.dispose();
    _stylePillController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final isDark = colors.background.computeLuminance() < 0.35;
    final media = MediaQuery.of(context);
    final screen = media.size;
    final textScale = media.textScaler.scale(1.0).clamp(1.0, 2.0);
    final safeTop = media.padding.top + 8;
    final safeLeft = media.padding.left + 12.0;
    final safeRight = screen.width - media.padding.right - 12.0;
    final safeBottom =
        screen.height - math.max(media.padding.bottom, media.viewInsets.bottom) - 8;
    final availableWidth = math.max(120.0, safeRight - safeLeft);
    final toolbarWidth = math.min(availableWidth, 344.0);
    final estimatedHeight = 78.0 + 28.0 * textScale;
    final primary = widget.anchors.primaryAnchor;
    final maxLeft = math.max(safeLeft, safeRight - toolbarWidth);
    final left = (primary.dx - toolbarWidth / 2)
        .clamp(safeLeft, maxLeft)
        .toDouble();
    final maxTop = math.max(safeTop, safeBottom - estimatedHeight);
    var top = primary.dy - estimatedHeight - 10;
    var opensAbove = true;
    if (top < safeTop) {
      opensAbove = false;
      final secondary = widget.anchors.secondaryAnchor ?? primary;
      final belowTop = secondary.dy + 26;
      if (belowTop > maxTop && primary.dy > safeTop + 20) {
        // Full-viewport selection: park cleanly near top safe inset instead of
        // colliding with the bottom drag handle.
        top = safeTop;
      } else {
        top = belowTop.clamp(safeTop, maxTop).toDouble();
      }
    } else {
      top = top.clamp(safeTop, maxTop).toDouble();
    }
    final rimColor = isDark
        ? Colors.white.withValues(alpha: 0.13)
        : colors.border.withValues(alpha: 0.92);

    return Stack(
      children: [
        AnimatedPositioned(
          duration: media.disableAnimations
              ? Duration.zero
              : const Duration(milliseconds: 140),
          curve: AppMotion.controlCurve,
          left: left,
          top: top,
          width: toolbarWidth,
          child: AnimatedBuilder(
            animation: _entryController,
            builder: (context, child) {
              final raw = _entryController.value;
              final opacity = (raw / 0.55).clamp(0.0, 1.0);
              final scale = (0.90 + 0.10 * raw).clamp(0.86, 1.06);
              final dy = (opensAbove ? 8.0 : -8.0) * (1.0 - raw.clamp(0.0, 1.2));
              return Opacity(
                opacity: opacity,
                child: Transform.translate(
                  offset: Offset(0, dy),
                  child: Transform.scale(
                    scale: scale,
                    alignment: opensAbove
                        ? Alignment.bottomCenter
                        : Alignment.topCenter,
                    child: child,
                  ),
                ),
              );
            },
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppRadius.lg + 2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.54 : 0.18),
                    blurRadius: 22,
                    spreadRadius: -4,
                    offset: const Offset(0, 8),
                  ),
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.08),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Material(
                color: colors.headerBg,
                surfaceTintColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.lg + 2),
                  side: BorderSide(color: rimColor, width: 0.9),
                ),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _HorizontalScrollEdgeFade(
                        color: colors.headerBg,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Row(
                            children: [
                              for (final color in NoteColor.values)
                                PressableScale(
                                  pressedScale: 0.82,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      widget.onQuickHighlight(color);
                                    },
                                    child: Semantics(
                                      button: true,
                                      label: '使用${color.label}高亮',
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                          vertical: 2,
                                        ),
                                        child: Container(
                                          width: 24,
                                          height: 24,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: color.swatchColor(isDark),
                                            border: Border.all(
                                              color: Colors.white.withValues(
                                                alpha: 0.78,
                                              ),
                                              width: 1.5,
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: color
                                                    .swatchColor(isDark)
                                                    .withValues(alpha: 0.32),
                                                blurRadius: 4,
                                                offset: const Offset(0, 1),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              Container(
                                width: 1,
                                height: 18,
                                margin: const EdgeInsets.symmetric(horizontal: 6),
                                color: colors.border,
                              ),
                              _SlidingStyleSwitcher(
                                controller: _stylePillController,
                                activeStyle: widget.activeStyle,
                                colors: colors,
                                isDark: isDark,
                                onChanged: (style) {
                                  HapticFeedback.selectionClick();
                                  widget.onStyleChanged(style);
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Divider(
                          height: 10,
                          thickness: 0.8,
                          color: colors.border,
                        ),
                      ),
                      _HorizontalScrollEdgeFade(
                        color: colors.headerBg,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Row(
                            children: [
                              if (widget.onAddNote != null)
                                _ToolbarAction(
                                  icon: Icons.edit_note_rounded,
                                  label: '写笔记',
                                  color: colors.accent,
                                  textColor: colors.text,
                                  onTap: widget.onAddNote!,
                                ),
                              _ToolbarAction(
                                icon: Icons.copy_rounded,
                                label: '复制',
                                color: colors.secondary,
                                textColor: colors.text,
                                onTap: widget.onCopy,
                              ),
                              if (widget.onSearchInBook != null)
                                _ToolbarAction(
                                  icon: Icons.manage_search_rounded,
                                  label: '书内搜',
                                  color: colors.accent,
                                  textColor: colors.text,
                                  onTap: widget.onSearchInBook!,
                                ),
                              if (widget.onQuoteCard != null)
                                _ToolbarAction(
                                  icon: Icons.style_outlined,
                                  label: '金句卡',
                                  color: colors.secondary,
                                  textColor: colors.text,
                                  onTap: widget.onQuoteCard!,
                                ),
                              _ToolbarAction(
                                icon: Icons.translate_rounded,
                                label: '翻译',
                                color: colors.secondary,
                                textColor: colors.text,
                                onTap: widget.onTranslate,
                              ),
                              _ToolbarAction(
                                icon: Icons.travel_explore_rounded,
                                label: '网页搜',
                                color: colors.secondary,
                                textColor: colors.text,
                                onTap: widget.onSearch,
                              ),
                              if (widget.onShare != null)
                                _ToolbarAction(
                                  icon: Icons.share_outlined,
                                  label: '分享',
                                  color: colors.secondary,
                                  textColor: colors.text,
                                  onTap: widget.onShare!,
                                ),
                              if (widget.onSelectAll != null)
                                _ToolbarAction(
                                  icon: Icons.select_all_rounded,
                                  label: '全选',
                                  color: colors.secondary,
                                  textColor: colors.text,
                                  onTap: widget.onSelectAll!,
                                ),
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
      ],
    );
  }
}

class _HorizontalScrollEdgeFade extends StatelessWidget {
  const _HorizontalScrollEdgeFade({
    required this.color,
    required this.child,
  });

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final transparent = color.withValues(alpha: 0);
    return Stack(
      children: [
        child,
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: 10,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [color, transparent],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: 10,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerRight,
                  end: Alignment.centerLeft,
                  colors: [color, transparent],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SlidingStyleSwitcher extends StatelessWidget {
  const _SlidingStyleSwitcher({
    required this.controller,
    required this.activeStyle,
    required this.colors,
    required this.isDark,
    required this.onChanged,
  });

  final AnimationController controller;
  final NoteStyle activeStyle;
  final ReaderThemeColors colors;
  final bool isDark;
  final ValueChanged<NoteStyle> onChanged;

  static const _slotWidth = 31.0;
  static const _slotHeight = 28.0;
  static const _pad = 2.0;

  @override
  Widget build(BuildContext context) {
    final styles = NoteStyle.values;
    final totalWidth = styles.length * _slotWidth + _pad * 2;
    final trackColor = Color.alphaBlend(
      colors.text.withValues(alpha: isDark ? 0.08 : 0.045),
      colors.headerBg,
    );

    return Container(
      width: totalWidth,
      height: _slotHeight + _pad * 2,
      padding: const EdgeInsets.all(_pad),
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(AppRadius.sm + 2),
      ),
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final maxPos = (styles.length - 1).toDouble();
          final pos = controller.value.clamp(-0.08, maxPos + 0.08);
          return Stack(
            children: [
              Positioned(
                left: pos * _slotWidth,
                top: 0,
                bottom: 0,
                width: _slotWidth,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.accent.withValues(alpha: isDark ? 0.24 : 0.16),
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < styles.length; i++)
                    PressableScale(
                      pressedScale: 0.88,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onChanged(styles[i]),
                        child: Tooltip(
                          message: styles[i].label,
                          child: SizedBox(
                            width: _slotWidth,
                            height: _slotHeight,
                            child: Center(
                              child: Icon(
                                styles[i].icon,
                                size: 17,
                                color: Color.lerp(
                                  colors.secondary,
                                  colors.accent,
                                  (1.0 - (pos - i).abs()).clamp(0.0, 1.0),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ToolbarAction extends StatelessWidget {
  const _ToolbarAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.textColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color textColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      pressedScale: 0.90,
      pressedOpacity: 0.82,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          borderRadius: BorderRadius.circular(AppRadius.sm),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 17, color: color),
                const SizedBox(height: 2),
                Text(
                  label,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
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
