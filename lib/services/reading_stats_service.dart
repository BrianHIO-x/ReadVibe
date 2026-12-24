import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Snapshot of quiet local reading habit metrics computed from on-device storage.
class ReadingStatsSummary {
  const ReadingStatsSummary({
    required this.todayMinutes,
    required this.streakDays,
    required this.totalMinutes,
    required this.bookMinutes,
    this.last7DaysMinutes = const <int>[0, 0, 0, 0, 0, 0, 0],
  });

  final int todayMinutes;
  final int streakDays;
  final int totalMinutes;
  final int bookMinutes;

  /// Daily reading minutes for the last 7 calendar days (`oldest -> today`,
  /// length 7). Active days with `1..59` seconds report `1` minute so every
  /// active reading day appears clearly in the 7-day rhythm bars.
  final List<int> last7DaysMinutes;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ReadingStatsSummary &&
            other.todayMinutes == todayMinutes &&
            other.streakDays == streakDays &&
            other.totalMinutes == totalMinutes &&
            other.bookMinutes == bookMinutes &&
            listEquals(other.last7DaysMinutes, last7DaysMinutes));
  }

  @override
  int get hashCode => Object.hash(
    todayMinutes,
    streakDays,
    totalMinutes,
    bookMinutes,
    Object.hashAll(last7DaysMinutes),
  );

  @override
  String toString() =>
      'ReadingStatsSummary(todayMinutes: $todayMinutes, '
      'streakDays: $streakDays, totalMinutes: $totalMinutes, '
      'bookMinutes: $bookMinutes, last7DaysMinutes: $last7DaysMinutes)';
}

/// 100% offline, [SharedPreferences]-backed quiet reading habit tracker.
///
/// Stores a rolling 90-day `yyyy-MM-dd` daily reading-seconds map, per-book
/// reading seconds, and cumulative lifetime seconds locally on device.
class ReadingStatsService {
  ReadingStatsService({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  static const String _storageKey = 'readvibe_reading_stats_v1';
  static const int rollingDailyWindowDays = 90;
  static const int _maxTrackedBooks = 2000;

  static Future<void>? _writeQueue;

  final DateTime Function() _clock;

  @visibleForTesting
  static void resetForTesting() {
    _writeQueue = null;
  }

  /// Formats a local calendar date as `yyyy-MM-dd`.
  static String formatDateKey(DateTime date) {
    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  /// Appends [seconds] of active reading time for [bookId] on [at]'s calendar day.
  Future<void> recordReadingSeconds({
    required String bookId,
    required int seconds,
    DateTime? at,
  }) {
    if (seconds <= 0) return Future<void>.value();
    final safeBookId = bookId.trim();
    final timestamp = at ?? _clock();
    final dayKey = formatDateKey(timestamp);
    return _enqueueWrite(() async {
      final prefs = await SharedPreferences.getInstance();
      final payload = _loadPayload(prefs);
      payload.dailySeconds[dayKey] =
          (payload.dailySeconds[dayKey] ?? 0) + seconds;
      if (safeBookId.isNotEmpty) {
        payload.bookSeconds[safeBookId] =
            (payload.bookSeconds[safeBookId] ?? 0) + seconds;
      }
      payload.totalSeconds += seconds;
      _pruneRollingDaily(payload.dailySeconds, anchor: timestamp);
      _capTrackedBooks(payload.bookSeconds);
      await prefs.setString(_storageKey, jsonEncode(payload.toJson()));
    });
  }

  /// Computes today's reading minutes, active consecutive reading-day streak,
  /// total lifetime minutes, and optional per-book minutes.
  Future<ReadingStatsSummary> getSummary({
    String? bookId,
    DateTime? now,
  }) async {
    if (_writeQueue case final pending?) await pending;
    final prefs = await SharedPreferences.getInstance();
    final payload = _loadPayload(prefs);
    final anchor = now ?? _clock();
    final todayKey = formatDateKey(anchor);
    final todaySeconds = payload.dailySeconds[todayKey] ?? 0;
    final safeBookId = bookId?.trim() ?? '';
    final bookSeconds = safeBookId.isEmpty
        ? 0
        : (payload.bookSeconds[safeBookId] ?? 0);
    final streak = computeStreakDays(payload.dailySeconds, anchor: anchor);
    final last7DaysMinutes = computeLast7DaysMinutes(
      payload.dailySeconds,
      anchor: anchor,
    );
    return ReadingStatsSummary(
      todayMinutes: todaySeconds ~/ 60,
      streakDays: streak,
      totalMinutes: payload.totalSeconds ~/ 60,
      bookMinutes: bookSeconds ~/ 60,
      last7DaysMinutes: last7DaysMinutes,
    );
  }

  /// Returns an unmodifiable copy of the rolling 90-day `yyyy-MM-dd -> seconds`
  /// map pruned against [now].
  Future<Map<String, int>> getDailySeconds({DateTime? now}) async {
    if (_writeQueue case final pending?) await pending;
    final prefs = await SharedPreferences.getInstance();
    final payload = _loadPayload(prefs);
    _pruneRollingDaily(payload.dailySeconds, anchor: now ?? _clock());
    final sortedKeys = payload.dailySeconds.keys.toList()..sort();
    return Map<String, int>.unmodifiable(<String, int>{
      for (final key in sortedKeys) key: payload.dailySeconds[key]!,
    });
  }

  /// Returns total locally recorded reading seconds for [bookId].
  Future<int> getBookSeconds(String bookId) async {
    final safeBookId = bookId.trim();
    if (safeBookId.isEmpty) return 0;
    if (_writeQueue case final pending?) await pending;
    final prefs = await SharedPreferences.getInstance();
    final payload = _loadPayload(prefs);
    return payload.bookSeconds[safeBookId] ?? 0;
  }

  /// Removes only the per-book counter (e.g., when a book is deleted) while
  /// preserving daily history and cumulative reading totals.
  Future<void> clearBookStats(String bookId) {
    final safeBookId = bookId.trim();
    if (safeBookId.isEmpty) return Future<void>.value();
    return _enqueueWrite(() async {
      final prefs = await SharedPreferences.getInstance();
      final payload = _loadPayload(prefs);
      if (payload.bookSeconds.remove(safeBookId) != null) {
        await prefs.setString(_storageKey, jsonEncode(payload.toJson()));
      }
    });
  }

  /// Waits for all queued local persistence writes to finish.
  Future<void> flushPendingWrites() => _writeQueue ?? Future<void>.value();

  /// Clears all locally stored reading stats.
  Future<void> clearAll() {
    return _enqueueWrite(() async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_storageKey);
    });
  }

  /// Computes daily reading minutes for the 7 calendar days ending on [anchor]
  /// (`oldest -> today`, length 7).
  ///
  /// Uses calendar-day stepping (`DateTime(y, m, d - offset)`) so daylight-
  /// saving transitions never skip or duplicate a day. Active days with
  /// `1..59` seconds report `1` minute so every reading day displays cleanly.
  static List<int> computeLast7DaysMinutes(
    Map<String, int> dailySeconds, {
    required DateTime anchor,
  }) {
    final series = List<int>.generate(7, (index) {
      final daysAgo = 6 - index;
      final day = DateTime(anchor.year, anchor.month, anchor.day - daysAgo);
      final seconds = dailySeconds[formatDateKey(day)] ?? 0;
      if (seconds <= 0) return 0;
      return seconds < 60 ? 1 : seconds ~/ 60;
    }, growable: false);
    return List<int>.unmodifiable(series);
  }

  /// Calculates consecutive days with active reading ending today (or ending
  /// yesterday if the reader has not opened a book yet today).
  ///
  /// Uses calendar-day stepping (`DateTime(y, m, d - 1)`) so daylight-saving
  /// transitions never skip or duplicate a day.
  static int computeStreakDays(
    Map<String, int> dailySeconds, {
    required DateTime anchor,
  }) {
    var cursor = DateTime(anchor.year, anchor.month, anchor.day);
    final todaySeconds = dailySeconds[formatDateKey(cursor)] ?? 0;
    if (todaySeconds <= 0) {
      cursor = DateTime(cursor.year, cursor.month, cursor.day - 1);
      if ((dailySeconds[formatDateKey(cursor)] ?? 0) <= 0) {
        return 0;
      }
    }
    var streak = 0;
    while (streak < rollingDailyWindowDays + 1) {
      final seconds = dailySeconds[formatDateKey(cursor)] ?? 0;
      if (seconds <= 0) break;
      streak += 1;
      cursor = DateTime(cursor.year, cursor.month, cursor.day - 1);
    }
    return streak;
  }

  static void _pruneRollingDaily(
    Map<String, int> dailySeconds, {
    required DateTime anchor,
  }) {
    final cutoff = DateTime(
      anchor.year,
      anchor.month,
      anchor.day - (rollingDailyWindowDays - 1),
    );
    final cutoffKey = formatDateKey(cutoff);
    dailySeconds.removeWhere((key, value) {
      if (value <= 0) return true;
      final parsed = _parseDateKey(key);
      if (parsed == null) return true;
      return key.compareTo(cutoffKey) < 0;
    });
  }

  static void _capTrackedBooks(Map<String, int> bookSeconds) {
    bookSeconds.removeWhere((key, value) => key.trim().isEmpty || value <= 0);
    if (bookSeconds.length <= _maxTrackedBooks) return;
    final entries = bookSeconds.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    bookSeconds
      ..clear()
      ..addEntries(entries.take(_maxTrackedBooks));
  }

  static DateTime? _parseDateKey(String key) {
    if (key.length != 10 || key[4] != '-' || key[7] != '-') return null;
    final year = int.tryParse(key.substring(0, 4));
    final month = int.tryParse(key.substring(5, 7));
    final day = int.tryParse(key.substring(8, 10));
    if (year == null || month == null || day == null) return null;
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    return DateTime(year, month, day);
  }

  static _ReadingStatsPayload _loadPayload(SharedPreferences prefs) {
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) {
      return _ReadingStatsPayload(
        dailySeconds: <String, int>{},
        bookSeconds: <String, int>{},
        totalSeconds: 0,
      );
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return _ReadingStatsPayload(
          dailySeconds: <String, int>{},
          bookSeconds: <String, int>{},
          totalSeconds: 0,
        );
      }
      final dailySeconds = <String, int>{};
      final rawDaily = decoded['dailySeconds'];
      if (rawDaily is Map) {
        for (final entry in rawDaily.entries) {
          final key = entry.key.toString();
          final value = entry.value;
          if (_parseDateKey(key) != null && value is num) {
            final sec = value.toInt();
            if (sec > 0) dailySeconds[key] = sec;
          }
        }
      }
      final bookSeconds = <String, int>{};
      final rawBooks = decoded['bookSeconds'];
      if (rawBooks is Map) {
        for (final entry in rawBooks.entries) {
          final key = entry.key.toString().trim();
          final value = entry.value;
          if (key.isNotEmpty && value is num) {
            final sec = value.toInt();
            if (sec > 0) bookSeconds[key] = sec;
          }
        }
      }
      final dailySum = dailySeconds.values.fold<int>(0, (sum, v) => sum + v);
      final rawTotal = decoded['totalSeconds'];
      final parsedTotal = rawTotal is num ? rawTotal.toInt() : 0;
      return _ReadingStatsPayload(
        dailySeconds: dailySeconds,
        bookSeconds: bookSeconds,
        totalSeconds: math.max(parsedTotal, dailySum),
      );
    } on Object {
      return _ReadingStatsPayload(
        dailySeconds: <String, int>{},
        bookSeconds: <String, int>{},
        totalSeconds: 0,
      );
    }
  }

  static Future<void> _enqueueWrite(Future<void> Function() action) {
    final previous = _writeQueue;
    final operation = previous == null
        ? action()
        : previous.then((_) => action());
    late final Future<void> safeTail;
    safeTail = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _writeQueue = safeTail;
    return operation.whenComplete(() {
      if (identical(_writeQueue, safeTail)) _writeQueue = null;
    });
  }
}

class _ReadingStatsPayload {
  _ReadingStatsPayload({
    required this.dailySeconds,
    required this.bookSeconds,
    required this.totalSeconds,
  });

  final Map<String, int> dailySeconds;
  final Map<String, int> bookSeconds;
  int totalSeconds;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'dailySeconds': dailySeconds,
    'bookSeconds': bookSeconds,
    'totalSeconds': totalSeconds,
  };
}

/// Foreground reading-session timer that counts active reading seconds,
/// automatically pauses when the app moves to the background or the reader goes
/// idle, flushes cleanly to [ReadingStatsService], and emits optional gentle
/// eye-rest reminders after continuous reading intervals (e.g. 30 / 45 / 60 min).
class ReadingSessionTracker with WidgetsBindingObserver {
  ReadingSessionTracker({
    required this.bookId,
    ReadingStatsService? statsService,
    int eyeRestIntervalMinutes = 0,
    this.idleTimeout = const Duration(minutes: 3),
    this.flushInterval = const Duration(seconds: 30),
    this.onEyeRestReminder,
    DateTime Function()? clock,
    this._observeAppLifecycle = true,
  }) : _clock = clock ?? DateTime.now,
       _statsService = statsService ?? ReadingStatsService(clock: clock),
       _eyeRestIntervalMinutes = math.max(0, eyeRestIntervalMinutes) {
    _lastActivityAt = _clock();
  }

  final String bookId;
  final Duration idleTimeout;
  final Duration flushInterval;
  final void Function(int continuousMinutes)? onEyeRestReminder;

  final DateTime Function() _clock;
  final ReadingStatsService _statsService;
  final bool _observeAppLifecycle;

  int _eyeRestIntervalMinutes;
  late DateTime _lastActivityAt;
  Timer? _tickTimer;
  bool _observingLifecycle = false;
  bool _started = false;
  bool _paused = false;
  bool _backgrounded = false;
  bool _idle = false;
  bool _disposed = false;

  int _pendingSeconds = 0;
  int _continuousSeconds = 0;
  int _remindersFired = 0;

  bool get isStarted => _started;
  bool get isPaused => _paused;
  bool get isBackgrounded => _backgrounded;
  bool get isIdle => _idle;
  bool get isActive =>
      _started && !_paused && !_backgrounded && !_idle && !_disposed;
  int get pendingSeconds => _pendingSeconds;
  int get continuousSeconds => _continuousSeconds;
  int get continuousMinutes => _continuousSeconds ~/ 60;
  int get eyeRestIntervalMinutes => _eyeRestIntervalMinutes;

  /// Begins counting active foreground reading time.
  void start() {
    if (_disposed || _started) return;
    _started = true;
    _paused = false;
    _idle = false;
    _lastActivityAt = _clock();
    if (_observeAppLifecycle && !_observingLifecycle) {
      try {
        WidgetsBinding.instance.addObserver(this);
        _observingLifecycle = true;
      } on Object {
        // Safe in pure Dart unit tests without a WidgetsBinding.
      }
    }
    _ensureTimer();
  }

  /// Records a reader gesture (page turn, scroll, tap) to keep the session active.
  void recordUserActivity() {
    if (_disposed) return;
    _lastActivityAt = _clock();
    if (_idle) {
      _idle = false;
    }
  }

  /// Updates the gentle eye-rest reminder interval (`0` disables reminders).
  void updateEyeRestInterval(int minutes) {
    final safe = math.max(0, minutes);
    if (_eyeRestIntervalMinutes == safe) return;
    _eyeRestIntervalMinutes = safe;
    _remindersFired = safe > 0 ? _continuousSeconds ~/ (safe * 60) : 0;
  }

  /// Resets the continuous eye-rest counter (e.g., after the user rests).
  void resetEyeRestCounter() {
    _continuousSeconds = 0;
    _remindersFired = 0;
  }

  /// Manually pauses counting and flushes buffered seconds to local storage.
  Future<void> pause() async {
    if (_disposed || _paused) return;
    _paused = true;
    _tickTimer?.cancel();
    _tickTimer = null;
    await flush();
  }

  /// Resumes counting after a manual pause.
  void resume() {
    if (_disposed || !_started || !_paused) return;
    _paused = false;
    _idle = false;
    _lastActivityAt = _clock();
    _ensureTimer();
  }

  /// Persists any accumulated active reading seconds to [ReadingStatsService]
  /// and waits for queued writes to finish durably.
  Future<void> flush() async {
    final secondsToPersist = _pendingSeconds;
    if (secondsToPersist > 0) {
      _pendingSeconds = 0;
      await _statsService.recordReadingSeconds(
        bookId: bookId,
        seconds: secondsToPersist,
        at: _clock(),
      );
      return;
    }
    await _statsService.flushPendingWrites();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    switch (state) {
      case AppLifecycleState.resumed:
        _backgrounded = false;
        _idle = false;
        _lastActivityAt = _clock();
        if (_started && !_paused) {
          _ensureTimer();
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        if (!_backgrounded) {
          _backgrounded = true;
          _tickTimer?.cancel();
          _tickTimer = null;
          unawaited(flush());
        }
    }
  }

  void _ensureTimer() {
    if (_disposed || _tickTimer != null) return;
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  void _onTick() {
    if (_disposed || !_started || _paused || _backgrounded) return;
    final now = _clock();
    if (idleTimeout > Duration.zero &&
        now.difference(_lastActivityAt) >= idleTimeout) {
      if (!_idle) {
        _idle = true;
        unawaited(flush());
      }
      return;
    }
    _pendingSeconds += 1;
    _continuousSeconds += 1;

    if (_eyeRestIntervalMinutes > 0) {
      final thresholdSeconds =
          (_remindersFired + 1) * _eyeRestIntervalMinutes * 60;
      if (_continuousSeconds >= thresholdSeconds) {
        _remindersFired += 1;
        onEyeRestReminder?.call(_continuousSeconds ~/ 60);
      }
    }

    final flushThreshold = math.max(1, flushInterval.inSeconds);
    if (_pendingSeconds >= flushThreshold) {
      unawaited(flush());
    }
  }

  /// Stops timers, removes lifecycle observers, and flushes remaining seconds.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _started = false;
    _tickTimer?.cancel();
    _tickTimer = null;
    if (_observingLifecycle) {
      try {
        WidgetsBinding.instance.removeObserver(this);
      } on Object {
        // Ignore if binding is no longer present.
      }
      _observingLifecycle = false;
    }
    await flush();
  }
}
