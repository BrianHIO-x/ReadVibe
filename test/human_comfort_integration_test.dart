import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:readvibe/controllers/reader_window_controller.dart';
import 'package:readvibe/models/book.dart';
import 'package:readvibe/models/reader_bookmark.dart';
import 'package:readvibe/models/reader_note.dart';
import 'package:readvibe/models/reader_settings.dart';
import 'package:readvibe/repositories/reader_repositories.dart';
import 'package:readvibe/screens/library_screen.dart';
import 'package:readvibe/screens/pdf_reader_screen.dart';
import 'package:readvibe/screens/reader_screen.dart';
import 'package:readvibe/services/motion_service.dart';
import 'package:readvibe/services/pdf_renderer_service.dart';
import 'package:readvibe/services/reader_ergonomics_service.dart';
import 'package:readvibe/services/reading_stats_service.dart';
import 'package:readvibe/services/storage_service.dart';
import 'package:readvibe/services/update_service.dart';
import 'package:readvibe/theme/app_overlay_theme.dart';
import 'package:readvibe/theme/app_theme.dart';
import 'package:readvibe/theme/reader_comfort_palettes.dart';
import 'package:readvibe/widgets/reader_auto_scroll_bar.dart';
import 'package:readvibe/widgets/reader_brightness_overlay.dart';
import 'package:readvibe/widgets/reader_jump_back_pill.dart';
import 'package:readvibe/widgets/reader_settings_sheet.dart';
import 'package:readvibe/widgets/reader_status_footer.dart';
import 'package:readvibe/widgets/shelf_continue_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeErgonomicsGateway implements ReaderErgonomicsGateway {
  final StreamController<VolumeKeyDirection> _volumeController =
      StreamController<VolumeKeyDirection>.broadcast();

  final List<bool> volumeCaptureHistory = <bool>[];
  final List<double?> brightnessHistory = <double?>[];
  double currentBrightness = 0.42;
  BatteryStatus batteryStatus = (level: 78, charging: false);

  void emitVolumeKey(VolumeKeyDirection direction) {
    if (!_volumeController.isClosed) {
      _volumeController.add(direction);
    }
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
  }) : settings = initialSettings,
       progress = initialProgress;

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

void _installPlatformMocks() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.readvibe.app/reader_window'),
    (_) async => null,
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

Future<void> _unmountCleanly(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 40)),
  );
  await tester.pump(const Duration(seconds: 3));
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 40)),
  );
  await tester.pump();
}

void main() {
  late _FakeErgonomicsGateway ergonomics;

  setUp(() {
    ReaderWindowController.resetForTesting();
    MotionService.resetForTesting();
    ReadingStatsService.resetForTesting();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    _installPlatformMocks();
    ergonomics = _FakeErgonomicsGateway();
    ReaderErgonomicsService.setGatewayForTesting(ergonomics);
  });

  tearDown(() {
    ReaderErgonomicsService.resetForTesting();
    MotionService.resetForTesting();
    ReaderWindowController.resetForTesting();
    _clearPlatformMocks();
  });

  group('1. 6-Theme WCAG AA & 7-Swatch Settings Sheet at 320dp @ 1.5x', () {
    test('all 6 concrete themes including sage & midnight pass WCAG AA & JSON roundtrip', () {
      const concreteModes = <ReaderThemeMode>[
        ReaderThemeMode.light,
        ReaderThemeMode.warm,
        ReaderThemeMode.sage,
        ReaderThemeMode.dark,
        ReaderThemeMode.midnight,
        ReaderThemeMode.black,
      ];
      expect(AppTheme.getReaderTheme(ReaderThemeMode.sage), kSageReaderColors);
      expect(
        AppTheme.getReaderTheme(ReaderThemeMode.midnight),
        kMidnightReaderColors,
      );

      for (final mode in concreteModes) {
        final colors = AppTheme.getReaderTheme(mode);
        final report = auditReaderPaletteContrast(colors);
        expect(
          report.passesAllWcagAa,
          isTrue,
          reason:
              '$mode failed WCAG audit: textBg=${report.textOnBackground}, '
              'secBg=${report.secondaryOnBackground}, '
              'accentBg=${report.accentOnBackground}, '
              'onAccent=${report.onAccentOnAccent}',
        );
        final roundtrip = ReaderSettings.fromJson(
          ReaderSettings(theme: mode).toJson(),
        );
        expect(roundtrip.theme, mode);
      }

      // Unknown future theme names degrade safely to system.
      expect(
        ReaderSettings.fromJson(const {'theme': 'future_paper'}).theme,
        ReaderThemeMode.system,
      );
    });

    testWidgets('7 theme swatches & 排版净化 entry render with zero overflow at 320dp @ 1.5x', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(960, 2100);
      tester.view.devicePixelRatio = 3.0; // 320x700 logical dp
      addTearDown(tester.view.reset);

      var settings = const ReaderSettings();
      var polishTapped = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.5),
            ),
            child: AppOverlayTheme(
              colors: AppTheme.getReaderTheme(settings.theme),
              child: child!,
            ),
          ),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setInner) => Align(
                alignment: Alignment.bottomCenter,
                child: ReaderSettingsSheet(
                  settings: settings,
                  colors: AppTheme.getReaderTheme(settings.theme),
                  onChange: (next) => setInner(() => settings = next),
                  onImportFont: () async {},
                  brightness: 0.6,
                  onBrightnessChanged: (_) {},
                  onStartAutoScroll: () {},
                  onOpenTextPolish: () => polishTapped++,
                  activeTextPolishCount: 2,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(BackdropFilter), findsNothing);

      // Tab 0 exposes 排版净化 trigger cleanly.
      final polishFinder = find.text('排版净化');
      await tester.ensureVisible(polishFinder);
      await tester.tap(polishFinder);
      await tester.pumpAndSettle();
      expect(polishTapped, 1);

      // Switch to Tab 2 (护眼) and verify all 7 swatches with zero overflow.
      await tester.tap(find.text('护眼'));
      await tester.pumpAndSettle();
      for (final label in const ['系统', '浅色', '暖色', '豆沙绿', '深色', '墨蓝', '纯黑']) {
        expect(find.text(label), findsAtLeastNWidgets(1));
      }
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(find.text('豆沙绿').last);
      await tester.tap(find.text('豆沙绿').last);
      await tester.pumpAndSettle();
      expect(settings.theme, ReaderThemeMode.sage);

      await tester.ensureVisible(find.text('墨蓝').last);
      await tester.tap(find.text('墨蓝').last);
      await tester.pumpAndSettle();
      expect(settings.theme, ReaderThemeMode.midnight);
      expect(tester.takeException(), isNull);
    });
  });

  group('2. LibraryScreen Hero Continue-Reading Card, Private Isolation & Stats', () {
    testWidgets('shows public continue card (never private), syncs stats to GlobalSettingsSheet, and supports dismiss Undo', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      final statsService = ReadingStatsService();
      await statsService.recordReadingSeconds(
        bookId: 'public_recent',
        seconds: 25 * 60,
      );

      final olderPublic = Book(
        id: 'public_old',
        title: '旧的公开书',
        format: BookFormat.txt,
        chapters: const [Chapter(index: 0, title: '第一章', content: '旧书正文')],
        chapterCount: 5,
        importDate: DateTime(2026, 1, 1),
      );
      final recentPublic = Book(
        id: 'public_recent',
        title: '最近在读公开书',
        format: BookFormat.epub,
        chapters: const [Chapter(index: 0, title: '第一章', content: '新书正文')],
        chapterCount: 20,
        importDate: DateTime(2026, 2, 1),
      );
      final newerPrivate = Book(
        id: 'private_secret',
        title: '绝密隐私书不可泄露',
        format: BookFormat.txt,
        chapters: const [Chapter(index: 0, title: '第一章', content: '隐私正文')],
        chapterCount: 10,
        importDate: DateTime(2026, 3, 1),
        isPrivate: true,
      );

      final repo = _MemoryLibraryRepository(
        books: <Book>[olderPublic, recentPublic, newerPrivate],
        progressMap: <String, ReadingProgress>{
          olderPublic.id: ReadingProgress(
            bookId: olderPublic.id,
            chapterIndex: 0,
            scrollProgress: 0.2,
            lastReadDate: DateTime(2026, 4, 1, 9, 0),
          ),
          recentPublic.id: ReadingProgress(
            bookId: recentPublic.id,
            chapterIndex: 4,
            scrollProgress: 0.5,
            lastReadDate: DateTime(2026, 4, 2, 10, 0),
          ),
          newerPrivate.id: ReadingProgress(
            bookId: newerPrivate.id,
            chapterIndex: 6,
            scrollProgress: 0.8,
            lastReadDate: DateTime(2026, 4, 3, 22, 0),
          ),
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: LibraryScreen(
            repository: repo,
            updateChecker: _NoOpUpdateChecker(),
          ),
        ),
      );
      await _flushAsyncAndFrames(tester, ticks: 10);

      // Hero Continue Card displays recentPublic (NOT newerPrivate!), plus today's reading badge.
      expect(find.byType(ShelfContinueCard), findsOneWidget);
      final card = tester.widget<ShelfContinueCard>(
        find.byType(ShelfContinueCard),
      );
      expect(card.book.id, recentPublic.id);
      expect(find.text('绝密隐私书不可泄露'), findsNothing);
      expect(find.text('今日 25 分钟'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);

      // Open GlobalSettingsSheet and verify reading stats were wired in.
      await tester.tap(find.byTooltip('设置'));
      await _settle(tester, steps: 12);
      expect(find.text('阅读时光'), findsOneWidget);
      expect(find.text('25 分钟'), findsAtLeastNWidgets(1));
      await tester.tap(find.byTooltip('关闭'));
      await _settle(tester, steps: 10);

      // Dismiss continue card -> hidden & persisted, Undo toast restores it.
      await tester.tap(find.byTooltip('隐藏继续阅读卡片'));
      await _settle(tester, steps: 8);
      expect(find.byType(ShelfContinueCard), findsNothing);
      expect(repo.settings.showContinueReadingCard, isFalse);
      expect(find.text('撤销'), findsOneWidget);

      await tester.tap(find.text('撤销'));
      await _settle(tester, steps: 8);
      expect(find.byType(ShelfContinueCard), findsOneWidget);
      expect(repo.settings.showContinueReadingCard, isTrue);
      expect(tester.takeException(), isNull);

      await _unmountCleanly(tester);
    });
  });

  group('3. ReaderScreen Full Comfort Wiring', () {
    testWidgets('wires volume keys, eye shield, micro footer, jump-back pill, text polish, auto-scroll, and left-edge brightness with zero leaks', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      const adLine = '天才一秒记住本站网址 www.example.com';
      const dirtyPunct = '你好,世界!';
      final chapter0Body = <String>[
        adLine,
        dirtyPunct,
        for (var i = 0; i < 42; i++)
          '第${i + 1}段：海风轻拂着石桥与木窗，读者正在安静地翻阅纸页，测试全链路阅读舒适体验与零漂移翻页。',
      ].join('\n');

      final book = Book(
        id: 'comfort_e2e_book',
        title: '全链路舒适集成测试书',
        format: BookFormat.txt,
        chapters: <Chapter>[
          Chapter(index: 0, title: '第一章 雾港启程', content: chapter0Body),
          Chapter(
            index: 1,
            title: '第二章 归途微光',
            content: List<String>.filled(
              15,
              '第二章正文段落：雨后的长街安静而明净，远方灯塔缓缓转动。',
            ).join('\n'),
          ),
          Chapter(
            index: 2,
            title: '第三章 远方群山',
            content: List<String>.filled(
              15,
              '第三章正文段落：山谷间升起淡青色薄雾，晨钟回响在松林里。',
            ).join('\n'),
          ),
        ],
        importDate: DateTime(2026),
        wordCount: 4000,
        chapterWordCounts: const [3000, 500, 500],
      );

      final repo = _MemoryReaderRepository(
        initialSettings: const ReaderSettings(
          readingMode: ReaderReadingMode.simulation,
          simulationPageTurnEffect: SimulationPageTurnEffect.smooth,
          theme: ReaderThemeMode.sage,
          extraDimLevel: 0.30,
          warmEyeShield: 0.28,
          showReadingStatusBar: true,
          volumeKeyPageTurn: true,
          leftEdgeBrightnessGesture: true,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: ReaderScreen(book: book, repository: repo),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 40));
        if (find.byType(Scrollable).evaluate().isNotEmpty) break;
      }
      await _flushAsyncAndFrames(tester, ticks: 8);

      // 1. Eye shield overlay active, zero BackdropFilter, micro status footer shows battery.
      expect(find.byType(ReaderEyeShieldOverlay), findsOneWidget);
      final eyeShield = tester.widget<ReaderEyeShieldOverlay>(
        find.byType(ReaderEyeShieldOverlay),
      );
      expect(eyeShield.extraDimLevel, 0.30);
      expect(eyeShield.warmEyeShield, 0.28);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(ReaderStatusFooter), findsOneWidget);
      expect(find.text('78%'), findsOneWidget);

      // 2. Volume key capture active & silent page turn down/up works.
      expect(ergonomics.volumeCaptureHistory.last, isTrue);
      double activeOffset() => tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byKey(const ValueKey('current-page')),
              matching: find.byType(Scrollable),
            ),
          )
          .position
          .pixels;
      expect(activeOffset(), 0.0);

      ergonomics.emitVolumeKey(VolumeKeyDirection.down);
      await _settle(tester, steps: 16);
      expect(activeOffset(), greaterThan(100.0));

      ergonomics.emitVolumeKey(VolumeKeyDirection.up);
      await _settle(tester, steps: 16);
      expect(activeOffset(), closeTo(0.0, 1.0));

      // 2b. One-handed tap zone turns page forward on right edge tap and back on left edge tap.
      await tester.tapAt(const Offset(320, 400));
      await _settle(tester, steps: 16);
      expect(activeOffset(), greaterThan(100.0));
      await tester.tapAt(const Offset(36, 400));
      await _settle(tester, steps: 16);
      expect(activeOffset(), closeTo(0.0, 1.0));

      // 3. Open overlay -> TOC jump -> volume key disabled during modal -> Jump-Back Pill appears!
      await tester.tapAt(const Offset(180, 400));
      await _settle(tester, steps: 10);
      await tester.tap(find.text('目录'));
      await _settle(tester, steps: 12);
      expect(ergonomics.volumeCaptureHistory.last, isFalse);

      await tester.tap(find.text('第三章 远方群山'));
      await _flushAsyncAndFrames(tester, ticks: 10);
      expect(ergonomics.volumeCaptureHistory.last, isTrue);

      // Jump-back pill offers 1-tap return to Chapter 0, then forward redo.
      expect(find.byType(ReaderJumpBackPill), findsOneWidget);
      expect(find.textContaining('第一章 雾港启程'), findsAtLeastNWidgets(1));
      await tester.tap(
        find.descendant(
          of: find.byType(ReaderJumpBackPill),
          matching: find.textContaining('返回'),
        ),
      );
      await _flushAsyncAndFrames(tester, ticks: 10);
      expect(find.textContaining('回到跳转处'), findsOneWidget);
      // Dismiss the jump pill cleanly.
      await tester.tap(
        find.byKey(const ValueKey<String>('reader-jump-back-dismiss')),
      );
      await _settle(tester, steps: 8);

      // 4. Open Settings -> Tab 0 -> 「排版净化」 -> toggle ad filter & CJK punctuation polish.
      await tester.tapAt(const Offset(180, 400));
      await _settle(tester, steps: 10);
      await tester.tap(find.text('设置'));
      await _settle(tester, steps: 12);
      await tester.ensureVisible(find.text('排版净化'));
      await tester.tap(find.text('排版净化'));
      await _settle(tester, steps: 12);
      expect(find.text('阅读净化与排版清洗'), findsOneWidget);

      await tester.tap(find.text('过滤常见广告与网址行'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('修正中文混杂半角标点'));
      await _flushAsyncAndFrames(tester, ticks: 6);

      // Close TextPolishSheet by tapping top barrier.
      await tester.tapAt(const Offset(180, 40));
      await _settle(tester, steps: 10);
      // Dismiss reader overlay if visible.
      if (find.text('设置').evaluate().isNotEmpty &&
          tester.getCenter(find.text('设置').first).dy < 795) {
        await tester.tapAt(const Offset(180, 400));
        await _settle(tester, steps: 10);
      }
      // Raw book chapter remains untouched (100% non-destructive).
      expect(book.chapters[0].content, contains(adLine));
      expect(book.chapters[0].content, contains(dirtyPunct));

      // 5. Open Settings -> Tab 1 (翻页) -> 开启自动滚屏 -> ReaderAutoScrollBar appears & stops cleanly.
      await tester.tapAt(const Offset(180, 400));
      await _settle(tester, steps: 10);
      await tester.tap(find.text('设置'));
      await _settle(tester, steps: 12);
      await tester.tap(find.text('翻页').last);
      await _settle(tester, steps: 8);
      await tester.ensureVisible(find.text('开启自动滚屏'));
      await tester.tap(find.text('开启自动滚屏'));
      await _settle(tester, steps: 12);

      expect(find.byType(ReaderAutoScrollBar), findsOneWidget);
      await tester.tap(find.byTooltip('加速'));
      await _settle(tester, steps: 4);
      expect(repo.settings.autoScrollSpeed, closeTo(1.1, 0.01));
      await tester.tap(find.byTooltip('关闭自动阅读'));
      await _settle(tester, steps: 6);
      expect(find.byType(ReaderAutoScrollBar), findsNothing);

      // 6. Left-edge vertical drag adjusts brightness & displays ReaderBrightnessHud.
      final brightnessCallsBefore = ergonomics.brightnessHistory.length;
      final drag = await tester.startGesture(const Offset(18, 500));
      await tester.pump(const Duration(milliseconds: 20));
      await drag.moveBy(const Offset(0, -140));
      await tester.pump(const Duration(milliseconds: 50));
      expect(ergonomics.brightnessHistory.length, greaterThan(brightnessCallsBefore));
      expect(ergonomics.brightnessHistory.last, isNotNull);
      expect(find.byType(ReaderBrightnessHud), findsOneWidget);
      await drag.up();
      await tester.pump(const Duration(milliseconds: 1200));

      expect(tester.takeException(), isNull);

      // 7. Unmount cleans up volume key capture, brightness override (null), and all timers.
      await _unmountCleanly(tester);
      expect(ergonomics.volumeCaptureHistory.last, isFalse);
      expect(ergonomics.brightnessHistory.last, isNull);
    });
  });

  group('4. PdfReaderScreen Full Ergonomics Wiring', () {
    testWidgets('wires volume keys, eye shield, micro status footer, and clean teardown', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      final tempDir = Directory.systemTemp.createTempSync('rv_pdf_ergo_');
      addTearDown(() {
        try {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        } on FileSystemException {
          // Windows may briefly hold a decoded image handle after unmount.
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
          volumeKeyPageTurn: true,
          extraDimLevel: 0.25,
          warmEyeShield: 0.20,
          showReadingStatusBar: true,
          leftEdgeBrightnessGesture: true,
        ),
      );
      final gateway = _FakePdfGateway(pngFile.path, pageCount: 5);
      final book = Book(
        id: 'pdf_ergo_e2e',
        title: 'PDF 护眼集成验证',
        format: BookFormat.pdf,
        chapters: const <Chapter>[],
        chapterCount: 0,
        importDate: DateTime(2026),
        sourcePath: pdfFile.path,
        pageCount: 5,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: PdfReaderScreen(
            book: book,
            initialPage: 0,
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
      await _settle(tester, steps: 8);

      // Eye shield overlay active & volume keys captured.
      final shield = tester.widget<ReaderEyeShieldOverlay>(
        find.byType(ReaderEyeShieldOverlay),
      );
      expect(shield.extraDimLevel, 0.25);
      expect(shield.warmEyeShield, 0.20);
      expect(ergonomics.volumeCaptureHistory.last, isTrue);

      // Volume down turns to page 2 (index 1) and hides chrome -> ReaderStatusFooter appears.
      ergonomics.emitVolumeKey(VolumeKeyDirection.down);
      await _settle(tester, steps: 12);
      expect(find.byType(ReaderStatusFooter), findsOneWidget);
      expect(find.text('2 / 5 · 40%'), findsOneWidget);
      expect(find.text('78%'), findsOneWidget);

      // Volume up turns back to page 1 (index 0).
      ergonomics.emitVolumeKey(VolumeKeyDirection.up);
      await _settle(tester, steps: 12);
      expect(find.text('1 / 5 · 20%'), findsOneWidget);

      // Left-edge drag adjusts brightness.
      final bBefore = ergonomics.brightnessHistory.length;
      final drag = await tester.startGesture(const Offset(18, 500));
      await tester.pump(const Duration(milliseconds: 20));
      await drag.moveBy(const Offset(0, -140));
      await tester.pump(const Duration(milliseconds: 50));
      expect(ergonomics.brightnessHistory.length, greaterThan(bBefore));
      await drag.up();
      await tester.pump(const Duration(milliseconds: 1200));

      expect(find.byType(BackdropFilter), findsNothing);
      expect(tester.takeException(), isNull);

      await _unmountCleanly(tester);
      expect(ergonomics.volumeCaptureHistory.last, isFalse);
      expect(ergonomics.brightnessHistory.last, isNull);
    });
  });
}
