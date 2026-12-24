import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../theme/app_motion.dart';
import '../theme/app_overlay_theme.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import 'app_micro_interactions.dart';
import 'pressable_scale.dart';

/// Compact spring-animated floating capsule dock for hands-free auto-read.
///
/// Offers `-` / speed pill (`1.2×`) / `+`, Play/Pause toggle, one-tap collapse
/// to a tiny unobtrusive corner speed pill, and Close (`×`) controls styled
/// directly in the active reader theme across all 6 concrete palettes with
/// zero blur filters.
class ReaderAutoScrollBar extends StatefulWidget {
  const ReaderAutoScrollBar({
    super.key,
    required this.colors,
    required this.speed,
    required this.isPaused,
    this.isTouchPaused = false,
    this.canDecreaseSpeed = true,
    this.canIncreaseSpeed = true,
    required this.onDecreaseSpeed,
    required this.onIncreaseSpeed,
    required this.onTogglePause,
    required this.onClose,
    this.onResetSpeed,
    this.initiallyCollapsed = false,
    this.onCollapsedChanged,
  });

  final ReaderThemeColors colors;
  final double speed;
  final bool isPaused;
  final bool isTouchPaused;
  final bool canDecreaseSpeed;
  final bool canIncreaseSpeed;
  final VoidCallback onDecreaseSpeed;
  final VoidCallback onIncreaseSpeed;
  final VoidCallback onTogglePause;
  final VoidCallback onClose;

  /// Optional callback when tapping the speed pill (e.g. reset to `1.0×`).
  final VoidCallback? onResetSpeed;

  /// Whether the dock starts collapsed into its tiny corner speed capsule.
  final bool initiallyCollapsed;

  /// Optional callback notified whenever the user collapses or expands the bar.
  final ValueChanged<bool>? onCollapsedChanged;

  static String formatSpeed(double speed) {
    final safe = speed.isFinite ? speed : 1.0;
    return '${safe.toStringAsFixed(1)}×';
  }

  @override
  State<ReaderAutoScrollBar> createState() => _ReaderAutoScrollBarState();
}

class _ReaderAutoScrollBarState extends State<ReaderAutoScrollBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entryController;
  late bool _collapsed;

  @override
  void initState() {
    super.initState();
    _collapsed = widget.initiallyCollapsed;
    _entryController = AnimationController.unbounded(vsync: this, value: 0.0);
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
  void didUpdateWidget(covariant ReaderAutoScrollBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initiallyCollapsed != widget.initiallyCollapsed) {
      _collapsed = widget.initiallyCollapsed;
    }
  }

  void _setCollapsed(bool next) {
    if (_collapsed == next) return;
    HapticFeedback.selectionClick();
    setState(() => _collapsed = next);
    widget.onCollapsedChanged?.call(next);
  }

  @override
  void dispose() {
    _entryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final isDark = AppOverlayTheme.isDark(colors);
    final isBlack = colors.background.computeLuminance() < 0.01;
    final isChromaticLight =
        !isDark && colors.background.computeLuminance() < 0.90;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    final surface = isBlack
        ? Color.alphaBlend(
            colors.text.withValues(alpha: 0.06),
            colors.headerBg,
          )
        : (isDark
              ? Color.alphaBlend(
                  colors.text.withValues(alpha: 0.07),
                  colors.headerBg,
                )
              : (isChromaticLight
                    ? Color.alphaBlend(
                        Colors.white.withValues(alpha: 0.48),
                        colors.background,
                      )
                    : colors.headerBg));
    final rimColor = isBlack
        ? Color.lerp(colors.border, colors.text, 0.22)!
        : (isDark
              ? Color.lerp(colors.border, colors.text, 0.16)!
              : (isChromaticLight
                    ? Color.alphaBlend(
                        colors.text.withValues(alpha: 0.10),
                        colors.border,
                      )
                    : colors.border.withValues(alpha: 0.95)));
    final shadowBase = isDark ? Colors.black : colors.text;
    final speedPillBg = Color.alphaBlend(
      colors.accent.withValues(alpha: isDark ? 0.22 : 0.12),
      surface,
    );
    final speedLabel = ReaderAutoScrollBar.formatSpeed(widget.speed);
    final playButtonBg = widget.isPaused
        ? colors.accent
        : Color.alphaBlend(
            colors.accent.withValues(alpha: isDark ? 0.24 : 0.15),
            surface,
          );
    final playButtonFg = widget.isPaused
        ? AppOverlayTheme.onAccent(colors)
        : colors.accent;

    final capsule = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: Border.all(color: rimColor, width: 0.95),
          boxShadow: [
            BoxShadow(
              color: shadowBase.withValues(
                alpha: isBlack ? 0.56 : (isDark ? 0.44 : 0.14),
              ),
              blurRadius: 20,
              spreadRadius: -4,
              offset: const Offset(0, 8),
            ),
            BoxShadow(
              color: shadowBase.withValues(alpha: isDark ? 0.24 : 0.06),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: AnimatedSize(
          duration: reduced ? Duration.zero : AppMotion.control,
          curve: AppMotion.controlCurve,
          alignment: Alignment.centerRight,
          child: AnimatedSwitcher(
            duration: reduced ? Duration.zero : AppMotion.fast,
            switchInCurve: AppMotion.controlCurve,
            switchOutCurve: Curves.easeInCubic,
            layoutBuilder: (currentChild, previousChildren) => Stack(
              alignment: Alignment.center,
              children: [...previousChildren, ?currentChild],
            ),
            child: _collapsed
                ? _buildMiniPill(
                    colors: colors,
                    speedLabel: speedLabel,
                    playButtonBg: playButtonBg,
                    playButtonFg: playButtonFg,
                    reduced: reduced,
                  )
                : _buildExpandedDock(
                    colors: colors,
                    isDark: isDark,
                    speedPillBg: speedPillBg,
                    speedLabel: speedLabel,
                    playButtonBg: playButtonBg,
                    playButtonFg: playButtonFg,
                    reduced: reduced,
                  ),
          ),
        ),
      ),
    );

    final animatedCapsule = AnimatedBuilder(
      animation: _entryController,
      builder: (context, child) {
        final raw = _entryController.value;
        final t = raw.clamp(0.0, 1.0);
        final scale = (0.92 + 0.08 * raw).clamp(0.88, 1.04);
        final dy = 14.0 * (1.0 - raw.clamp(0.0, 1.15));
        return Transform.translate(
          offset: Offset(0, dy),
          child: Transform.scale(
            scale: scale,
            alignment: Alignment.bottomCenter,
            child: Opacity(opacity: t, child: child),
          ),
        );
      },
      child: capsule,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.md + safeBottom,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (!constraints.hasBoundedWidth) {
            return animatedCapsule;
          }
          return AnimatedAlign(
            duration: reduced ? Duration.zero : AppMotion.control,
            curve: AppMotion.controlCurve,
            alignment: _collapsed
                ? Alignment.bottomRight
                : Alignment.bottomCenter,
            child: animatedCapsule,
          );
        },
      ),
    );
  }

  Widget _buildMiniPill({
    required ReaderThemeColors colors,
    required String speedLabel,
    required Color playButtonBg,
    required Color playButtonFg,
    required bool reduced,
  }) {
    return Semantics(
      key: const ValueKey<String>('reader-auto-scroll-mini-pill'),
      button: true,
      label: '展开自动阅读控制，当前速度 $speedLabel',
      child: Tooltip(
        message: '展开自动阅读控制',
        child: PressableScale(
          pressedScale: 0.92,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _setCollapsed(false),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(11, 5, 6, 5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedRollingText(
                    speedLabel,
                    numericValue: widget.speed,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.15,
                      fontWeight: FontWeight.w700,
                      color: widget.isTouchPaused
                          ? colors.secondary
                          : colors.accent,
                    ),
                  ),
                  const SizedBox(width: 6),
                  AnimatedContainer(
                    duration: reduced ? Duration.zero : AppMotion.fast,
                    curve: AppMotion.controlCurve,
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: playButtonBg,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: AnimatedPopIcon(
                      active: widget.isPaused,
                      activeIcon: Icons.play_arrow_rounded,
                      inactiveIcon: Icons.pause_rounded,
                      activeColor: playButtonFg,
                      inactiveColor: playButtonFg,
                      size: 15,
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

  Widget _buildExpandedDock({
    required ReaderThemeColors colors,
    required bool isDark,
    required Color speedPillBg,
    required String speedLabel,
    required Color playButtonBg,
    required Color playButtonFg,
    required bool reduced,
  }) {
    return Padding(
      key: const ValueKey<String>('reader-auto-scroll-expanded'),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _DockIconButton(
            icon: Icons.remove_rounded,
            tooltip: '减速',
            color: colors.text,
            disabledColor: colors.secondary.withValues(alpha: 0.36),
            enabled: widget.canDecreaseSpeed,
            onTap: widget.onDecreaseSpeed,
          ),
          const SizedBox(width: 2),
          Flexible(
            child: Semantics(
              button: widget.onResetSpeed != null,
              label: '当前滚动速度 $speedLabel',
              child: PressableScale(
                enabled: widget.onResetSpeed != null,
                pressedScale: 0.93,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onResetSpeed != null
                      ? () {
                          HapticFeedback.selectionClick();
                          widget.onResetSpeed!();
                        }
                      : null,
                  child: AnimatedContainer(
                    duration: reduced ? Duration.zero : AppMotion.fast,
                    curve: AppMotion.controlCurve,
                    constraints: const BoxConstraints(minWidth: 46),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: widget.isTouchPaused
                          ? colors.text.withValues(
                              alpha: isDark ? 0.10 : 0.06,
                            )
                          : speedPillBg,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                      border: Border.all(
                        color: widget.isTouchPaused
                            ? colors.border
                            : colors.accent.withValues(
                                alpha: isDark ? 0.40 : 0.26,
                              ),
                        width: 0.85,
                      ),
                    ),
                    child: AnimatedRollingText(
                      speedLabel,
                      numericValue: widget.speed,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                        color: widget.isTouchPaused
                            ? colors.secondary
                            : colors.accent,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 2),
          _DockIconButton(
            icon: Icons.add_rounded,
            tooltip: '加速',
            color: colors.text,
            disabledColor: colors.secondary.withValues(alpha: 0.36),
            enabled: widget.canIncreaseSpeed,
            onTap: widget.onIncreaseSpeed,
          ),
          Container(
            width: 1,
            height: 18,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            color: colors.border,
          ),
          Semantics(
            button: true,
            label: widget.isPaused ? '继续自动阅读' : '暂停自动阅读',
            child: Tooltip(
              message: widget.isPaused ? '继续' : '暂停',
              child: PressableScale(
                pressedScale: 0.88,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    widget.onTogglePause();
                  },
                  child: AnimatedContainer(
                    duration: reduced ? Duration.zero : AppMotion.fast,
                    curve: AppMotion.controlCurve,
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: playButtonBg,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: AnimatedPopIcon(
                      active: widget.isPaused,
                      activeIcon: Icons.play_arrow_rounded,
                      inactiveIcon: Icons.pause_rounded,
                      activeColor: playButtonFg,
                      inactiveColor: playButtonFg,
                      size: 19,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 2),
          _DockIconButton(
            key: const ValueKey<String>('reader-auto-scroll-collapse'),
            icon: Icons.unfold_less_rounded,
            tooltip: '收起为迷你胶囊',
            color: colors.secondary,
            disabledColor: colors.secondary.withValues(alpha: 0.36),
            enabled: true,
            onTap: () => _setCollapsed(true),
          ),
          const SizedBox(width: 1),
          _DockIconButton(
            icon: Icons.close_rounded,
            tooltip: '关闭自动阅读',
            color: colors.secondary,
            disabledColor: colors.secondary.withValues(alpha: 0.36),
            enabled: true,
            onTap: widget.onClose,
          ),
        ],
      ),
    );
  }
}

class _DockIconButton extends StatelessWidget {
  const _DockIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.disabledColor,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final Color disabledColor;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: enabled,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: PressableScale(
          enabled: enabled,
          pressedScale: 0.86,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: enabled
                ? () {
                    HapticFeedback.selectionClick();
                    onTap();
                  }
                : null,
            child: SizedBox(
              width: 34,
              height: 34,
              child: Icon(
                icon,
                size: 18.5,
                color: enabled ? color : disabledColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
