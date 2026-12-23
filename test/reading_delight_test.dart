import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:readvibe/controllers/reader_jump_history_controller.dart';
import 'package:readvibe/models/reader_settings.dart';
import 'package:readvibe/services/text_polish_service.dart';
import 'package:readvibe/theme/app_overlay_theme.dart';
import 'package:readvibe/theme/app_theme.dart';
import 'package:readvibe/theme/reader_comfort_palettes.dart';
import 'package:readvibe/widgets/app_switch.dart';
import 'package:readvibe/widgets/reader_jump_back_pill.dart';
import 'package:readvibe/widgets/text_polish_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

List<ReaderThemeColors> _allSixThemes() => <ReaderThemeColors>[
  AppTheme.getReaderTheme(ReaderThemeMode.light),
  AppTheme.getReaderTheme(ReaderThemeMode.warm),
  AppTheme.getReaderTheme(ReaderThemeMode.dark),
  AppTheme.getReaderTheme(ReaderThemeMode.black),
  kSageReaderColors,
  kMidnightReaderColors,
];

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('ReaderComfortPalettes WCAG contrast verification', () {
    test('kSageReaderColors and kMidnightReaderColors pass strict WCAG AA/AAA', () {
      expect(AppOverlayTheme.isDark(kSageReaderColors), isFalse);
      expect(AppOverlayTheme.isDark(kMidnightReaderColors), isTrue);
      expect(kReaderComfortPalettePresets.length, 2);

      for (final palette in <ReaderThemeColors>[
        kSageReaderColors,
        kMidnightReaderColors,
      ]) {
        final report = auditReaderPaletteContrast(palette);

        // Primary ink must satisfy WCAG AAA (>= 7.0:1) on both surfaces.
        expect(report.textOnBackground, greaterThanOrEqualTo(7.0));
        expect(report.textOnHeader, greaterThanOrEqualTo(7.0));
        expect(meetsWcagAaa(palette.text, palette.background), isTrue);
        expect(meetsWcagAaa(palette.text, palette.headerBg), isTrue);

        // Secondary ink must satisfy comfortable WCAG AA (>= 4.6:1) on both.
        expect(report.secondaryOnBackground, greaterThanOrEqualTo(4.6));
        expect(report.secondaryOnHeader, greaterThanOrEqualTo(4.6));
        expect(meetsWcagAa(palette.secondary, palette.background), isTrue);
        expect(meetsWcagAa(palette.secondary, palette.headerBg), isTrue);

        // Accent ink and onAccent fill must satisfy WCAG AA (>= 4.5:1).
        expect(report.accentOnBackground, greaterThanOrEqualTo(4.5));
        expect(report.accentOnHeader, greaterThanOrEqualTo(4.5));
        expect(report.onAccentOnAccent, greaterThanOrEqualTo(4.5));
        expect(report.passesAllWcagAa, isTrue);
      }
    });
  });

  group('ReaderJumpHistoryController', () {
    test('caps stack at 12 entries and keeps most recent LIFO anchors', () {
      final controller = ReaderJumpHistoryController();
      addTearDown(controller.dispose);

      for (var i = 0; i < 16; i++) {
        controller.recordJumpFrom(
          chapterIndex: i,
          paragraphIndex: i * 2,
          characterOffset: i * 5,
          chapterTitle: '第 ${i + 1} 章',
          reasonLabel: '目录',
          timestamp: DateTime(2026, 1, 1, 0, i),
        );
      }

      expect(controller.length, 12);
      expect(controller.canGoBack, isTrue);
      expect(controller.canGoForward, isFalse);
      expect(controller.bannerVisible, isTrue);
      expect(controller.backTarget?.chapterIndex, 15);
      expect(controller.history.first.chapterIndex, 4);
      expect(controller.history.last.chapterIndex, 15);
    });

    test('supports back and 1-step forward redo roundtrip', () {
      final controller = ReaderJumpHistoryController();
      addTearDown(controller.dispose);

      controller.recordJumpFrom(
        chapterIndex: 2,
        paragraphIndex: 7,
        characterOffset: 18,
        chapterTitle: '第三章 雨夜来信',
        reasonLabel: '搜索',
      );
      expect(controller.canGoBack, isTrue);
      expect(controller.canGoForward, isFalse);
      expect(controller.isShowingForward, isFalse);

      // Jump back while recording where we currently are (Chapter 10).
      final currentAtJumpDest = ReaderJumpEntry(
        chapterIndex: 9,
        paragraphIndex: 1,
        characterOffset: 4,
        chapterTitle: '第十章 真相',
        reasonLabel: '返回前',
      );
      final backAnchor = controller.popBack(currentPosition: currentAtJumpDest);
      expect(backAnchor?.chapterIndex, 2);
      expect(backAnchor?.paragraphIndex, 7);
      expect(backAnchor?.characterOffset, 18);

      // Redo slot now holds Chapter 10 and banner switches to forward mode.
      expect(controller.canGoBack, isFalse);
      expect(controller.canGoForward, isTrue);
      expect(controller.isShowingForward, isTrue);
      expect(controller.bannerVisible, isTrue);
      expect(controller.forwardTarget?.chapterIndex, 9);

      // Accidental back tap undone via popForward() -> returns to Chapter 10
      // and restores Chapter 3 back onto the return stack.
      final forwardAnchor = controller.popForward();
      expect(forwardAnchor?.chapterIndex, 9);
      expect(controller.canGoForward, isFalse);
      expect(controller.canGoBack, isTrue);
      expect(controller.backTarget?.chapterIndex, 2);
      expect(controller.isShowingForward, isFalse);
      expect(controller.bannerVisible, isTrue);

      // Recording a brand new jump clears any lingering forward slot.
      controller.popBack(currentPosition: currentAtJumpDest);
      expect(controller.canGoForward, isTrue);
      controller.recordJumpFrom(
        chapterIndex: 11,
        chapterTitle: '第十二章 新起点',
        reasonLabel: '书签',
      );
      expect(controller.canGoForward, isFalse);
      expect(controller.forwardTarget, isNull);
    });

    test('dismissBanner hides pill without erasing stack and clear resets all', () {
      final controller = ReaderJumpHistoryController();
      addTearDown(controller.dispose);

      controller.recordJumpFrom(
        chapterIndex: 4,
        chapterTitle: '第五章',
        reasonLabel: '脚注',
      );
      expect(controller.bannerVisible, isTrue);

      controller.dismissBanner();
      expect(controller.bannerVisible, isFalse);
      expect(controller.canGoBack, isTrue);

      controller.clear();
      expect(controller.canGoBack, isFalse);
      expect(controller.canGoForward, isFalse);
      expect(controller.bannerVisible, isFalse);
      expect(controller.backTarget, isNull);
      expect(controller.forwardTarget, isNull);
    });

    testWidgets('auto-hides cleanly after 9 seconds and cancels timer on dispose', (
      tester,
    ) async {
      final controller = ReaderJumpHistoryController();
      controller.recordJumpFrom(
        chapterIndex: 1,
        chapterTitle: '第二章',
        reasonLabel: '进度条',
      );
      expect(controller.bannerVisible, isTrue);

      await tester.pump(const Duration(seconds: 8));
      expect(controller.bannerVisible, isTrue);

      await tester.pump(const Duration(seconds: 1));
      expect(controller.bannerVisible, isFalse);

      // Start another 9-second timer, then dispose immediately to ensure no
      // pending timer remains in the fake async zone.
      controller.recordJumpFrom(
        chapterIndex: 6,
        chapterTitle: '第七章',
        reasonLabel: '目录',
      );
      expect(controller.bannerVisible, isTrue);
      controller.dispose();
      await tester.pump(const Duration(seconds: 10));
    });
  });

  group('ReaderJumpBackPill widget', () {
    testWidgets(
      'renders across all 6 themes at 320dp width and 1.5x text scale with zero overflow and zero blur',
      (tester) async {
        // 320dp x 640dp narrow phone viewport.
        tester.view.physicalSize = const Size(960, 1920);
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.reset);

        for (final colors in _allSixThemes()) {
          for (final scale in <double>[1.0, 1.5]) {
            final controller = ReaderJumpHistoryController();
            controller.recordJumpFrom(
              chapterIndex: 17,
              paragraphIndex: 3,
              chapterTitle: '第十八章 这是一个特别特别长的章节标题用来验证极窄屏幕绝不溢出',
              reasonLabel: '目录',
            );

            await tester.pumpWidget(
              _harness(
                colors: colors,
                textScale: scale,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ReaderJumpBackPill(
                      controller: controller,
                      colors: colors,
                      onJumpTo: (_) {},
                    ),
                  ],
                ),
              ),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 350));

            expect(tester.takeException(), isNull);
            expect(find.byType(BackdropFilter), findsNothing);
            expect(find.textContaining('返回 · 第十八章'), findsOneWidget);

            controller.dispose();
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump(const Duration(milliseconds: 250));
          }
        }
      },
    );

    testWidgets('supports back -> forward redo teleport and dismiss button', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      final controller = ReaderJumpHistoryController();
      addTearDown(controller.dispose);
      final jumpedTargets = <ReaderJumpEntry>[];
      var livePosition = ReaderJumpEntry(
        chapterIndex: 14,
        paragraphIndex: 0,
        chapterTitle: '第十五章 归途',
      );

      controller.recordJumpFrom(
        chapterIndex: 3,
        paragraphIndex: 5,
        chapterTitle: '第四章 雾港',
        reasonLabel: '目录',
      );

      await tester.pumpWidget(
        _harness(
          colors: kSageReaderColors,
          textScale: 1.5,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ReaderJumpBackPill(
                controller: controller,
                colors: kSageReaderColors,
                currentPositionProvider: () => livePosition,
                onJumpTo: (entry) {
                  jumpedTargets.add(entry);
                  livePosition = entry;
                },
              ),
            ],
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.textContaining('返回 · 第四章 雾港'), findsOneWidget);

      // Tap pill to return to Chapter 4 -> pill morphs to forward redo label.
      await tester.tap(find.textContaining('返回 · 第四章 雾港'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(jumpedTargets.length, 1);
      expect(jumpedTargets.first.chapterIndex, 3);
      expect(find.textContaining('回到跳转处'), findsOneWidget);

      // Tap again to undo the accidental back tap -> teleports to Chapter 15.
      await tester.tap(find.textContaining('回到跳转处'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(jumpedTargets.length, 2);
      expect(jumpedTargets.last.chapterIndex, 14);
      expect(find.textContaining('返回 · 第四章 雾港'), findsOneWidget);

      // Tap mini dismiss button -> hides pill cleanly.
      await tester.tap(find.byKey(const ValueKey<String>('reader-jump-back-dismiss')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(controller.bannerVisible, isFalse);
      expect(find.byKey(const ValueKey<String>('reader-jump-back-pill-surface')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('TextPolishService', () {
    test('leaves text untouched when default all-off config is used', () {
      const raw = '  求收藏，求推荐！\n\n\n你好,世界!  ';
      expect(TextPolishService.applyToText(raw, const TextPolishConfig()), raw);
      expect(
        TextPolishService.applyToParagraphs(const <String>[raw], const TextPolishConfig()),
        const <String>[raw],
      );
    });

    test('removeAdLines strips web-novel noise while preserving real dialogue', () {
      const config = TextPolishConfig(removeAdLines: true);
      const paragraphs = <String>[
        '天才一秒记住本站地址：www.biquge.com，最快更新！',
        '“我求你收藏好这把剑，万不可遗失。”',
        '他笑着说：「求收藏，求推荐，求月票！」',
        '求收藏，求推荐，求月票！',
        '（PS：新书上架，求订阅求月票~）',
        'www.example.com',
        'https://m.novel-site.cn/book/42',
        '手机阅读请访问 m.demo-read.net',
        '章节报错',
        '李明打开浏览器，输入 www.example.com 查看气象报告。',
        '夜雨渐歇，远山浮出一抹淡青。',
      ];

      final cleaned = TextPolishService.applyToParagraphs(paragraphs, config);
      expect(cleaned, const <String>[
        '“我求你收藏好这把剑，万不可遗失。”',
        '他笑着说：「求收藏，求推荐，求月票！」',
        '李明打开浏览器，输入 www.example.com 查看气象报告。',
        '夜雨渐歇，远山浮出一抹淡青。',
      ]);
    });

    test('collapseExcessBlankLines cleans multi-blank runs and edge spaces', () {
      const config = TextPolishConfig(collapseExcessBlankLines: true);
      const rawText = '\n\n   第一段正文   \r\n\r\n\r\n\t  \n  第二段正文　　\n\n\n';
      expect(
        TextPolishService.applyToText(rawText, config),
        '第一段正文\n\n第二段正文',
      );

      final paragraphs = TextPolishService.applyToParagraphs(
        const <String>['  第一段  ', '', '   \u3000  ', '　第二段　'],
        config,
      );
      expect(paragraphs, const <String>['第一段', '第二段']);
    });

    test('normalizeCjkPunctuation fixes CJK half-width marks without breaking numbers, versions, or English', () {
      const config = TextPolishConfig(normalizeCjkPunctuation: true);
      final polished = TextPolishService.applyToText(
        '你好,世界!这是真的吗?\n'
        '他说:一方面;另一方面(补充说明)!\n'
        '圆周率约等于3.14, 版本号是v0.8, 价格1,000元, 时间12:30.\n'
        'Hello, world! ReadVibe (v0.8) at https://example.com/a?x=1&y=2.',
        config,
      );

      expect(
        polished,
        '你好，世界！这是真的吗？\n'
        '他说：一方面；另一方面（补充说明）！\n'
        '圆周率约等于3.14，版本号是v0.8，价格1,000元，时间12:30.\n'
        'Hello, world! ReadVibe (v0.8) at https://example.com/a?x=1&y=2.',
      );
    });

    test('applies custom literal replace, block rules, disabled rules, and guards invalid regex', () {
      const config = TextPolishConfig(
        rules: <TextReplaceRule>[
          TextReplaceRule(id: '1', pattern: '错别字', replacement: '正确词'),
          TextReplaceRule(id: '2', pattern: '[广告]', replacement: ''),
          TextReplaceRule(
            id: '3',
            pattern: '不生效',
            replacement: '已替换',
            enabled: false,
          ),
          TextReplaceRule(
            id: '4',
            pattern: r'第\d+次',
            replacement: '多次',
            isRegex: true,
          ),
          TextReplaceRule(
            id: '5',
            pattern: '[unclosed-regex',
            replacement: 'x',
            isRegex: true,
          ),
        ],
      );

      expect(
        TextPolishService.validateRulePattern('[unclosed-regex', isRegex: true),
        isNotNull,
      );
      expect(
        TextPolishService.validateRulePattern(r'第\d+次', isRegex: true),
        isNull,
      );

      final output = TextPolishService.applyToText(
        '[广告]这里有错别字，第3次出现，不生效。',
        config,
      );
      expect(output, '这里有正确词，多次出现，不生效。');
    });

    test('persists global and per-book overrides cleanly in SharedPreferences', () async {
      const service = TextPolishService();

      expect(await service.loadConfig(), const TextPolishConfig());

      const globalConfig = TextPolishConfig(
        removeAdLines: true,
        normalizeCjkPunctuation: true,
        rules: <TextReplaceRule>[
          TextReplaceRule(id: 'g1', pattern: '旧词', replacement: '新词'),
        ],
      );
      await service.saveConfig(globalConfig);
      expect(await service.loadConfig(), globalConfig);
      expect(await service.loadConfig(bookId: 'book_1'), globalConfig);

      const bookOverride = TextPolishConfig(
        collapseExcessBlankLines: true,
        rules: <TextReplaceRule>[
          TextReplaceRule(id: 'b1', pattern: '屏蔽词', replacement: ''),
        ],
      );
      await service.saveConfig(bookOverride, bookId: 'book_1');
      expect(await service.hasBookOverride('book_1'), isTrue);
      expect(await service.loadConfig(bookId: 'book_1'), bookOverride);
      expect(await service.loadConfig(bookId: 'book_2'), globalConfig);

      await service.clearBookOverride('book_1');
      expect(await service.hasBookOverride('book_1'), isFalse);
      expect(await service.loadConfig(bookId: 'book_1'), globalConfig);

      // Corrupt JSON falls back safely without throwing.
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(TextPolishService.storageKey, '{corrupt json');
      expect(await service.loadConfig(), const TextPolishConfig());
    });
  });

  group('TextPolishSheet widget', () {
    testWidgets(
      'renders across all 6 themes at 1.5x text scale and 320dp width with zero overflow and zero blur',
      (tester) async {
        tester.view.physicalSize = const Size(960, 2100);
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.reset);

        const initial = TextPolishConfig(
          removeAdLines: true,
          normalizeCjkPunctuation: true,
          rules: <TextReplaceRule>[
            TextReplaceRule(
              id: 'r1',
              pattern: '这是一个非常长的原词用来验证卡片在放大字体时不会溢出',
              replacement: '替换为简短词',
            ),
            TextReplaceRule(
              id: 'r2',
              pattern: '广告词',
              replacement: '',
              isRegex: true,
            ),
          ],
        );

        for (final colors in _allSixThemes()) {
          await tester.pumpWidget(
            _harness(
              colors: colors,
              textScale: 1.5,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: TextPolishSheet(
                  initialConfig: initial,
                  colors: colors,
                  onChanged: (_) {},
                ),
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 250));

          expect(tester.takeException(), isNull);
          expect(find.byType(BackdropFilter), findsNothing);
          expect(find.text('仅在阅读渲染时生效，不修改原始书籍文件'), findsOneWidget);
          expect(find.text('过滤常见广告与网址行'), findsOneWidget);
          expect(find.text('规整多余空行'), findsOneWidget);
          expect(find.text('修正中文混杂半角标点'), findsOneWidget);
        }
      },
    );

    testWidgets(
      'showTextPolishSheet toggles built-in filters and supports adding, toggling, and deleting custom rules',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.reset);

        var latest = const TextPolishConfig();

        await tester.pumpWidget(
          _harness(
            colors: kMidnightReaderColors,
            textScale: 1.5,
            child: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showTextPolishSheet(
                    context: context,
                    initialConfig: latest,
                    colors: kMidnightReaderColors,
                    onChanged: (next) => latest = next,
                  ),
                  child: const Text('open_polish_sheet'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('open_polish_sheet'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));

        expect(find.text('仅在阅读渲染时生效，不修改原始书籍文件'), findsOneWidget);

        // Toggle built-in switches.
        await tester.tap(find.text('过滤常见广告与网址行'));
        await tester.pumpAndSettle(const Duration(milliseconds: 300));
        expect(latest.removeAdLines, isTrue);

        await tester.tap(find.text('修正中文混杂半角标点'));
        await tester.pumpAndSettle(const Duration(milliseconds: 300));
        expect(latest.normalizeCjkPunctuation, isTrue);

        // Open "+ 添加规则" dialog and add a block rule (empty replacement).
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('text-polish-add-rule')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('text-polish-add-rule')),
        );
        await tester.pumpAndSettle(const Duration(milliseconds: 350));

        final fields = find.byType(TextField);
        expect(fields, findsNWidgets(2));
        await tester.enterText(fields.at(0), '杂乱水印');
        await tester.pump();
        await tester.tap(find.widgetWithText(FilledButton, '添加'));
        await tester.pumpAndSettle(const Duration(milliseconds: 350));

        expect(latest.rules.length, 1);
        expect(latest.rules.first.pattern, '杂乱水印');
        expect(latest.rules.first.isBlockRule, isTrue);
        expect(find.text('屏蔽'), findsOneWidget);

        // Add a second replacement rule (`原词 -> 新词`) and swipe to delete it.
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('text-polish-add-rule')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('text-polish-add-rule')),
        );
        await tester.pumpAndSettle(const Duration(milliseconds: 350));

        final secondFields = find.byType(TextField);
        await tester.enterText(secondFields.at(0), '旧称呼');
        await tester.enterText(secondFields.at(1), '新称呼');
        await tester.pump();
        await tester.tap(find.widgetWithText(FilledButton, '添加'));
        await tester.pumpAndSettle(const Duration(milliseconds: 350));

        expect(latest.rules.length, 2);
        expect(find.text('→ 新称呼'), findsOneWidget);

        // Toggle the first rule's switch off, then delete via button.
        final ruleSwitches = find.byType(AppSwitch);
        await tester.ensureVisible(ruleSwitches.at(3));
        await tester.tap(ruleSwitches.at(3));
        await tester.pumpAndSettle(const Duration(milliseconds: 300));
        expect(latest.rules.first.enabled, isFalse);

        await tester.tap(find.byTooltip('删除规则').first);
        await tester.pumpAndSettle(const Duration(milliseconds: 300));
        expect(latest.rules.length, 1);
        expect(latest.rules.first.pattern, '旧称呼');

        // Swipe the remaining rule left to delete via Dismissible.
        await tester.drag(find.byType(Dismissible).first, const Offset(-400, 0));
        await tester.pumpAndSettle(const Duration(milliseconds: 350));
        expect(latest.rules, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
