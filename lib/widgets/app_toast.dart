import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../models/reader_settings.dart';
import '../theme/app_motion.dart';
import '../theme/app_overlay_theme.dart';
import '../theme/app_theme.dart';
import 'pressable_scale.dart';

enum AppToastTone { info, success, error }

/// App-wide floating capsule notification toast rendered in the root [Overlay].
///
/// Key properties:
/// - **Zero heavy blur / saveLayer**: pure compositor `Transform` + `Opacity`
///   inside a [RepaintBoundary] so underlying reading pages never repaint.
/// - **Compact editorial capsule**: self-sizes to fit its message instead of
///   stretching across the entire bottom edge over reading text.
/// - **Live in-place morphing**: consecutive toasts glide smoothly in width,
///   crossfade text/icon, and deliver a gentle spring pulse without flickering.
/// - **Always on top & non-blocking**: floats cleanly above sheets and dialogs
///   while passing taps everywhere outside the capsule straight through.
class AppToast {
  AppToast._();

  static OverlayEntry? _activeEntry;
  static final GlobalKey<_ToastCapsuleOverlayState> _overlayKey =
      GlobalKey<_ToastCapsuleOverlayState>();
  static int _serial = 0;

  static void show(
    BuildContext context,
    String message, {
    AppToastTone tone = AppToastTone.info,
    Duration? duration,
    ReaderThemeColors? colors,
    IconData? icon,
    Color? accentColor,
    Color? swatchColor,
    double bottomOffset = 0,
    String? actionLabel,
    VoidCallback? onAction,
  }) => _present(
    context,
    message,
    tone: tone,
    duration: duration,
    colors: colors,
    icon: icon,
    accentColor: accentColor,
    swatchColor: swatchColor,
    bottomOffset: bottomOffset,
    actionLabel: actionLabel,
    onAction: onAction,
  );

  static void info(
    BuildContext context,
    String message, {
    ReaderThemeColors? colors,
    IconData? icon,
    Color? accentColor,
    Color? swatchColor,
    Duration? duration,
    double bottomOffset = 0,
    String? actionLabel,
    VoidCallback? onAction,
  }) => show(
    context,
    message,
    tone: AppToastTone.info,
    colors: colors,
    icon: icon,
    accentColor: accentColor,
    swatchColor: swatchColor,
    duration: duration,
    bottomOffset: bottomOffset,
    actionLabel: actionLabel,
    onAction: onAction,
  );

  static void success(
    BuildContext context,
    String message, {
    ReaderThemeColors? colors,
    IconData? icon,
    Duration? duration,
    double bottomOffset = 0,
    String? actionLabel,
    VoidCallback? onAction,
  }) => show(
    context,
    message,
    tone: AppToastTone.success,
    colors: colors,
    icon: icon,
    duration: duration,
    bottomOffset: bottomOffset,
    actionLabel: actionLabel,
    onAction: onAction,
  );

  static void error(
    BuildContext context,
    String message, {
    ReaderThemeColors? colors,
    IconData? icon,
    Duration? duration,
    double bottomOffset = 0,
    String? actionLabel,
    VoidCallback? onAction,
  }) => show(
    context,
    message,
    tone: AppToastTone.error,
    colors: colors,
    icon: icon,
    duration: duration,
    bottomOffset: bottomOffset,
    actionLabel: actionLabel,
    onAction: onAction,
  );

  static void loading(
    BuildContext context,
    String message, {
    ReaderThemeColors? colors,
    double bottomOffset = 0,
  }) => _present(
    context,
    message,
    colors: colors,
    loading: true,
    bottomOffset: bottomOffset,
  );

  static void hide(BuildContext context) => hideCurrent();

  static void hideCurrent() {
    final state = _overlayKey.currentState;
    if (state != null && state.mounted) {
      state.dismiss();
    } else {
      _removeEntryImmediately();
    }
  }

  static void _removeEntryImmediately() {
    _activeEntry?.remove();
    _activeEntry = null;
  }

  static void _present(
    BuildContext context,
    String message, {
    AppToastTone tone = AppToastTone.info,
    Duration? duration,
    ReaderThemeColors? colors,
    bool loading = false,
    IconData? icon,
    Color? accentColor,
    Color? swatchColor,
    double bottomOffset = 0,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final overlay =
        Overlay.maybeOf(context, rootOverlay: true) ?? Overlay.maybeOf(context);
    if (overlay == null) return;

    final palette =
        colors ??
        AppTheme.getReaderTheme(
          ReaderThemeMode.system,
          systemBrightness: Theme.of(context).brightness,
        );
    final hasAction = actionLabel != null && onAction != null;
    final effectiveDuration =
        duration ??
        (loading
            ? const Duration(seconds: 30)
            : Duration(
                milliseconds: hasAction
                    ? 4000
                    : (tone == AppToastTone.error ? 3200 : 2200),
              ));

    final payload = _ToastPayload(
      id: ++_serial,
      message: message,
      tone: tone,
      palette: palette,
      duration: effectiveDuration,
      loading: loading,
      icon: icon,
      accentColor: accentColor,
      swatchColor: swatchColor,
      bottomOffset: bottomOffset,
      actionLabel: hasAction ? actionLabel : null,
      onAction: hasAction ? onAction : null,
    );

    final activeState = _overlayKey.currentState;
    if (_activeEntry != null && activeState != null && activeState.mounted) {
      activeState.updatePayload(payload);
      return;
    }

    _removeEntryImmediately();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _ToastCapsuleOverlay(
        key: _overlayKey,
        initialPayload: payload,
        onRemoved: () {
          if (_activeEntry == entry) {
            _activeEntry?.remove();
            _activeEntry = null;
          }
        },
      ),
    );
    _activeEntry = entry;
    overlay.insert(entry);
  }
}

class _ToastPayload {
  const _ToastPayload({
    required this.id,
    required this.message,
    required this.tone,
    required this.palette,
    required this.duration,
    required this.loading,
    this.icon,
    this.accentColor,
    this.swatchColor,
    this.bottomOffset = 0,
    this.actionLabel,
    this.onAction,
  });

  final int id;
  final String message;
  final AppToastTone tone;
  final ReaderThemeColors palette;
  final Duration duration;
  final bool loading;
  final IconData? icon;
  final Color? accentColor;
  final Color? swatchColor;
  final double bottomOffset;
  final String? actionLabel;
  final VoidCallback? onAction;

  bool get hasAction => actionLabel != null && onAction != null;
}

class _ToastCapsuleOverlay extends StatefulWidget {
  const _ToastCapsuleOverlay({
    super.key,
    required this.initialPayload,
    required this.onRemoved,
  });

  final _ToastPayload initialPayload;
  final VoidCallback onRemoved;

  @override
  State<_ToastCapsuleOverlay> createState() => _ToastCapsuleOverlayState();
}

class _ToastCapsuleOverlayState extends State<_ToastCapsuleOverlay>
    with TickerProviderStateMixin {
  static const _enterSpring = SpringDescription(
    mass: 1.0,
    stiffness: 430.0,
    damping: 25.0,
  );
  static const _pulseSpring = SpringDescription(
    mass: 1.0,
    stiffness: 520.0,
    damping: 22.0,
  );

  late _ToastPayload _payload;
  late final AnimationController _entryController;
  late final AnimationController _pulseController;
  late final AnimationController _dragController;
  late final AnimationController _shakeController;
  late final AnimationController _countdownController;
  Timer? _dismissTimer;
  bool _dismissing = false;
  bool _actionTriggered = false;

  @override
  void initState() {
    super.initState();
    _payload = widget.initialPayload;
    _entryController = AnimationController.unbounded(vsync: this, value: 0.0);
    _pulseController = AnimationController.unbounded(vsync: this, value: 0.0);
    _dragController = AnimationController.unbounded(vsync: this, value: 0.0);
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    );
    _countdownController = AnimationController(
      vsync: this,
      duration: _payload.duration,
      value: 1.0,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _animateIn();
      _triggerToneFeedback(_payload);
    });
    _scheduleDismiss();
  }

  void _triggerToneFeedback(_ToastPayload payload) {
    if (!mounted || MediaQuery.disableAnimationsOf(context)) return;
    if (payload.tone == AppToastTone.error && !payload.loading) {
      HapticFeedback.lightImpact();
      _shakeController.forward(from: 0.0);
    }
  }

  void _animateIn() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _entryController.value = 1.0;
      return;
    }
    _entryController.animateWith(
      SpringSimulation(_enterSpring, _entryController.value, 1.0, 0.0),
    );
  }

  void updatePayload(_ToastPayload next) {
    if (!mounted) return;
    _dismissTimer?.cancel();
    final wasDismissing = _dismissing;
    _dismissing = false;
    _actionTriggered = false;
    _dragController.value = 0.0;
    setState(() => _payload = next);
    _scheduleDismiss();
    _triggerToneFeedback(next);

    if (MediaQuery.disableAnimationsOf(context)) {
      _entryController.value = 1.0;
      _pulseController.value = 0.0;
      return;
    }
    if (wasDismissing || _entryController.value < 0.85) {
      _entryController.animateWith(
        SpringSimulation(_enterSpring, _entryController.value, 1.0, 0.0),
      );
    } else {
      // Subtle buoyant pop to acknowledge in-place morph.
      _pulseController.value = 1.0;
      _pulseController.animateWith(
        SpringSimulation(_pulseSpring, 1.0, 0.0, 0.0),
      );
    }
  }

  void _scheduleDismiss() {
    _dismissTimer?.cancel();
    _countdownController.stop();
    if (_payload.hasAction && !_payload.loading) {
      _countdownController.duration = _payload.duration;
      _countdownController.reverse(from: 1.0);
    } else {
      _countdownController.value = 0.0;
    }
    _dismissTimer = Timer(_payload.duration, dismiss);
  }

  void _handleActionTap() {
    if (_actionTriggered || _dismissing) return;
    final callback = _payload.onAction;
    if (callback == null) return;
    _actionTriggered = true;
    HapticFeedback.selectionClick();
    callback();
    unawaited(dismiss());
  }

  Future<void> dismiss() async {
    if (_dismissing || !mounted) return;
    _dismissing = true;
    _dismissTimer?.cancel();
    if (MediaQuery.disableAnimationsOf(context)) {
      widget.onRemoved();
      return;
    }
    await _entryController.animateTo(
      0.0,
      duration: const Duration(milliseconds: 190),
      curve: Curves.easeInCubic,
    );
    if (mounted && _dismissing) {
      widget.onRemoved();
    }
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    if (_payload.loading || _dismissing) return;
    final delta = details.primaryDelta ?? 0;
    _dragController.value = (_dragController.value + delta).clamp(-6.0, 48.0);
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    if (_payload.loading || _dismissing) return;
    final velocity = details.primaryVelocity ?? 0;
    if (_dragController.value > 18 || velocity > 240) {
      dismiss();
    } else {
      _dragController.animateWith(
        SpringSimulation(_pulseSpring, _dragController.value, 0.0, 0.0),
      );
    }
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    _entryController.dispose();
    _pulseController.dispose();
    _dragController.dispose();
    _shakeController.dispose();
    _countdownController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final bottomReserve =
        math.max(mq.viewInsets.bottom, mq.viewPadding.bottom) +
        20.0 +
        (mq.viewInsets.bottom > 20 ? 0.0 : _payload.bottomOffset);
    final maxWidth = math.max(180.0, math.min(mq.size.width - 32.0, 360.0));
    final reduced = mq.disableAnimations;

    final palette = _payload.palette;
    final isDarkPaper = AppOverlayTheme.isDark(palette);
    final isOledBlack = palette.background.computeLuminance() < 0.01;
    final isPureWhite = palette.background.computeLuminance() > 0.98;
    final isChromaticLight =
        !isDarkPaper && !isPureWhite && palette.background.computeLuminance() < 0.90;

    // Follow the active book / app reading theme seamlessly across all 6
    // concrete themes (light, warm, sage, dark, midnight, black) with
    // harmonized chromatic elevation, tinted rims, and color-matched shadows.
    final Color bgTop;
    final Color bgBottom;
    final Color rimColor;
    final Color textColor;
    final Color shadowBase;
    final double shadowWideAlpha;
    final double shadowTightAlpha;
    if (isOledBlack) {
      bgTop = Color.alphaBlend(
        palette.text.withValues(alpha: 0.095),
        palette.headerBg,
      );
      bgBottom = Color.alphaBlend(
        palette.text.withValues(alpha: 0.045),
        palette.headerBg,
      );
      rimColor = Color.lerp(palette.border, palette.text, 0.22)!;
      textColor = palette.text;
      shadowBase = Colors.black;
      shadowWideAlpha = 0.58;
      shadowTightAlpha = 0.38;
    } else if (isDarkPaper) {
      bgTop = Color.alphaBlend(
        palette.text.withValues(alpha: 0.095),
        palette.headerBg,
      );
      bgBottom = Color.alphaBlend(
        palette.text.withValues(alpha: 0.035),
        palette.headerBg,
      );
      rimColor = Color.lerp(palette.border, palette.text, 0.17)!;
      textColor = palette.text;
      shadowBase = Colors.black;
      shadowWideAlpha = 0.44;
      shadowTightAlpha = 0.26;
    } else if (isPureWhite) {
      bgTop = const Color(0xFFFFFFFF);
      bgBottom = const Color(0xFFFAF8F5);
      rimColor = palette.border;
      textColor = palette.text;
      shadowBase = palette.text;
      shadowWideAlpha = 0.13;
      shadowTightAlpha = 0.06;
    } else if (isChromaticLight) {
      bgTop = Color.alphaBlend(
        Colors.white.withValues(alpha: 0.56),
        palette.background,
      );
      bgBottom = Color.alphaBlend(
        Colors.white.withValues(alpha: 0.16),
        palette.headerBg,
      );
      rimColor = Color.alphaBlend(
        palette.text.withValues(alpha: 0.10),
        palette.border,
      );
      textColor = palette.text;
      shadowBase = palette.text;
      shadowWideAlpha = 0.14;
      shadowTightAlpha = 0.065;
    } else {
      bgTop = Color.alphaBlend(
        Colors.white.withValues(alpha: 0.78),
        palette.headerBg,
      );
      bgBottom = Color.alphaBlend(
        Colors.white.withValues(alpha: 0.36),
        palette.headerBg,
      );
      rimColor = Color.alphaBlend(
        palette.text.withValues(alpha: 0.06),
        palette.border,
      );
      textColor = palette.text;
      shadowBase = palette.text;
      shadowWideAlpha = 0.14;
      shadowTightAlpha = 0.065;
    }

    final Color badgeAccent =
        _payload.swatchColor ??
        _payload.accentColor ??
        switch (_payload.tone) {
          AppToastTone.info => palette.accent,
          AppToastTone.success =>
            isDarkPaper ? const Color(0xFF82C99A) : AppTheme.success,
          AppToastTone.error =>
            isDarkPaper
                ? const Color(0xFFF08A8A)
                : AppOverlayTheme.danger(palette),
        };
    final IconData iconData =
        _payload.icon ??
        switch (_payload.tone) {
          AppToastTone.info => Icons.info_outline_rounded,
          AppToastTone.success => Icons.check_rounded,
          AppToastTone.error => Icons.priority_high_rounded,
        };
    final scaledLength =
        _payload.message.length * mq.textScaler.scale(1.0).clamp(1.0, 2.0);
    final isCompactPill =
        !_payload.message.contains('\n') &&
        scaledLength <= (_payload.hasAction ? 14.0 : 20.0);
    final borderRadius = BorderRadius.circular(isCompactPill ? 999 : 20);

    return AnimatedPositioned(
      duration: reduced ? Duration.zero : AppMotion.fast,
      curve: AppMotion.controlCurve,
      left: 16,
      right: 16,
      bottom: bottomReserve,
      child: IgnorePointer(
        ignoring: false,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: Listenable.merge([
                _entryController,
                _pulseController,
                _dragController,
                _shakeController,
              ]),
              builder: (context, child) {
                final entry = _entryController.value;
                final clampedOpacity = (entry / 0.55).clamp(0.0, 1.0);
                final scale =
                    (0.88 + 0.12 * entry) +
                    0.038 * _pulseController.value.clamp(-0.2, 1.0);
                final dy = (1.0 - entry) * 20.0 + _dragController.value;
                final st = _shakeController.value;
                final shakeDx = _shakeController.isAnimating
                    ? math.sin(st * math.pi * 5) * 6.5 * (1.0 - st)
                    : 0.0;
                return Opacity(
                  opacity: clampedOpacity,
                  child: Transform.translate(
                    offset: Offset(shakeDx, dy),
                    child: Transform.scale(
                      scale: scale.clamp(0.82, 1.08),
                      alignment: Alignment.bottomCenter,
                      child: child,
                    ),
                  ),
                );
              },
              child: Semantics(
                liveRegion: true,
                label: _payload.message,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _payload.loading ? null : dismiss,
                  onVerticalDragUpdate: _onVerticalDragUpdate,
                  onVerticalDragEnd: _onVerticalDragEnd,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: 42,
                      maxWidth: maxWidth,
                    ),
                    child: AnimatedContainer(
                      key: const ValueKey('app-toast-surface'),
                      duration: reduced ? Duration.zero : AppMotion.fast,
                      curve: AppMotion.controlCurve,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [bgTop, bgBottom],
                        ),
                        borderRadius: borderRadius,
                        border: Border.all(color: rimColor, width: 0.9),
                        boxShadow: [
                          BoxShadow(
                            color: shadowBase.withValues(
                              alpha: shadowWideAlpha,
                            ),
                            blurRadius: 22,
                            spreadRadius: -3,
                            offset: const Offset(0, 8),
                          ),
                          BoxShadow(
                            color: shadowBase.withValues(
                              alpha: shadowTightAlpha,
                            ),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: borderRadius,
                        child: Stack(
                          fit: StackFit.loose,
                          children: [
                            AnimatedSize(
                              duration: reduced ? Duration.zero : AppMotion.normal,
                              curve: AppMotion.controlCurve,
                              alignment: Alignment.center,
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  11,
                                  isCompactPill ? 9 : 11,
                                  _payload.hasAction ? 9 : 16,
                                  isCompactPill ? 9 : 11,
                                ),
                                child: AnimatedSwitcher(
                                  duration: reduced
                                      ? Duration.zero
                                      : const Duration(milliseconds: 190),
                                  switchInCurve: AppMotion.controlCurve,
                                  switchOutCurve: Curves.easeInCubic,
                                  transitionBuilder: (child, animation) =>
                                      FadeTransition(
                                        opacity: animation,
                                        child: SlideTransition(
                                          position: Tween<Offset>(
                                            begin: const Offset(0, 0.14),
                                            end: Offset.zero,
                                          ).animate(animation),
                                          child: child,
                                        ),
                                      ),
                                  child: Row(
                                    key: ValueKey<int>(_payload.id),
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _ToastBadge(
                                        loading: _payload.loading,
                                        swatchColor: _payload.swatchColor,
                                        accent: badgeAccent,
                                        icon: iconData,
                                        isDark: isDarkPaper,
                                      ),
                                      const SizedBox(width: 9),
                                      Flexible(
                                        child: Text(
                                          _payload.message,
                                          maxLines: 3,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: textColor,
                                            fontSize: 13.5,
                                            height: 1.38,
                                            fontWeight: FontWeight.w500,
                                            letterSpacing: 0.15,
                                            decoration: TextDecoration.none,
                                          ),
                                        ),
                                      ),
                                      if (_payload.hasAction) ...[
                                        const SizedBox(width: 8),
                                        Semantics(
                                          button: true,
                                          label: _payload.actionLabel!,
                                          child: PressableScale(
                                            pressedScale: 0.92,
                                            child: GestureDetector(
                                              behavior: HitTestBehavior.opaque,
                                              onTap: _handleActionTap,
                                              child: ConstrainedBox(
                                                constraints:
                                                    const BoxConstraints(
                                                      minWidth: 44,
                                                      minHeight: 36,
                                                    ),
                                                child: Center(
                                                  widthFactor: 1.0,
                                                  heightFactor: 1.0,
                                                  child: Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 12,
                                                          vertical: 6,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color: palette.accent
                                                          .withValues(
                                                            alpha: isDarkPaper
                                                                ? 0.22
                                                                : 0.13,
                                                          ),
                                                      border: Border.all(
                                                        color: palette.accent
                                                            .withValues(
                                                              alpha: isDarkPaper
                                                                  ? 0.34
                                                                  : 0.24,
                                                            ),
                                                        width: 0.75,
                                                      ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            999,
                                                          ),
                                                    ),
                                                    child: Text(
                                                      _payload.actionLabel!,
                                                      style: TextStyle(
                                                        color: palette.accent,
                                                        fontSize: 12.5,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        height: 1.2,
                                                        decoration:
                                                            TextDecoration.none,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            if (_payload.hasAction && !reduced)
                              Positioned(
                                left: isCompactPill ? 24 : 18,
                                right: isCompactPill ? 24 : 18,
                                bottom: 1.5,
                                height: 2.0,
                                child: AnimatedBuilder(
                                  animation: _countdownController,
                                  builder: (context, _) => Align(
                                    alignment: Alignment.centerLeft,
                                    child: FractionallySizedBox(
                                      widthFactor: _countdownController.value
                                          .clamp(0.0, 1.0),
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: palette.accent.withValues(
                                            alpha: isDarkPaper ? 0.65 : 0.48,
                                          ),
                                          borderRadius:
                                              BorderRadius.circular(999),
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
            ),
          ),
        ),
      ),
    );
  }
}

class _ToastBadge extends StatelessWidget {
  const _ToastBadge({
    required this.loading,
    required this.swatchColor,
    required this.accent,
    required this.icon,
    required this.isDark,
  });

  final bool loading;
  final Color? swatchColor;
  final Color accent;
  final IconData icon;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return SizedBox.square(
        dimension: 22,
        child: Center(
          child: SizedBox.square(
            dimension: 15,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: accent,
            ),
          ),
        ),
      );
    }

    if (swatchColor != null) {
      return Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: swatchColor!.withValues(alpha: isDark ? 0.24 : 0.18),
        ),
        child: Center(
          child: Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: swatchColor,
              border: isDark
                  ? null
                  : Border.all(
                      color: swatchColor!.withValues(alpha: 0.45),
                      width: 0.6,
                    ),
              boxShadow: [
                BoxShadow(
                  color: swatchColor!.withValues(alpha: isDark ? 0.55 : 0.35),
                  blurRadius: 5,
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: accent.withValues(alpha: isDark ? 0.19 : 0.13),
      ),
      child: Center(child: Icon(icon, size: 14.5, color: accent)),
    );
  }
}
