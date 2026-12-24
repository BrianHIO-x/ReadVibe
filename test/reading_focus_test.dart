import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:readvibe/controllers/reader_window_controller.dart';
import 'package:readvibe/models/reader_settings.dart';
import 'package:readvibe/services/reading_pace_estimator.dart';
import 'package:readvibe/theme/app_overlay_theme.dart';
import 'package:readvibe/theme/app_theme.dart';
import 'package:readvibe/theme/reader_comfort_palettes.dart';
import 'package:readvibe/widgets/reader_focus_ruler.dart';

const List<ReaderThemeMode> _allConcreteThemes = <ReaderThemeMode>[
  ReaderThemeMode.light,
  ReaderThemeMode.warm,
  ReaderThemeMode.sage,
  ReaderThemeMode.dark,
  ReaderThemeMode.midnight,
  ReaderThemeMode.black,
];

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

  const windowChannel = MethodChannel('com.readvibe.app/reader_window');

  setUp(() {
    ReaderWindowController.resetForTesting();
  });

  tearDown(() {
    ReaderWindowController.resetForTesting();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowChannel, null);
  });

  group('ReaderWindowController.setOrientationLock', () {
    test('exposes Chinese labels, wire names, and safe fromWireName mapping', () {
      expect(ReaderOrientationLock.auto.label, '跟随系统');
      expect(ReaderOrientationLock.portrait.label, '锁定竖屏');
      expect(ReaderOrientationLock.landscape.label, '锁定横屏');

      expect(ReaderOrientationLock.auto.wireName, 'auto');
      expect(ReaderOrientationLock.portrait.wireName, 'portrait');
      expect(ReaderOrientationLock.landscape.wireName, 'landscape');

      expect(
        ReaderOrientationLock.fromWireName('portrait'),
        ReaderOrientationLock.portrait,
      );
      expect(
        ReaderOrientationLock.fromWireName('landscape'),
        ReaderOrientationLock.landscape,
      );
      expect(
        ReaderOrientationLock.fromWireName('auto'),
        ReaderOrientationLock.auto,
      );
      expect(
        ReaderOrientationLock.fromWireName('unknown'),
        ReaderOrientationLock.auto,
      );
      expect(
        ReaderOrientationLock.fromWireName(null),
        ReaderOrientationLock.auto,
      );
    });

    test('resolves multi-owner lock stack, falls back on release, restores auto, and resets cleanly', () async {
      final sentModes = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(windowChannel, (call) async {
            if (call.method == 'setOrientationLock') {
              final args = call.arguments as Map<Object?, Object?>;
              sentModes.add(args['mode'] as String);
            }
            return null;
          });

      final ownerA = Object();
      final ownerB = Object();
      final ownerC = Object();

      expect(
        ReaderWindowController.activeOrientationLock,
        ReaderOrientationLock.auto,
      );

      // Releasing when nothing is locked is a no-op.
      await ReaderWindowController.setOrientationLock(
        ownerA,
        ReaderOrientationLock.auto,
      );
      expect(sentModes, isEmpty);

      // Owner A locks portrait.
      await ReaderWindowController.setOrientationLock(
        ownerA,
        ReaderOrientationLock.portrait,
      );
      expect(
        ReaderWindowController.activeOrientationLock,
        ReaderOrientationLock.portrait,
      );
      expect(sentModes, ['portrait']);

      // Repeated identical call from owner A is deduplicated.
      await ReaderWindowController.setOrientationLock(
        ownerA,
        ReaderOrientationLock.portrait,
      );
      expect(sentModes, ['portrait']);

      // Stacked Owner B locks landscape -> takes precedence.
      await ReaderWindowController.setOrientationLock(
        ownerB,
        ReaderOrientationLock.landscape,
      );
      expect(
        ReaderWindowController.activeOrientationLock,
        ReaderOrientationLock.landscape,
      );
      expect(sentModes, ['portrait', 'landscape']);

      // Background Owner A re-sending its unchanged portrait lock does not
      // override Owner B's active landscape lock.
      await ReaderWindowController.setOrientationLock(
        ownerA,
        ReaderOrientationLock.portrait,
      );
      expect(
        ReaderWindowController.activeOrientationLock,
        ReaderOrientationLock.landscape,
      );
      expect(sentModes, ['portrait', 'landscape']);

      // Owner B releases -> falls back cleanly to Owner A's portrait lock.
      await ReaderWindowController.setOrientationLock(
        ownerB,
        ReaderOrientationLock.auto,
      );
      expect(
        ReaderWindowController.activeOrientationLock,
        ReaderOrientationLock.portrait,
      );
      expect(sentModes, ['portrait', 'landscape', 'portrait']);

      // Owner C also requests portrait -> active stays portrait (no duplicate call).
      await ReaderWindowController.setOrientationLock(
        ownerC,
        ReaderOrientationLock.portrait,
      );
      expect(sentModes, ['portrait', 'landscape', 'portrait']);

      // Owner A releases while Owner C still holds portrait -> stays portrait.
      await ReaderWindowController.setOrientationLock(
        ownerA,
        ReaderOrientationLock.auto,
      );
      expect(
        ReaderWindowController.activeOrientationLock,
        ReaderOrientationLock.portrait,
      );
      expect(sentModes, ['portrait', 'landscape', 'portrait']);

      // Last owner (Owner C) releases -> restores auto!
      await ReaderWindowController.setOrientationLock(
        ownerC,
        ReaderOrientationLock.auto,
      );
      expect(
        ReaderWindowController.activeOrientationLock,
        ReaderOrientationLock.auto,
      );
      expect(sentModes, ['portrait', 'landscape', 'portrait', 'auto']);

      // Re-lock then call resetForTesting(): internal state resets to auto.
      await ReaderWindowController.setOrientationLock(
        ownerA,
        ReaderOrientationLock.landscape,
      );
      expect(
        ReaderWindowController.activeOrientationLock,
        ReaderOrientationLock.landscape,
      );
      ReaderWindowController.resetForTesting();
      expect(
        ReaderWindowController.activeOrientationLock,
        ReaderOrientationLock.auto,
      );

      // After reset, locking landscape again sends a fresh command.
      await ReaderWindowController.setOrientationLock(
        ownerB,
        ReaderOrientationLock.landscape,
      );
      expect(sentModes.last, 'landscape');
    });

    test('fails silently when platform channel is absent (MissingPluginException)', () async {
      final owner = Object();
      await expectLater(
        ReaderWindowController.setOrientationLock(
          owner,
          ReaderOrientationLock.portrait,
        ),
        completes,
      );
      expect(
        ReaderWindowController.activeOrientationLock,
        ReaderOrientationLock.portrait,
      );
    });
  });

  group('ReadingPaceEstimator & ReadingPaceEstimate', () {
    test('estimates pure CJK text at 450 chars/min excluding punctuation', () {
      // 1800 CJK characters with punctuation -> exactly 4.0 minutes.
      final text = List<String>.filled(180, '春风吹拂山野绿意盎然，。！？').join('\n');
      final estimate = ReadingPaceEstimator.estimateChapter(text);

      expect(estimate.cjkCharCount, 1800);
      expect(estimate.latinWordCount, 0);
      expect(estimate.chapterTotalMinutes, closeTo(4.0, 1e-6));
      expect(estimate.chapterTotalLabel, '约 4 分钟');
      expect(estimate.chapterRemainingMinutes(0.0), closeTo(4.0, 1e-6));
      expect(estimate.chapterRemainingMinutes(0.5), closeTo(2.0, 1e-6));
      expect(estimate.chapterRemainingLabel(0.5), '约 2 分钟');
      expect(estimate.chapterRemainingMinutes(1.0), 0.0);
      expect(estimate.chapterRemainingLabel(1.0), '< 1 分钟');
    });

    test('estimates pure English & numeric text at 220 words/min accurately', () {
      // 220 words including contractions, hyphenated compounds, and decimals.
      final sentence = "Don't skip well-known chapter 3.14 notes today.Next ";
      // Tokens per repeat: Don't(1), skip(2), well-known(3), chapter(4),
      // 3.14(5), notes(6), today(7), Next(8) -> 8 words.
      // 55 repeats = 440 words -> exactly 2.0 minutes.
      final text = List<String>.filled(55, sentence).join();
      final estimate = ReadingPaceEstimator.estimateChapter(text);

      expect(estimate.cjkCharCount, 0);
      expect(estimate.latinWordCount, 440);
      expect(estimate.chapterTotalMinutes, closeTo(2.0, 1e-6));
      expect(estimate.chapterTotalLabel, '约 2 分钟');
    });

    test('handles mixed CJK + English + numbers cleanly without double counting', () {
      const sample = '阅读Flutter 3.24文档，体验ReadVibe阅读器！';
      final estimate = ReadingPaceEstimator.estimateChapter(sample);

      // CJK: 阅 读 文 档 体 验 阅 读 器 = 9 chars
      // Latin/numeric: Flutter, 3.24, ReadVibe = 3 words
      expect(estimate.cjkCharCount, 9);
      expect(estimate.latinWordCount, 3);
      expect(
        estimate.chapterTotalMinutes,
        closeTo(9 / 450.0 + 3 / 220.0, 1e-9),
      );
      expect(estimate.chapterTotalLabel, '< 1 分钟');
    });

    test('handles empty text, progress clamping, book remaining minutes, and >60 min formatting', () {
      final empty = ReadingPaceEstimator.estimateChapter('   \n\t ，。！... ');
      expect(empty.isEmpty, isTrue);
      expect(empty.cjkCharCount, 0);
      expect(empty.latinWordCount, 0);
      expect(empty.chapterTotalMinutes, 0.0);
      expect(empty.chapterRemainingMinutes(0.0), 0.0);
      expect(empty.chapterRemainingMinutes(0.5), 0.0);
      expect(empty.chapterRemainingMinutes(1.0), 0.0);
      expect(empty.chapterTotalLabel, '< 1 分钟');

      // Progress edge clamping (negative, >1, NaN).
      final sample = ReadingPaceEstimator.estimateChapter('字' * 900); // 2.0 min
      expect(sample.chapterRemainingMinutes(-0.5), closeTo(2.0, 1e-6));
      expect(sample.chapterRemainingMinutes(1.5), 0.0);
      expect(sample.chapterRemainingMinutes(double.nan), closeTo(2.0, 1e-6));

      // Book remaining estimation & label formatting.
      expect(ReadingPaceEstimator.bookRemainingMinutes(0), 0.0);
      expect(ReadingPaceEstimator.bookRemainingMinutes(-100), 0.0);
      expect(
        ReadingPaceEstimator.bookRemainingMinutes(33750),
        closeTo(75.0, 1e-6),
      );
      expect(sample.bookRemainingLabel(33750), '约 1 小时 15 分');
      expect(sample.bookRemainingLabel(27000), '约 1 小时');
      expect(sample.bookRemainingLabel(1800), '约 4 分钟');
      expect(sample.bookRemainingLabel(200), '< 1 分钟');

      // Remaining word count across chapters.
      final remainingWords = ReadingPaceEstimator.computeRemainingBookWordCount(
        chapterWordCounts: const <int>[1000, 2000, 3000],
        currentChapterIndex: 1,
        chapterProgress: 0.5,
      );
      expect(remainingWords, 4000); // 50% of 2000 + 3000

      // Formatting boundaries.
      expect(ReadingPaceEstimator.formatDurationMinutes(double.nan), '< 1 分钟');
      expect(ReadingPaceEstimator.formatDurationMinutes(0.0), '< 1 分钟');
      expect(ReadingPaceEstimator.formatDurationMinutes(0.95), '< 1 分钟');
      expect(ReadingPaceEstimator.formatDurationMinutes(1.0), '约 1 分钟');
      expect(ReadingPaceEstimator.formatDurationMinutes(4.2), '约 4 分钟');
      expect(ReadingPaceEstimator.formatDurationMinutes(59.4), '约 59 分钟');
      expect(ReadingPaceEstimator.formatDurationMinutes(59.6), '约 1 小时');
      expect(ReadingPaceEstimator.formatDurationMinutes(60.0), '约 1 小时');
      expect(ReadingPaceEstimator.formatDurationMinutes(75.0), '约 1 小时 15 分');
      expect(ReadingPaceEstimator.formatDurationMinutes(125.0), '约 2 小时 5 分');
    });
  });

  group('DayNightThemeHelper', () {
    test('classifies all 7 ReaderThemeMode values accurately under light and dark system brightness', () {
      for (final lightTheme in const [
        ReaderThemeMode.light,
        ReaderThemeMode.warm,
        ReaderThemeMode.sage,
      ]) {
        expect(
          DayNightThemeHelper.isDarkReaderTheme(lightTheme, Brightness.light),
          isFalse,
        );
        expect(
          DayNightThemeHelper.isDarkReaderTheme(lightTheme, Brightness.dark),
          isFalse,
        );
      }

      for (final darkTheme in const [
        ReaderThemeMode.dark,
        ReaderThemeMode.midnight,
        ReaderThemeMode.black,
      ]) {
        expect(
          DayNightThemeHelper.isDarkReaderTheme(darkTheme, Brightness.light),
          isTrue,
        );
        expect(
          DayNightThemeHelper.isDarkReaderTheme(darkTheme, Brightness.dark),
          isTrue,
        );
      }

      expect(
        DayNightThemeHelper.isDarkReaderTheme(
          ReaderThemeMode.system,
          Brightness.light,
        ),
        isFalse,
      );
      expect(
        DayNightThemeHelper.isDarkReaderTheme(
          ReaderThemeMode.system,
          Brightness.dark,
        ),
        isTrue,
      );
    });

    test('roundtrips sage <-> midnight and warm <-> black while remembering both sides', () {
      // sage -> midnight -> sage
      final toNight = DayNightThemeHelper.resolveDayNightToggle(
        ReaderThemeMode.sage,
        lastLight: ReaderThemeMode.warm,
        lastDark: ReaderThemeMode.midnight,
        systemBrightness: Brightness.light,
      );
      expect(toNight.nextTheme, ReaderThemeMode.midnight);
      expect(toNight.nextLastLight, ReaderThemeMode.sage);
      expect(toNight.nextLastDark, ReaderThemeMode.midnight);

      final backToSage = DayNightThemeHelper.resolveDayNightToggle(
        toNight.nextTheme,
        lastLight: toNight.nextLastLight,
        lastDark: toNight.nextLastDark,
        systemBrightness: Brightness.light,
      );
      expect(backToSage.nextTheme, ReaderThemeMode.sage);
      expect(backToSage.nextLastLight, ReaderThemeMode.sage);
      expect(backToSage.nextLastDark, ReaderThemeMode.midnight);

      // black -> warm -> black
      final toWarm = DayNightThemeHelper.resolveDayNightToggle(
        ReaderThemeMode.black,
        lastLight: ReaderThemeMode.warm,
        lastDark: ReaderThemeMode.dark,
        systemBrightness: Brightness.light,
      );
      expect(toWarm.nextTheme, ReaderThemeMode.warm);
      expect(toWarm.nextLastLight, ReaderThemeMode.warm);
      expect(toWarm.nextLastDark, ReaderThemeMode.black);

      final backToBlack = DayNightThemeHelper.resolveDayNightToggle(
        toWarm.nextTheme,
        lastLight: toWarm.nextLastLight,
        lastDark: toWarm.nextLastDark,
        systemBrightness: Brightness.light,
      );
      expect(backToBlack.nextTheme, ReaderThemeMode.black);
      expect(backToBlack.nextLastLight, ReaderThemeMode.warm);
      expect(backToBlack.nextLastDark, ReaderThemeMode.black);
    });

    test('handles system theme under both brightness modes and sanitizes invalid favorites', () {
      // System (light) preserves remembered sage and jumps to remembered black.
      final fromSystemLight = DayNightThemeHelper.resolveDayNightToggle(
        ReaderThemeMode.system,
        lastLight: ReaderThemeMode.sage,
        lastDark: ReaderThemeMode.black,
        systemBrightness: Brightness.light,
      );
      expect(fromSystemLight.nextTheme, ReaderThemeMode.black);
      expect(fromSystemLight.nextLastLight, ReaderThemeMode.sage);
      expect(fromSystemLight.nextLastDark, ReaderThemeMode.black);

      // System (dark) preserves remembered midnight and jumps to remembered light.
      final fromSystemDark = DayNightThemeHelper.resolveDayNightToggle(
        ReaderThemeMode.system,
        lastLight: ReaderThemeMode.light,
        lastDark: ReaderThemeMode.midnight,
        systemBrightness: Brightness.dark,
      );
      expect(fromSystemDark.nextTheme, ReaderThemeMode.light);
      expect(fromSystemDark.nextLastLight, ReaderThemeMode.light);
      expect(fromSystemDark.nextLastDark, ReaderThemeMode.midnight);

      // Swapped/invalid favorites are normalized so polarity always flips safely.
      final sanitized = DayNightThemeHelper.resolveDayNightToggle(
        ReaderThemeMode.light,
        lastLight: ReaderThemeMode.black,
        lastDark: ReaderThemeMode.warm,
        systemBrightness: Brightness.light,
      );
      expect(sanitized.nextTheme, ReaderThemeMode.midnight);
      expect(sanitized.nextLastLight, ReaderThemeMode.light);
      expect(sanitized.nextLastDark, ReaderThemeMode.midnight);
    });
  });

  group('ReaderFocusRulerOverlay', () {
    test('uses adaptive curtain alpha and WCAG AA contrast on drag pill across all 6 concrete themes', () {
      for (final mode in _allConcreteThemes) {
        final colors = AppTheme.getReaderTheme(mode);
        final curtain = ReaderFocusRulerOverlay.computeCurtainColor(colors);
        final isDark = AppOverlayTheme.isDark(colors);

        expect(
          curtain.a,
          closeTo(
            isDark
                ? ReaderFocusRulerOverlay.darkCurtainAlpha
                : ReaderFocusRulerOverlay.lightCurtainAlpha,
            1e-4,
          ),
          reason: '$mode curtain alpha mismatch',
        );

        final pillSurface = ReaderFocusRulerOverlay.computePillSurfaceColor(
          colors,
        );
        final contrast = wcagContrastRatio(colors.accent, pillSurface);
        expect(
          contrast,
          greaterThanOrEqualTo(4.5),
          reason: '$mode drag pill accent contrast was $contrast (< 4.5)',
        );
      }
    });

    testWidgets('supports vertical thumb drag, safe inset clamping, resize ratio memory, and non-blocking text taps', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0; // 360x800 logical
      addTearDown(tester.view.reset);

      var topTaps = 0;
      var bandTaps = 0;
      var bottomTaps = 0;
      final reportedRatios = <double>[];
      final sage = AppTheme.getReaderTheme(ReaderThemeMode.sage);

      await tester.pumpWidget(
        _themedHarness(
          colors: sage,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Column(
                children: [
                  Expanded(
                    child: GestureDetector(
                      key: const ValueKey<String>('tap-top'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => topTaps++,
                      child: const SizedBox.expand(),
                    ),
                  ),
                  Expanded(
                    child: GestureDetector(
                      key: const ValueKey<String>('tap-middle'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => bandTaps++,
                      child: const SizedBox.expand(),
                    ),
                  ),
                  Expanded(
                    child: GestureDetector(
                      key: const ValueKey<String>('tap-bottom'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => bottomTaps++,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ],
              ),
              Positioned.fill(
                child: ReaderFocusRulerOverlay(
                  colors: sage,
                  bandHeight: 120.0,
                  topInset: 40.0,
                  bottomInset: 60.0,
                  initialVerticalRatio: 0.5,
                  onVerticalRatioChanged: reportedRatios.add,
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pump();

      // Verify zero BackdropFilter and zero Opacity (zero saveLayer).
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(Opacity), findsNothing);

      // Verify handle dimensions (26x44dp).
      final handleFinder = find.byKey(ReaderFocusRulerOverlay.dragHandleKey);
      expect(handleFinder, findsOneWidget);
      final handleSize = tester.getSize(handleFinder);
      expect(handleSize.width, closeTo(26.0, 0.01));
      expect(handleSize.height, closeTo(44.0, 0.01));

      // Tapping top curtain, clear band, and bottom curtain passes straight
      // through to the underlying reading layer.
      await tester.tapAt(const Offset(160, 80));
      await tester.tapAt(const Offset(160, 400));
      await tester.tapAt(const Offset(160, 700));
      await tester.pump();
      expect(topTaps, 1);
      expect(bandTaps, 1);
      expect(bottomTaps, 1);

      // Drag handle downward way past bottom inset -> must clamp strictly.
      await tester.drag(handleFinder, const Offset(0, 900));
      await tester.pump();
      expect(reportedRatios, isNotEmpty);
      expect(reportedRatios.last, closeTo(1.0, 1e-6));

      final bottomCurtainRectAtMax = tester.getRect(
        find.byKey(ReaderFocusRulerOverlay.bottomCurtainKey),
      );
      // Viewport 800 - bottomInset 60 = 740 -> bottom curtain starts at 740.
      expect(bottomCurtainRectAtMax.top, closeTo(740.0, 0.5));

      // Drag handle upward way past top inset -> must clamp strictly at topInset.
      await tester.drag(handleFinder, const Offset(0, -1200));
      await tester.pump();
      expect(reportedRatios.last, closeTo(0.0, 1e-6));

      final topCurtainRectAtMin = tester.getRect(
        find.byKey(ReaderFocusRulerOverlay.topCurtainKey),
      );
      expect(topCurtainRectAtMin.height, closeTo(40.0, 0.5));

      // Drag to middle (~50% of 580dp travelRange = 290dp down).
      await tester.drag(handleFinder, const Offset(0, 290));
      await tester.pump();
      final ratioBeforeResize = reportedRatios.last;
      expect(ratioBeforeResize, closeTo(0.5, 0.05));

      // Resize viewport to compact landscape (720x360 logical) -> ratio preserved
      // and band remains clamped safely within insets!
      tester.view.physicalSize = const Size(2160, 1080);
      await tester.pump();

      final topCurtainAfterResize = tester.getRect(
        find.byKey(ReaderFocusRulerOverlay.topCurtainKey),
      );
      // Available = 360 - 40 - 60 = 260, band = 120, travel = 140
      final expectedBandTop = 40.0 + ratioBeforeResize * 140.0;
      expect(topCurtainAfterResize.height, closeTo(expectedBandTop, 1.0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders cleanly across all 6 concrete themes at 1.5x text scale and 320dp width with zero overflow and zero BackdropFilter', (
      tester,
    ) async {
      // Narrow 320dp viewport at 1.5x text scale.
      tester.view.physicalSize = const Size(960, 1920);
      tester.view.devicePixelRatio = 3.0; // 320x640 logical
      addTearDown(tester.view.reset);

      for (final mode in _allConcreteThemes) {
        final colors = AppTheme.getReaderTheme(mode);
        for (final textScale in const <double>[1.0, 1.5]) {
          await tester.pumpWidget(
            _themedHarness(
              colors: colors,
              textScale: textScale,
              padding: const EdgeInsets.fromLTRB(8, 28, 8, 20),
              child: ReaderFocusRulerOverlay(
                colors: colors,
                bandHeight: 124.0,
                topInset: 28.0,
                bottomInset: 24.0,
                rightInset: 4.0,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    '专注阅读行尺在长篇护眼模式下柔和遮罩上下文区域，避免视线跳行。',
                    style: TextStyle(color: colors.text, fontSize: 18),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          expect(
            tester.takeException(),
            isNull,
            reason: 'Overflow or render exception in $mode @ ${textScale}x',
          );
          expect(find.byType(BackdropFilter), findsNothing);
          expect(find.byType(Opacity), findsNothing);
          expect(
            find.byKey(ReaderFocusRulerOverlay.topCurtainKey),
            findsOneWidget,
          );
          expect(
            find.byKey(ReaderFocusRulerOverlay.bottomCurtainKey),
            findsOneWidget,
          );
          expect(
            find.byKey(ReaderFocusRulerOverlay.topHairlineKey),
            findsOneWidget,
          );
          expect(
            find.byKey(ReaderFocusRulerOverlay.bottomHairlineKey),
            findsOneWidget,
          );
          expect(
            find.byKey(ReaderFocusRulerOverlay.dragHandleKey),
            findsOneWidget,
          );
        }
      }
    });

    testWidgets('hides overlay cleanly when enabled is false while preserving child', (
      tester,
    ) async {
      final midnight = AppTheme.getReaderTheme(ReaderThemeMode.midnight);
      await tester.pumpWidget(
        _themedHarness(
          colors: midnight,
          child: ReaderFocusRulerOverlay(
            colors: midnight,
            enabled: false,
            child: const Center(child: Text('正文内容')),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('正文内容'), findsOneWidget);
      expect(find.byKey(ReaderFocusRulerOverlay.dragHandleKey), findsNothing);
      expect(find.byKey(ReaderFocusRulerOverlay.topCurtainKey), findsNothing);
    });

    testWidgets('allows vertical scrolling through reading area without interference', (
      tester,
    ) async {
      final warm = AppTheme.getReaderTheme(ReaderThemeMode.warm);
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);

      await tester.pumpWidget(
        _themedHarness(
          colors: warm,
          child: ReaderFocusRulerOverlay(
            colors: warm,
            bandHeight: 124.0,
            child: ListView.builder(
              controller: scrollController,
              itemCount: 40,
              itemExtent: 48,
              itemBuilder: (context, index) => Text('第 $index 段正文内容'),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(scrollController.offset, 0.0);
      await tester.dragFrom(const Offset(160, 320), const Offset(0, -180));
      await tester.pumpAndSettle();
      expect(scrollController.offset, greaterThan(100.0));
    });
  });
}
