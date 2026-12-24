import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Bedtime screen orientation lock choices bridged to Android's Activity window.
enum ReaderOrientationLock {
  auto('跟随系统', 'auto'),
  portrait('锁定竖屏', 'portrait'),
  landscape('锁定横屏', 'landscape');

  const ReaderOrientationLock(this.label, this.wireName);

  final String label;
  final String wireName;

  /// Maps a wire string (e.g. `'portrait'`, `'landscape'`, `'auto'`) to a
  /// [ReaderOrientationLock], defaulting cleanly to [ReaderOrientationLock.auto].
  static ReaderOrientationLock fromWireName(String? wireName) =>
      switch (wireName) {
        'portrait' => ReaderOrientationLock.portrait,
        'landscape' => ReaderOrientationLock.landscape,
        _ => ReaderOrientationLock.auto,
      };
}

/// Keeps the paper edge-to-edge while independently controlling status icons.
/// Physical cutout metrics do not change when the IME or reader menus appear.
class ReaderWindowController extends ChangeNotifier
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('com.readvibe.app/reader_window');
  static Future<void> _commands = Future<void>.value();
  static final Set<Object> _secureTokens = <Object>{};
  static final Set<Object> _keepScreenOnTokens = <Object>{};
  static final Map<Object, ReaderOrientationLock> _orientationLocks =
      <Object, ReaderOrientationLock>{};

  /// Currently resolved orientation lock across all active owners.
  static ReaderOrientationLock get activeOrientationLock =>
      _orientationLocks.isEmpty
      ? ReaderOrientationLock.auto
      : _orientationLocks.values.last;

  @visibleForTesting
  static void resetForTesting() {
    _commands = Future<void>.value();
    _secureTokens.clear();
    _keepScreenOnTokens.clear();
    _orientationLocks.clear();
  }
  EdgeInsets? _cutout;
  EdgeInsets? _bars;
  bool _visible = true;
  bool _disposed = false;
  bool _refreshing = false;
  bool _refreshAgain = false;
  bool _keyboardVisible = false;
  Timer? _restoreTimer;

  /// Where the page's text may go. Both sides take the wider of the two side
  /// insets, a camera or a navigation bar on one side in landscape among
  /// them, so the text stays centred on the screen.
  EdgeInsets contentInsets(EdgeInsets fallback) {
    final side = [
      _cutout?.left ?? fallback.left,
      _cutout?.right ?? fallback.right,
      _bars?.left ?? 0.0,
      _bars?.right ?? 0.0,
    ].reduce(math.max);
    return EdgeInsets.fromLTRB(
      side,
      _cutout?.top ?? fallback.top,
      side,
      (_bars?.bottom ?? fallback.bottom).clamp(
        _cutout?.bottom ?? 0,
        double.infinity,
      ),
    );
  }

  EdgeInsets chromeInsets(EdgeInsets fallback) => _bars ?? fallback;

  Future<void> initialize() async {
    WidgetsBinding.instance.addObserver(this);
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    } on Object catch (error) {
      debugPrint('Edge-to-edge initialization failed: $error');
    }
    if (_disposed) return;
    await showChrome(true);
    await _refreshMetrics();
  }

  Future<void> showChrome(bool visible) {
    if (_disposed) return Future<void>.value();
    _visible = visible;
    return _enqueueChrome(visible);
  }

  static Future<void> _enqueueChrome(bool visible) {
    // Serial across routes too: an old reader's restoration cannot arrive
    // after a new reader has already hidden its chrome.
    return _enqueueCommand('setChrome', {'visible': visible});
  }

  /// Controls Android FLAG_SECURE using caller-owned tokens so overlapping
  /// private routes (shelf + open private book) never clear each other's lock.
  static Future<void> setSecure(Object token, bool enabled) {
    final wasEnabled = _secureTokens.isNotEmpty;
    if (enabled) {
      _secureTokens.add(token);
    } else {
      _secureTokens.remove(token);
    }
    final isEnabled = _secureTokens.isNotEmpty;
    if (wasEnabled == isEnabled) return Future<void>.value();
    return _enqueueCommand('setSecure', {'enabled': isEnabled});
  }

  /// Controls Android FLAG_KEEP_SCREEN_ON using caller-owned tokens.
  static Future<void> setKeepScreenOn(Object token, bool enabled) {
    final wasEnabled = _keepScreenOnTokens.isNotEmpty;
    if (enabled) {
      _keepScreenOnTokens.add(token);
    } else {
      _keepScreenOnTokens.remove(token);
    }
    final isEnabled = _keepScreenOnTokens.isNotEmpty;
    if (wasEnabled == isEnabled) return Future<void>.value();
    return _enqueueCommand('setKeepScreenOn', {'enabled': isEnabled});
  }

  /// Controls Android bedtime orientation lock using caller-owned tokens so
  /// overlapping routes never clobber each other's lock.
  ///
  /// Passing [ReaderOrientationLock.auto] releases [owner]'s lock and falls
  /// back to the next most recent active owner, restoring `auto` when the last
  /// owner releases.
  static Future<void> setOrientationLock(
    Object owner,
    ReaderOrientationLock mode,
  ) {
    final previous = activeOrientationLock;
    if (mode == ReaderOrientationLock.auto) {
      _orientationLocks.remove(owner);
    } else if (_orientationLocks[owner] != mode) {
      _orientationLocks.remove(owner);
      _orientationLocks[owner] = mode;
    }
    final next = activeOrientationLock;
    if (previous == next) return Future<void>.value();
    return _enqueueCommand('setOrientationLock', {'mode': next.wireName});
  }

  static Future<void> _enqueueCommand(
    String method,
    Map<String, Object?> arguments,
  ) {
    return _commands = _commands.then((_) async {
      try {
        await _channel.invokeMethod<void>(method, arguments);
      } on MissingPluginException {
        // Non-Android hosts retain Flutter's default surface behavior.
      } on Object catch (error) {
        debugPrint('Reader window $method failed: $error');
      }
    });
  }

  Future<void> _refreshMetrics() async {
    if (_disposed) return;
    if (_refreshing) {
      _refreshAgain = true;
      return;
    }
    _refreshing = true;
    try {
      do {
        _refreshAgain = false;
        final metrics = await _channel.invokeMapMethod<String, dynamic>(
          'metrics',
        );
        if (_disposed || metrics == null) return;
        final cutout = _insets(metrics['cutout']);
        final bars = _insets(metrics['bars']);
        if (cutout != _cutout || bars != _bars) {
          _cutout = cutout;
          _bars = bars;
          notifyListeners();
        }
      } while (_refreshAgain && !_disposed);
    } on MissingPluginException {
      // MediaQuery remains the safe fallback when native metrics are absent.
    } on Object catch (error) {
      debugPrint('Reader window metrics failed: $error');
    } finally {
      _refreshing = false;
    }
  }

  static EdgeInsets? _insets(Object? raw) {
    if (raw is! List || raw.length != 4) return null;
    final values = raw.whereType<num>().map((v) => v.toDouble()).toList();
    if (values.length != 4 || values.any((v) => !v.isFinite || v < 0)) {
      return null;
    }
    return EdgeInsets.fromLTRB(values[0], values[1], values[2], values[3]);
  }

  @override
  void didChangeMetrics() {
    unawaited(_refreshMetrics());
    final views = WidgetsBinding.instance.platformDispatcher.views;
    final keyboard = views.any((view) => view.viewInsets.bottom > 0);
    if (_keyboardVisible && !keyboard) _scheduleRestore();
    _keyboardVisible = keyboard;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshMetrics());
      _scheduleRestore();
    } else {
      _restoreTimer?.cancel();
    }
  }

  void _scheduleRestore() {
    _restoreTimer?.cancel();
    // Android temporarily owns overlays during IME dismissal. The latest
    // requested chrome state wins, including a modal opened in the meantime.
    _restoreTimer = Timer(const Duration(milliseconds: 1100), () {
      if (!_disposed) unawaited(showChrome(_visible));
    });
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _restoreTimer?.cancel();
    unawaited(_enqueueChrome(true));
    super.dispose();
  }
}
