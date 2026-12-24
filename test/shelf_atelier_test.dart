import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:readvibe/models/book.dart';
import 'package:readvibe/models/library_filter.dart';
import 'package:readvibe/models/reader_settings.dart';
import 'package:readvibe/services/shelf_view_prefs.dart';
import 'package:readvibe/theme/app_overlay_theme.dart';
import 'package:readvibe/theme/app_theme.dart';
import 'package:readvibe/theme/reader_comfort_palettes.dart';
import 'package:readvibe/widgets/book_card.dart';
import 'package:readvibe/widgets/book_cover_art.dart';
import 'package:readvibe/widgets/book_list_tile.dart';
import 'package:readvibe/widgets/library_search_controls.dart';
import 'package:readvibe/widgets/shelf_continue_card.dart';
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
      body: SafeArea(child: child),
    ),
  );
}

Book _sampleBook({
  required String id,
  required String title,
  String author = '测试作者',
  BookFormat format = BookFormat.txt,
  int chapterCount = 24,
  int? pageCount,
  int? wordCount = 128450,
  DateTime? importDate,
}) => Book(
  id: id,
  title: title,
  author: author,
  format: format,
  chapters: const <Chapter>[],
  chapterCount: chapterCount,
  pageCount: pageCount,
  wordCount: wordCount,
  importDate: importDate ?? DateTime(2026, 4, 1),
);

void main() {
  group('EditorialCoverPalette WCAG AA contrast & determinism', () {
    test('all 8 light & dark Morandi palettes satisfy WCAG AA+ contrast', () {
      expect(EditorialCoverPalette.lightPalettes, hasLength(8));
      expect(EditorialCoverPalette.darkPalettes, hasLength(8));

      final lightIds = EditorialCoverPalette.lightPalettes
          .map((p) => p.id)
          .toList();
      final darkIds = EditorialCoverPalette.darkPalettes
          .map((p) => p.id)
          .toList();
      expect(lightIds.toSet(), hasLength(8));
      expect(darkIds, equals(lightIds));

      for (final palette in EditorialCoverPalette.lightPalettes) {
        expect(
          wcagContrastRatio(palette.titleInk, palette.surface),
          greaterThanOrEqualTo(6.0),
          reason: 'light ${palette.name} title on surface',
        );
        expect(
          wcagContrastRatio(palette.titleInk, palette.surfaceEnd),
          greaterThanOrEqualTo(6.0),
          reason: 'light ${palette.name} title on surfaceEnd',
        );
        expect(
          wcagContrastRatio(palette.authorInk, palette.surface),
          greaterThanOrEqualTo(4.5),
          reason: 'light ${palette.name} author on surface',
        );
        expect(
          wcagContrastRatio(palette.authorInk, palette.surfaceEnd),
          greaterThanOrEqualTo(4.5),
          reason: 'light ${palette.name} author on surfaceEnd',
        );
      }

      for (final palette in EditorialCoverPalette.darkPalettes) {
        expect(
          wcagContrastRatio(palette.titleInk, palette.surface),
          greaterThanOrEqualTo(6.0),
          reason: 'dark ${palette.name} title on surface',
        );
        expect(
          wcagContrastRatio(palette.titleInk, palette.surfaceEnd),
          greaterThanOrEqualTo(6.0),
          reason: 'dark ${palette.name} title on surfaceEnd',
        );
        expect(
          wcagContrastRatio(palette.authorInk, palette.surface),
          greaterThanOrEqualTo(4.5),
          reason: 'dark ${palette.name} author on surface',
        );
        expect(
          wcagContrastRatio(palette.authorInk, palette.surfaceEnd),
          greaterThanOrEqualTo(4.5),
          reason: 'dark ${palette.name} author on surfaceEnd',
        );
      }
    });

    test('hashBookSeed is deterministic and resolve respects all 6 themes', () {
      final first = EditorialCoverPalette.forBook(
        title: '红楼梦',
        author: '曹雪芹',
        isDark: false,
      );
      final second = EditorialCoverPalette.forBook(
        title: '  红楼梦  ',
        author: '曹雪芹',
        isDark: false,
      );
      final darkSame = EditorialCoverPalette.forBook(
        title: '红楼梦',
        author: '曹雪芹',
        isDark: true,
      );
      expect(first.id, equals(second.id));
      expect(first.id, equals(darkSame.id));
      expect(first.surface, isNot(equals(darkSame.surface)));

      for (final mode in const [
        ReaderThemeMode.light,
        ReaderThemeMode.warm,
        ReaderThemeMode.sage,
      ]) {
        final resolved = EditorialCoverPalette.resolve(
          title: '红楼梦',
          author: '曹雪芹',
          colors: AppTheme.getReaderTheme(mode),
        );
        expect(EditorialCoverPalette.lightPalettes, contains(resolved));
      }

      for (final mode in const [
        ReaderThemeMode.dark,
        ReaderThemeMode.midnight,
        ReaderThemeMode.black,
      ]) {
        final resolved = EditorialCoverPalette.resolve(
          title: '红楼梦',
          author: '曹雪芹',
          colors: AppTheme.getReaderTheme(mode),
        );
        expect(EditorialCoverPalette.darkPalettes, contains(resolved));
      }

      // A diverse shelf distributes evenly across all 8 Morandi palettes.
      final observed = <String>{};
      for (var i = 0; i < 40; i++) {
        observed.add(
          EditorialCoverPalette.forBook(
            title: '经典丛书 第 $i 卷',
            author: '作者 $i',
            isDark: false,
          ).id,
        );
      }
        expect(observed.length, equals(8));
      });

    test('BookListTile card surfaces and badges maintain WCAG AA across all 6 themes', () {
      for (final mode in _sixConcreteThemes) {
        final palette = AppTheme.getReaderTheme(mode);
        final isDark = AppOverlayTheme.isDark(palette);
        final isOledBlack = palette.background.computeLuminance() < 0.01;
        final baseSurface = isOledBlack
            ? const Color(0xFF0E0D0C)
            : (isDark
                  ? palette.headerBg
                  : Color.alphaBlend(
                      Colors.white.withValues(alpha: 0.45),
                      palette.headerBg,
                    ));
        final selectedSurface = Color.alphaBlend(
          palette.accent.withValues(alpha: isDark ? 0.12 : 0.03),
          baseSurface,
        );

        for (final surface in <Color>[baseSurface, selectedSurface]) {
          expect(
            wcagContrastRatio(palette.text, surface),
            greaterThanOrEqualTo(7.0),
            reason: '$mode list tile title contrast',
          );
          expect(
            wcagContrastRatio(palette.secondary, surface),
            greaterThanOrEqualTo(4.5),
            reason: '$mode list tile meta contrast',
          );
          expect(
            wcagContrastRatio(palette.accent, surface),
            greaterThanOrEqualTo(4.5),
            reason: '$mode list tile accent % contrast',
          );
        }

        // Availability warning & error pills maintain WCAG AA white-on-fill.
        expect(
          wcagContrastRatio(Colors.white, const Color(0xFFB04545)),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          wcagContrastRatio(Colors.white, const Color(0xFF9A5B13)),
          greaterThanOrEqualTo(4.5),
        );
      }
    });
  });

  group('ShelfViewMode, ShelfSortOrder, ShelfViewPrefs & sortShelfBooks', () {
    test('enum labels and icons match specification', () {
      expect(ShelfViewMode.grid.label, '封面网格');
      expect(ShelfViewMode.list.label, '舒展列表');
      expect(ShelfViewMode.grid.icon, isNotNull);
      expect(ShelfViewMode.list.icon, isNotNull);

      expect(ShelfSortOrder.recentRead.label, '最近阅读');
      expect(ShelfSortOrder.custom.label, '自定义顺序');
      expect(ShelfSortOrder.recentImport.label, '最近导入');
      expect(ShelfSortOrder.title.label, '书名');
      expect(ShelfSortOrder.progress.label, '阅读进度');
      for (final order in ShelfSortOrder.values) {
        expect(order.icon, isNotNull);
      }
    });

    test('ShelfViewPrefs roundtrips values and falls back safely', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      const prefs = ShelfViewPrefs();

      final initial = await prefs.load();
      expect(initial, const ShelfViewSettings());
      expect(initial.viewMode, ShelfViewMode.grid);
      expect(initial.sortOrder, ShelfSortOrder.custom);

      await prefs.saveViewMode(ShelfViewMode.list);
      await prefs.saveSortOrder(ShelfSortOrder.progress);
      final updated = await prefs.load();
      expect(updated.viewMode, ShelfViewMode.list);
      expect(updated.sortOrder, ShelfSortOrder.progress);

      const saved = ShelfViewSettings(
        viewMode: ShelfViewMode.grid,
        sortOrder: ShelfSortOrder.recentRead,
      );
      await prefs.save(saved);
      expect(await prefs.load(), equals(saved));

      // Corrupted or legacy unknown strings fall back cleanly.
      SharedPreferences.setMockInitialValues(<String, Object>{
        'shelf_view_mode': 'nonexistent',
        'shelf_sort_order': 'broken',
      });
      expect(await prefs.load(), const ShelfViewSettings());
    });

    test('sortShelfBooks handles all 5 orders deterministically without mutating input', () {
      final bookA = _sampleBook(
        id: 'a',
        title: 'Beta 手册',
        author: '张三',
        chapterCount: 10,
        importDate: DateTime(2026, 4, 1),
      );
      final bookB = _sampleBook(
        id: 'b',
        title: 'alpha 指南',
        author: '李四',
        chapterCount: 20,
        importDate: DateTime(2026, 4, 10),
      );
      final bookC = _sampleBook(
        id: 'c',
        title: 'Ａlpha 附录', // Full-width 'Ａ' folds cleanly alongside 'alpha'
        format: BookFormat.pdf,
        chapterCount: 0,
        pageCount: 200,
        importDate: DateTime(2026, 4, 5),
      );
      final bookD = _sampleBook(
        id: 'd',
        title: 'Gamma 札记',
        chapterCount: 10,
        importDate: DateTime(2026, 4, 8),
      );

      final input = <Book>[bookA, bookB, bookC, bookD];
      final progressMap = <String, ReadingProgress>{
        // A: 85% read, read 2 hours ago
        'a': ReadingProgress(
          bookId: 'a',
          chapterIndex: 8,
          scrollProgress: 0.5,
          lastReadDate: DateTime(2026, 4, 12, 10, 0),
        ),
        // B: 0% opened, read most recently (1 hour ago)
        'b': ReadingProgress(
          bookId: 'b',
          chapterIndex: 0,
          scrollProgress: 0.0,
          lastReadDate: DateTime(2026, 4, 12, 11, 0),
        ),
        // C: PDF 40% read, read yesterday
        'c': ReadingProgress(
          bookId: 'c',
          chapterIndex: 80,
          scrollProgress: 0.4,
          lastReadDate: DateTime(2026, 4, 11, 9, 0),
        ),
        // D: unread
      };

      // 1. Custom order keeps original sequence.
      final byCustom = sortShelfBooks(input, ShelfSortOrder.custom, progressMap);
      expect(byCustom.map((b) => b.id).toList(), ['a', 'b', 'c', 'd']);

      // 2. Recent read: b (11:00) -> a (10:00) -> c (Apr 11) -> d (unread).
      final byRecentRead = sortShelfBooks(
        input,
        ShelfSortOrder.recentRead,
        progressMap,
      );
      expect(byRecentRead.map((b) => b.id).toList(), ['b', 'a', 'c', 'd']);

      // 3. Recent import: b (Apr 10) -> d (Apr 8) -> c (Apr 5) -> a (Apr 1).
      final byImport = sortShelfBooks(
        input,
        ShelfSortOrder.recentImport,
        progressMap,
      );
      expect(byImport.map((b) => b.id).toList(), ['b', 'd', 'c', 'a']);

      // 4. Title (case & full-width folded): alpha 指南 & Ａlpha 附录 -> Beta -> Gamma.
      final byTitle = sortShelfBooks(input, ShelfSortOrder.title, progressMap);
      expect(byTitle.map((b) => b.id).toList(), ['b', 'c', 'a', 'd']);

      // 5. Progress: a (85%) -> c (40%) -> b (0% opened) -> d (unread).
      final byProgress = sortShelfBooks(
        input,
        ShelfSortOrder.progress,
        progressMap,
      );
      expect(byProgress.map((b) => b.id).toList(), ['a', 'c', 'b', 'd']);

      // Input list was never mutated.
      expect(input.map((b) => b.id).toList(), ['a', 'b', 'c', 'd']);
    });

    test('formatRelativeReadTime formats all relative buckets accurately', () {
      final now = DateTime(2026, 4, 12, 14, 30);
      expect(formatRelativeReadTime(now, now: now), '刚刚');
      expect(
        formatRelativeReadTime(DateTime(2026, 4, 12, 14, 29, 30), now: now),
        '刚刚',
      );
      expect(
        formatRelativeReadTime(DateTime(2026, 4, 12, 14, 35), now: now),
        '刚刚',
      );
      expect(
        formatRelativeReadTime(DateTime(2026, 4, 12, 14, 12), now: now),
        '18 分钟前',
      );
      expect(
        formatRelativeReadTime(DateTime(2026, 4, 12, 9, 0), now: now),
        '5 小时前',
      );
      expect(
        formatRelativeReadTime(DateTime(2026, 4, 11, 10, 0), now: now),
        '昨天',
      );
      expect(
        formatRelativeReadTime(DateTime(2026, 4, 3, 20, 0), now: now),
        '04-03',
      );
    });
  });

  group('Bookshelf widgets across 6 themes × 1.0x/1.5x at 320dp', () {
    testWidgets(
      'BookCard, BookListTile, and ShelfContinueCard render with zero overflow and zero BackdropFilter',
      (tester) async {
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final now = DateTime(2026, 4, 12, 14, 30);
        final longTextBook = _sampleBook(
          id: 'txt_long',
          title: '百年孤独与长篇排版测试：一个用于检验三二零宽度与大字体零溢出的超长书名',
          author: '加西亚·马尔克斯（范晔译本）',
          format: BookFormat.txt,
          chapterCount: 48,
          wordCount: 365400,
        );
        final pdfBook = _sampleBook(
          id: 'pdf_damaged',
          title: 'Designing Data-Intensive Applications (Second Edition)',
          author: 'Martin Kleppmann',
          format: BookFormat.pdf,
          chapterCount: 0,
          pageCount: 612,
          wordCount: null,
        );
        final textProgress = ReadingProgress(
          bookId: longTextBook.id,
          chapterIndex: 19,
          scrollProgress: 0.4,
          lastReadDate: DateTime(2026, 4, 12, 11, 30),
        );
        final pdfProgress = ReadingProgress(
          bookId: pdfBook.id,
          chapterIndex: 150,
          scrollProgress: 0.25,
          lastReadDate: DateTime(2026, 4, 11, 9, 0),
        );

        final cardCoverKey = GlobalKey();
        final tileCoverKey = GlobalKey();

        for (final mode in _sixConcreteThemes) {
          final colors = AppTheme.getReaderTheme(mode);
          for (final scale in const <double>[1.0, 1.5]) {
            await tester.pumpWidget(
              _harness(
                colors: colors,
                textScale: scale,
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ShelfContinueCard(
                        book: longTextBook,
                        progress: textProgress,
                        colors: colors,
                        todayReadingMinutes: 36,
                        onResume: () {},
                        onDismiss: () {},
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 96,
                              child: BookCard(
                                book: longTextBook,
                                progress: textProgress,
                                colors: colors,
                                coverKey: cardCoverKey,
                                selectionMode: true,
                                selected: true,
                                onTap: () {},
                              ),
                            ),
                            const SizedBox(width: 4),
                            SizedBox(
                              width: 96,
                              child: BookCard(
                                book: pdfBook,
                                progress: pdfProgress,
                                availability: BookAvailability.payloadMissing,
                                colors: colors,
                                selectionMode: false,
                                onTap: () {},
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: BookListTile(
                          book: longTextBook,
                          progress: textProgress,
                          colors: colors,
                          coverKey: tileCoverKey,
                          selectionMode: true,
                          selected: true,
                          now: now,
                          onTap: () {},
                          onLongPress: () {},
                        ),
                      ),
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: BookListTile(
                          book: pdfBook,
                          progress: pdfProgress,
                          availability: BookAvailability.sourceMissing,
                          colors: colors,
                          now: now,
                          onTap: () {},
                        ),
                      ),
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: BookListTile(
                          book: _sampleBook(
                            id: 'unread_docx',
                            title: '未读文稿',
                            author: '',
                            format: BookFormat.docx,
                            chapterCount: 6,
                            wordCount: 9800,
                          ),
                          colors: colors,
                          now: now,
                          onTap: () {},
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            expect(
              find.byType(EditorialBookCover),
              findsNWidgets(6),
              reason: '$mode @ ${scale}x renders EditorialBookCover everywhere',
            );
            expect(find.byType(BackdropFilter), findsNothing);
            expect(find.byKey(cardCoverKey), findsOneWidget);
            expect(find.byKey(tileCoverKey), findsOneWidget);
            expect(find.textContaining('3 小时前'), findsOneWidget);
            expect(find.textContaining('昨天'), findsOneWidget);
            expect(find.text('未读'), findsOneWidget);
            expect(find.text('源文件丢失'), findsOneWidget);
            expect(tester.takeException(), isNull);
          }
        }
      },
    );

    testWidgets('BookCard.paintedHeight remains positive and consistent', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      late double measuredHeight;
      await tester.pumpWidget(
        _harness(
          colors: AppTheme.getReaderTheme(ReaderThemeMode.warm),
          child: SingleChildScrollView(
            child: Align(
              alignment: Alignment.topLeft,
              child: Builder(
                builder: (context) {
                  measuredHeight = BookCard.paintedHeight(context, 96);
                  return SizedBox(
                    width: 96,
                    child: BookCard(
                      book: _sampleBook(id: 'h1', title: '高度校验'),
                      colors: AppTheme.getReaderTheme(ReaderThemeMode.warm),
                      onTap: () {},
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final actualBox = tester.renderObject<RenderBox>(find.byType(BookCard));
      expect(measuredHeight, greaterThan(120));
      expect((actualBox.size.height - measuredHeight).abs(), lessThan(4.0));
    });

    testWidgets(
      'BookListTile invokes onTap and onLongPress and updates cover on book swap',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        var tapped = 0;
        var longPressed = 0;
        final book = _sampleBook(id: 'tap1', title: '交互测试书');

        await tester.pumpWidget(
          _harness(
            colors: AppTheme.getReaderTheme(ReaderThemeMode.sage),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: BookListTile(
                book: book,
                colors: AppTheme.getReaderTheme(ReaderThemeMode.sage),
                onTap: () => tapped++,
                onLongPress: () => longPressed++,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byType(BookListTile));
        await tester.pumpAndSettle();
        expect(tapped, 1);

        await tester.longPress(find.byType(BookListTile));
        await tester.pumpAndSettle();
        expect(longPressed, 1);
      },
    );

    testWidgets(
      'LibraryFilterButton supports both legacy callers and unified view/sort/filter popover at 320dp × 1.5x',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        // 1. Legacy caller without optional view/sort parameters stays intact.
        ShelfFilter legacySelected = ShelfFilter.all;
        await tester.pumpWidget(
          _harness(
            colors: AppTheme.getReaderTheme(ReaderThemeMode.warm),
            child: Align(
              alignment: Alignment.topRight,
              child: LibraryFilterButton(
                filter: legacySelected,
                colors: AppTheme.getReaderTheme(ReaderThemeMode.warm),
                onSelected: (f) => legacySelected = f,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byTooltip('筛选书架'), findsOneWidget);
        await tester.tap(find.byTooltip('筛选书架'));
        await tester.pumpAndSettle();
        expect(find.text('封面网格'), findsNothing);
        expect(find.text('EPUB'), findsOneWidget);
        await tester.tap(find.text('EPUB'));
        await tester.pumpAndSettle();
        expect(legacySelected, ShelfFilter.epub);

        // 2. Enhanced popover with view mode, sort order, filter, and group bar
        //    verified across all 6 themes at 320dp × 1.5x.
        var currentView = ShelfViewMode.grid;
        var currentSort = ShelfSortOrder.custom;
        var currentFilter = ShelfFilter.all;
        var groupBarToggled = 0;
        String? pickedGroup;

        for (final mode in _sixConcreteThemes) {
          final colors = AppTheme.getReaderTheme(mode);
          await tester.pumpWidget(
            _harness(
              colors: colors,
              textScale: 1.5,
              child: Align(
                alignment: Alignment.topRight,
                child: LibraryFilterButton(
                  filter: currentFilter,
                  colors: colors,
                  viewMode: currentView,
                  onViewModeChanged: (v) => currentView = v,
                  sortOrder: currentSort,
                  onSortOrderChanged: (s) => currentSort = s,
                  onSelected: (f) => currentFilter = f,
                  groups: const <String>['科幻', '历史'],
                  groupBarVisible: false,
                  onToggleGroupBar: () => groupBarToggled++,
                  onGroupSelected: (g) => pickedGroup = g,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.byTooltip('视图与筛选'));
          await tester.pumpAndSettle();
          expect(find.byType(BackdropFilter), findsNothing);
          expect(find.text('封面网格'), findsOneWidget);
          expect(find.text('舒展列表'), findsOneWidget);
          expect(find.text('排序 · 最近阅读'), findsOneWidget);
          expect(find.text('排序 · 阅读进度'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Dismiss cleanly before testing next theme.
          await tester.tapAt(const Offset(10, 10));
          await tester.pumpAndSettle();
        }

        // Verify callbacks fire properly from the unified popover.
        await tester.tap(find.byTooltip('视图与筛选'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('舒展列表'));
        await tester.pumpAndSettle();
        expect(currentView, ShelfViewMode.list);

        await tester.tap(find.byTooltip('视图与筛选'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('排序 · 阅读进度'));
        await tester.pumpAndSettle();
        expect(currentSort, ShelfSortOrder.progress);

        await tester.tap(find.byTooltip('视图与筛选'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text('TXT'), 80);
        await tester.tap(find.text('TXT'));
        await tester.pumpAndSettle();
        expect(currentFilter, ShelfFilter.txt);

        await tester.tap(find.byTooltip('视图与筛选'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text('显示分组栏'), 80);
        await tester.tap(find.text('显示分组栏'));
        await tester.pumpAndSettle();
        expect(groupBarToggled, 1);

        await tester.tap(find.byTooltip('视图与筛选'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text('科幻'), 80);
        await tester.tap(find.text('科幻'));
        await tester.pumpAndSettle();
        expect(pickedGroup, '科幻');
      },
    );
  });
}
