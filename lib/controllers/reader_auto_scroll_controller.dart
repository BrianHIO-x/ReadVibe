import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../models/reader_settings.dart';

/// How auto-read advances the book surface.
enum AutoScrollMode {
  /// Smooth continuous vertical scroll (`chapter` / `continuous` modes).
  continuousScroll,

  /// Periodic automatic page turn (`simulation` mode).
  pagedTurn;

  static AutoScrollMode fromReadingMode(ReaderReadingMode mode) {
    return mode == ReaderReadingMode.simulation
        ? AutoScrollMode.pagedTurn
        : AutoScrollMode.continuousScroll;
  }
}

/// Hands-free Auto-Read / Auto-Scroll controller driven by a frame [Ticker].
///
/// - Speed ranges from `0.5×` to `3.0×` (default `1.0×`), mapped smoothly to
///   `24..144 logical px/s` for scrolling modes and `18s..4s` page-turn
///   intervals for simulation mode.
/// - Touch-to-pause halts motion immediately on pointer down (`pauseForTouch`)
///   and resumes automatically `900ms` after pointer lift (`resumeAfterTouch`).
class ReaderAutoScrollController extends ChangeNotifier {
  ReaderAutoScrollController({
    this._vsync,
    this._mode = AutoScrollMode.continuousScroll,
    double initialSpeed = defaultSpeed,
    this.touchResumeGrace = defaultTouchResumeGrace,
    this.onScrollDelta,
    this.onTurnNextPage,
  }) : _speed = clampSpeed(initialSpeed);

  static const double minSpeed = 0.5;
  static const double maxSpeed = 3.0;
  static const double defaultSpeed = 1.0;
  static const double defaultSpeedStep = 0.1;

  /// Base scroll velocity at `1.0×` (`0.5× -> 24 px/s`, `3.0× -> 144 px/s`).
  static const double basePixelsPerSecond = 48.0;

  /// Timed page-turn bounds for simulation mode (`0.5× -> 18s`, `3.0× -> 4s`).
  static const double slowestPageTurnSeconds = 18.0;
  static const double fastestPageTurnSeconds = 4.0;

  /// Grace period before resuming motion after the reader lifts their finger.
  static const Duration defaultTouchResumeGrace = Duration(milliseconds: 900);

  /// Caps single-frame delta so background pauses never jump the page.
  static const double _maxFrameDeltaSeconds = 0.1;

  final TickerProvider? _vsync;
  final Duration touchResumeGrace;

  /// Invoked each frame in [AutoScrollMode.continuousScroll] with logical dy.
  void Function(double dy)? onScrollDelta;

  /// Invoked when the dwell interval elapses in [AutoScrollMode.pagedTurn].
  VoidCallback? onTurnNextPage;

  Ticker? _ticker;
  Timer? _touchResumeTimer;
  Duration? _lastTickElapsed;

  AutoScrollMode _mode;
  double _speed;
  bool _isActive = false;
  bool _isPaused = false;
  bool _isTouchPaused = false;
  bool _disposed = false;
  double _pageTurnElapsedSeconds = 0.0;

  bool get isActive => _isActive;
  bool get isPaused => _isPaused;
  bool get isTouchPaused => _isTouchPaused;
  bool get isRunning => _isActive && !_isPaused && !_isTouchPaused && !_disposed;
  double get speed => _speed;
  AutoScrollMode get mode => _mode;

  bool get canDecreaseSpeed => _speed > minSpeed + 0.001;
  bool get canIncreaseSpeed => _speed < maxSpeed - 0.001;

  /// Logical pixels per second for scroll/chapter modes (`24..144 px/s`).
  double get pixelsPerSecond => pixelsPerSecondForSpeed(_speed);

  /// Dwell interval before turning to the next page in simulation mode (`18s..4s`).
  Duration get pageTurnInterval => pageTurnIntervalForSpeed(_speed);

  /// Progress (`0.0..1.0`) toward the next automatic page turn.
  double get pageTurnProgress {
    final intervalSeconds = pageTurnSecondsForSpeed(_speed);
    if (intervalSeconds <= 0) return 0.0;
    return (_pageTurnElapsedSeconds / intervalSeconds).clamp(0.0, 1.0);
  }

  /// Clamps any speed input safely into `[minSpeed, maxSpeed]`.
  static double clampSpeed(double value) {
    if (!value.isFinite) return defaultSpeed;
    return value.clamp(minSpeed, maxSpeed).toDouble();
  }

  /// Maps speed (`0.5..3.0`) linearly to `24..144 px/s`.
  static double pixelsPerSecondForSpeed(double speed) {
    return clampSpeed(speed) * basePixelsPerSecond;
  }

  /// Maps speed (`0.5..3.0`) inversely to `18.0..4.0` seconds (`1.0× -> 9.6s`).
  static double pageTurnSecondsForSpeed(double speed) {
    final s = clampSpeed(speed);
    // Exact hyperbola passing through (0.5, 18.0) and (3.0, 4.0): 8.4 / s + 1.2
    return (8.4 / s + 1.2)
        .clamp(fastestPageTurnSeconds, slowestPageTurnSeconds)
        .toDouble();
  }

  static Duration pageTurnIntervalForSpeed(double speed) {
    return Duration(
      milliseconds: (pageTurnSecondsForSpeed(speed) * 1000).round(),
    );
  }

  /// Starts an auto-read cruise session.
  void start({AutoScrollMode? mode, double? speed}) {
    if (_disposed) return;
    if (mode != null) _mode = mode;
    if (speed != null) _speed = clampSpeed(speed);
    _touchResumeTimer?.cancel();
    _touchResumeTimer = null;
    _isActive = true;
    _isPaused = false;
    _isTouchPaused = false;
    _pageTurnElapsedSeconds = 0.0;
    _lastTickElapsed = null;
    _syncTicker();
    notifyListeners();
  }

  /// Updates scroll vs. paged-turn mode on the fly (e.g., when reader mode changes).
  void setMode(AutoScrollMode mode) {
    if (_disposed || _mode == mode) return;
    _mode = mode;
    _pageTurnElapsedSeconds = 0.0;
    _lastTickElapsed = null;
    notifyListeners();
  }

  /// Updates speed cleanly within `[0.5, 3.0]`.
  void setSpeed(double value) {
    if (_disposed) return;
    final clamped = clampSpeed(value);
    if ((clamped - _speed).abs() < 1e-6) return;
    _speed = clamped;
    notifyListeners();
  }

  /// Steps speed up by [step] (default `0.1`), avoiding floating-point drift.
  void increaseSpeed({double step = defaultSpeedStep}) {
    final safeStep = step.isFinite && step > 0 ? step : defaultSpeedStep;
    final next = ((_speed + safeStep) * 100).round() / 100.0;
    setSpeed(next);
  }

  /// Steps speed down by [step] (default `0.1`), avoiding floating-point drift.
  void decreaseSpeed({double step = defaultSpeedStep}) {
    final safeStep = step.isFinite && step > 0 ? step : defaultSpeedStep;
    final next = ((_speed - safeStep) * 100).round() / 100.0;
    setSpeed(next);
  }

  /// Manually pauses auto-read while keeping the floating dock open.
  void pause() {
    if (_disposed || !_isActive || _isPaused) return;
    _touchResumeTimer?.cancel();
    _touchResumeTimer = null;
    _isPaused = true;
    _isTouchPaused = false;
    _syncTicker();
    notifyListeners();
  }

  /// Manually resumes auto-read immediately (clearing manual and touch pauses).
  void resume() {
    if (_disposed || !_isActive) return;
    if (!_isPaused && !_isTouchPaused) return;
    _touchResumeTimer?.cancel();
    _touchResumeTimer = null;
    _isPaused = false;
    _isTouchPaused = false;
    _lastTickElapsed = null;
    _syncTicker();
    notifyListeners();
  }

  /// Toggles between manually paused and active running states.
  void togglePause() {
    if (!_isActive) {
      start();
      return;
    }
    if (_isPaused) {
      resume();
    } else {
      pause();
    }
  }

  /// Pauses motion while the user touches the page.
  ///
  /// Call [resumeAfterTouch] on pointer up/cancel to schedule the 900ms grace
  /// auto-resume, or pass `autoScheduleResume: true` for single-shot events.
  void pauseForTouch({bool autoScheduleResume = false}) {
    if (_disposed || !_isActive || _isPaused) return;
    _touchResumeTimer?.cancel();
    _touchResumeTimer = null;
    final changed = !_isTouchPaused;
    _isTouchPaused = true;
    _syncTicker();
    if (autoScheduleResume) {
      _scheduleTouchResume();
    }
    if (changed) notifyListeners();
  }

  /// Starts the 900ms grace countdown after the user lifts their finger.
  void resumeAfterTouch() {
    if (_disposed || !_isActive || _isPaused || !_isTouchPaused) return;
    _scheduleTouchResume();
  }

  void _scheduleTouchResume() {
    _touchResumeTimer?.cancel();
    _touchResumeTimer = Timer(touchResumeGrace, () {
      _touchResumeTimer = null;
      if (_disposed || !_isActive || _isPaused || !_isTouchPaused) return;
      _isTouchPaused = false;
      _lastTickElapsed = null;
      _syncTicker();
      notifyListeners();
    });
  }

  /// Ends the auto-read cruise session completely and stops the [Ticker].
  void stop() {
    if (_disposed) return;
    _touchResumeTimer?.cancel();
    _touchResumeTimer = null;
    final wasActive = _isActive || _isPaused || _isTouchPaused;
    _isActive = false;
    _isPaused = false;
    _isTouchPaused = false;
    _pageTurnElapsedSeconds = 0.0;
    _lastTickElapsed = null;
    _syncTicker();
    if (wasActive) notifyListeners();
  }

  void _syncTicker() {
    if (isRunning) {
      _ticker ??= _vsync != null
          ? _vsync.createTicker(_onTick)
          : Ticker(_onTick);
      if (!_ticker!.isActive) {
        _lastTickElapsed = null;
        _ticker!.start();
      }
    } else {
      if (_ticker != null && _ticker!.isActive) {
        _ticker!.stop();
      }
      _lastTickElapsed = null;
    }
  }

  void _onTick(Duration elapsed) {
    if (!isRunning) return;
    final previous = _lastTickElapsed;
    _lastTickElapsed = elapsed;
    if (previous == null) return;

    final rawDt = (elapsed - previous).inMicroseconds / 1000000.0;
    if (!rawDt.isFinite || rawDt <= 0) return;
    final dt = rawDt > _maxFrameDeltaSeconds ? _maxFrameDeltaSeconds : rawDt;

    switch (_mode) {
      case AutoScrollMode.continuousScroll:
        final dy = pixelsPerSecond * dt;
        if (dy > 0) {
          onScrollDelta?.call(dy);
        }
      case AutoScrollMode.pagedTurn:
        _pageTurnElapsedSeconds += dt;
        final intervalSeconds = pageTurnSecondsForSpeed(_speed);
        if (_pageTurnElapsedSeconds >= intervalSeconds) {
          _pageTurnElapsedSeconds = 0.0;
          onTurnNextPage?.call();
        }
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _touchResumeTimer?.cancel();
    _touchResumeTimer = null;
    _ticker?.stop();
    _ticker?.dispose();
    _ticker = null;
    super.dispose();
  }
}
