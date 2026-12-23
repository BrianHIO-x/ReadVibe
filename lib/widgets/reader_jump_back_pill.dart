import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../controllers/reader_jump_history_controller.dart';
import '../theme/app_motion.dart';
import '../theme/app_overlay_theme.dart';
import '../theme/app_theme.dart';
import 'pressable_scale.dart';

/// Whisper-quiet, theme-matched, zero-blur, spring-animated floating pill that
/// appears above the bottom edge after a non-linear jump so readers can return
/// to their previous anchor in a single tap — or redo back if tapped by
/// accident.
class ReaderJumpBackPill extends StatefulWidget {
  const ReaderJumpBackPill({
    super.key,
    required this.controller,
    required this.colors,
    required this.onJumpTo,
    this.currentPositionProvider,
    this.bottomInset = 18.0,
  });

  final ReaderJumpHistoryController controller;
  final ReaderThemeColors colors;
  final ValueChanged<ReaderJumpEntry> onJumpTo;

  /// Optional callback returning the reader's live anchor immediately before
  /// jumping back or forward, enabling 1-step redo after an accidental tap.
  final ReaderJumpEntry? Function()? currentPositionProvider;

  /// Extra vertical clearance above the bottom system safe area.
  final double bottomInset;

  @override
  State<ReaderJumpBackPill> createState() => _ReaderJumpBackPillState();
}

class _ReaderJumpBackPillState extends State<ReaderJumpBackPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _visibility;
  ReaderJumpEntry? _cachedEntry;
  bool _cachedForward = false;
  bool _lastVisible = false;

  @override
  void initState() {
    super.initState();
    _lastVisible = widget.controller.bannerVisible;
    _captureDisplaySnapshot();
    _visibility = AnimationController.unbounded(
      vsync: this,
      value: _lastVisible ? 1.0 : 0.0,
    );
    widget.controller.addListener(_handleControllerChanged);
  }

  @override
  void didUpdateWidget(covariant ReaderJumpBackPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_handleControllerChanged);
      widget.controller.addListener(_handleControllerChanged);
      _handleControllerChanged();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleControllerChanged);
    _visibility.dispose();
    super.dispose();
  }

  void _captureDisplaySnapshot() {
    final controller = widget.controller;
    if (controller.isShowingForward && controller.forwardTarget != null) {
      _cachedForward = true;
      _cachedEntry = controller.forwardTarget;
    } else if (controller.backTarget != null) {
      _cachedForward = false;
      _cachedEntry = controller.backTarget;
    }
  }

  void _handleControllerChanged() {
    if (!mounted) return;
    final visible = widget.controller.bannerVisible;
    if (visible) {
      _captureDisplaySnapshot();
    }

    final reduced = MediaQuery.disableAnimationsOf(context);
    if (visible != _lastVisible) {
      _lastVisible = visible;
      if (reduced) {
        _visibility.value = visible ? 1.0 : 0.0;
      } else if (visible) {
        _visibility.animateWith(
          SpringSimulation(AppSpring.bouncy, _visibility.value, 1.0, 0.0),
        );
      } else {
        _visibility.animateTo(
          0.0,
          duration: AppMotion.fast,
          curve: Curves.easeInCubic,
        );
      }
    }
    setState(() {});
  }

  void _handleJumpTap() {
    HapticFeedback.selectionClick();
    final current = widget.currentPositionProvider?.call();
    final target = widget.controller.isShowingForward
        ? widget.controller.popForward(currentPosition: current)
        : widget.controller.popBack(currentPosition: current);
    if (target != null) {
      widget.onJumpTo(target);
    }
  }

  void _handleDismiss() {
    HapticFeedback.selectionClick();
    widget.controller.dismissBanner();
  }

  String _formatLabel(ReaderJumpEntry? entry, bool isForward) {
    if (isForward) return '回到跳转处';
    final title = entry?.displayTitle ?? '原阅读位置';
    return '返回 · $title';
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final mq = MediaQuery.of(context);
    final reduced = mq.disableAnimations;
    final isVisible = widget.controller.bannerVisible;
    final bottomPadding = mq.viewPadding.bottom + widget.bottomInset;
    final maxPillWidth = math.max(160.0, math.min(mq.size.width - 32.0, 340.0));

    final isDark = AppOverlayTheme.isDark(colors);
    final isOledBlack = colors.background.toARGB32() == 0xFF000000;

    final Color surfaceColor;
    final Color borderColor;
    final Color shadowBase;
    final double shadowAlpha;
    if (isOledBlack) {
      surfaceColor = const Color(0xFF1D1A18);
      borderColor = Colors.white.withValues(alpha: 0.16);
      shadowBase = Colors.black;
      shadowAlpha = 0.50;
    } else if (isDark) {
      surfaceColor = Color.alphaBlend(
        Colors.white.withValues(alpha: 0.06),
        colors.headerBg,
      );
      borderColor = Color.alphaBlend(
        Colors.white.withValues(alpha: 0.12),
        colors.border,
      );
      shadowBase = Colors.black;
      shadowAlpha = 0.36;
    } else {
      surfaceColor = Color.alphaBlend(
        Colors.white.withValues(alpha: 0.45),
        colors.headerBg,
      );
      borderColor = colors.border;
      shadowBase = colors.text;
      shadowAlpha = 0.12;
    }

    final dividerColor = colors.border.withValues(alpha: isDark ? 0.72 : 0.90);
    final glyph = _cachedForward ? '↪' : '↩';
    final label = _formatLabel(_cachedEntry, _cachedForward);
    final fullAccessibleLabel = '$glyph $label';

    return AnimatedBuilder(
      animation: _visibility,
      builder: (context, child) {
        final raw = _visibility.value;
        if (!isVisible && raw <= 0.001) {
          return const SizedBox.shrink();
        }
        final opacity = (raw / 0.6).clamp(0.0, 1.0);
        final scale = (0.91 + 0.09 * raw).clamp(0.86, 1.05);
        final translateY = (1.0 - raw) * 16.0;

        return Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, bottomPadding),
            child: IgnorePointer(
              ignoring: !isVisible,
              child: RepaintBoundary(
                child: Opacity(
                  opacity: opacity,
                  child: Transform.translate(
                    offset: Offset(0, translateY),
                    child: Transform.scale(
                      scale: scale,
                      alignment: Alignment.bottomCenter,
                      child: child,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      child: Semantics(
        liveRegion: true,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: 40,
            maxWidth: maxPillWidth,
          ),
          child: AnimatedContainer(
            key: const ValueKey<String>('reader-jump-back-pill-surface'),
            duration: reduced ? Duration.zero : AppMotion.fast,
            curve: AppMotion.controlCurve,
            decoration: BoxDecoration(
              color: surfaceColor,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: borderColor, width: 0.9),
              boxShadow: [
                BoxShadow(
                  color: shadowBase.withValues(alpha: shadowAlpha),
                  blurRadius: 18,
                  spreadRadius: -3,
                  offset: const Offset(0, 6),
                ),
                BoxShadow(
                  color: shadowBase.withValues(alpha: shadowAlpha * 0.45),
                  blurRadius: 5,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Semantics(
                      button: true,
                      label: fullAccessibleLabel,
                      child: PressableScale(
                        pressedScale: 0.96,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _handleJumpTap,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 9, 10, 9),
                            child: AnimatedSwitcher(
                              duration: reduced
                                  ? Duration.zero
                                  : const Duration(milliseconds: 180),
                              switchInCurve: AppMotion.controlCurve,
                              switchOutCurve: Curves.easeInCubic,
                              transitionBuilder: (inner, anim) => FadeTransition(
                                opacity: anim,
                                child: SlideTransition(
                                  position: Tween<Offset>(
                                    begin: const Offset(0, 0.16),
                                    end: Offset.zero,
                                  ).animate(anim),
                                  child: inner,
                                ),
                              ),
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: '$glyph ',
                                      style: TextStyle(
                                        color: colors.accent,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        height: 1.25,
                                        decoration: TextDecoration.none,
                                      ),
                                    ),
                                    TextSpan(
                                      text: label,
                                      style: TextStyle(
                                        color: colors.text,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        height: 1.25,
                                        letterSpacing: 0.1,
                                        decoration: TextDecoration.none,
                                      ),
                                    ),
                                  ],
                                ),
                                key: ValueKey<String>(fullAccessibleLabel),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                softWrap: false,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 18,
                    child: VerticalDivider(
                      width: 1,
                      thickness: 1,
                      color: dividerColor,
                    ),
                  ),
                  Semantics(
                    button: true,
                    label: '关闭返回提示',
                    child: Tooltip(
                      message: '关闭',
                      child: PressableScale(
                        pressedScale: 0.86,
                        child: GestureDetector(
                          key: const ValueKey<String>('reader-jump-back-dismiss'),
                          behavior: HitTestBehavior.opaque,
                          onTap: _handleDismiss,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minWidth: 36,
                              minHeight: 36,
                            ),
                            child: Center(
                              widthFactor: 1.0,
                              heightFactor: 1.0,
                              child: Icon(
                                Icons.close_rounded,
                                size: 15.5,
                                color: colors.secondary,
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
          ),
        ),
      ),
    );
  }
}
