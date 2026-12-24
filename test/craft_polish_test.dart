import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:readvibe/controllers/reader_jump_history_controller.dart';
import 'package:readvibe/models/book.dart';
import 'package:readvibe/models/reader_note.dart';
import 'package:readvibe/models/reader_settings.dart';
import 'package:readvibe/repositories/reader_repositories.dart';
import 'package:readvibe/services/private_shelf_lock.dart';
import 'package:readvibe/services/text_polish_service.dart';
import 'package:readvibe/theme/app_overlay_theme.dart';
import 'package:readvibe/theme/app_theme.dart';
import 'package:readvibe/theme/reader_comfort_palettes.dart';
import 'package:readvibe/widgets/app_segmented_control.dart';
import 'package:readvibe/widgets/app_sheet.dart';
import 'package:readvibe/widgets/app_toast.dart';
import 'package:readvibe/widgets/chapter_list.dart';
import 'package:readvibe/widgets/global_settings_sheet.dart';
import 'package:readvibe/widgets/private_shelf_sheets.dart';
import 'package:readvibe/widgets/reader_auto_scroll_bar.dart';
import 'package:readvibe/widgets/reader_jump_back_pill.dart';
import 'package:readvibe/widgets/reader_quote_card_sheet.dart';
import 'package:readvibe/widgets/reader_status_footer.dart';
import 'package:readvibe/widgets/text_polish_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

const List<ReaderThemeMode> _sixConcreteThemes = <ReaderThemeMode>[
  ReaderThemeMode.light,
  ReaderThemeMode.warm,
  ReaderThemeMode.sage,
  ReaderThemeMode.dark,
  ReaderThemeMode.midnight,
  ReaderThemeMode.black,
];

Widget _harness({
  required ReaderThemeColors colors,
  required Widget child,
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

void _setNarrow320Viewport(WidgetTester tester, {double heightDp = 700}) {
  tester.view.devicePixelRatio = 3.0;
  tester.view.physicalSize = Size(320.0 * 3.0, heightDp * 3.0);
  addTearDown(tester.view.reset);
}

double _contrastRatio(Color foreground, Color background) {
  final effectiveFg = foreground.a < 1.0
      ? Color.alphaBlend(foreground, background)
      : foreground;
  final l1 = effectiveFg.computeLuminance();
  final l2 = background.computeLuminance();
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('1. ChapterListSheet reverse-order toggle, active indicator & progress summary', () {
    testWidgets(
      'reverses flat & multi-volume TOC accurately, keeps reveal-current accurate, and displays progress summary',
      (tester) async {
        _setNarrow320Viewport(tester, heightDp: 680);

        final chapters = <Chapter>[
          const Chapter(
            index: 0,
            title: '第一章 雾港晨钟',
            volumeTitle: '第一卷 启程',
            content: '正文',
          ),
          const Chapter(
            index: 1,
            title: '第二章 石桥细雨',
            volumeTitle: '第一卷 启程',
            content: '正文',
          ),
          const Chapter(
            index: 2,
            title: '第三章 远山青影',
            volumeTitle: '第二卷 归途',
            content: '正文',
          ),
          const Chapter(
            index: 3,
            title: '第四章 星夜灯塔',
            volumeTitle: '第二卷 归途',
            content: '正文',
          ),
        ];

        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);
        final wordCount = ValueNotifier<int?>(128000);
        addTearDown(wordCount.dispose);
        final chapterWords = ValueNotifier<List<int>?>(
          const <int>[3200, 2900, 4100, 3800],
        );
        addTearDown(chapterWords.dispose);

        int? selectedChapter;
        final toggledGroups = <String, bool>{};

        await tester.pumpWidget(
          _harness(
            colors: kSageReaderColors,
            textScale: 1.5,
            child: ChapterListSheet(
              chapters: chapters,
              currentChapter: 1,
              onSelect: (index) => selectedChapter = index,
              scrollController: scrollController,
              colors: kSageReaderColors,
              wordCountListenable: wordCount,
              chapterWordCountsListenable: chapterWords,
              collapsedGroupIds: const <String>{},
              onGroupExpansionChanged: (id, expanded) =>
                  toggledGroups[id] = expanded,
              readingProgressSummary: '全书 38% · 本章约 4 分钟',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(BackdropFilter), findsNothing);
        expect(find.text('全书 38% · 本章约 4 分钟'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('toc-active-indicator')),
          findsOneWidget,
        );

        // Ascending order: Volume 1 above Volume 2, Chapter 1 above Chapter 2.
        expect(
          tester.getTopLeft(find.text('第一卷 启程')).dy,
          lessThan(tester.getTopLeft(find.text('第二卷 归途')).dy),
        );
        expect(
          tester.getTopLeft(find.text('第一章 雾港晨钟')).dy,
          lessThan(tester.getTopLeft(find.text('第二章 石桥细雨')).dy),
        );
        expect(find.byTooltip('倒序排列'), findsOneWidget);

        // Toggle to reversed order: Volume 2 above Volume 1, Chapter 4 above Chapter 3.
        await tester.tap(
          find.byKey(const ValueKey<String>('toc-reverse-order-button')),
        );
        await tester.pumpAndSettle();

        expect(find.byTooltip('正序排列'), findsOneWidget);
        expect(find.text('倒序'), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('第二卷 归途')).dy,
          lessThan(tester.getTopLeft(find.text('第一卷 启程')).dy),
        );
        expect(
          tester.getTopLeft(find.text('第四章 星夜灯塔')).dy,
          lessThan(tester.getTopLeft(find.text('第三章 远山青影')).dy),
        );
        expect(
          tester.getTopLeft(find.text('第二章 石桥细雨')).dy,
          lessThan(tester.getTopLeft(find.text('第一章 雾港晨钟')).dy),
        );

        // Collapse Volume 1 while reversed, then tap '回到当前章' -> expands Volume 1 cleanly!
        await tester.tap(find.text('第一卷 启程'));
        await tester.pumpAndSettle();
        expect(find.text('第二章 石桥细雨'), findsNothing);

        await tester.tap(find.byTooltip('回到当前章'));
        await tester.pumpAndSettle();
        expect(find.text('第二章 石桥细雨'), findsOneWidget);
        expect(toggledGroups.values.last, isTrue);

        // Tapping latest chapter in reversed order returns its true original index (3).
        await tester.tap(find.text('第四章 星夜灯塔'));
        await tester.pumpAndSettle();
        expect(selectedChapter, 3);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'renders ChapterListSheet cleanly across all 6 themes at 320dp x 1.5x',
      (tester) async {
        _setNarrow320Viewport(tester);

        final chapters = List<Chapter>.generate(
          24,
          (i) => Chapter(index: i, title: '第 ${i + 1} 章 长卷漫游测试标题', content: '文'),
        );
        final wordCount = ValueNotifier<int?>(96000);
        addTearDown(wordCount.dispose);
        final chapterWords = ValueNotifier<List<int>?>(null);
        addTearDown(chapterWords.dispose);

        for (final mode in _sixConcreteThemes) {
          final colors = AppTheme.getReaderTheme(mode);
          final scroll = ScrollController();
          await tester.pumpWidget(
            _harness(
              colors: colors,
              textScale: 1.5,
              child: ChapterListSheet(
                chapters: chapters,
                currentChapter: 12,
                onSelect: (_) {},
                scrollController: scroll,
                colors: colors,
                wordCountListenable: wordCount,
                chapterWordCountsListenable: chapterWords,
                collapsedGroupIds: const <String>{},
                onGroupExpansionChanged: (_, _) {},
                readingProgressSummary: '全书 54% · 本章约 3 分钟',
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'ChapterListSheet failed in $mode @ 320dp x 1.5x',
          );
          expect(find.byType(BackdropFilter), findsNothing);
          scroll.dispose();
        }
      },
    );
  });

  group('2. ReaderQuoteCardSheet 6 gallery templates & font size switcher', () {
    final sampleNote = ReaderNote(
      id: 'n_craft_1',
      bookId: 'b_craft',
      chapterIndex: 4,
      chapterTitle: '第五章 青山远黛',
      paragraphIndex: 2,
      quote: '山川异域，风月同天。夜读至此，忽觉心静如水。',
      content: '这句在静夜里读来格外动人。',
      color: NoteColor.sage,
      category: NoteCategory.insight,
      createdAt: DateTime(2026, 4, 1),
      updatedAt: DateTime(2026, 4, 1),
    );

    testWidgets(
      'supports all 6 templates including sageLeaf & midnightInk and 3 text sizes across all 6 themes at 320dp x 1.5x',
      (tester) async {
        _setNarrow320Viewport(tester, heightDp: 720);

        expect(QuoteCardTemplate.values.length, 6);
        expect(QuoteCardTemplate.sageLeaf.label, '豆沙青笺');
        expect(QuoteCardTemplate.midnightInk.label, '墨蓝星夜');
        expect(QuoteCardTextSize.values.length, 3);

        for (final mode in _sixConcreteThemes) {
          final colors = AppTheme.getReaderTheme(mode);
          await tester.pumpWidget(
            _harness(
              colors: colors,
              textScale: 1.5,
              child: Builder(
                builder: (context) => Center(
                  child: ElevatedButton(
                    onPressed: () => showReaderQuoteCardSheet(
                      context: context,
                      colors: colors,
                      bookTitle: '山居笔记',
                      author: '林清远',
                      note: sampleNote,
                    ),
                    child: const Text('open_quote'),
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.text('open_quote'));
          await tester.pumpAndSettle();

          expect(find.byType(BackdropFilter), findsNothing);
          expect(tester.takeException(), isNull);

          if (mode == ReaderThemeMode.sage) {
            // Switch through all 6 templates.
            for (final template in QuoteCardTemplate.values) {
              final pill = find.byKey(
                ValueKey<String>('quote-card-template-${template.name}'),
              );
              await tester.ensureVisible(pill);
              await tester.tap(pill);
              await tester.pumpAndSettle();
              expect(
                find.byKey(
                  ValueKey<String>('quote-card-canvas-${template.name}'),
                ),
                findsOneWidget,
              );
            }

            // Switch through all 3 text sizes and verify live quote fontSize.
            for (final size in QuoteCardTextSize.values) {
              final sizePill = find.byKey(
                ValueKey<String>('quote-card-size-${size.name}'),
              );
              await tester.ensureVisible(sizePill);
              await tester.tap(sizePill);
              await tester.pumpAndSettle();
              final quoteText = tester.widget<Text>(
                find.byKey(const ValueKey<String>('quote-card-main-text')),
              );
              expect(quoteText.style?.fontSize, size.quoteFontSize);
            }
          }

          Navigator.of(
            tester.element(find.byType(AppSheetSurface)),
          ).pop();
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'ReaderQuoteCardSheet failed in $mode @ 320dp x 1.5x',
          );
        }
      },
    );
  });

  group('3. ReaderAutoScrollBar collapse/expand mini speed capsule', () {
    testWidgets(
      'collapses to tiny corner speed pill and expands back cleanly across all 6 themes at 320dp x 1.5x',
      (tester) async {
        _setNarrow320Viewport(tester);

        final collapseEvents = <bool>[];

        for (final mode in _sixConcreteThemes) {
          final colors = AppTheme.getReaderTheme(mode);
          await tester.pumpWidget(
            _harness(
              colors: colors,
              textScale: 1.5,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: ReaderAutoScrollBar(
                  key: ValueKey<ReaderThemeMode>(mode),
                  colors: colors,
                  speed: 1.4,
                  isPaused: false,
                  onDecreaseSpeed: () {},
                  onIncreaseSpeed: () {},
                  onTogglePause: () {},
                  onClose: () {},
                  onCollapsedChanged: collapseEvents.add,
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 400));

          expect(
            find.byKey(const ValueKey<String>('reader-auto-scroll-expanded')),
            findsOneWidget,
          );
          expect(find.text('1.4×'), findsOneWidget);
          expect(find.byType(BackdropFilter), findsNothing);
          expect(tester.takeException(), isNull);

          // Tap collapse button -> morphs to mini corner speed capsule.
          await tester.tap(
            find.byKey(const ValueKey<String>('reader-auto-scroll-collapse')),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const ValueKey<String>('reader-auto-scroll-mini-pill')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey<String>('reader-auto-scroll-expanded')),
            findsNothing,
          );
          expect(find.text('1.4×'), findsOneWidget);
          expect(collapseEvents.last, isTrue);
          expect(tester.takeException(), isNull);

          // Tap mini pill -> expands full controls again.
          await tester.tap(
            find.byKey(const ValueKey<String>('reader-auto-scroll-mini-pill')),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const ValueKey<String>('reader-auto-scroll-expanded')),
            findsOneWidget,
          );
          expect(collapseEvents.last, isFalse);
          expect(tester.takeException(), isNull);
        }
      },
    );
  });

  group('4. ReaderJumpBackPill countdown hairline & horizontal swipe-to-dismiss', () {
    testWidgets(
      'animates 9s bottom countdown hairline, rebounds short drags, and dismisses on horizontal swipe',
      (tester) async {
        _setNarrow320Viewport(tester);

        final controller = ReaderJumpHistoryController();
        addTearDown(controller.dispose);
        controller.recordJumpFrom(
          chapterIndex: 2,
          chapterTitle: '第三章 江南烟雨',
          reasonLabel: '目录',
        );

        await tester.pumpWidget(
          _harness(
            colors: kMidnightReaderColors,
            textScale: 1.5,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ReaderJumpBackPill(
                  controller: controller,
                  colors: kMidnightReaderColors,
                  onJumpTo: (_) {},
                ),
              ],
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(BackdropFilter), findsNothing);
        expect(find.byType(ShaderMask), findsNothing);

        final countdownFinder = find.byKey(
          const ValueKey<String>('reader-jump-back-countdown'),
        );
        expect(countdownFinder, findsOneWidget);
        final initialFactor =
            tester.widget<FractionallySizedBox>(countdownFinder).widthFactor!;
        expect(initialFactor, greaterThan(0.85));

        // Advance 4.5 seconds -> countdown hairline shrinks roughly halfway.
        await tester.pump(const Duration(milliseconds: 4500));
        final midFactor =
            tester.widget<FractionallySizedBox>(countdownFinder).widthFactor!;
        expect(midFactor, lessThan(initialFactor - 0.35));
        expect(midFactor, greaterThan(0.15));

        // Short horizontal nudge (< 48dp) rebounds without dismissing.
        await tester.drag(
          find.byKey(const ValueKey<String>('reader-jump-back-pill-surface')),
          const Offset(24, 0),
        );
        await tester.pump(const Duration(milliseconds: 250));
        expect(controller.bannerVisible, isTrue);

        // Decisive horizontal swipe dismisses the pill cleanly.
        await tester.drag(
          find.byKey(const ValueKey<String>('reader-jump-back-pill-surface')),
          const Offset(-140, 0),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(controller.bannerVisible, isFalse);
        expect(
          find.byKey(const ValueKey<String>('reader-jump-back-pill-surface')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('5. ReaderStatusFooter optional hairline progress & 6-theme contrast', () {
    testWidgets(
      'omits hairline when bookProgressFraction is null, paints accurate 1.5dp hairline when provided, and passes WCAG AA across all 6 themes at 320dp x 1.5x',
      (tester) async {
        _setNarrow320Viewport(tester);
        final fixedNow = DateTime(2026, 5, 1, 21, 15, 0);

        for (final mode in _sixConcreteThemes) {
          final colors = AppTheme.getReaderTheme(mode);

          // Verify ink WCAG AA contrast on all 6 concrete themes.
          final isDark = AppOverlayTheme.isDark(colors);
          final isBlack = colors.background.computeLuminance() < 0.01;
          final inkAlpha = isBlack ? 0.82 : (isDark ? 0.86 : 0.92);
          final ink = colors.secondary.withValues(alpha: inkAlpha);
          expect(
            _contrastRatio(ink, colors.background),
            greaterThanOrEqualTo(4.5),
            reason: 'Footer ink contrast failed on $mode',
          );

          // Without bookProgressFraction -> no hairline rendered.
          await tester.pumpWidget(
            _harness(
              colors: colors,
              textScale: 1.5,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: ReaderStatusFooter(
                  colors: colors,
                  chapterTitle: '第十九章 极窄屏幕长标题防溢出验证',
                  progressFraction: 0.48,
                  batteryLevel: 82,
                  clock: () => fixedNow,
                ),
              ),
            ),
          );
          await tester.pump();
          expect(
            find.byKey(
              const ValueKey<String>('reader-status-footer-progress-hairline'),
            ),
            findsNothing,
          );
          expect(tester.takeException(), isNull);

          // With bookProgressFraction -> delicate 1.5dp hairline rendered cleanly.
          await tester.pumpWidget(
            _harness(
              colors: colors,
              textScale: 1.5,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: ReaderStatusFooter(
                  colors: colors,
                  currentPage: 14,
                  totalPages: 40,
                  progressFraction: 0.35,
                  bookProgressFraction: 0.62,
                  batteryLevel: 82,
                  isCharging: true,
                  clock: () => fixedNow,
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 300));
          final hairlineFinder = find.byKey(
            const ValueKey<String>('reader-status-footer-progress-hairline'),
          );
          expect(hairlineFinder, findsOneWidget);
          expect(tester.widget<SizedBox>(hairlineFinder).height, 1.5);
          expect(find.byType(BackdropFilter), findsNothing);
          expect(tester.takeException(), isNull);
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  });

  group('6. TextPolishSheet real-time live preview card', () {
    testWidgets(
      'updates live before/after preview instantaneously for default & custom sampleParagraph across all 6 themes at 320dp x 1.5x',
      (tester) async {
        _setNarrow320Viewport(tester, heightDp: 720);

        // 1. Live toggle updates on default demo sample.
        var latest = const TextPolishConfig();
        await tester.pumpWidget(
          _harness(
            colors: kSageReaderColors,
            textScale: 1.5,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: TextPolishSheet(
                initialConfig: latest,
                colors: kSageReaderColors,
                onChanged: (next) => latest = next,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('text-polish-live-preview')),
          findsOneWidget,
        );
        expect(find.text('清洗效果预览'), findsOneWidget);
        expect(find.text('未产生变动'), findsOneWidget);

        String previewOutput() => tester
            .widget<Text>(
              find.byKey(
                const ValueKey<String>('text-polish-live-preview-output'),
              ),
            )
            .data!;

        expect(previewOutput(), contains('www.example.com'));
        expect(previewOutput(), contains('夜雨渐歇,山寺传来钟声!'));

        // Toggle ad filter + CJK punctuation polish + blank lines -> preview morphs live.
        await tester.ensureVisible(find.text('过滤常见广告与网址行'));
        await tester.tap(find.text('过滤常见广告与网址行'));
        await tester.pumpAndSettle();
        expect(find.text('已实时净化'), findsOneWidget);
        expect(previewOutput(), isNot(contains('www.example.com')));

        await tester.ensureVisible(find.text('修正中文混杂半角标点'));
        await tester.tap(find.text('修正中文混杂半角标点'));
        await tester.pumpAndSettle();
        expect(previewOutput(), contains('夜雨渐歇，山寺传来钟声！'));
        expect(previewOutput(), contains('（雾色渐浓）'));

        // 2. Custom book sampleParagraph across all 6 concrete themes @ 320dp x 1.5x.
        for (final mode in _sixConcreteThemes) {
          final colors = AppTheme.getReaderTheme(mode);
          await tester.pumpWidget(
            _harness(
              colors: colors,
              textScale: 1.5,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: TextPolishSheet(
                  initialConfig: const TextPolishConfig(
                    normalizeCjkPunctuation: true,
                    rules: <TextReplaceRule>[
                      TextReplaceRule(
                        id: 'r_live',
                        pattern: '错字',
                        replacement: '正字',
                      ),
                    ],
                  ),
                  sampleParagraph: '这里有错字,请立刻修正!',
                  colors: colors,
                  onChanged: (_) {},
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('清洗效果预览 · 当前书摘'), findsOneWidget);
          expect(previewOutput(), '这里有正字，请立刻修正！');
          expect(find.byType(BackdropFilter), findsNothing);
          expect(
            tester.takeException(),
            isNull,
            reason: 'TextPolishSheet failed in $mode @ 320dp x 1.5x',
          );
        }
      },
    );
  });

  group('7. GlobalSettingsSheet 7-day reading rhythm micro-bar chart', () {
    StorageUsageReport sampleReport() => const StorageUsageReport(
      bookCount: 8,
      bookPayloadBytes: 3 * 1024 * 1024,
      cacheBytes: 256 * 1024,
    );

    testWidgets(
      'hides chart when null, shows serene baseline when empty, and renders 7 micro-bars with peak & today highlight across all 6 themes at 320dp x 1.5x',
      (tester) async {
        _setNarrow320Viewport(tester);

        // 1. Omitted last7DaysMinutes -> chart cleanly hidden.
        await tester.pumpWidget(
          _harness(
            colors: kSageReaderColors,
            textScale: 1.5,
            child: GlobalSettingsSheet(
              settings: const ReaderSettings(),
              colors: kSageReaderColors,
              onChange: (_) {},
              onImportFont: () async {},
              onCheckUpdate: () async {},
              onMeasureStorage: () async => sampleReport(),
              onClearCaches: () async => 0,
              applicationVersion: '0.8.12',
              privateShelfConfigured: false,
              privateShelfOpen: false,
              onPrivateShelf: () {},
              onPrivateShelfSettings: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('reading-rhythm-7day-chart')),
          findsNothing,
        );

        // 2. Empty all-zero 7-day list -> calm baseline bars & empty hint.
        await tester.pumpWidget(
          _harness(
            colors: kMidnightReaderColors,
            textScale: 1.5,
            child: GlobalSettingsSheet(
              settings: const ReaderSettings(),
              colors: kMidnightReaderColors,
              onChange: (_) {},
              onImportFont: () async {},
              onCheckUpdate: () async {},
              onMeasureStorage: () async => sampleReport(),
              onClearCaches: () async => 0,
              applicationVersion: '0.8.12',
              privateShelfConfigured: false,
              privateShelfOpen: false,
              onPrivateShelf: () {},
              onPrivateShelfSettings: () {},
              last7DaysMinutes: const <int>[0, 0, 0, 0, 0, 0, 0],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('reading-rhythm-7day-chart')),
          findsOneWidget,
        );
        expect(find.text('近 7 天暂无记录'), findsOneWidget);
        for (var i = 0; i < 7; i++) {
          expect(
            find.byKey(ValueKey<String>('reading-rhythm-bar-$i')),
            findsOneWidget,
          );
        }

        // 3. Populated 7-day reading rhythm across all 6 themes at 320dp x 1.5x.
        for (final mode in _sixConcreteThemes) {
          final colors = AppTheme.getReaderTheme(mode);
          await tester.pumpWidget(
            _harness(
              colors: colors,
              textScale: 1.5,
              child: GlobalSettingsSheet(
                settings: const ReaderSettings(),
                colors: colors,
                onChange: (_) {},
                onImportFont: () async {},
                onCheckUpdate: () async {},
                onMeasureStorage: () async => sampleReport(),
                onClearCaches: () async => 0,
                applicationVersion: '0.8.12',
                privateShelfConfigured: true,
                privateShelfOpen: false,
                onPrivateShelf: () {},
                onPrivateShelfSettings: () {},
                todayReadingMinutes: 35,
                readingStreakDays: 5,
                totalReadingMinutes: 540,
                last7DaysMinutes: const <int>[12, 0, 40, 25, 60, 18, 35],
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey<String>('reading-rhythm-7day-chart')),
            findsOneWidget,
          );
          expect(find.text('近 7 天节律'), findsOneWidget);
          expect(find.text('峰值 1 小时'), findsOneWidget);
          for (var i = 0; i < 7; i++) {
            expect(
              find.byKey(ValueKey<String>('reading-rhythm-bar-$i')),
              findsOneWidget,
            );
          }
          expect(find.byType(BackdropFilter), findsNothing);
          expect(
            tester.takeException(),
            isNull,
            reason: 'GlobalSettingsSheet failed in $mode @ 320dp x 1.5x',
          );
        }
      },
    );
  });

  group('8. 6-Theme x 1.5x x 320dp craft audit for Chrome & PrivateShelfPinPad', () {
    testWidgets(
      'AppSheetSurface, AppToast, AppSegmentedControl (elevated & accent), and PrivateShelfPinPad render cleanly across all 6 themes on narrow & short viewports',
      (tester) async {
        _setNarrow320Viewport(tester, heightDp: 560);

        for (final mode in _sixConcreteThemes) {
          final colors = AppTheme.getReaderTheme(mode);
          var selectedTab = 0;

          await tester.pumpWidget(
            _harness(
              colors: colors,
              textScale: 1.5,
              child: StatefulBuilder(
                builder: (context, setInner) => SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppSheetSurface(
                        colors: colors,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const AppSheetHeader(
                              title: '六主题质感验收',
                              subtitle: '检查护眼豆沙绿、深海墨蓝与纯黑边缘层级',
                            ),
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                children: [
                                  AppSegmentedControl<int>(
                                    options: const [
                                      AppSegmentOption(value: 0, label: '排版'),
                                      AppSegmentOption(value: 1, label: '翻页'),
                                      AppSegmentOption(value: 2, label: '护眼'),
                                    ],
                                    value: selectedTab,
                                    colors: colors,
                                    variant: AppSegmentedVariant.elevated,
                                    onChanged: (v) =>
                                        setInner(() => selectedTab = v),
                                  ),
                                  const SizedBox(height: 12),
                                  AppSegmentedControl<int>(
                                    options: const [
                                      AppSegmentOption(value: 0, label: '标准'),
                                      AppSegmentOption(value: 1, label: '单手'),
                                    ],
                                    value: selectedTab.clamp(0, 1),
                                    colors: colors,
                                    variant: AppSegmentedVariant.accent,
                                    onChanged: (v) =>
                                        setInner(() => selectedTab = v),
                                  ),
                                  const SizedBox(height: 12),
                                  ElevatedButton(
                                    onPressed: () => AppToast.info(
                                      context,
                                      '主题 $mode 通知胶囊验证',
                                      colors: colors,
                                      actionLabel: '撤销',
                                      onAction: () {},
                                    ),
                                    child: const Text('show_toast'),
                                  ),
                                  const SizedBox(height: 16),
                                  PrivateShelfPinPad(
                                    lock: PrivateShelfLock(),
                                    colors: colors,
                                    title: '输入隐私书架密码',
                                    verifying: true,
                                    purpose: '进入隐私书架',
                                    biometric:
                                        PrivateShelfBiometric.fingerprint,
                                    onForgot: () {},
                                  ),
                                ],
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
          );
          await tester.pumpAndSettle();

          // Exercise segmented control switching.
          await tester.tap(find.text('护眼'));
          await tester.pumpAndSettle();
          expect(selectedTab, 2);

          // Exercise AppToast with action button on every concrete theme.
          await tester.tap(find.text('show_toast'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          expect(
            find.byKey(const ValueKey('app-toast-surface')),
            findsOneWidget,
          );
          expect(find.text('撤销'), findsOneWidget);
          expect(find.byType(BackdropFilter), findsNothing);
          expect(
            tester.takeException(),
            isNull,
            reason: 'Chrome & PinPad audit failed in $mode @ 320x560 x 1.5x',
          );

          AppToast.hideCurrent();
          await tester.pump(const Duration(milliseconds: 250));
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 5));
      },
    );
  });
}
