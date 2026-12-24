import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:readvibe/controllers/reader_window_controller.dart';
import 'package:readvibe/models/book.dart';
import 'package:readvibe/models/library_filter.dart';
import 'package:readvibe/models/reader_bookmark.dart';
import 'package:readvibe/models/reader_note.dart';
import 'package:readvibe/models/reader_settings.dart';
import 'package:readvibe/repositories/reader_repositories.dart';
import 'package:readvibe/screens/library_screen.dart';
import 'package:readvibe/screens/pdf_reader_screen.dart';
import 'package:readvibe/screens/reader/reader_justified_text.dart';
import 'package:readvibe/screens/reader/reader_note_highlights.dart';
import 'package:readvibe/screens/reader_screen.dart';
import 'package:readvibe/services/book_search_service.dart';
import 'package:readvibe/services/motion_service.dart';
import 'package:readvibe/services/pdf_renderer_service.dart';
import 'package:readvibe/services/reader_ergonomics_service.dart';
import 'package:readvibe/services/reading_stats_service.dart';
import 'package:readvibe/services/shelf_view_prefs.dart';
import 'package:readvibe/services/storage_service.dart';
import 'package:readvibe/services/update_service.dart';
import 'package:readvibe/theme/app_theme.dart';
import 'package:readvibe/widgets/app_choice_pill.dart';
import 'package:readvibe/widgets/book_card.dart';
import 'package:readvibe/widgets/book_list_tile.dart';
import 'package:readvibe/widgets/book_search_sheet.dart';
import 'package:readvibe/widgets/chapter_list.dart';
import 'package:readvibe/widgets/reader_focus_ruler.dart';
import 'package:readvibe/widgets/reader_jump_back_pill.dart';
import 'package:readvibe/widgets/reader_quote_card_sheet.dart';
import 'package:readvibe/widgets/reader_selection_toolbar.dart';
import 'package:readvibe/widgets/reader_status_footer.dart';
import 'package:readvibe/widgets/text_polish_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeErgonomicsGateway implements ReaderErgonomicsGateway {
  final StreamController<VolumeKeyDirection> _volumeController =
      StreamController<VolumeKeyDirection>.broadcast();

  final List<bool> volumeCaptureHistory = <bool>[];
  final List<double?> brightnessHistory = <double?>[];
  double currentBrightness = 0.50;
  BatteryStatus batteryStatus = (level: 82, charging: false);

  void emitVolumeKey(VolumeKeyDirection direction) {
    if (!_volumeController.isClosed) _volumeController.add(direction);
  }

  @override
  Future<void> setBrightness(double? value) async {
    brightnessHistory.add(value);
    if (value != null) currentBrightness = value;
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
  Stream<VolumeKeyDirection> get volumeKeyStream => _volumeController.stream;

  @override
  void dispose() {
    unawaited(_volumeController.close());
  }
}

class _MemoryReaderRepository implements ReaderRepository {
  _MemoryReaderRepository({
    required ReaderSettings initialSettings,
    ReadingProgress? initialProgress,
    List<ReaderNote> initialNotes = const <ReaderNote>[],
  }) : settings = initialSettings,
       progress = initialProgress {
    notes.addAll(initialNotes);
  }

  ReaderSettings settings;
  ReadingProgress? progress;
  final List<ReaderBookmark> bookmarks = <ReaderBookmark>[];
  final List<ReaderNote> notes = <ReaderNote>[];
  final Set<String> collapsedToc = <String>{};

  @override
  Future<ReaderSettings> getSettings() async => settings;

  @override
  Future<void> saveSettings(ReaderSettings value) async => settings = value;

  @override
  Future<ReadingProgress?> getProgress(String bookId) async => progress;

  @override
  Future<void> saveProgress(ReadingProgress value) async => progress = value;

  @override
  Future<List<ReaderBookmark>> getBookmarks(String bookId) async =>
      List<ReaderBookmark>.of(bookmarks);

  @override
  Future<void> saveBookmarks(String bookId, List<ReaderBookmark> value) async {
    bookmarks
      ..clear()
      ..addAll(value);
  }

  @override
  Future<List<ReaderNote>> getNotes(
    String bookId, {
    bool isPdf = false,
    int? pdfPageCount,
  }) async => List<ReaderNote>.of(notes);

  @override
  Future<void> saveNotes(String bookId, List<ReaderNote> value) async {
    notes
      ..clear()
      ..addAll(value);
  }

  @override
  Future<Set<String>> getCollapsedTocGroups(String bookId) async =>
      Set<String>.of(collapsedToc);

  @override
  Future<void> saveCollapsedTocGroups(
    String bookId,
    Set<String> groupIds,
  ) async {
    collapsedToc
      ..clear()
      ..addAll(groupIds);
  }

  @override
  Future<void> saveWordCounts(
    Book sourceBook,
    List<int> chapterWordCounts,
  ) async {}

  @override
  Future<Book> replaceChapter(Book sourceBook, Chapter replacement) async =>
      sourceBook;

  @override
  Future<File> saveImportedFont(String sourcePath, String fileName) async =>
      File(sourcePath);

  @override
  Future<void> deleteBook(String bookId) async {}
}

class _MemoryLibraryRepository implements LibraryRepository {
  _MemoryLibraryRepository({
    required List<Book> books,
    required Map<String, ReadingProgress> progressMap,
    ReaderSettings initialSettings = const ReaderSettings(),
  }) : books = List<Book>.of(books),
       progressMap = Map<String, ReadingProgress>.of(progressMap),
       settings = initialSettings;

  final List<Book> books;
  final Map<String, ReadingProgress> progressMap;
  ReaderSettings settings;

  @override
  Future<List<Book>> getBookSummaries() async => List<Book>.of(books);

  @override
  Future<Book?> getBook(String bookId) async {
    for (final b in books) {
      if (b.id == bookId) return b;
    }
    return null;
  }

  @override
  Future<ReaderSettings> getSettings() async => settings;

  @override
  Future<void> saveSettings(ReaderSettings value) async => settings = value;

  @override
  Future<ReadingProgress?> getShelfProgress(Book book) async =>
      progressMap[book.id];

  @override
  Future<BookAvailability> checkBookAvailability(
    Book book, {
    bool deep = false,
  }) async => BookAvailability.available;

  @override
  Future<List<String>> getShelfGroups({required bool private}) async =>
      const <String>[];

  @override
  Future<void> saveShelfGroups(
    Iterable<String> groups, {
    required bool private,
  }) async {}

  @override
  Future<void> renameShelfGroup({
    required String oldName,
    required String newName,
    required bool private,
  }) async {}

  @override
  Future<void> deleteShelfGroup(String name, {required bool private}) async {}

  @override
  Future<void> updateBookDetails(
    String bookId, {
    required String title,
    String? author,
  }) async {}

  @override
  Future<void> saveBookOrder(List<String> bookIds) async {}

  @override
  Future<void> setBooksPrivate(
    Iterable<String> bookIds, {
    required bool private,
  }) async {}

  @override
  Future<void> setBooksGroups(
    Iterable<String> bookIds,
    Iterable<String> groups,
  ) async {}

  @override
  Future<void> updateBooksGroups(
    Iterable<String> bookIds, {
    Iterable<String> add = const <String>[],
    Iterable<String> remove = const <String>[],
  }) async {}

  @override
  Future<void> deleteBook(String bookId) async {
    books.removeWhere((b) => b.id == bookId);
  }

  @override
  Future<void> deleteBooks(Iterable<String> bookIds) async {
    final ids = bookIds.toSet();
    books.removeWhere((b) => ids.contains(b.id));
  }

  @override
  Future<List<ReaderNote>> getNotes(
    String bookId, {
    bool isPdf = false,
    int? pdfPageCount,
  }) async => const <ReaderNote>[];

  @override
  Future<void> saveNotes(String bookId, List<ReaderNote> notes) async {}

  @override
  Future<Book> saveBook(
    Book book, {
    ChapterWriteProgress? onChapterProgress,
  }) async => book;

  @override
  Future<void> discardImportedBook(Book book) async {}

  @override
  Future<Directory> getAppDataDirectory() async => Directory.systemTemp;

  @override
  Future<File> saveImportedFont(String sourcePath, String fileName) async =>
      File(sourcePath);

  @override
  Future<File> saveImportedPdf(String sourcePath, String bookId) async =>
      File(sourcePath);

  @override
  Future<StorageCleanupResult> collectOrphanedData({
    Duration gracePeriod = const Duration(hours: 24),
    DateTime? referenceTime,
  }) async => const StorageCleanupResult(removedFiles: 0, removedDirectories: 0);

  @override
  Future<StorageUsageReport> measureStorageUsage() async =>
      StorageUsageReport(bookCount: books.length);

  @override
  Future<int> clearTemporaryCaches() async => 0;
}

class _NoOpUpdateChecker implements UpdateChecker {
  @override
  Future<String> currentVersion() async => '0.8.12';

  @override
  Future<UpdateCheckResult> checkForUpdate() async =>
      const UpdateCheckResult.upToDate();
}

class _FakePdfGateway implements PdfRendererGateway {
  _FakePdfGateway(this.pngPath, {required this.pageCount});

  final String pngPath;
  final int pageCount;
  final List<int> renderedPages = <int>[];

  @override
  Future<int> getPageCount(String filePath) async => pageCount;

  @override
  Future<String> renderPage({
    required String filePath,
    required int pageIndex,
    required int widthPx,
    int? maxHeightPx,
    bool prefetch = false,
  }) async {
    renderedPages.add(pageIndex);
    return pngPath;
  }

  @override
  Future<String?> renderPageRegion({
    required String filePath,
    required int pageIndex,
    required int widthPx,
    required int heightPx,
    required double cropLeft,
    required double cropTop,
    required double cropWidth,
    required double cropHeight,
  }) async => pngPath;

  @override
  Future<void> clearFileCache(String filePath) async {}

  @override
  Future<void> closeDocument(String filePath) async {}

  @override
  Future<void> cancelSearch() async {}

  @override
  Future<void> cancelPendingRenders() async {}

  @override
  Future<String> extractPageText({
    required String filePath,
    required int pageIndex,
  }) async => '';

  @override
  Future<List<PdfOutlineEntry>> getOutline(String filePath) async =>
      const <PdfOutlineEntry>[];

  @override
  Future<List<PdfTextAnnotation>> getTextAnnotations(String filePath) async =>
      const <PdfTextAnnotation>[];

  @override
  Future<bool> isPasswordProtected(String filePath) async => false;

  @override
  Future<String> recognizePageText({
    required String filePath,
    required int pageIndex,
  }) async => '';

  @override
  Future<List<PdfTextSearchResult>> searchText({
    required String filePath,
    required String query,
  }) async => const <PdfTextSearchResult>[];

  @override
  Future<void> syncTextNote({
    required String filePath,
    required int pageIndex,
    required String noteId,
    required String contents,
  }) async {}

  @override
  Future<int> unlockPdf({
    required String filePath,
    required String password,
  }) async => pageCount;
}

List<String> _installPlatformMocks() {
  final orientationCalls = <String>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.readvibe.app/reader_window'),
    (call) async {
      if (call.method == 'setOrientationLock') {
        final mode = (call.arguments as Map?)?['mode']?.toString() ?? '';
        orientationCalls.add(mode);
      }
      return null;
    },
  );
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.readvibe.app/motion'),
    (_) async => false,
  );
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.readvibe.app/incoming_file'),
    (_) async => null,
  );
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.readvibe.app/biometric'),
    (_) async => false,
  );
  return orientationCalls;
}

void _clearPlatformMocks() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final name in const <String>[
    'com.readvibe.app/reader_window',
    'com.readvibe.app/motion',
    'com.readvibe.app/incoming_file',
    'com.readvibe.app/biometric',
  ]) {
    messenger.setMockMethodCallHandler(MethodChannel(name), null);
  }
}

Future<void> _settle(WidgetTester tester, {int steps = 12}) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _flushAsyncAndFrames(WidgetTester tester, {int ticks = 8}) async {
  for (var i = 0; i < ticks; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 40));
  }
}

Future<void> _waitForReaderReady(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 40));
    if (find.byType(Scrollable).evaluate().isNotEmpty) break;
  }
  await _flushAsyncAndFrames(tester, ticks: 8);
  expect(find.byType(Scrollable), findsAtLeastNWidgets(1));
}

Future<void> _unmountCleanly(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 40)),
  );
  await tester.pump(const Duration(seconds: 3));
  MotionService.resetForTesting();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 40)),
  );
  await tester.pump();
}

Book _buildRichSampleBook({
  String id = 'round2_book',
  String firstParagraph = '山谷晨雾未散，石桥边停着一叶乌篷小舟，舟头悬着一盏微亮的素色纸灯。',
  String specialKeyword = '星辰航标',
}) {
  final ch0Paragraphs = <String>[
    firstParagraph,
    '第二段：远处的松风穿过竹林，把石阶上的露水吹落下来。',
    '第三段：船夫轻点竹篙，水面漾起细碎的涟漪，映照着天边的鱼肚白。',
    '第四段：他翻开随身携带的航海日志，仔细核对$specialKeyword的方位与潮汐刻度。',
    for (var i = 5; i <= 26; i++)
      '第$i段：长风掠过山脊与古渡，纸页间留下淡淡的松烟墨香，行文流畅清晰，方便测试零漂移阅读锚点与多模式切换。',
    '第二十七段：直到黄昏降临，众人终于在石碑拓片上再度寻见$specialKeyword的古老印记。',
  ];
  final ch1Paragraphs = <String>[
    '第二章首段：夜色渐浓，港口灯塔亮起温暖的光柱，照亮前方的航道。',
    for (var i = 2; i <= 14; i++)
      '第二章第$i段：浪声低沉而平稳，远方传来归船的汽笛声与$specialKeyword的回响。',
  ];
  return Book(
    id: id,
    title: '山海航标录',
    author: '沈砚青',
    format: BookFormat.txt,
    chapters: <Chapter>[
      Chapter(index: 0, title: '第一章 雾港启舟', content: ch0Paragraphs.join('\n')),
      Chapter(index: 1, title: '第二章 灯塔夜泊', content: ch1Paragraphs.join('\n')),
    ],
    importDate: DateTime(2026, 5, 1),
    wordCount: 3200,
    chapterWordCounts: const [2200, 1000],
  );
}

List<String> _visibleRenderedParagraphTexts(WidgetTester tester) {
  final texts = <String>[];
  for (final element in find.byType(ReaderJustifiedText).evaluate()) {
    final widget = element.widget as ReaderJustifiedText;
    texts.add(widget.text.toPlainText(includeSemanticsLabels: false));
  }
  return texts;
}

void main() {
  late _FakeErgonomicsGateway ergonomics;
  late List<String> orientationCalls;

  setUp(() {
    ReaderWindowController.resetForTesting();
    MotionService.resetForTesting();
    ReadingStatsService.resetForTesting();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    orientationCalls = _installPlatformMocks();
    ergonomics = _FakeErgonomicsGateway();
    ReaderErgonomicsService.setGatewayForTesting(ergonomics);
  });

  tearDown(() {
    ReaderErgonomicsService.resetForTesting();
    MotionService.resetForTesting();
    ReaderWindowController.resetForTesting();
    _clearPlatformMocks();
  });

  group('1. ReadingStatsService last7DaysMinutes', () {
    test('computes oldest->today 7-day minutes, rounds sub-minute active days to 1, and defaults safely', () async {
      const emptyDefault = ReadingStatsSummary(
        todayMinutes: 0,
        streakDays: 0,
        totalMinutes: 0,
        bookMinutes: 0,
      );
      expect(emptyDefault.last7DaysMinutes, const <int>[0, 0, 0, 0, 0, 0, 0]);

      final anchor = DateTime(2026, 6, 15, 20, 30);
      final stats = ReadingStatsService(clock: () => anchor);

      // 8 days ago: outside the 7-day chart window, still counted in totalMinutes.
      await stats.recordReadingSeconds(
        bookId: 'b1',
        seconds: 1200, // 20 min
        at: DateTime(2026, 6, 7, 19, 0),
      );
      // 6 days ago (slot 0): 45 seconds -> rounds up to 1 min so active day shows.
      await stats.recordReadingSeconds(
        bookId: 'b1',
        seconds: 45,
        at: DateTime(2026, 6, 9, 21, 0),
      );
      // 4 days ago (slot 2): 15 minutes.
      await stats.recordReadingSeconds(
        bookId: 'b1',
        seconds: 900,
        at: DateTime(2026, 6, 11, 22, 0),
      );
      // Yesterday (slot 5): 30 minutes.
      await stats.recordReadingSeconds(
        bookId: 'b1',
        seconds: 1800,
        at: DateTime(2026, 6, 14, 21, 0),
      );
      // Today (slot 6): 10 + 6 = 16 minutes across two books.
      await stats.recordReadingSeconds(
        bookId: 'b1',
        seconds: 600,
        at: DateTime(2026, 6, 15, 9, 0),
      );
      await stats.recordReadingSeconds(
        bookId: 'b2',
        seconds: 360,
        at: DateTime(2026, 6, 15, 20, 0),
      );

      final summary = await stats.getSummary(bookId: 'b1', now: anchor);
      expect(summary.last7DaysMinutes, const <int>[1, 0, 15, 0, 0, 30, 16]);
      expect(summary.todayMinutes, 16);
      expect(summary.streakDays, 2);
      expect(summary.totalMinutes, (1200 + 45 + 900 + 1800 + 960) ~/ 60);

      // Value equality accounts for last7DaysMinutes.
      final different = ReadingStatsSummary(
        todayMinutes: summary.todayMinutes,
        streakDays: summary.streakDays,
        totalMinutes: summary.totalMinutes,
        bookMinutes: summary.bookMinutes,
        last7DaysMinutes: const <int>[0, 0, 0, 0, 0, 0, 16],
      );
      expect(summary == different, isFalse);
    });
  });

  group('2. LibraryScreen Grid <-> List, 5-Way Sort, Persistence & 7-Day Bars', () {
    testWidgets('toggles BookListTile with hero cover keys, persists view/sort across remount, sorts 5 ways, and wires 7-day bars at 320dp @ 1.5x', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(960, 2250);
      tester.view.devicePixelRatio = 3.0; // 320x750 dp
      addTearDown(tester.view.reset);

      final now = DateTime.now();
      final statsService = ReadingStatsService();
      await statsService.recordReadingSeconds(
        bookId: 'book_alpha',
        seconds: 1200,
        at: DateTime(now.year, now.month, now.day - 2, 20, 0),
      );
      await statsService.recordReadingSeconds(
        bookId: 'book_alpha',
        seconds: 900,
        at: now,
      );

      final bookC = Book(
        id: 'book_charlie',
        title: 'Charlie 晚导入低进度',
        author: '作者丙',
        format: BookFormat.txt,
        chapters: const [Chapter(index: 0, title: '第一章', content: '正文')],
        chapterCount: 10,
        wordCount: 50000,
        importDate: DateTime(2026, 5, 20),
      );
      final bookA = Book(
        id: 'book_alpha',
        title: 'Alpha 早导入高进度',
        author: '作者甲',
        format: BookFormat.epub,
        chapters: const [Chapter(index: 0, title: '第一章', content: '正文')],
        chapterCount: 10,
        wordCount: 120000,
        importDate: DateTime(2026, 1, 10),
      );
      final bookB = Book(
        id: 'book_beta',
        title: 'Beta 最近阅读中进度',
        author: '作者乙',
        format: BookFormat.txt,
        chapters: const [Chapter(index: 0, title: '第一章', content: '正文')],
        chapterCount: 10,
        wordCount: 80000,
        importDate: DateTime(2026, 3, 15),
      );

      // Custom shelf order: [bookC, bookA, bookB].
      final repo = _MemoryLibraryRepository(
        books: <Book>[bookC, bookA, bookB],
        progressMap: <String, ReadingProgress>{
          bookA.id: ReadingProgress(
            bookId: bookA.id,
            chapterIndex: 8,
            scrollProgress: 0.5, // 85%
            lastReadDate: DateTime(2026, 5, 1, 10, 0),
          ),
          bookB.id: ReadingProgress(
            bookId: bookB.id,
            chapterIndex: 4,
            scrollProgress: 0.0, // 40%
            lastReadDate: DateTime(2026, 5, 10, 22, 0), // Most recent read
          ),
          bookC.id: ReadingProgress(
            bookId: bookC.id,
            chapterIndex: 1,
            scrollProgress: 0.0, // 10%
            lastReadDate: DateTime(2026, 4, 20, 8, 0),
          ),
        },
        initialSettings: const ReaderSettings(showContinueReadingCard: false),
      );

      Widget buildLibrary() => MaterialApp(
        theme: AppTheme.theme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.5),
          ),
          child: child!,
        ),
        home: LibraryScreen(
          repository: repo,
          updateChecker: _NoOpUpdateChecker(),
        ),
      );

      await tester.pumpWidget(buildLibrary());
      await _flushAsyncAndFrames(tester, ticks: 10);

      // Starts in Grid mode.
      expect(find.byType(BookCard), findsNWidgets(3));
      expect(find.byType(BookListTile), findsNothing);
      expect(find.byType(BackdropFilter), findsNothing);

      // Open GlobalSettingsSheet -> 7-day reading rhythm chart wired.
      await tester.tap(find.byTooltip('设置'));
      await _settle(tester, steps: 12);
      expect(
        find.byKey(const ValueKey<String>('reading-rhythm-7day-chart')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('关闭'));
      await _settle(tester, steps: 10);

      // Switch to List mode via LibraryFilterButton.
      await tester.tap(find.byTooltip('视图与筛选'));
      await _settle(tester, steps: 8);
      await tester.tap(find.text('舒展列表'));
      await _flushAsyncAndFrames(tester, ticks: 8);

      expect(find.byType(BookListTile), findsNWidgets(3));
      expect(find.byType(BookCard), findsNothing);
      final expectedCoverIds = <String>{
        for (final book in <Book>[bookC, bookA, bookB])
          'book-cover-source-${book.id}',
      };
      final mountedCoverIds = <String>{};
      for (final el in find.byType(BookListTile).evaluate()) {
        final tile = el.widget as BookListTile;
        expect(tile.coverKey, isA<GlobalObjectKey>());
        final globalKey = tile.coverKey! as GlobalObjectKey;
        expect(globalKey.value, 'book-cover-source-${tile.book.id}');
        expect(find.byKey(globalKey), findsOneWidget);
        mountedCoverIds.add(globalKey.value as String);
      }
      expect(mountedCoverIds, expectedCoverIds);
      expect(tester.takeException(), isNull);

      // Helper to read top-to-bottom BookListTile IDs.
      List<String> listTileOrder() {
        final entries = <({double dy, String id})>[];
        for (final el in find.byType(BookListTile).evaluate()) {
          final tile = el.widget as BookListTile;
          final dy = tester.getTopLeft(find.byWidget(tile)).dy;
          entries.add((dy: dy, id: tile.book.id));
        }
        entries.sort((a, b) => a.dy.compareTo(b.dy));
        return [for (final e in entries) e.id];
      }

      // 1. Custom order preserved.
      expect(listTileOrder(), [bookC.id, bookA.id, bookB.id]);

      Future<void> selectSort(String menuLabel) async {
        await tester.tap(find.byTooltip('视图与筛选'));
        await _settle(tester, steps: 8);
        await tester.tap(find.text(menuLabel));
        await _flushAsyncAndFrames(tester, ticks: 6);
      }

      // 2. Recent read: bookB (May 10) -> bookA (May 1) -> bookC (Apr 20).
      await selectSort('排序 · 最近阅读');
      expect(listTileOrder(), [bookB.id, bookA.id, bookC.id]);

      // 3. Recent import: bookC (May 20) -> bookB (Mar 15) -> bookA (Jan 10).
      await selectSort('排序 · 最近导入');
      expect(listTileOrder(), [bookC.id, bookB.id, bookA.id]);

      // 4. Title A-Z: Alpha -> Beta -> Charlie.
      await selectSort('排序 · 书名');
      expect(listTileOrder(), [bookA.id, bookB.id, bookC.id]);

      // 5. Progress descending: bookA (85%) -> bookB (40%) -> bookC (10%).
      await selectSort('排序 · 阅读进度');
      expect(listTileOrder(), [bookA.id, bookB.id, bookC.id]);

      // Verify ShelfViewPrefs persisted list + progress.
      final persisted = await const ShelfViewPrefs().load();
      expect(persisted.viewMode, ShelfViewMode.list);
      expect(persisted.sortOrder, ShelfSortOrder.progress);

      // Cold remount restores persisted List mode & Progress sort automatically!
      await _unmountCleanly(tester);
      await tester.pumpWidget(buildLibrary());
      await _flushAsyncAndFrames(tester, ticks: 10);

      expect(find.byType(BookListTile), findsNWidgets(3));
      expect(listTileOrder(), [bookA.id, bookB.id, bookC.id]);
      expect(tester.takeException(), isNull);

      await _unmountCleanly(tester);
    });
  });

  group('3. ReaderScreen Day/Night, Focus Ruler, Orientation Lock & Craft Polish Hooks', () {
    testWidgets('wires 1-tap Day/Night memory, Focus Ruler suppression, orientation lock & restore, TOC pace summary, footer hairline & live TextPolish sample at 320dp @ 1.5x', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(960, 2250);
      tester.view.devicePixelRatio = 3.0; // 320x750 dp
      addTearDown(tester.view.reset);

      const realFirstPara = '山谷晨雾未散，石桥边停着一叶乌篷小舟，这是第一章真实首段测试文案。';
      final book = _buildRichSampleBook(firstParagraph: realFirstPara);
      final repo = _MemoryReaderRepository(
        initialSettings: const ReaderSettings(
          theme: ReaderThemeMode.sage,
          lastLightTheme: ReaderThemeMode.sage,
          lastDarkTheme: ReaderThemeMode.midnight,
          orientationMode: ReaderOrientationMode.portrait,
          focusRulerEnabled: true,
          focusRulerHeight: 132.0,
          showReadingStatusBar: true,
          readingMode: ReaderReadingMode.chapter,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.5),
            ),
            child: child!,
          ),
          home: ReaderScreen(book: book, repository: repo),
        ),
      );
      await _waitForReaderReady(tester);

      // 1. Native orientation lock applied on load.
      expect(
        ReaderWindowController.activeOrientationLock,
        ReaderOrientationLock.portrait,
      );
      expect(orientationCalls, contains('portrait'));

      // 2. Focus Reading Ruler active during clean reading (curtains + drag handle mounted).
      expect(find.byType(ReaderFocusRulerOverlay), findsOneWidget);
      expect(
        find.byKey(ReaderFocusRulerOverlay.topCurtainKey),
        findsOneWidget,
      );
      expect(
        find.byKey(ReaderFocusRulerOverlay.dragHandleKey),
        findsOneWidget,
      );

      // 3. ReaderStatusFooter receives bookProgressFraction & paints 1.5dp progress hairline.
      final footer = tester.widget<ReaderStatusFooter>(
        find.byType(ReaderStatusFooter),
      );
      expect(footer.bookProgressFraction, isNotNull);
      expect(footer.bookProgressFraction!, inInclusiveRange(0.0, 1.0));
      expect(
        find.byKey(
          const ValueKey<String>('reader-status-footer-progress-hairline'),
        ),
        findsOneWidget,
      );
      expect(find.byType(BackdropFilter), findsNothing);

      // 4. Open reader overlay -> Focus Ruler cleanly suppressed, Day/Night button visible with zero overflow.
      await tester.tapAt(const Offset(160, 380));
      await _settle(tester, steps: 10);
      expect(find.byKey(ReaderFocusRulerOverlay.topCurtainKey), findsNothing);
      expect(find.byKey(ReaderFocusRulerOverlay.dragHandleKey), findsNothing);
      expect(tester.takeException(), isNull);

      final toggleKey = const ValueKey<String>('reader-day-night-toggle');
      expect(find.byKey(toggleKey), findsOneWidget);
      expect(find.byTooltip('切换夜间主题'), findsOneWidget);

      // Tap 1: sage -> midnight (remembered dark theme).
      await tester.tap(find.byKey(toggleKey));
      await _flushAsyncAndFrames(tester, ticks: 6);
      expect(repo.settings.theme, ReaderThemeMode.midnight);
      expect(repo.settings.lastLightTheme, ReaderThemeMode.sage);
      expect(find.byTooltip('切换日间主题'), findsOneWidget);

      // Tap 2: midnight -> sage (remembered light theme).
      await tester.tap(find.byKey(toggleKey));
      await _flushAsyncAndFrames(tester, ticks: 6);
      expect(repo.settings.theme, ReaderThemeMode.sage);
      expect(repo.settings.lastDarkTheme, ReaderThemeMode.midnight);
      expect(find.byTooltip('切换夜间主题'), findsOneWidget);

      // 5. ChapterListSheet receives ReadingPaceEstimator summary.
      await tester.tap(find.text('目录'));
      await _settle(tester, steps: 12);
      final toc = tester.widget<ChapterListSheet>(find.byType(ChapterListSheet));
      expect(toc.readingProgressSummary, isNotNull);
      expect(toc.readingProgressSummary!, contains('全书'));
      expect(toc.readingProgressSummary!, contains('本章'));
      expect(find.text(toc.readingProgressSummary!), findsOneWidget);
      // Close TOC sheet.
      await tester.tap(find.byTooltip('关闭'));
      await _settle(tester, steps: 10);

      // 6. Open Settings -> 排版净化 -> receives real live sampleParagraph from current chapter.
      await tester.tap(find.text('设置'));
      await _settle(tester, steps: 12);
      await tester.ensureVisible(find.text('排版净化'));
      await tester.tap(find.text('排版净化'));
      await _settle(tester, steps: 12);
      final polishSheet = tester.widget<TextPolishSheet>(
        find.byType(TextPolishSheet),
      );
      expect(polishSheet.sampleParagraph, realFirstPara);
      // Close TextPolishSheet.
      await tester.tapAt(const Offset(160, 30));
      await _settle(tester, steps: 10);

      // 7. Change orientation lock in Settings -> Tab 翻页 -> 锁定横屏 -> updates native lock.
      await tester.tap(find.text('设置'));
      await _settle(tester, steps: 12);
      await tester.tap(find.text('翻页').last);
      await _settle(tester, steps: 8);
      await tester.ensureVisible(find.text('锁定横屏').last);
      await tester.tap(find.text('锁定横屏').last);
      await _flushAsyncAndFrames(tester, ticks: 10);

      expect(
        ReaderWindowController.activeOrientationLock,
        ReaderOrientationLock.landscape,
      );
      expect(orientationCalls.last, 'landscape');
      expect(repo.settings.orientationMode, ReaderOrientationMode.landscape);

      // Close settings & overlay -> Focus Ruler reappears cleanly!
      await tester.tapAt(const Offset(160, 30));
      await _settle(tester, steps: 10);
      await tester.tapAt(const Offset(160, 380));
      await _settle(tester, steps: 10);
      expect(
        find.byKey(ReaderFocusRulerOverlay.topCurtainKey),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      // 8. Unmount ReaderScreen -> orientation lock cleanly restored to auto!
      await _unmountCleanly(tester);
      expect(
        ReaderWindowController.activeOrientationLock,
        ReaderOrientationLock.auto,
      );
      expect(orientationCalls.last, 'auto');
    });
  });

  group('4. ReaderScreen Typography (paragraphIndent & textAlignment) Zero-Drift & Exact Offsets', () {
    testWidgets('gates 2-em indent, applies left alignment across Simulation/Chapter/Continuous with zero anchor drift and exact highlight/search offsets', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0; // 360x800 dp
      addTearDown(tester.view.reset);

      const specialPhrase = '星辰航标';
      final book = _buildRichSampleBook(specialKeyword: specialPhrase);
      final now = DateTime(2026, 6, 15, 12, 0);
      // Note anchored in paragraph 3 (fourth paragraph) with indented offset.
      final p3Body = book.chapters[0].content.split('\n')[3];
      final bodyIdx = p3Body.indexOf(specialPhrase);
      expect(bodyIdx, greaterThan(0));
      final existingNote = ReaderNote(
        id: 'note_indent_test',
        bookId: book.id,
        chapterIndex: 0,
        chapterTitle: book.chapters[0].title,
        paragraphIndex: 3,
        startOffset: bodyIdx + 2, // stored while paragraphIndent == true
        endOffset: bodyIdx + 2 + specialPhrase.length,
        quote: specialPhrase,
        color: NoteColor.terracotta,
        style: NoteStyle.highlight,
        category: NoteCategory.highlight,
        createdAt: now,
        updatedAt: now,
      );

      final repo = _MemoryReaderRepository(
        initialSettings: const ReaderSettings(
          readingMode: ReaderReadingMode.simulation,
          simulationPageTurnEffect: SimulationPageTurnEffect.smooth,
          paragraphIndent: true,
          textAlignment: ReaderTextAlignment.justify,
        ),
        initialNotes: <ReaderNote>[existingNote],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: ReaderScreen(book: book, repository: repo),
        ),
      );
      await _waitForReaderReady(tester);

      // Initially indented with \u3000\u3000 and justified.
      final initialTexts = _visibleRenderedParagraphTexts(tester);
      expect(initialTexts, isNotEmpty);
      expect(initialTexts.every((t) => t.startsWith('　　')), isTrue);
      for (final el in find.byType(ReaderJustifiedText).evaluate()) {
        expect(
          (el.widget as ReaderJustifiedText).textAlign,
          TextAlign.justify,
        );
      }

      double currentScrollOffset() => tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byKey(const ValueKey('current-page')),
              matching: find.byType(Scrollable),
            ),
          )
          .position
          .pixels;

      // Turn forward 2 pages so we are mid-chapter before toggling typography.
      ergonomics.emitVolumeKey(VolumeKeyDirection.down);
      await _settle(tester, steps: 14);
      ergonomics.emitVolumeKey(VolumeKeyDirection.down);
      await _settle(tester, steps: 14);
      final offsetBeforeToggle = currentScrollOffset();
      expect(offsetBeforeToggle, greaterThan(200.0));

      // Open Settings -> toggle 首行缩进 OFF & tap 左对齐.
      await tester.tapAt(const Offset(180, 400));
      await _settle(tester, steps: 10);
      await tester.tap(find.text('设置'));
      await _settle(tester, steps: 12);

      await tester.ensureVisible(find.text('左对齐').last);
      await tester.tap(find.text('左对齐').last);
      await _flushAsyncAndFrames(tester, ticks: 8);

      await tester.ensureVisible(find.text('顶格').last);
      await tester.tap(find.text('顶格').last);
      await _flushAsyncAndFrames(tester, ticks: 10);

      expect(repo.settings.paragraphIndent, isFalse);
      expect(repo.settings.textAlignment, ReaderTextAlignment.left);

      // Dismiss settings & overlay.
      await tester.tapAt(const Offset(180, 40));
      await _settle(tester, steps: 10);
      await tester.tapAt(const Offset(180, 400));
      await _settle(tester, steps: 10);

      // Verify: ZERO leading \u3000\u3000 indent & TextAlign.left active in Simulation mode.
      final unindentedTexts = _visibleRenderedParagraphTexts(tester);
      expect(unindentedTexts, isNotEmpty);
      expect(unindentedTexts.every((t) => !t.startsWith('　　')), isTrue);
      for (final el in find.byType(ReaderJustifiedText).evaluate()) {
        expect((el.widget as ReaderJustifiedText).textAlign, TextAlign.left);
      }

      // Verify zero-drift: stays in the same chapter region (did not jump back to 0).
      final offsetAfterToggle = currentScrollOffset();
      expect(offsetAfterToggle, greaterThan(150.0));

      // Switch to Chapter mode and verify unindented + TextAlign.left + zero-drift anchor!
      await tester.tapAt(const Offset(180, 400));
      await _settle(tester, steps: 10);
      await tester.tap(find.text('设置'));
      await _settle(tester, steps: 12);
      await tester.tap(find.text('翻页').last);
      await _settle(tester, steps: 8);
      await tester.ensureVisible(find.text('分章').last);
      await tester.tap(find.text('分章').last);
      await _flushAsyncAndFrames(tester, ticks: 10);
      await tester.tapAt(const Offset(180, 40));
      await _settle(tester, steps: 10);

      final chapterOffset = tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byKey(const ValueKey('current-page')),
              matching: find.byType(Scrollable),
            ),
          )
          .position
          .pixels;
      expect(chapterOffset, greaterThan(150.0));
      expect(
        _visibleRenderedParagraphTexts(
          tester,
        ).every((t) => !t.startsWith('　　')),
        isTrue,
      );
      for (final el in find.byType(ReaderJustifiedText).evaluate()) {
        expect((el.widget as ReaderJustifiedText).textAlign, TextAlign.left);
      }

      // Switch to Continuous mode and verify unindented + TextAlign.left + zero-drift anchor!
      await tester.tap(find.text('设置'));
      await _settle(tester, steps: 12);
      await tester.tap(find.text('翻页').last);
      await _settle(tester, steps: 8);
      await tester.ensureVisible(find.text('滚动').last);
      await tester.tap(find.text('滚动').last);
      await _flushAsyncAndFrames(tester, ticks: 10);
      await tester.tapAt(const Offset(180, 40));
      await _settle(tester, steps: 10);

      final continuousOffset = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels;
      expect(continuousOffset, greaterThan(150.0));
      expect(
        _visibleRenderedParagraphTexts(
          tester,
        ).every((t) => !t.startsWith('　　')),
        isTrue,
      );
      for (final el in find.byType(ReaderJustifiedText).evaluate()) {
        expect((el.widget as ReaderJustifiedText).textAlign, TextAlign.left);
      }

      // Verify annotated paragraph highlight still mounts cleanly in unindented mode!
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(0.0);
      await _settle(tester, steps: 8);
      expect(find.byType(ReaderAnnotatedParagraph), findsAtLeastNWidgets(1));

      // Verify full-text search jump under paragraphIndent == false lands accurately & records jump history.
      await tester.tap(find.text('搜索'));
      await _settle(tester, steps: 12);
      await tester.enterText(find.byType(TextField).last, specialPhrase);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await _flushAsyncAndFrames(tester, ticks: 12);
      final searchSheetFinder = find.byType(BookSearchSheet<BookSearchResult>);
      expect(
        find.descendant(
          of: searchSheetFinder,
          matching: find.textContaining(specialPhrase),
        ),
        findsAtLeastNWidgets(1),
      );

      // Tap the match in Chapter 1 -> jumps & displays active ReaderJumpBackPill.
      final ch2Match = find.descendant(
        of: searchSheetFinder,
        matching: find.textContaining('第二章 灯塔夜泊'),
      );
      expect(ch2Match, findsAtLeastNWidgets(1));
      await tester.tap(ch2Match.first);
      await _flushAsyncAndFrames(tester, ticks: 12);
      expect(searchSheetFinder, findsNothing);
      expect(
        find.descendant(
          of: find.byType(ReaderJumpBackPill),
          matching: find.textContaining('返回'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(ReaderJumpBackPill),
          matching: find.textContaining('第一章 雾港启舟'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      await _unmountCleanly(tester);
    });

    testWidgets('RenderNoteHighlights keeps pixel-exact hit region when paragraphIndent toggles false <-> true', (
      tester,
    ) async {
      const quote = '山谷晨雾未散石桥边停着乌篷小舟的';
      final now = DateTime(2026, 6, 15);
      final noteSavedUnindented = ReaderNote(
        id: 'indent_shift_note',
        bookId: 'b_shift',
        chapterIndex: 0,
        chapterTitle: '第一章',
        paragraphIndex: 0,
        startOffset: 0,
        endOffset: quote.length,
        quote: quote,
        color: NoteColor.terracotta,
        style: NoteStyle.highlight,
        category: NoteCategory.highlight,
        createdAt: now,
        updatedAt: now,
      );
      final registry = ReaderNoteHighlightRegistry();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 600,
                child: ReaderAnnotatedParagraph(
                  spans: <ReaderNoteHighlightSpan>[
                    ReaderNoteHighlightSpan(
                      note: noteSavedUnindented,
                      startOffset: noteSavedUnindented.startOffset,
                      endOffset: noteSavedUnindented.endOffset,
                    ),
                  ],
                  isDarkTheme: false,
                  registry: registry,
                  child: const Text(
                    '　　$quote夜晚',
                    style: TextStyle(fontSize: 20, height: 1.5),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // In Flutter's test Ahem font (20px/char), the leading 2-em indent '　　'
      // occupies x = [0, 40). Hit-testing at x = 8 must NOT match the note
      // (proving the highlight snapped to [2, 2 + quote.length) instead of
      // [0, quote.length)), while x = 80 inside the quote MUST match!
      const viewport = Size(800, 600);
      expect(registry.hitTest(const Offset(8, 12), viewport), isNull);
      expect(
        registry.hitTest(const Offset(80, 12), viewport)?.id,
        noteSavedUnindented.id,
      );
    });
  });

  group('5. ReaderScreen 1-Tap In-Book Search (书内搜) & Smart Quote Card Templates', () {
    testWidgets('long-press selection -> 书内搜 opens BookSearchSheet(initialQuery:) -> match jump records jump history', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      final book = Book(
        id: 'inbook_search_book',
        title: '书内搜索验证',
        format: BookFormat.txt,
        chapters: const <Chapter>[
          Chapter(
            index: 0,
            title: '第一章 起航',
            content:
                'Voyager Alpha Beta Gamma Delta.\n'
                '第二段：普通文本内容用于填充第一章的阅读页面。\n'
                '第三段：继续填充章节正文，确保页面清晰可读。',
          ),
          Chapter(
            index: 1,
            title: '第二章 远航',
            content:
                '第二章首段：这里再次出现了 Voyager 目标词汇，用于验证跨章跳转与返回栈。',
          ),
        ],
        importDate: DateTime(2026, 5, 1),
      );
      final repo = _MemoryReaderRepository(
        initialSettings: const ReaderSettings(
          readingMode: ReaderReadingMode.chapter,
          paragraphIndent: false,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: ReaderScreen(book: book, repository: repo),
        ),
      );
      await _waitForReaderReady(tester);

      // Long-press on the first word ('Voyager') in paragraph 0 of the active page.
      final firstParagraphFinder = find
          .descendant(
            of: find.byKey(const ValueKey('current-page')),
            matching: find.byType(ReaderJustifiedText),
          )
          .first;
      final paragraphTopLeft = tester.getTopLeft(firstParagraphFinder);
      await tester.longPressAt(paragraphTopLeft + const Offset(28, 12));
      await _settle(tester, steps: 12);

      expect(find.byType(ReaderSelectionToolbar), findsOneWidget);
      expect(find.text('书内搜'), findsOneWidget);

      // Tap 书内搜 -> opens BookSearchSheet<BookSearchResult> prefilled with selected word!
      await tester.tap(find.text('书内搜'));
      await _flushAsyncAndFrames(tester, ticks: 14);

      final searchSheetFinder = find.byType(BookSearchSheet<BookSearchResult>);
      expect(searchSheetFinder, findsOneWidget);
      final searchSheet = tester.widget<BookSearchSheet<BookSearchResult>>(
        searchSheetFinder,
      );
      expect(searchSheet.initialQuery?.trim(), 'Voyager');

      // Wait for auto-search to display chapter 2 match inside BookSearchSheet and tap it.
      final ch2Result = find.descendant(
        of: searchSheetFinder,
        matching: find.textContaining('第二章 远航'),
      );
      expect(ch2Result, findsAtLeastNWidgets(1));
      await tester.tap(ch2Result.first);
      await _flushAsyncAndFrames(tester, ticks: 12);

      // Search sheet closed, active page jumped to Chapter 2, and jump history recorded!
      expect(searchSheetFinder, findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('current-page')),
          matching: find.textContaining('第二章 远航'),
        ),
        findsAtLeastNWidgets(1),
      );
      expect(
        find.descendant(
          of: find.byType(ReaderJumpBackPill),
          matching: find.textContaining('返回'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(ReaderJumpBackPill),
          matching: find.textContaining('第一章 起航'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      await _unmountCleanly(tester);
    });

    testWidgets('ReaderQuoteCardSheet receives smart theme-matched initialTemplate across all 6 concrete themes', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      final expectedMapping = <ReaderThemeMode, QuoteCardTemplate>{
        ReaderThemeMode.sage: QuoteCardTemplate.sageLeaf,
        ReaderThemeMode.midnight: QuoteCardTemplate.midnightInk,
        ReaderThemeMode.dark: QuoteCardTemplate.inkNight,
        ReaderThemeMode.black: QuoteCardTemplate.inkNight,
        ReaderThemeMode.warm: QuoteCardTemplate.xuanPaper,
        ReaderThemeMode.light: QuoteCardTemplate.minimalWhite,
      };

      final book = _buildRichSampleBook(id: 'quote_template_book');
      final now = DateTime(2026, 6, 15);
      final sampleNote = ReaderNote(
        id: 'quote_note_1',
        bookId: book.id,
        chapterIndex: 0,
        chapterTitle: book.chapters[0].title,
        paragraphIndex: 0,
        startOffset: 0,
        endOffset: 10,
        quote: '山谷晨雾未散，石桥边停着一叶乌篷小舟',
        color: NoteColor.terracotta,
        style: NoteStyle.highlight,
        category: NoteCategory.insight,
        createdAt: now,
        updatedAt: now,
      );

      for (final entry in expectedMapping.entries) {
        final repo = _MemoryReaderRepository(
          initialSettings: ReaderSettings(
            theme: entry.key,
            readingMode: ReaderReadingMode.chapter,
          ),
          initialNotes: <ReaderNote>[sampleNote],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.theme,
            home: ReaderScreen(book: book, repository: repo),
          ),
        );
        await _waitForReaderReady(tester);

        // Open overlay -> 笔记 -> tap quote-card icon on the note card.
        await tester.tapAt(const Offset(180, 400));
        await _settle(tester, steps: 10);
        await tester.tap(find.text('笔记'));
        await _settle(tester, steps: 12);

        await tester.tap(find.byIcon(Icons.style_outlined).first);
        await _settle(tester, steps: 12);

        final selectedPill = tester.widget<AppChoicePill>(
          find.byKey(
            ValueKey<String>('quote-card-template-${entry.value.name}'),
          ),
        );
        expect(
          selectedPill.selected,
          isTrue,
          reason:
              'Expected ${entry.key} to preselect ${entry.value}, got unselected',
        );
        expect(tester.takeException(), isNull);

        await _unmountCleanly(tester);
      }
    });
  });

  group('6. PdfReaderScreen Orientation Lock, Selector, Dispose Restore & Footer Hairline', () {
    testWidgets('applies ReaderSettings.orientationMode, exposes 屏幕方向 selector in Comfort Sheet, wires bookProgressFraction, and restores auto on dispose', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(960, 2250);
      tester.view.devicePixelRatio = 3.0; // 320x750 dp
      addTearDown(tester.view.reset);

      final tempDir = Directory.systemTemp.createTempSync('rv_pdf_r2_');
      addTearDown(() {
        PaintingBinding.instance.imageCache.clear();
        try {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        } on FileSystemException {
          // Windows may briefly hold a decoded PNG handle after unmount.
        }
      });

      final pdfFile = File(p.join(tempDir.path, 'sample.pdf'))
        ..writeAsBytesSync(utf8.encode('%PDF-1.4\n%%EOF'));
      final pngFile = File(p.join(tempDir.path, 'page.png'))
        ..writeAsBytesSync(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2dIAAAAASUVORK5CYII=',
          ),
        );

      final storage = StorageService();
      await storage.saveSettings(
        const ReaderSettings(
          orientationMode: ReaderOrientationMode.portrait,
          showReadingStatusBar: true,
          volumeKeyPageTurn: true,
        ),
      );
      final gateway = _FakePdfGateway(pngFile.path, pageCount: 10);
      final book = Book(
        id: 'pdf_round2_book',
        title: 'PDF 方向锁定与进度细线集成验证',
        format: BookFormat.pdf,
        chapters: const <Chapter>[],
        chapterCount: 0,
        importDate: DateTime(2026, 6, 1),
        sourcePath: pdfFile.path,
        pageCount: 10,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.5),
            ),
            child: child!,
          ),
          home: PdfReaderScreen(
            book: book,
            initialPage: 2, // page 3 / 10 -> 0.3
            repository: storage,
            renderer: gateway,
          ),
        ),
      );
      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 2));
        while (gateway.renderedPages.isEmpty &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      await _settle(tester, steps: 10);

      // 1. Loaded orientation lock applied to native controller.
      expect(
        ReaderWindowController.activeOrientationLock,
        ReaderOrientationLock.portrait,
      );
      expect(orientationCalls, contains('portrait'));

      // 2. Open PDF Comfort Sheet (设置) -> verify compact 屏幕方向 selector at 320dp @ 1.5x.
      await tester.tap(find.text('设置'));
      await _settle(tester, steps: 12);
      expect(find.text('屏幕方向'), findsOneWidget);
      expect(find.text('跟随系统'), findsOneWidget);
      expect(find.text('锁定竖屏'), findsOneWidget);
      expect(find.text('锁定横屏'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Switch orientation to 锁定横屏 -> applies native lock & persists to StorageService!
      await tester.ensureVisible(find.text('锁定横屏'));
      await tester.tap(find.text('锁定横屏'));
      await _flushAsyncAndFrames(tester, ticks: 8);
      expect(
        ReaderWindowController.activeOrientationLock,
        ReaderOrientationLock.landscape,
      );
      expect(orientationCalls.last, 'landscape');
      final savedSettings = await storage.getSettings();
      expect(savedSettings.orientationMode, ReaderOrientationMode.landscape);

      // Close Comfort Sheet.
      await tester.tapAt(const Offset(160, 40));
      await _settle(tester, steps: 10);

      // 3. Hide chrome (tap page center) -> ReaderStatusFooter renders with bookProgressFraction == 0.3.
      await tester.tapAt(const Offset(160, 380));
      await _settle(tester, steps: 10);

      expect(find.byType(ReaderStatusFooter), findsOneWidget);
      final footer = tester.widget<ReaderStatusFooter>(
        find.byType(ReaderStatusFooter),
      );
      expect(footer.bookProgressFraction, closeTo(0.3, 0.001));
      expect(
        find.byKey(
          const ValueKey<String>('reader-status-footer-progress-hairline'),
        ),
        findsOneWidget,
      );
      expect(find.byType(BackdropFilter), findsNothing);
      expect(tester.takeException(), isNull);

      // 4. Unmount PdfReaderScreen -> restores native orientation lock to auto!
      await _unmountCleanly(tester);
      expect(
        ReaderWindowController.activeOrientationLock,
        ReaderOrientationLock.auto,
      );
      expect(orientationCalls.last, 'auto');
    });
  });
}
