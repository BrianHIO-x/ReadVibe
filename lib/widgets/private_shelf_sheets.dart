import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../services/private_shelf_lock.dart';
import '../theme/app_motion.dart';
import '../theme/app_overlay_theme.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import 'app_choice_pill.dart';
import 'app_micro_interactions.dart';
import 'app_sheet.dart';
import 'app_switch.dart';
import 'app_toast.dart';
import 'pressable_scale.dart';

enum PrivateShelfUnlock { unlocked, cancelled, cleared }

enum _PinOutcome { unlocked, forgot }

/// Asks for a new six-digit PIN twice and saves it.
Future<bool> showPrivateShelfPinSetup(
  BuildContext context, {
  required PrivateShelfLock lock,
  required ReaderThemeColors colors,
  String title = '设置隐私书架密码',
}) async {
  final saved = await showAppSheet<bool>(
    context: context,
    colors: colors,
    builder: (_) => _PinSheet(lock: lock, colors: colors, title: title),
  );
  return saved == true;
}

/// Verifies the reader before a private shelf action.
///
/// The default biometric is tried first through the system prompt, and the
/// PIN pad follows when it is declined or fails. A forgotten PIN is reset
/// through that same biometric. Without one, [onClearShelf] is the only way
/// back, and the caller decides what clearing involves.
Future<PrivateShelfUnlock> unlockPrivateShelf(
  BuildContext context, {
  required PrivateShelfLock lock,
  required ReaderThemeColors colors,
  required String purpose,
  required Future<bool> Function() onClearShelf,
}) async {
  final config = await lock.load();
  if (!config.configured) return PrivateShelfUnlock.cancelled;
  final kind = config.unlockBiometric;
  PrivateShelfBiometric? usable;
  String? notice;
  if (kind != null) {
    final support = await lock.biometricSupport();
    if (support.canUse(kind)) {
      usable = kind;
      final outcome = await lock.authenticate(kind, purpose: purpose);
      if (outcome == BiometricOutcome.success) {
        return PrivateShelfUnlock.unlocked;
      }
      notice = biometricNotice(kind, outcome);
    } else {
      notice = '${kind.label}验证暂时不可用，请输入密码';
    }
  }
  if (!context.mounted) return PrivateShelfUnlock.cancelled;
  final result = await showAppSheet<_PinOutcome>(
    context: context,
    colors: colors,
    builder: (_) => _PinSheet(
      lock: lock,
      colors: colors,
      title: '输入隐私书架密码',
      verifying: true,
      purpose: purpose,
      biometric: usable,
      notice: notice,
    ),
  );
  switch (result) {
    case _PinOutcome.unlocked:
      return PrivateShelfUnlock.unlocked;
    case null:
      return PrivateShelfUnlock.cancelled;
    case _PinOutcome.forgot:
      if (!context.mounted) return PrivateShelfUnlock.cancelled;
      if (usable == null) {
        return await onClearShelf()
            ? PrivateShelfUnlock.cleared
            : PrivateShelfUnlock.cancelled;
      }
      final outcome = await lock.authenticate(
        usable,
        purpose: '验证后重新设置密码',
        fallbackLabel: '取消',
      );
      if (outcome != BiometricOutcome.success) {
        final message = biometricNotice(usable, outcome);
        if (message != null && context.mounted) {
          AppToast.error(context, message, colors: colors);
        }
        return PrivateShelfUnlock.cancelled;
      }
      if (!context.mounted) return PrivateShelfUnlock.cancelled;
      final saved = await showPrivateShelfPinSetup(
        context,
        lock: lock,
        colors: colors,
        title: '设置新密码',
      );
      return saved ? PrivateShelfUnlock.unlocked : PrivateShelfUnlock.cancelled;
  }
}

/// Lets the reader switch biometrics, pick the default, change the PIN or
/// turn the private shelf off. [onDisable] returns whether it went through.
Future<void> showPrivateShelfSettings(
  BuildContext context, {
  required PrivateShelfLock lock,
  required ReaderThemeColors colors,
  required Future<bool> Function() onDisable,
  bool justCreated = false,
}) => showAppSheet<void>(
  context: context,
  colors: colors,
  builder: (_) => _PrivateShelfSettingsSheet(
    lock: lock,
    colors: colors,
    onDisable: onDisable,
    justCreated: justCreated,
  ),
);

String? biometricNotice(
  PrivateShelfBiometric kind,
  BiometricOutcome outcome,
) => switch (outcome) {
  BiometricOutcome.success ||
  BiometricOutcome.cancelled ||
  BiometricOutcome.fallback => null,
  BiometricOutcome.lockout => '${kind.label}验证次数过多，请输入密码',
  BiometricOutcome.notEnrolled => '系统里还没有可用的${kind.label}，请输入密码',
  BiometricOutcome.unavailable ||
  BiometricOutcome.error => '${kind.label}验证没有完成，请输入密码',
};

IconData biometricIcon(PrivateShelfBiometric kind) => switch (kind) {
  PrivateShelfBiometric.fingerprint => Icons.fingerprint,
  PrivateShelfBiometric.face => Icons.face_outlined,
};

/// Modal wrapper around [PrivateShelfPinPad].
class _PinSheet extends StatelessWidget {
  const _PinSheet({
    required this.lock,
    required this.colors,
    required this.title,
    this.verifying = false,
    this.purpose,
    this.biometric,
    this.notice,
  });

  final PrivateShelfLock lock;
  final ReaderThemeColors colors;
  final String title;
  final bool verifying;
  final String? purpose;
  final PrivateShelfBiometric? biometric;
  final String? notice;

  @override
  Widget build(BuildContext context) {
    return AppSheetSurface(
      colors: colors,
      // A landscape phone is shorter than the pad, so it scrolls there.
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.sm,
          AppSpacing.xl,
          AppSpacing.lg + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Align(
                  alignment: Alignment.topCenter,
                  child: AppSheetDragHandle(
                    colors: colors,
                    padding: const EdgeInsets.only(top: 4, bottom: 20),
                  ),
                ),
                Positioned(
                  right: -12,
                  bottom: 0,
                  child: IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: colors.secondary),
                  ),
                ),
              ],
            ),
            PrivateShelfPinPad(
              lock: lock,
              colors: colors,
              title: title,
              verifying: verifying,
              purpose: purpose,
              biometric: biometric,
              notice: notice,
              onUnlocked: () => Navigator.of(context).pop(_PinOutcome.unlocked),
              onCreated: () => Navigator.of(context).pop(true),
              onForgot: () => Navigator.of(context).pop(_PinOutcome.forgot),
            ),
          ],
        ),
      ),
    );
  }
}

/// Six-digit pad used both to create and to verify a PIN.
///
/// The pad draws its own keys so the system keyboard, and any input method
/// that learns from typing, never sees the PIN.
class PrivateShelfPinPad extends StatefulWidget {
  const PrivateShelfPinPad({
    super.key,
    required this.lock,
    required this.colors,
    required this.title,
    this.verifying = false,
    this.purpose,
    this.biometric,
    this.notice,
    this.busy = false,
    this.onUnlocked,
    this.onCreated,
    this.onForgot,
    this.onBiometricPressed,
  });

  final PrivateShelfLock lock;
  final ReaderThemeColors colors;
  final String title;
  final bool verifying;
  final String? purpose;
  final PrivateShelfBiometric? biometric;
  final String? notice;
  final bool busy;
  final VoidCallback? onUnlocked;
  final VoidCallback? onCreated;
  final VoidCallback? onForgot;
  final Future<void> Function()? onBiometricPressed;

  @override
  State<PrivateShelfPinPad> createState() => _PrivateShelfPinPadState();
}

class _PrivateShelfPinPadState extends State<PrivateShelfPinPad>
    with TickerProviderStateMixin {
  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  late final AnimationController _successWave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );
  String _digits = '';
  String? _firstEntry;
  String? _message;
  bool _error = false;
  bool _errorFlash = false;
  bool _success = false;
  bool _busy = false;
  DateTime? _lockedUntil;
  Timer? _ticker;
  Timer? _errorFlashTimer;

  @override
  void initState() {
    super.initState();
    _message = widget.notice;
    _error = widget.notice != null;
    if (widget.verifying) unawaited(_restoreLockout());
  }

  @override
  void didUpdateWidget(covariant PrivateShelfPinPad oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.notice != oldWidget.notice && widget.notice != null) {
      _message = widget.notice;
      _error = true;
    }
    if (widget.verifying != oldWidget.verifying) {
      _digits = '';
      _firstEntry = null;
      _message = widget.notice;
      _error = widget.notice != null;
      if (widget.verifying) unawaited(_restoreLockout());
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _errorFlashTimer?.cancel();
    _shake.dispose();
    _successWave.dispose();
    super.dispose();
  }

  Future<void> _restoreLockout() async {
    final until = await widget.lock.lockedUntil();
    if (until != null && mounted) _startLockout(until);
  }

  void _startLockout(DateTime until) {
    _ticker?.cancel();
    setState(() => _lockedUntil = until);
    _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (!DateTime.now().isBefore(until)) {
        timer.cancel();
        setState(() {
          _lockedUntil = null;
          _message = null;
          _error = false;
        });
      } else {
        setState(() {});
      }
    });
  }

  bool get _locked => _lockedUntil != null;
  bool get _effectiveBusy => _busy || widget.busy;

  void _press(int digit) {
    if (_effectiveBusy ||
        _locked ||
        _success ||
        _digits.length >= PrivateShelfLock.pinLength) {
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _digits += '$digit';
      if (_digits.length == 1 && _error) {
        _message = null;
        _error = false;
        _errorFlash = false;
      }
    });
    if (_digits.length == PrivateShelfLock.pinLength) {
      unawaited(_complete(_digits));
    }
  }

  void _backspace() {
    if (_effectiveBusy || _locked || _success || _digits.isEmpty) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() => _digits = _digits.substring(0, _digits.length - 1));
  }

  Future<void> _playSuccessWave(String label) async {
    if (!mounted) return;
    unawaited(HapticFeedback.mediumImpact());
    setState(() {
      _success = true;
      _error = false;
      _errorFlash = false;
      _message = label;
    });
    if (!MediaQuery.disableAnimationsOf(context)) {
      await _successWave.forward(from: 0.0);
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
  }

  Future<void> _complete(String pin) async {
    setState(() => _busy = true);
    // Let the last dot fill before the pad clears or closes.
    await Future<void>.delayed(const Duration(milliseconds: 110));
    if (!mounted) return;
    if (!widget.verifying) {
      await _completeCreation(pin);
      return;
    }
    final PinCheck check;
    try {
      check = await widget.lock.verifyPin(pin);
    } on Object catch (error) {
      debugPrint('Failed to verify private shelf PIN: $error');
      _reject('验证失败，请稍后重试');
      return;
    }
    if (!mounted) return;
    if (check.accepted) {
      await _playSuccessWave('验证通过');
      if (!mounted) return;
      _digits = '';
      _busy = false;
      widget.onUnlocked?.call();
      return;
    }
    final until = check.lockedUntil;
    if (until != null) {
      _reject(null);
      _startLockout(until);
    } else {
      _reject('密码错误 · 剩余 ${check.remaining} 次机会');
    }
  }

  Future<void> _completeCreation(String pin) async {
    final first = _firstEntry;
    if (first == null) {
      unawaited(HapticFeedback.lightImpact());
      setState(() {
        _firstEntry = pin;
        _digits = '';
        _busy = false;
      });
      return;
    }
    if (first != pin) {
      _firstEntry = null;
      _reject('两次输入的密码不一致');
      return;
    }
    try {
      await widget.lock.setPin(pin);
      if (mounted) {
        await _playSuccessWave('密码已设置');
        if (!mounted) return;
        _digits = '';
        _firstEntry = null;
        _busy = false;
        widget.onCreated?.call();
      }
    } on Object catch (error) {
      debugPrint('Failed to save private shelf PIN: $error');
      _firstEntry = null;
      _reject('密码保存失败，请重新设置');
    }
  }

  void _reject(String? message) {
    if (!mounted) return;
    unawaited(HapticFeedback.heavyImpact());
    _errorFlashTimer?.cancel();
    setState(() {
      _busy = false;
      _message = message;
      _error = true;
      _errorFlash = true;
    });
    _shake.forward(from: 0);
    _errorFlashTimer = Timer(const Duration(milliseconds: 280), () {
      if (!mounted) return;
      setState(() {
        _digits = '';
        _errorFlash = false;
      });
    });
  }

  Future<void> _useBiometric() async {
    if (_effectiveBusy) return;
    final custom = widget.onBiometricPressed;
    if (custom != null) {
      await custom();
      return;
    }
    final kind = widget.biometric;
    if (kind == null) return;
    setState(() => _busy = true);
    final outcome = await widget.lock.authenticate(
      kind,
      purpose: widget.purpose ?? '进入隐私书架',
    );
    if (!mounted) return;
    if (outcome == BiometricOutcome.success) {
      _busy = false;
      widget.onUnlocked?.call();
      return;
    }
    final notice = biometricNotice(kind, outcome);
    setState(() {
      _busy = false;
      if (notice != null) {
        _message = notice;
        _error = true;
      }
    });
  }

  String get _statusText {
    final until = _lockedUntil;
    if (until != null) {
      final seconds = math.max(1, until.difference(DateTime.now()).inSeconds);
      return seconds >= 60
          ? '请在 ${seconds ~/ 60} 分 ${seconds % 60} 秒后重试'
          : '请在 $seconds 秒后重试';
    }
    if (_message != null) return _message!;
    if (widget.verifying) return widget.purpose ?? '';
    return _firstEntry == null ? '请输入 6 位数字密码' : '请再输入一次，确认新密码';
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final dark = AppOverlayTheme.isDark(colors);
    final danger = AppOverlayTheme.danger(colors);
    final successColor = dark ? const Color(0xFF72CA92) : AppTheme.success;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final statusColor = _success
        ? successColor
        : (_error || _locked ? danger : colors.secondary);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedContainer(
          duration: reduced ? Duration.zero : AppMotion.normal,
          curve: AppMotion.controlCurve,
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: (_success
                    ? successColor
                    : (_errorFlash ? danger : colors.accent))
                .withValues(alpha: dark ? 0.18 : 0.12),
          ),
          child: Center(
            child: AnimatedPopIcon(
              active: _success,
              activeIcon: Icons.lock_open_rounded,
              inactiveIcon: Icons.lock_outline_rounded,
              activeColor: successColor,
              inactiveColor: _errorFlash ? danger : colors.accent,
              size: 26,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          widget.title,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: colors.text,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Center(
            child: AnimatedSwitcher(
              duration: reduced
                  ? Duration.zero
                  : const Duration(milliseconds: 210),
              switchInCurve: AppMotion.controlCurve,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.24),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: Text(
                _statusText,
                key: ValueKey<String>(
                  _locked ? 'locked' : '$_statusText-$_error-$_success',
                ),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  fontWeight: _success || _error ? FontWeight.w600 : FontWeight.w400,
                  color: statusColor,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AnimatedBuilder(
          animation: Listenable.merge([_shake, _successWave]),
          builder: (context, child) {
            final t = _shake.value;
            return Transform.translate(
              offset: Offset(
                math.sin(t * math.pi * 6) * 11 * (1 - t),
                0,
              ),
              child: _buildDots(colors, danger, successColor),
            );
          },
        ),
        const SizedBox(height: AppSpacing.xl),
        _buildKeypad(colors),
        if (widget.verifying && widget.onForgot != null)
          TextButton(
            onPressed: _effectiveBusy || _success ? null : widget.onForgot,
            child: const Text('忘记密码'),
          ),
      ],
    );
  }

  Widget _buildDots(
    ReaderThemeColors colors,
    Color danger,
    Color successColor,
  ) {
    final dark = AppOverlayTheme.isDark(colors);
    final oledBlack = colors.background.computeLuminance() < 0.01;
    final isChromaticLight =
        !dark && colors.background.computeLuminance() < 0.90;
    final slotSurface = oledBlack
        ? Color.alphaBlend(
            colors.text.withValues(alpha: 0.075),
            colors.headerBg,
          )
        : (dark
              ? Color.alphaBlend(
                  colors.text.withValues(alpha: 0.065),
                  colors.headerBg,
                )
              : (isChromaticLight
                    ? Color.alphaBlend(
                        Colors.white.withValues(alpha: 0.42),
                        colors.background,
                      )
                    : Color.alphaBlend(
                        colors.text.withValues(alpha: 0.03),
                        colors.headerBg,
                      )));
    final slotBorder = oledBlack
        ? Color.lerp(colors.border, colors.text, 0.20)!
        : (dark
              ? Color.lerp(colors.border, colors.text, 0.12)!
              : (isChromaticLight
                    ? Color.alphaBlend(
                        colors.text.withValues(alpha: 0.08),
                        colors.border,
                      )
                    : colors.border));

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 280.0;
        final slotMargin = maxW < 252 ? 3.5 : 5.0;
        final slotWidth =
            ((maxW - slotMargin * 2 * PrivateShelfLock.pinLength) /
                    PrivateShelfLock.pinLength)
                .clamp(28.0, 36.0);
        final slotHeight = (slotWidth * 1.18).clamp(36.0, 42.0);
        return Semantics(
          label: '已输入 ${_digits.length} 位，共 ${PrivateShelfLock.pinLength} 位',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < PrivateShelfLock.pinLength; i++)
                _PinSlotCapsule(
                  width: slotWidth,
                  height: slotHeight,
                  horizontalMargin: slotMargin,
                  filled: i < _digits.length,
                  active:
                      !_success && !_errorFlash && !_locked && i == _digits.length,
                  error: _errorFlash,
                  successProgress: _success
                      ? ((_successWave.value * 1.45) - i * 0.09).clamp(0.0, 1.0)
                      : 0.0,
                  accent: colors.accent,
                  danger: danger,
                  successColor: successColor,
                  borderColor: slotBorder,
                  surfaceColor: slotSurface,
                  isDark: dark,
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildKeypad(ReaderThemeColors colors) {
    final enabled = !_effectiveBusy && !_locked;
    final biometric = widget.biometric;
    final dark = AppOverlayTheme.isDark(colors);
    final oledBlack = colors.background.computeLuminance() < 0.01;
    final isChromaticLight =
        !dark && colors.background.computeLuminance() < 0.90;
    final isPureWhite = colors.background.computeLuminance() > 0.98;

    final Color keycapFill;
    final Color keycapRim;
    final Color keycapShadow;
    final double keycapShadowAlpha;
    if (oledBlack) {
      keycapFill = Color.alphaBlend(
        colors.text.withValues(alpha: 0.085),
        colors.headerBg,
      );
      keycapRim = Color.lerp(colors.border, colors.text, 0.22)!;
      keycapShadow = Colors.black;
      keycapShadowAlpha = 0.42;
    } else if (dark) {
      keycapFill = Color.alphaBlend(
        colors.text.withValues(alpha: 0.075),
        colors.headerBg,
      );
      keycapRim = Color.lerp(colors.border, colors.text, 0.16)!;
      keycapShadow = Colors.black;
      keycapShadowAlpha = 0.28;
    } else if (isChromaticLight) {
      keycapFill = Color.alphaBlend(
        Colors.white.withValues(alpha: 0.50),
        colors.background,
      );
      keycapRim = Color.alphaBlend(
        colors.text.withValues(alpha: 0.09),
        colors.border,
      );
      keycapShadow = colors.text;
      keycapShadowAlpha = 0.075;
    } else if (isPureWhite) {
      keycapFill = Color.alphaBlend(
        colors.text.withValues(alpha: 0.03),
        colors.headerBg,
      );
      keycapRim = colors.border.withValues(alpha: 0.88);
      keycapShadow = colors.text;
      keycapShadowAlpha = 0.055;
    } else {
      keycapFill = Color.alphaBlend(
        Colors.white.withValues(alpha: 0.68),
        colors.headerBg,
      );
      keycapRim = colors.border.withValues(alpha: 0.92);
      keycapShadow = colors.text;
      keycapShadowAlpha = 0.065;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final mq = MediaQuery.of(context);
        final maxW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 280.0;
        final gapX = maxW >= 256 ? 16.0 : 10.0;
        final keyWidth = ((maxW - gapX * 2) / 3).clamp(58.0, 76.0);
        final isShortViewport = mq.size.height < 660;
        final scaledDigit = mq.textScaler.scale(24.0);
        final keyHeight = math.max(
          isShortViewport ? 50.0 : 56.0,
          (scaledDigit + 18.0).clamp(50.0, 64.0),
        );
        final rowPadV = isShortViewport ? 3.0 : 4.5;
        final keyRadius = BorderRadius.circular(keyHeight / 2);

        Widget key({
          required Widget child,
          String? label,
          VoidCallback? onTap,
          bool elevatedCap = false,
        }) {
          final shape = RoundedRectangleBorder(
            borderRadius: keyRadius,
            side: elevatedCap
                ? BorderSide(color: keycapRim, width: 0.85)
                : BorderSide.none,
          );
          return Semantics(
            button: true,
            label: label,
            child: PressableScale(
              enabled: onTap != null,
              pressedScale: 0.91,
              pressedOpacity: 0.82,
              child: DecoratedBox(
                decoration: elevatedCap
                    ? BoxDecoration(
                        borderRadius: keyRadius,
                        boxShadow: [
                          BoxShadow(
                            color: keycapShadow.withValues(
                              alpha: keycapShadowAlpha,
                            ),
                            blurRadius: 7,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      )
                    : const BoxDecoration(),
                child: SizedBox(
                  width: keyWidth,
                  height: keyHeight,
                  child: Material(
                    color: elevatedCap ? keycapFill : Colors.transparent,
                    shape: shape,
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      customBorder: shape,
                      overlayColor: WidgetStateProperty.resolveWith(
                        (states) => states.contains(WidgetState.pressed)
                            ? colors.accent.withValues(
                                alpha: dark ? 0.18 : 0.12,
                              )
                            : Colors.transparent,
                      ),
                      onTap: onTap,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: child,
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

        Widget digit(int value) => key(
          label: '$value',
          elevatedCap: true,
          onTap: enabled ? () => _press(value) : null,
          child: Text(
            '$value',
            style: TextStyle(
              fontSize: 24,
              height: 1.1,
              fontWeight: FontWeight.w500,
              color: enabled ? colors.text : colors.secondary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        );

        Widget row(List<Widget> keys) => Padding(
          padding: EdgeInsets.symmetric(vertical: rowPadV),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < keys.length; i++) ...[
                if (i > 0) SizedBox(width: gapX),
                keys[i],
              ],
            ],
          ),
        );

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            row([digit(1), digit(2), digit(3)]),
            row([digit(4), digit(5), digit(6)]),
            row([digit(7), digit(8), digit(9)]),
            row([
              biometric == null
                  ? SizedBox(width: keyWidth, height: keyHeight)
                  : key(
                      label: '使用${biometric.label}验证',
                      onTap: _effectiveBusy ? null : _useBiometric,
                      child: Icon(
                        biometricIcon(biometric),
                        size: 26,
                        color: colors.accent,
                      ),
                    ),
              digit(0),
              key(
                label: '删除',
                onTap: enabled && _digits.isNotEmpty ? _backspace : null,
                child: Icon(
                  Icons.backspace_outlined,
                  size: 23,
                  color: enabled && _digits.isNotEmpty
                      ? colors.text
                      : colors.secondary.withValues(alpha: 0.55),
                ),
              ),
            ]),
          ],
        );
      },
    );
  }
}

/// Individual tactile OTP/PIN capsule slot with spring digit pop, active
/// focus highlight, red error wash, and staggered green success wave fill.
class _PinSlotCapsule extends StatefulWidget {
  const _PinSlotCapsule({
    required this.width,
    required this.height,
    required this.horizontalMargin,
    required this.filled,
    required this.active,
    required this.error,
    required this.successProgress,
    required this.accent,
    required this.danger,
    required this.successColor,
    required this.borderColor,
    required this.surfaceColor,
    required this.isDark,
  });

  final double width;
  final double height;
  final double horizontalMargin;
  final bool filled;
  final bool active;
  final bool error;
  final double successProgress;
  final Color accent;
  final Color danger;
  final Color successColor;
  final Color borderColor;
  final Color surfaceColor;
  final bool isDark;

  @override
  State<_PinSlotCapsule> createState() => _PinSlotCapsuleState();
}

class _PinSlotCapsuleState extends State<_PinSlotCapsule>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pop;

  @override
  void initState() {
    super.initState();
    _pop = AnimationController.unbounded(
      vsync: this,
      value: widget.filled ? 1.0 : 0.0,
    );
  }

  @override
  void didUpdateWidget(covariant _PinSlotCapsule oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filled != widget.filled) {
      final target = widget.filled ? 1.0 : 0.0;
      if (MediaQuery.disableAnimationsOf(context)) {
        _pop.value = target;
      } else {
        _pop.animateWith(
          SpringSimulation(
            widget.filled ? AppSpring.bouncy : AppSpring.snappy,
            _pop.value,
            target,
            widget.filled ? 3.2 : 0.0,
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.successProgress;
    final boxFill = s > 0.01
        ? Color.lerp(widget.surfaceColor, widget.successColor, s)!
        : (widget.error
              ? widget.danger.withValues(alpha: 0.14)
              : widget.surfaceColor);
    final boxBorder = s > 0.01
        ? Color.lerp(widget.accent, widget.successColor, s)!
        : (widget.error
              ? widget.danger
              : (widget.active
                    ? widget.accent
                    : (widget.filled
                          ? widget.accent.withValues(alpha: 0.55)
                          : widget.borderColor)));
    final waveScale = s > 0.01 ? 1.0 + math.sin(s * math.pi) * 0.12 : 1.0;

    return Transform.scale(
      scale: waveScale,
      child: AnimatedContainer(
        duration: AppMotion.quick,
        curve: AppMotion.controlCurve,
        width: widget.width,
        height: widget.height,
        margin: EdgeInsets.symmetric(horizontal: widget.horizontalMargin),
        decoration: BoxDecoration(
          color: boxFill,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: boxBorder,
            width: widget.active || widget.error || s > 0.01 ? 1.6 : 1.05,
          ),
          boxShadow: widget.active
              ? [
                  BoxShadow(
                    color: widget.accent.withValues(
                      alpha: widget.isDark ? 0.24 : 0.16,
                    ),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : const <BoxShadow>[],
        ),
        child: Center(
          child: AnimatedBuilder(
            animation: _pop,
            builder: (context, _) {
              final raw = _pop.value;
              final dotScale = raw.clamp(0.0, 1.35);
              if (dotScale <= 0.02 && s <= 0.01) {
                return const SizedBox.shrink();
              }
              final dotColor = s > 0.01
                  ? Color.lerp(widget.accent, Colors.white, s)!
                  : (widget.error ? widget.danger : widget.accent);
              return Transform.scale(
                scale: dotScale,
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: dotColor,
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

class _PrivateShelfSettingsSheet extends StatefulWidget {
  const _PrivateShelfSettingsSheet({
    required this.lock,
    required this.colors,
    required this.onDisable,
    required this.justCreated,
  });

  final PrivateShelfLock lock;
  final ReaderThemeColors colors;
  final Future<bool> Function() onDisable;
  final bool justCreated;

  @override
  State<_PrivateShelfSettingsSheet> createState() =>
      _PrivateShelfSettingsSheetState();
}

class _PrivateShelfSettingsSheetState
    extends State<_PrivateShelfSettingsSheet> {
  PrivateShelfConfig _config = const PrivateShelfConfig();
  BiometricSupport _support = const BiometricSupport();
  bool _loaded = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  Future<void> _reload() async {
    final results = await Future.wait<Object>([
      widget.lock.load(),
      widget.lock.biometricSupport(),
    ]);
    if (!mounted) return;
    setState(() {
      _config = results[0] as PrivateShelfConfig;
      _support = results[1] as BiometricSupport;
      _loaded = true;
    });
  }

  Future<void> _toggle(PrivateShelfBiometric kind, bool enable) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final enabled = Set<PrivateShelfBiometric>.of(_config.biometrics);
      if (enable) {
        // One successful check proves the sensor answers for this phone
        // before the shelf starts relying on it.
        final outcome = await widget.lock.authenticate(
          kind,
          purpose: '开启${kind.label}验证',
          fallbackLabel: '取消',
        );
        if (outcome != BiometricOutcome.success) {
          final message = switch (outcome) {
            BiometricOutcome.cancelled || BiometricOutcome.fallback => null,
            BiometricOutcome.lockout => '${kind.label}验证次数过多，请稍后再试',
            BiometricOutcome.notEnrolled => '请先在系统设置里录入${kind.label}',
            _ => '${kind.label}验证没有完成',
          };
          if (message != null && mounted) {
            AppToast.error(context, message, colors: widget.colors);
          }
          return;
        }
        enabled.add(kind);
      } else {
        enabled.remove(kind);
      }
      await widget.lock.saveBiometrics(
        enabled,
        enable && _config.biometrics.isEmpty ? kind : _config.unlockBiometric,
      );
      await _reload();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _chooseDefault(PrivateShelfBiometric kind) async {
    await widget.lock.saveBiometrics(_config.biometrics, kind);
    await _reload();
  }

  Future<void> _chooseLockDelay(PrivateShelfLockDelay delay) async {
    await widget.lock.saveLockDelay(delay);
    await _reload();
  }

  Future<void> _changePin() async {
    final saved = await showPrivateShelfPinSetup(
      context,
      lock: widget.lock,
      colors: widget.colors,
      title: '设置新密码',
    );
    if (saved && mounted) {
      AppToast.success(context, '密码已修改', colors: widget.colors);
    }
  }

  Future<void> _disable() async {
    if (await widget.onDisable() && mounted) Navigator.of(context).pop();
  }

  String _hint(PrivateShelfBiometric kind) {
    final label = kind.label;
    if (_support.status == BiometricStatus.unsupported) {
      return '需要 Android 10 或更高版本';
    }
    if (!_support.hasHardware(kind)) return '这台设备没有向应用开放$label验证';
    if (_config.biometrics.contains(kind)) {
      return _config.unlockBiometric == kind ? '解锁时默认使用' : '已开启';
    }
    return switch (_support.status) {
      BiometricStatus.ready => '开启前需要验证一次$label',
      BiometricStatus.notEnrolled => '请先在系统设置里录入$label',
      _ => '$label验证暂时不可用',
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final danger = AppOverlayTheme.danger(colors);
    final enabled = _config.biometrics;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: AppSheetSurface(
        colors: colors,
        child: SafeArea(
          top: false,
          bottom: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppSheetHeader(
                title: widget.justCreated ? '隐私书架已开启' : '隐私书架设置',
                subtitle: '除了 6 位数字密码，还可以开启指纹或人脸验证。',
              ),
              Divider(height: 1, color: colors.border),
              Flexible(
                child: AppScrollEdgeFade(
                  color: colors.headerBg,
                  fadeTop: true,
                  fadeBottom: true,
                  topHeight: 14,
                  bottomHeight: 14,
                  child: SingleChildScrollView(
                    padding: EdgeInsets.only(
                      top: AppSpacing.xs,
                      bottom: AppSpacing.lg + MediaQuery.paddingOf(context).bottom,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!_loaded)
                          const Padding(
                            padding: EdgeInsets.all(AppSpacing.xl),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else
                          Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final kind in PrivateShelfBiometric.values)
                        AppSwitchTile(
                          colors: colors,
                          secondary: Icon(biometricIcon(kind)),
                          title: Text('${kind.label}验证'),
                          subtitle: Text(_hint(kind)),
                          value: enabled.contains(kind),
                          onChanged:
                              !_busy &&
                                  (enabled.contains(kind) ||
                                      _support.canUse(kind))
                              ? (value) => _toggle(kind, value)
                              : null,
                        ),
                      if (enabled.length > 1)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '解锁时使用',
                                style: TextStyle(
                                  color: colors.text,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Wrap(
                                spacing: AppSpacing.sm,
                                children: [
                                  for (final kind
                                      in PrivateShelfBiometric.values)
                                    AppChoicePill(
                                      icon: biometricIcon(kind),
                                      label: kind.label,
                                      selected: _config.unlockBiometric == kind,
                                      colors: colors,
                                      onTap: () => _chooseDefault(kind),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '后台自动锁定',
                              style: TextStyle(
                                color: colors.text,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              '离开应用再返回时停留在原隐私页面，重新验证即可继续阅读。',
                              style: TextStyle(
                                color: colors.secondary,
                                fontSize: 12,
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.xs,
                              children: [
                                for (final delay
                                    in PrivateShelfLockDelay.values)
                                  AppChoicePill(
                                    label: delay.label,
                                    selected: _config.lockDelay == delay,
                                    enabled: !_busy,
                                    colors: colors,
                                    onTap: () => _chooseLockDelay(delay),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      ListTile(
                        leading: const Icon(Icons.password_rounded),
                        title: const Text('修改密码'),
                        onTap: _busy ? null : _changePin,
                      ),
                      ListTile(
                        leading: Icon(Icons.lock_open_rounded, color: danger),
                        title: Text('关闭隐私书架', style: TextStyle(color: danger)),
                        subtitle: const Text('书籍移回普通书架，并清除密码'),
                        onTap: _busy ? null : _disable,
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                        child: Text(
                          '按照安卓系统的规则，验证框接受哪种生物信息由系统决定。'
                          '手机同时向应用开放指纹和人脸时，两种方式都可能通过验证。',
                          style: TextStyle(
                            color: colors.secondary,
                            fontSize: 12,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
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
