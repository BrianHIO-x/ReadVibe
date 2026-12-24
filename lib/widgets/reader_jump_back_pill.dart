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
    with TickerProviderStateMixin {
  late final AnimationController _visibility;
  late final AnimationController _countdown;
  late final AnimationController _dragX;
  ReaderJumpEntry? _cachedEntry;
  bool _cachedForward = false;
  bool _lastVisible = false;
  String _lastSignature = '';

  @override
  void initState() {
    super.initState();
    _lastVisible = widget.controller.bannerVisible;
    _captureDisplaySnapshot();
    _lastSignature = _computeSnapshotSignature();
    _visibility = AnimationController.unbounded(
      vsync: this,
      value: _lastVisible ? 1.0 : 0.0,
    );
    _countdown = AnimationController(
      vsync: this,
      duration: widget.controller.bannerTimeout,
      value: _lastVisible ? 1.0 : 0.0,
    );
    _dragX = AnimationController.unbounded(vsync: this, value: 0.0);
    widget.controller.addListener(_handleControllerChanged);
    if (_lastVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.controller.bannerVisible) {
          _restartCountdown();
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant ReaderJumpBackPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_handleControllerChanged);
      widget.controller.addListener(_handleControllerChanged);
      _countdown.duration = widget.controller.bannerTimeout;
      _handleControllerChanged();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleControllerChanged);
    _visibility.dispose();
    _countdown.dispose();
    _dragX.dispose();
    super.dispose();
  }

  String _computeSnapshotSignature() {
    final entry = _cachedEntry;
    if (entry == null) return '';
    return '${_cachedForward ? 1 : 0}:${entry.chapterIndex}:${entry.paragraphIndex}:'
        '${entry.characterOffset}:${entry.timestamp.microsecondsSinceEpoch}';
  }

  void _restartCountdown() {
    if (!mounted) return;
    _countdown.stop();
    if (MediaQuery.disableAnimationsOf(context) ||
        widget.controller.bannerTimeout <= Duration.zero) {
      _countdown.value = 1.0;
      return;
    }
    _countdown.duration = widget.controller.bannerTimeout;
    _countdown.reverse(from: 1.0);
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
    final sig = _computeSnapshotSignature();

    final reduced = MediaQuery.disableAnimationsOf(context);
    final transitioned = visible != _lastVisible;
    final refreshed = visible && (transitioned || sig != _lastSignature);
    _lastVisible = visible;
    _lastSignature = sig;

    if (refreshed) {
      _dragX.value = 0.0;
      _restartCountdown();
    } else if (!visible) {
      _countdown.stop();
    }

    if (transitioned) {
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

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    if (!widget.controller.bannerVisible) return;
    final delta = details.primaryDelta ?? 0.0;
    _dragX.value = (_dragX.value + delta).clamp(-180.0, 180.0);
  }

  void _onHorizontalDragEnd(DragEndDetails details) {
    if (!widget.controller.bannerVisible) return;
    final velocity = details.primaryVelocity ?? 0.0;
    if (_dragX.value.abs() > 48.0 || velocity.abs() > 320.0) {
      final dir = _dragX.value != 0.0
          ? _dragX.value.sign
          : (velocity >= 0 ? 1.0 : -1.0);
      if (!MediaQuery.disableAnimationsOf(context)) {
        _dragX.animateTo(
          dir * 120.0,
          duration: AppMotion.fast,
          curve: Curves.easeOutCubic,
        );
      }
      _handleDismiss();
    } else {
      _reboundDrag();
    }
  }

  void _reboundDrag() {
    if (!mounted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _dragX.value = 0.0;
    } else {
      _dragX.animateWith(
        SpringSimulation(AppSpring.snappy, _dragX.value, 0.0, 0.0),
      );
    }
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
    final isOledBlack = colors.background.computeLuminance() < 0.01;
    final isChromaticLight =
        !isDark && colors.background.computeLuminance() < 0.90;

    final Color surfaceColor;
    final Color borderColor;
    final Color shadowBase;
    final double shadowAlpha;
    if (isOledBlack) {
      surfaceColor = Color.alphaBlend(
        colors.text.withValues(alpha: 0.075),
        colors.headerBg,
      );
      borderColor = Color.lerp(colors.border, colors.text, 0.22)!;
      shadowBase = Colors.black;
      shadowAlpha = 0.52;
    } else if (isDark) {
      surfaceColor = Color.alphaBlend(
        colors.text.withValues(alpha: 0.075),
        colors.headerBg,
      );
      borderColor = Color.lerp(colors.border, colors.text, 0.16)!;
      shadowBase = Colors.black;
      shadowAlpha = 0.38;
    } else if (isChromaticLight) {
      surfaceColor = Color.alphaBlend(
        Colors.white.withValues(alpha: 0.48),
        colors.background,
      );
      borderColor = Color.alphaBlend(
        colors.text.withValues(alpha: 0.10),
        colors.border,
      );
      shadowBase = colors.text;
      shadowAlpha = 0.13;
    } else {
      surfaceColor = Color.alphaBlend(
        Colors.white.withValues(alpha: 0.48),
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
      animation: Listenable.merge([_visibility, _dragX]),
      builder: (context, child) {
        final raw = _visibility.value;
        if (!isVisible && raw <= 0.001) {
          return const SizedBox.shrink();
        }
        final dragOffset = _dragX.value;
        final dragFade = (1.0 - (dragOffset.abs() / 160.0)).clamp(0.22, 1.0);
        final opacity = ((raw / 0.6).clamp(0.0, 1.0)) * dragFade;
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
                    offset: Offset(dragOffset, translateY),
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
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragUpdate: _onHorizontalDragUpdate,
          onHorizontalDragEnd: _onHorizontalDragEnd,
          onHorizontalDragCancel: _reboundDrag,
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
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: Stack(
                  fit: StackFit.loose,
                  children: [
                    Material(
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
                                    padding: const EdgeInsets.fromLTRB(
                                      14,
                                      9,
                                      10,
                                      10,
                                    ),
                                    child: AnimatedSwitcher(
                                      duration: reduced
                                          ? Duration.zero
                                          : const Duration(milliseconds: 180),
                                      switchInCurve: AppMotion.controlCurve,
                                      switchOutCurve: Curves.easeInCubic,
                                      transitionBuilder: (inner, anim) =>
                                          FadeTransition(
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
                                        key: ValueKey<String>(
                                          fullAccessibleLabel,
                                        ),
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
                                  key: const ValueKey<String>(
                                    'reader-jump-back-dismiss',
                                  ),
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
                    if (!reduced)
                      Positioned(
                        left: 20,
                        right: 20,
                        bottom: 1.5,
                        height: 1.8,
                        child: IgnorePointer(
                          child: AnimatedBuilder(
                            animation: _countdown,
                            builder: (context, _) => Align(
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(
                                key: const ValueKey<String>(
                                  'reader-jump-back-countdown',
                                ),
                                widthFactor: _countdown.value.clamp(0.0, 1.0),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: colors.accent.withValues(
                                      alpha: isDark ? 0.62 : 0.46,
                                    ),
                                    borderRadius: BorderRadius.circular(999),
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
      ),
    );
  }
}
