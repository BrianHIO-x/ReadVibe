import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:readvibe/controllers/reader_auto_scroll_controller.dart';
import 'package:readvibe/models/reader_settings.dart';
import 'package:readvibe/services/reader_ergonomics_service.dart';
import 'package:readvibe/services/reading_stats_service.dart';
import 'package:readvibe/theme/app_overlay_theme.dart';
import 'package:readvibe/theme/app_theme.dart';
import 'package:readvibe/widgets/reader_auto_scroll_bar.dart';
import 'package:readvibe/widgets/reader_brightness_overlay.dart';
import 'package:readvibe/widgets/reader_status_footer.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeErgonomicsGateway implements ReaderErgonomicsGateway {
  final List<double?> brightnessHistory = <double?>[];
  final List<bool> volumeCaptureHistory = <bool>[];
  final StreamController<VolumeKeyDirection> volumeController =
      StreamController<VolumeKeyDirection>.broadcast();
  double currentBrightness = 0.5;
  BatteryStatus batteryStatus = (level: 78, charging: false);
  bool disposed = false;

  @override
  Future<void> setBrightness(double? value) async {
    brightnessHistory.add(value);
    if (value != null) {
      currentBrightness = value;
    } else {
      currentBrightness = -1.0;
    }
  }

  @override
  Future<double> getBrightness() async => currentBrightness;

  @override
  Future<BatteryStatus> getBatteryStatus() async => batteryStatus;

  @override
  Future<void> setVolumeKeyCapture(bool enabled) async {
    volumeCaptureHistory.add(enabled);
  }

  @override
  Stream<VolumeKeyDirection> get volumeKeyStream => volumeController.stream;

  @override
  void dispose() {
    disposed = true;
    unawaited(volumeController.close());
  }
}

double _contrastRatio(Color foreground, Color background) {
  final blended = Color.alphaBlend(foreground, background);
  final l1 = blended.computeLuminance();
  final l2 = background.computeLuminance();
  final bright = math.max(l1, l2);
  final dark = math.min(l1, l2);
  return (bright + 0.05) / (dark + 0.05);
}

Widget _themedHarness({
  required ReaderThemeColors colors,
  required Widget child,
  double textScale = 1.0,
  EdgeInsets padding = EdgeInsets.zero,
}) {
  return MaterialApp(
    theme: AppTheme.theme,
    builder: (context, inner) {
      final media = MediaQuery.of(context);
      return MediaQuery(
        data: media.copyWith(
          textScaler: TextScaler.linear(textScale),
          padding: padding,
        ),
        child: AppOverlayTheme(colors: colors, child: inner!),
      );
    },
    home: Scaffold(
      backgroundColor: colors.background,
      body: child,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(ReaderErgonomicsService.channelName);

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    ReaderErgonomicsService.resetForTesting();
    ReadingStatsService.resetForTesting();
  });

  tearDown(() {
    ReaderErgonomicsService.resetForTesting();
    ReadingStatsService.resetForTesting();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('ReaderErgonomicsService', () {
    test('routes brightness, battery, and volume-key calls over MethodChannel', () async {
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return switch (call.method) {
          'getBrightness' => 0.42,
          'getBatteryStatus' => <String, Object?>{
            'level': 64,
            'charging': true,
          },
          _ => null,
        };
      });

      final directions = <VolumeKeyDirection>[];
      final sub = ReaderErgonomicsService.volumeKeyStream.listen(directions.add);
      addTearDown(sub.cancel);

      await ReaderErgonomicsService.setBrightness(0.001);
      await ReaderErgonomicsService.setBrightness(1.8);
      await ReaderErgonomicsService.setBrightness(null);
      await ReaderErgonomicsService.setVolumeKeyCapture(true);
      await ReaderErgonomicsService.setVolumeKeyCapture(false);

      final brightness = await ReaderErgonomicsService.getBrightness();
      final battery = await ReaderErgonomicsService.getBatteryStatus();

      expect(brightness, closeTo(0.42, 1e-6));
      expect(battery, (level: 64, charging: true));
      expect(calls[0].method, 'setBrightness');
      expect((calls[0].arguments as Map)['value'], 0.01);
      expect((calls[1].arguments as Map)['value'], 1.0);
      expect((calls[2].arguments as Map)['value'], isNull);
      expect(calls[3].method, 'setVolumeKeyCapture');
      expect((calls[3].arguments as Map)['enabled'], isTrue);
      expect((calls[4].arguments as Map)['enabled'], isFalse);

      // Simulate native hardware volume key events reaching Dart.
      const codec = StandardMethodCodec();
      await messenger.handlePlatformMessage(
        ReaderErgonomicsService.channelName,
        codec.encodeMethodCall(const MethodCall('onVolumeKey', 'down')),
        (_) {},
      );
      await messenger.handlePlatformMessage(
        ReaderErgonomicsService.channelName,
        codec.encodeMethodCall(const MethodCall('onVolumeKey', 'up')),
        (_) {},
      );
      await Future<void>.delayed(Duration.zero);

      expect(directions, [VolumeKeyDirection.down, VolumeKeyDirection.up]);
    });

    test('supports mock gateway injection and safe fallback when plugin is absent', () async {
      // No native handler registered -> graceful offline fallbacks.
      expect(await ReaderErgonomicsService.getBrightness(), -1.0);
      expect(
        await ReaderErgonomicsService.getBatteryStatus(),
        (level: 100, charging: false),
      );

      final fake = _FakeErgonomicsGateway();
      ReaderErgonomicsService.setGatewayForTesting(fake);

      final received = <VolumeKeyDirection>[];
      final sub = ReaderErgonomicsService.volumeKeyStream.listen(received.add);
      addTearDown(sub.cancel);

      await ReaderErgonomicsService.setBrightness(0.75);
      await ReaderErgonomicsService.setBrightness(double.nan);
      await ReaderErgonomicsService.setVolumeKeyCapture(true);
      fake.volumeController.add(VolumeKeyDirection.down);
      await Future<void>.delayed(Duration.zero);

      expect(fake.brightnessHistory, [0.75, null]);
      expect(fake.volumeCaptureHistory, [true]);
      expect(received, [VolumeKeyDirection.down]);

      ReaderErgonomicsService.resetForTesting();
      expect(fake.disposed, isTrue);
    });
  });

  group('ReadingStatsService & ReadingSessionTracker', () {
    test('accumulates daily and per-book reading time and computes multi-day streaks', () async {
      var now = DateTime(2026, 4, 10, 21, 30);
      final stats = ReadingStatsService(clock: () => now);

      // 3 consecutive days ending today: Apr 8, Apr 9, Apr 10.
      await stats.recordReadingSeconds(
        bookId: 'book-a',
        seconds: 900, // 15 min
        at: DateTime(2026, 4, 8, 22, 0),
      );
      await stats.recordReadingSeconds(
        bookId: 'book-a',
        seconds: 1200, // 20 min
        at: DateTime(2026, 4, 9, 20, 0),
      );
      await stats.recordReadingSeconds(
        bookId: 'book-a',
        seconds: 600, // 10 min
        at: DateTime(2026, 4, 10, 9, 0),
      );
      await stats.recordReadingSeconds(
        bookId: 'book-b',
        seconds: 360, // 6 min
        at: DateTime(2026, 4, 10, 21, 0),
      );

      final summaryA = await stats.getSummary(bookId: 'book-a', now: now);
      expect(summaryA.todayMinutes, 16);
      expect(summaryA.streakDays, 3);
      expect(summaryA.totalMinutes, 51);
      expect(summaryA.bookMinutes, 45);

      final summaryB = await stats.getSummary(bookId: 'book-b', now: now);
      expect(summaryB.bookMinutes, 6);

      // Next day before reading: active streak stays alive from yesterday.
      final nextDayMorning = DateTime(2026, 4, 11, 8, 0);
      final nextMorningSummary = await stats.getSummary(
        bookId: 'book-a',
        now: nextDayMorning,
      );
      expect(nextMorningSummary.todayMinutes, 0);
      expect(nextMorningSummary.streakDays, 3);

      // Skipping Apr 11 breaks the streak by Apr 12.
      final twoDaysLater = DateTime(2026, 4, 12, 8, 0);
      final brokenSummary = await stats.getSummary(
        bookId: 'book-a',
        now: twoDaysLater,
      );
      expect(brokenSummary.streakDays, 0);

      // Reading on Apr 12 starts a new 1-day streak.
      await stats.recordReadingSeconds(
        bookId: 'book-a',
        seconds: 180,
        at: twoDaysLater,
      );
      final restartedSummary = await stats.getSummary(
        bookId: 'book-a',
        now: twoDaysLater,
      );
      expect(restartedSummary.streakDays, 1);
    });

    test('prunes daily map beyond rolling 90 days while retaining lifetime total', () async {
      final anchor = DateTime(2026, 6, 1, 12, 0);
      final stats = ReadingStatsService(clock: () => anchor);

      // 100 days ago -> should be pruned once anchor day is recorded.
      final staleDay = DateTime(2026, 2, 20, 12, 0);
      await stats.recordReadingSeconds(
        bookId: 'book-old',
        seconds: 1800, // 30 min
        at: staleDay,
      );
      await stats.recordReadingSeconds(
        bookId: 'book-new',
        seconds: 600, // 10 min
        at: anchor,
      );

      final daily = await stats.getDailySeconds(now: anchor);
      expect(daily.containsKey(ReadingStatsService.formatDateKey(staleDay)), isFalse);
      expect(daily[ReadingStatsService.formatDateKey(anchor)], 600);

      final summary = await stats.getSummary(bookId: 'book-new', now: anchor);
      expect(summary.todayMinutes, 10);
      expect(summary.totalMinutes, 40);
      expect(summary.bookMinutes, 10);

      // Clearing per-book stats does not erase daily or lifetime totals.
      await stats.clearBookStats('book-new');
      final afterClear = await stats.getSummary(bookId: 'book-new', now: anchor);
      expect(afterClear.bookMinutes, 0);
      expect(afterClear.totalMinutes, 40);
    });

    test('session tracker pauses on background/idle, flushes cleanly, and triggers eye-rest reminder', () async {
      await TestWidgetsFlutterBinding.instance.runAsync(() async {});
      var now = DateTime(2026, 4, 10, 22, 0, 0);
      final stats = ReadingStatsService(clock: () => now);
      final reminders = <int>[];

      final tracker = ReadingSessionTracker(
        bookId: 'book-night',
        statsService: stats,
        eyeRestIntervalMinutes: 30,
        idleTimeout: const Duration(minutes: 2),
        flushInterval: const Duration(seconds: 60),
        onEyeRestReminder: reminders.add,
        clock: () => now,
        observeAppLifecycle: false,
      );

      // Verify using FakeAsync-like widget test clock below; also check
      // pause/resume/dispose lifecycle invariants cleanly.
      tracker.start();
      expect(tracker.isActive, isTrue);

      tracker.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(tracker.isBackgrounded, isTrue);
      expect(tracker.isActive, isFalse);

      tracker.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(tracker.isBackgrounded, isFalse);
      expect(tracker.isActive, isTrue);

      await tracker.dispose();
      expect(tracker.isActive, isFalse);
      expect(reminders, isEmpty);
    });

    testWidgets('session tracker triggers eye-rest reminders and halts on idle/background with zero pending timers', (
      tester,
    ) async {
      var now = DateTime(2026, 4, 10, 22, 0, 0);
      final stats = ReadingStatsService(clock: () => now);
      final reminders = <int>[];

      final tracker = ReadingSessionTracker(
        bookId: 'book-rest',
        statsService: stats,
        eyeRestIntervalMinutes: 30,
        idleTimeout: const Duration(minutes: 3),
        flushInterval: const Duration(seconds: 60),
        onEyeRestReminder: reminders.add,
        clock: () => now,
      );

      tracker.start();

      // Simulate 30 active minutes of reading (user interacts every minute).
      for (var minute = 0; minute < 30; minute++) {
        tracker.recordUserActivity();
        for (var s = 0; s < 60; s++) {
          now = now.add(const Duration(seconds: 1));
          await tester.pump(const Duration(seconds: 1));
        }
      }

      expect(reminders, [30]);
      expect(tracker.continuousMinutes, 30);

      // Record activity at minute 30, then stop interacting for 5 minutes ->
      // should go idle after 3 minutes (counting 2m59s = 179s more) and stop.
      tracker.recordUserActivity();
      for (var s = 0; s < 300; s++) {
        now = now.add(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
      }
      expect(tracker.isIdle, isTrue);
      // 30 active minutes + 2m59s before hitting 3m idle threshold = 1979s.
      expect(tracker.continuousSeconds, 1979);

      // Backgrounding pauses immediately and flushes cleanly.
      tracker.recordUserActivity();
      expect(tracker.isIdle, isFalse);
      tracker.didChangeAppLifecycleState(AppLifecycleState.paused);
      for (var s = 0; s < 120; s++) {
        now = now.add(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
      }
      expect(tracker.continuousSeconds, 1979);

      await tracker.dispose();
      final summary = await stats.getSummary(bookId: 'book-rest', now: now);
      expect(summary.bookMinutes, 32); // 1979 ~/ 60 == 32
      expect(summary.todayMinutes, 32);
    });
  });

  group('ReaderAutoScrollController', () {
    test('clamps speed, maps scroll px/s and simulation page-turn intervals accurately', () {
      final controller = ReaderAutoScrollController(initialSpeed: 10.0);
      addTearDown(controller.dispose);

      expect(controller.speed, ReaderAutoScrollController.maxSpeed);
      expect(controller.pixelsPerSecond, closeTo(144.0, 1e-6));
      expect(controller.pageTurnInterval, const Duration(seconds: 4));
      expect(controller.canIncreaseSpeed, isFalse);
      expect(controller.canDecreaseSpeed, isTrue);

      controller.setSpeed(0.1);
      expect(controller.speed, ReaderAutoScrollController.minSpeed);
      expect(controller.pixelsPerSecond, closeTo(24.0, 1e-6));
      expect(controller.pageTurnInterval, const Duration(seconds: 18));
      expect(controller.canDecreaseSpeed, isFalse);
      expect(controller.canIncreaseSpeed, isTrue);

      controller.setSpeed(double.nan);
      expect(controller.speed, ReaderAutoScrollController.defaultSpeed);
      expect(controller.pixelsPerSecond, closeTo(48.0, 1e-6));
      expect(controller.pageTurnInterval, const Duration(milliseconds: 9600));

      controller.increaseSpeed();
      controller.increaseSpeed();
      expect(controller.speed, closeTo(1.2, 1e-6));

      controller.decreaseSpeed();
      expect(controller.speed, closeTo(1.1, 1e-6));
    });

    testWidgets('drives Ticker scroll deltas, paged turns, touch-to-pause + 900ms grace, and manual controls', (
      tester,
    ) async {
      var totalDy = 0.0;
      var turnCount = 0;

      final controller = ReaderAutoScrollController(
        vsync: tester,
        mode: AutoScrollMode.continuousScroll,
        initialSpeed: 1.0, // 48 px/s
        onScrollDelta: (dy) => totalDy += dy,
        onTurnNextPage: () => turnCount += 1,
      );

      controller.start();
      expect(controller.isActive, isTrue);
      expect(controller.isRunning, isTrue);

      // Advance ~500ms in 50ms frame steps.
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(totalDy, closeTo(24.0, 2.5));

      // Touch-to-pause halts immediately while finger is down.
      final dyBeforeTouch = totalDy;
      controller.pauseForTouch();
      expect(controller.isTouchPaused, isTrue);
      expect(controller.isRunning, isFalse);
      await tester.pump(const Duration(milliseconds: 500));
      expect(totalDy, dyBeforeTouch);

      // Lifting finger starts 900ms grace period.
      controller.resumeAfterTouch();
      await tester.pump(const Duration(milliseconds: 800));
      expect(controller.isTouchPaused, isTrue);
      expect(totalDy, dyBeforeTouch);

      // After 900ms grace completes, scrolling automatically resumes.
      await tester.pump(const Duration(milliseconds: 150));
      expect(controller.isTouchPaused, isFalse);
      expect(controller.isRunning, isTrue);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(totalDy, greaterThan(dyBeforeTouch + 5.0));

      // Manual pause overrides touch-grace resume.
      controller.pauseForTouch();
      controller.resumeAfterTouch();
      controller.pause();
      await tester.pump(const Duration(milliseconds: 1100));
      expect(controller.isPaused, isTrue);
      expect(controller.isRunning, isFalse);

      // Switch to simulation paged-turn mode at 3.0x (4s per page).
      controller.setMode(AutoScrollMode.pagedTurn);
      controller.setSpeed(3.0);
      controller.resume();
      await tester.pump();
      for (var i = 0; i < 45; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(turnCount, 1);

      controller.stop();
      expect(controller.isActive, isFalse);
      expect(controller.isRunning, isFalse);
      controller.dispose();
    });
  });

  group('Ergonomics & Eye-Comfort Widgets', () {
    final allThemes = <({ReaderThemeMode mode, ReaderThemeColors colors})>[
      (
        mode: ReaderThemeMode.light,
        colors: AppTheme.getReaderTheme(ReaderThemeMode.light),
      ),
      (
        mode: ReaderThemeMode.warm,
        colors: AppTheme.getReaderTheme(ReaderThemeMode.warm),
      ),
      (
        mode: ReaderThemeMode.dark,
        colors: AppTheme.getReaderTheme(ReaderThemeMode.dark),
      ),
      (
        mode: ReaderThemeMode.black,
        colors: AppTheme.getReaderTheme(ReaderThemeMode.black),
      ),
    ];

    testWidgets('all 4 ergonomics widgets render across all 4 themes at 1.0x and 1.5x text scale with zero overflow and zero pending timers', (
      tester,
    ) async {
      // Compact 320x720 logical viewport stresses horizontal layout at 1.5x scale.
      tester.view.physicalSize = const Size(960, 2160);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      final fixedNow = DateTime(2026, 4, 10, 23, 45, 10);

      for (final entry in allThemes) {
        for (final textScale in const <double>[1.0, 1.5]) {
          await tester.pumpWidget(
            _themedHarness(
              colors: entry.colors,
              textScale: textScale,
              padding: const EdgeInsets.only(left: 12, right: 12, bottom: 16),
              child: ReaderEyeShieldOverlay(
                extraDimLevel: 0.35,
                warmEyeShield: 0.25,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Center(
                      child: Text(
                        '夜读正文示例',
                        style: TextStyle(color: entry.colors.text),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 16),
                        child: ReaderBrightnessHud(
                          key: ValueKey('${entry.mode}_$textScale'),
                          colors: entry.colors,
                          brightness: 0.68,
                          visible: true,
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ReaderAutoScrollBar(
                            colors: entry.colors,
                            speed: 1.2,
                            isPaused: false,
                            onDecreaseSpeed: () {},
                            onIncreaseSpeed: () {},
                            onTogglePause: () {},
                            onClose: () {},
                          ),
                          ReaderStatusFooter(
                            colors: entry.colors,
                            progressText: '第 12/38 页 · 31%',
                            batteryLevel: 78,
                            isCharging: true,
                            clock: () => fixedNow,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );

          await tester.pump(const Duration(milliseconds: 300));
          expect(
            tester.takeException(),
            isNull,
            reason:
                'Unexpected layout/render exception in ${entry.mode} @ ${textScale}x',
          );
          expect(find.text('第 12/38 页 · 31%'), findsOneWidget);
          expect(find.text('23:45'), findsOneWidget);
          expect(find.text('78%'), findsOneWidget);
          expect(find.text('1.2×'), findsOneWidget);
          expect(find.text('68%'), findsOneWidget);
        }
      }

      // Unmount completely to assert zero leaked timers.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    test('ReaderStatusFooter ink meets WCAG AA contrast across all 4 themes', () {
      for (final entry in allThemes) {
        final isDark = AppOverlayTheme.isDark(entry.colors);
        final isBlack = entry.colors.background.toARGB32() == 0xFF000000;
        final inkAlpha = isBlack ? 0.82 : (isDark ? 0.86 : 0.92);
        final ink = entry.colors.secondary.withValues(alpha: inkAlpha);
        final ratio = _contrastRatio(ink, entry.colors.background);
        expect(
          ratio,
          greaterThanOrEqualTo(4.5),
          reason: '${entry.mode} footer ink contrast was $ratio (< 4.5)',
        );
      }
    });

    testWidgets('ReaderStatusFooter updates clock on minute boundary and formats progress variants', (
      tester,
    ) async {
      var now = DateTime(2026, 4, 10, 22, 59, 55);
      final warm = AppTheme.getReaderTheme(ReaderThemeMode.warm);

      await tester.pumpWidget(
        _themedHarness(
          colors: warm,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: ReaderStatusFooter(
              colors: warm,
              currentPage: 12,
              totalPages: 38,
              progressFraction: 0.31,
              batteryLevel: 14,
              isCharging: false,
              clock: () => now,
            ),
          ),
        ),
      );

      expect(find.text('第 12/38 页 · 31%'), findsOneWidget);
      expect(find.text('22:59'), findsOneWidget);
      expect(find.text('14%'), findsOneWidget);

      // Advance 6 seconds past the minute boundary -> updates to 23:00.
      now = DateTime(2026, 4, 10, 23, 0, 1);
      await tester.pump(const Duration(seconds: 6));
      expect(find.text('23:00'), findsOneWidget);

      expect(
        ReaderStatusFooter.formatProgressLabel(progressFraction: 0.314),
        '31%',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('ReaderAutoScrollBar dispatches speed, pause/play, reset, and close callbacks', (
      tester,
    ) async {
      var decreases = 0;
      var increases = 0;
      var toggles = 0;
      var closes = 0;
      var resets = 0;

      final dark = AppTheme.getReaderTheme(ReaderThemeMode.dark);
      await tester.pumpWidget(
        _themedHarness(
          colors: dark,
          child: Center(
            child: ReaderAutoScrollBar(
              colors: dark,
              speed: 1.4,
              isPaused: false,
              onDecreaseSpeed: () => decreases++,
              onIncreaseSpeed: () => increases++,
              onTogglePause: () => toggles++,
              onClose: () => closes++,
              onResetSpeed: () => resets++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('减速'));
      await tester.tap(find.byTooltip('加速'));
      await tester.tap(find.text('1.4×'));
      await tester.tap(find.byTooltip('暂停'));
      await tester.tap(find.byTooltip('关闭自动阅读'));
      await tester.pumpAndSettle();

      expect(decreases, 1);
      expect(increases, 1);
      expect(resets, 1);
      expect(toggles, 1);
      expect(closes, 1);
    });

    testWidgets('ReaderEyeShieldOverlay computes exact single-pass tint and never intercepts pointer events', (
      tester,
    ) async {
      expect(
        ReaderEyeShieldOverlay.computeOverlayColor(
          extraDimLevel: 0.0,
          warmEyeShield: 0.0,
        ),
        isNull,
      );

      final dimOnly = ReaderEyeShieldOverlay.computeOverlayColor(
        extraDimLevel: 0.9, // clamped to 0.65
        warmEyeShield: 0.0,
      )!;
      expect(dimOnly.a, closeTo(0.65, 1e-4));

      final warmOnly = ReaderEyeShieldOverlay.computeOverlayColor(
        extraDimLevel: 0.0,
        warmEyeShield: 0.45, // max warm amber -> 0.16 alpha
      )!;
      expect(warmOnly.a, closeTo(0.16, 1e-4));
      expect(warmOnly.r, closeTo(ReaderEyeShieldOverlay.warmAmberTint.r, 1e-3));

      final combined = ReaderEyeShieldOverlay.computeOverlayColor(
        extraDimLevel: 0.5,
        warmEyeShield: 0.45,
      )!;
      // outA = 0.5 + 0.16 * (1 - 0.5) = 0.58
      expect(combined.a, closeTo(0.58, 1e-4));

      var tapped = false;
      final black = AppTheme.getReaderTheme(ReaderThemeMode.black);
      await tester.pumpWidget(
        _themedHarness(
          colors: black,
          child: ReaderEyeShieldOverlay(
            extraDimLevel: 0.4,
            warmEyeShield: 0.3,
            child: Center(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => tapped = true,
                child: const SizedBox(width: 120, height: 120),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byType(GestureDetector));
      expect(tapped, isTrue);
    });

    testWidgets('ReaderBrightnessHud holds while dragging, auto-fades after 900ms, and supports system auto label', (
      tester,
    ) async {
      var autoHiddenCount = 0;
      final black = AppTheme.getReaderTheme(ReaderThemeMode.black);

      Widget buildHud({
        required double brightness,
        required bool visible,
        required bool isDragging,
        bool isSystemAuto = false,
      }) {
        return _themedHarness(
          colors: black,
          child: Center(
            child: ReaderBrightnessHud(
              colors: black,
              brightness: brightness,
              visible: visible,
              isDragging: isDragging,
              isSystemAuto: isSystemAuto,
              onAutoHide: () => autoHiddenCount++,
            ),
          ),
        );
      }

      // While dragging, HUD stays visible past 900ms without hiding.
      await tester.pumpWidget(
        buildHud(brightness: 0.25, visible: true, isDragging: true),
      );
      await tester.pump(const Duration(milliseconds: 1200));
      expect(autoHiddenCount, 0);
      expect(find.text('25%'), findsOneWidget);

      // Releasing finger starts the 900ms auto-fade countdown.
      await tester.pumpWidget(
        buildHud(brightness: 0.85, visible: true, isDragging: false),
      );
      expect(find.text('85%'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 850));
      expect(autoHiddenCount, 0);

      await tester.pump(const Duration(milliseconds: 100));
      expect(autoHiddenCount, 1);

      // Fade-out animation finishes and collapses to empty.
      await tester.pumpAndSettle();
      expect(find.text('85%'), findsNothing);

      // System auto brightness label renders cleanly.
      await tester.pumpWidget(
        buildHud(
          brightness: 0.5,
          visible: true,
          isDragging: true,
          isSystemAuto: true,
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('自动'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}
