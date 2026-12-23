import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:readvibe/models/book.dart';
import 'package:readvibe/models/reader_settings.dart';
import 'package:readvibe/repositories/reader_repositories.dart';
import 'package:readvibe/theme/app_overlay_theme.dart';
import 'package:readvibe/theme/app_theme.dart';
import 'package:readvibe/widgets/font_settings_section.dart';
import 'package:readvibe/widgets/global_settings_sheet.dart';
import 'package:readvibe/widgets/reader_settings_sheet.dart';
import 'package:readvibe/widgets/shelf_continue_card.dart';

double _contrastRatio(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

Widget _harness({
  required Widget child,
  required ReaderThemeColors colors,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: AppTheme.theme,
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
      ),
      child: AppOverlayTheme(colors: colors, child: inner!),
    ),
    home: Scaffold(
      backgroundColor: colors.background,
      body: child,
    ),
  );
}

const _allThemes = <ReaderThemeMode>[
  ReaderThemeMode.light,
  ReaderThemeMode.warm,
  ReaderThemeMode.dark,
  ReaderThemeMode.black,
];

void main() {
  group('ReaderSettings v8 model, presets & backward compatibility', () {
    test('v8 JSON roundtrip preserves all comfort fields and value equality', () {
      const original = ReaderSettings(
        fontSize: 21.0,
        lineHeight: 1.95,
        theme: ReaderThemeMode.black,
        fontWeight: ReaderFontWeight.bold,
        fontFamily: ReaderSettings.builtinSerifFamily,
        importedFontFamily: 'CustomSerif',
        importedFontName: '霞鹜文楷',
        importedFontPath: '/tmp/lxgw.ttf',
        pageMargin: ReaderPageMargin.wide,
        paragraphSpacing: ReaderParagraphSpacing.blankLine,
        readingMode: ReaderReadingMode.simulation,
        simulationPageTurnEffect: SimulationPageTurnEffect.smooth,
        automaticUpdateChecks: true,
        autoResumeLastRead: false,
        volumeKeyPageTurn: false,
        oneHandedTapMode: OneHandedTapMode.leftHanded,
        showReadingStatusBar: false,
        leftEdgeBrightnessGesture: false,
        extraDimLevel: 0.45,
        warmEyeShield: 0.28,
        eyeRestReminderMinutes: 45,
        autoScrollSpeed: 1.75,
        ttsRate: 1.35,
        ttsPitch: 1.15,
        ttsVoiceName: 'zh-CN-local-a',
        showContinueReadingCard: false,
      );

      final json = original.toJson();
      expect(json['schemaVersion'], 8);
      expect(ReaderSettings.schemaVersion, 8);

      final restored = ReaderSettings.fromJson(json);
      expect(restored, equals(original));
      expect(restored.hashCode, equals(original.hashCode));
      expect(restored.fontSize, 21.0);
      expect(restored.lineHeight, 1.95);
      expect(restored.volumeKeyPageTurn, isFalse);
      expect(restored.oneHandedTapMode, OneHandedTapMode.leftHanded);
      expect(restored.showReadingStatusBar, isFalse);
      expect(restored.leftEdgeBrightnessGesture, isFalse);
      expect(restored.extraDimLevel, 0.45);
      expect(restored.warmEyeShield, 0.28);
      expect(restored.eyeRestReminderMinutes, 45);
      expect(restored.autoScrollSpeed, 1.75);
      expect(restored.ttsRate, 1.35);
      expect(restored.ttsPitch, 1.15);
      expect(restored.ttsVoiceName, 'zh-CN-local-a');
      expect(restored.showContinueReadingCard, isFalse);

      final clearedVoice = restored.copyWith(clearTtsVoiceName: true);
      expect(clearedVoice.ttsVoiceName, isNull);
      expect(clearedVoice, isNot(equals(original)));
    });

    test('v7 JSON migrates cleanly with safe defaults for all new v8 fields', () {
      final legacyV7 = <String, dynamic>{
        'schemaVersion': 7,
        'fontSize': 22.0,
        'lineHeight': 1.8,
        'theme': 'warm',
        'fontWeight': 'regular',
        'fontFamily': 'SourceHanSerifSC',
        'pageMargin': 'medium',
        'paragraphSpacing': 'blankLine',
        'readingMode': 'chapter',
        'simulationPageTurnEffect': 'simulation',
        'automaticUpdateChecks': false,
        'autoResumeLastRead': true,
      };

      final parsed = ReaderSettings.fromJson(legacyV7);
      expect(parsed.fontSize, 22.0);
      expect(parsed.theme, ReaderThemeMode.warm);
      expect(parsed.paragraphSpacing, ReaderParagraphSpacing.blankLine);
      expect(parsed.volumeKeyPageTurn, isTrue);
      expect(parsed.oneHandedTapMode, OneHandedTapMode.standard);
      expect(parsed.showReadingStatusBar, isTrue);
      expect(parsed.leftEdgeBrightnessGesture, isTrue);
      expect(parsed.extraDimLevel, 0.0);
      expect(parsed.warmEyeShield, 0.0);
      expect(parsed.eyeRestReminderMinutes, 0);
      expect(parsed.autoScrollSpeed, 1.0);
      expect(parsed.ttsRate, 1.0);
      expect(parsed.ttsPitch, 1.0);
      expect(parsed.ttsVoiceName, isNull);
      expect(parsed.showContinueReadingCard, isTrue);
    });

    test('out-of-range numeric comfort fields clamp cleanly in copyWith & fromJson', () {
      final clampedJson = ReaderSettings.fromJson(<String, dynamic>{
        'schemaVersion': 8,
        'extraDimLevel': 0.99,
        'warmEyeShield': -0.5,
        'eyeRestReminderMinutes': 50,
        'autoScrollSpeed': 10.0,
        'ttsRate': 0.1,
        'ttsPitch': 5.0,
      });
      expect(clampedJson.extraDimLevel, 0.60);
      expect(clampedJson.warmEyeShield, 0.0);
      expect(clampedJson.eyeRestReminderMinutes, 45);
      expect(clampedJson.autoScrollSpeed, 3.0);
      expect(clampedJson.ttsRate, 0.6);
      expect(clampedJson.ttsPitch, 1.4);

      final clampedCopy = const ReaderSettings().copyWith(
        extraDimLevel: 1.5,
        warmEyeShield: 0.9,
        autoScrollSpeed: 0.1,
        ttsRate: 9.0,
        ttsPitch: 0.2,
      );
      expect(clampedCopy.extraDimLevel, 0.60);
      expect(clampedCopy.warmEyeShield, 0.40);
      expect(clampedCopy.autoScrollSpeed, 0.5);
      expect(clampedCopy.ttsRate, 2.5);
      expect(clampedCopy.ttsPitch, 0.7);
    });

    test('ReadingComfortPreset applyPreset and matchingPreset roundtrip across all 4 presets', () {
      const base = ReaderSettings();
      expect(base.matchingPreset, ReadingComfortPreset.balanced);

      final longRead = base.applyPreset(ReadingComfortPreset.longRead);
      expect(longRead.fontSize, 21.0);
      expect(longRead.lineHeight, 1.95);
      expect(longRead.pageMargin, ReaderPageMargin.wide);
      expect(longRead.paragraphSpacing, ReaderParagraphSpacing.blankLine);
      expect(longRead.usesBuiltinSerif, isTrue);
      expect(longRead.matchingPreset, ReadingComfortPreset.longRead);
      // Preserves Kaiti choice if user switches from Serif to Kaiti in longRead.
      expect(
        longRead
            .copyWith(fontFamily: ReaderSettings.builtinKaitiFamily)
            .matchingPreset,
        ReadingComfortPreset.longRead,
      );
      // Preserves longRead match after JSON roundtrip (21pt must not snap away).
      expect(
        ReaderSettings.fromJson(longRead.toJson()).matchingPreset,
        ReadingComfortPreset.longRead,
      );

      final compact = longRead.applyPreset(ReadingComfortPreset.compact);
      expect(compact.fontSize, 18.0);
      expect(compact.lineHeight, 1.6);
      expect(compact.pageMargin, ReaderPageMargin.compact);
      expect(compact.paragraphSpacing, ReaderParagraphSpacing.none);
      expect(compact.matchingPreset, ReadingComfortPreset.compact);

      final largePrint = compact.applyPreset(ReadingComfortPreset.largePrint);
      expect(largePrint.fontSize, 24.0);
      expect(largePrint.lineHeight, 2.0);
      expect(largePrint.pageMargin, ReaderPageMargin.medium);
      expect(largePrint.fontWeight, ReaderFontWeight.bold);
      expect(largePrint.paragraphSpacing, ReaderParagraphSpacing.blankLine);
      expect(largePrint.matchingPreset, ReadingComfortPreset.largePrint);

      final balanced = largePrint.applyPreset(ReadingComfortPreset.balanced);
      expect(balanced.matchingPreset, ReadingComfortPreset.balanced);

      // Custom adjustment clears preset match cleanly.
      expect(balanced.copyWith(fontSize: 23.0).matchingPreset, isNull);
    });
  });

  group('FontSettingsSection inline subtraction', () {
    testWidgets('uses inline +导入 / 更换 pill instead of permanent full-width button', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      var importTapped = 0;
      for (final mode in _allThemes) {
        final colors = AppTheme.getReaderTheme(mode);
        await tester.pumpWidget(
          _harness(
            colors: colors,
            textScale: 1.5,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: FontSettingsSection(
                settings: const ReaderSettings(),
                colors: colors,
                onChange: (_) {},
                onImportFont: () async => importTapped++,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('导入 .ttf / .otf 字体'), findsNothing);
        expect(find.byType(OutlinedButton), findsNothing);
        expect(find.bySemanticsLabel('导入本地字体'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }

      await tester.tap(find.bySemanticsLabel('导入本地字体'));
      await tester.pumpAndSettle();
      expect(importTapped, 1);

      // With an imported font present, shows 更换 inline pill cleanly.
      await tester.pumpWidget(
        _harness(
          colors: AppTheme.getReaderTheme(ReaderThemeMode.dark),
          textScale: 1.5,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: FontSettingsSection(
              settings: const ReaderSettings(
                importedFontFamily: 'MyFont',
                importedFontName: '霞鹜文楷',
                importedFontPath: '/tmp/font.ttf',
              ),
              colors: AppTheme.getReaderTheme(ReaderThemeMode.dark),
              onChange: (_) {},
              onImportFont: () async => importTapped++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('更换'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('ReaderSettingsSheet 3-tab comfort redesign', () {
    testWidgets('switches across 排版 / 翻页 / 护眼 tabs and updates comfort settings', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      var current = const ReaderSettings();
      double? brightness = 0.65;
      var autoScrollStarted = 0;
      var ttsStarted = 0;

      await tester.pumpWidget(
        _harness(
          colors: AppTheme.getReaderTheme(ReaderThemeMode.warm),
          child: StatefulBuilder(
            builder: (context, setInner) => Align(
              alignment: Alignment.bottomCenter,
              child: ReaderSettingsSheet(
                settings: current,
                colors: AppTheme.getReaderTheme(ReaderThemeMode.warm),
                onChange: (next) => setInner(() => current = next),
                onImportFont: () async {},
                brightness: brightness,
                onBrightnessChanged: (v) => setInner(() => brightness = v),
                onStartAutoScroll: () => autoScrollStarted++,
                onStartTts: () => ttsStarted++,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tab 0 (排版): apply 长篇护眼 preset in 1 tap.
      expect(find.text('舒适预设'), findsOneWidget);
      await tester.tap(find.text('长篇护眼'));
      await tester.pumpAndSettle();
      expect(current.matchingPreset, ReadingComfortPreset.longRead);
      expect(current.fontSize, 21.0);
      expect(current.lineHeight, 1.95);

      // Stepper A+ increases font size cleanly.
      await tester.tap(find.byTooltip('增大字号'));
      await tester.pumpAndSettle();
      expect(current.fontSize, 22.0);

      // Quick-tap font size option also works directly.
      await tester.tap(find.text('24'));
      await tester.pumpAndSettle();
      expect(current.fontSize, 24.0);

      // Switch to Tab 1 (翻页).
      await tester.tap(find.text('翻页'));
      await tester.pumpAndSettle();
      expect(find.text('单手翻页'), findsOneWidget);
      expect(find.text('音量键翻页'), findsOneWidget);

      await tester.tap(find.text('单手顺手'));
      await tester.pumpAndSettle();
      expect(current.oneHandedTapMode, OneHandedTapMode.nextEverywhere);

      await tester.ensureVisible(find.text('自动滚屏'));
      await tester.tap(find.text('自动滚屏'));
      await tester.tap(find.text('离线听书'));
      await tester.pumpAndSettle();
      expect(autoScrollStarted, 1);
      expect(ttsStarted, 1);

      // Switch to Tab 2 (护眼).
      await tester.tap(find.text('护眼'));
      await tester.pumpAndSettle();
      expect(find.text('深夜压暗'), findsOneWidget);
      expect(find.text('暖光护眼滤镜'), findsOneWidget);

      await tester.tap(find.text('跟随系统'));
      await tester.pumpAndSettle();
      expect(brightness, isNull);

      await tester.tap(find.text('30%'));
      await tester.pumpAndSettle();
      expect(current.extraDimLevel, 0.30);

      await tester.tap(find.text('柔和'));
      await tester.pumpAndSettle();
      expect(current.warmEyeShield, 0.28);

      await tester.ensureVisible(find.text('45分'));
      await tester.tap(find.text('45分'));
      await tester.pumpAndSettle();
      expect(current.eyeRestReminderMinutes, 45);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders all 3 tabs with zero overflow across all 4 themes at 1.5x text scale', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      for (final mode in _allThemes) {
        final colors = AppTheme.getReaderTheme(mode);
        for (final tab in const <int>[0, 1, 2]) {
          await tester.pumpWidget(
            _harness(
              colors: colors,
              textScale: 1.5,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: ReaderSettingsSheet(
                  settings: const ReaderSettings(
                    readingMode: ReaderReadingMode.simulation,
                  ),
                  colors: colors,
                  initialTab: tab,
                  onChange: (_) {},
                  onImportFont: () async {},
                  brightness: 0.4,
                  onBrightnessChanged: (_) {},
                  onStartAutoScroll: () {},
                  onStartTts: () {},
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'Overflow or error on $mode tab $tab at 1.5x text scale',
          );
        }
      }
    });
  });

  group('GlobalSettingsSheet declutter, stats card & collapsible storage', () {
    StorageUsageReport sampleReport() => const StorageUsageReport(
      bookCount: 12,
      bookPayloadBytes: 4 * 1024 * 1024,
      epubResourceBytes: 2 * 1024 * 1024,
      wordResourceBytes: 0,
      pdfCopyBytes: 8 * 1024 * 1024,
      fontBytes: 1024 * 1024,
      cacheBytes: 512 * 1024,
    );

    testWidgets('shows calm empty reading card, stats card, continue-card toggle, and collapsible storage', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      var settings = const ReaderSettings();
      final colors = AppTheme.getReaderTheme(ReaderThemeMode.light);

      // 1. Zero reading stats -> serene "开始今天的第一页".
      await tester.pumpWidget(
        _harness(
          colors: colors,
          child: GlobalSettingsSheet(
            settings: settings,
            colors: colors,
            onChange: (next) => settings = next,
            onImportFont: () async {},
            onCheckUpdate: () async {},
            onMeasureStorage: () async => sampleReport(),
            onClearCaches: () async => 512 * 1024,
            applicationVersion: '0.8.12',
            privateShelfConfigured: false,
            privateShelfOpen: false,
            onPrivateShelf: () {},
            onPrivateShelfSettings: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('阅读时光'), findsOneWidget);
      expect(find.text('开始今天的第一页'), findsOneWidget);
      expect(find.text('书架顶部“继续阅读”卡片'), findsOneWidget);

      // Storage breakdown is collapsed behind "查看明细" by default.
      expect(find.textContaining('可清理缓存 512 KB'), findsOneWidget);
      expect(find.text('查看明细'), findsOneWidget);

      await tester.ensureVisible(find.text('查看明细'));
      await tester.tap(find.text('查看明细'));
      await tester.pumpAndSettle();
      expect(find.text('收起明细'), findsOneWidget);
      expect(find.text('EPUB 图片与字体'), findsOneWidget);

      // 2. Populated reading stats across all 4 themes at 1.5x text scale.
      for (final mode in _allThemes) {
        final themeColors = AppTheme.getReaderTheme(mode);
        await tester.pumpWidget(
          _harness(
            colors: themeColors,
            textScale: 1.5,
            child: SizedBox(
              width: 312,
              child: GlobalSettingsSheet(
                settings: settings,
                colors: themeColors,
                onChange: (next) => settings = next,
                onImportFont: () async {},
                onCheckUpdate: () async {},
                onMeasureStorage: () async => sampleReport(),
                onClearCaches: () async => 0,
                applicationVersion: '0.8.12',
                privateShelfConfigured: true,
                privateShelfOpen: false,
                onPrivateShelf: () {},
                onPrivateShelfSettings: () {},
                onOpenNotes: () {},
                onOpenBackup: () {},
                todayReadingMinutes: 35,
                readingStreakDays: 6,
                totalReadingMinutes: 420,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('35 分钟'), findsOneWidget);
        expect(find.text('6 天'), findsOneWidget);
        expect(find.text('7 小时'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('ShelfContinueCard editorial hero resume card', () {
    testWidgets('renders text & PDF books across all 4 themes at 1.0x & 1.5x with zero overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      final textBook = Book(
        id: 'b_text',
        title: '三体全集：一个特别长的测试书名用来验证高缩放下的折行',
        author: '刘慈欣',
        format: BookFormat.epub,
        chapters: const [],
        chapterCount: 40,
        importDate: DateTime(2026),
      );
      final pdfBook = Book(
        id: 'b_pdf',
        title: 'Designing Data-Intensive Applications',
        format: BookFormat.pdf,
        chapters: const [],
        pageCount: 612,
        importDate: DateTime(2026),
      );

      var resumed = 0;
      var dismissed = 0;

      for (final mode in _allThemes) {
        final colors = AppTheme.getReaderTheme(mode);
        // Verify WCAG AA contrast for accent button text & secondary meta.
        expect(
          _contrastRatio(AppOverlayTheme.onAccent(colors), colors.accent),
          greaterThanOrEqualTo(4.5),
          reason: '$mode resume pill button text contrast',
        );
        for (final scale in const <double>[1.0, 1.5]) {
          await tester.pumpWidget(
            _harness(
              colors: colors,
              textScale: scale,
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    ShelfContinueCard(
                      book: textBook,
                      progress: ReadingProgress(
                        bookId: 'b_text',
                        chapterIndex: 11,
                        scrollProgress: 0.4,
                        lastReadDate: DateTime(2026),
                      ),
                      colors: colors,
                      todayReadingMinutes: 28,
                      onResume: () => resumed++,
                      onDismiss: () => dismissed++,
                    ),
                    ShelfContinueCard(
                      book: pdfBook,
                      progress: ReadingProgress(
                        bookId: 'b_pdf',
                        chapterIndex: 149,
                        scrollProgress: 0.25,
                        lastReadDate: DateTime(2026),
                      ),
                      colors: colors,
                      onResume: () => resumed++,
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('继续阅读'), findsNWidgets(2));
          expect(find.text('今日 28 分钟'), findsOneWidget);
          expect(find.textContaining('第 12 章'), findsOneWidget);
          expect(find.textContaining('第 150 / 612 页'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      }

      await tester.tap(find.text('继续').first);
      await tester.pumpAndSettle();
      expect(resumed, 1);

      await tester.tap(find.byTooltip('隐藏继续阅读卡片'));
      await tester.pumpAndSettle();
      expect(dismissed, 1);
    });
  });
}
