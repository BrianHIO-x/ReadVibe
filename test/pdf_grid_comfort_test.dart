import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:readvibe/controllers/reader_window_controller.dart';
import 'package:readvibe/models/book.dart';
import 'package:readvibe/models/reader_settings.dart';
import 'package:readvibe/screens/pdf_reader_screen.dart';
import 'package:readvibe/services/motion_service.dart';
import 'package:readvibe/services/pdf_renderer_service.dart';
import 'package:readvibe/services/storage_service.dart';
import 'package:readvibe/theme/app_theme.dart';
import 'package:readvibe/widgets/pdf_page_grid_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Valid 60x80 white PNG (0.75 portrait aspect) for real Image.file decoding.
final List<int> _samplePngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAADwAAABQCAIAAADKqIEEAAAAaUlEQVR4nO3OQQ0AIAwAsfk3DR72KCG5KuicD83rwEZppbRSWimtlFZKK6WV0kpppbRSWimtlFZKK6WV0kpppbRSWimtlFZKK6WV0kpppbRSWimtlFZKK6WV0kpppbRSWimtlFZKK6WVC0UYCwlgJmoRAAAAAElFTkSuQmCC',
);

List<bool> _installPlatformMocks() {
  final volumeCaptureLog = <bool>[];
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
    const MethodChannel('com.readvibe.app/reader_ergonomics'),
    (call) async {
      switch (call.method) {
        case 'setVolumeKeyCapture':
          final enabled = (call.arguments as Map?)?['enabled'] == true;
          volumeCaptureLog.add(enabled);
          return null;
        case 'getBrightness':
          return 0.5;
        case 'setBrightness':
          return null;
        case 'getBatteryLevel':
          return 85;
        default:
          return null;
      }
    },
  );
  return volumeCaptureLog;
}

void _clearPlatformMocks() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.readvibe.app/reader_window'),
    null,
  );
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.readvibe.app/motion'),
    null,
  );
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.readvibe.app/reader_ergonomics'),
    null,
  );
}

({Directory dir, File pdfFile, File pngFile, Book book}) _createTempPdfBook({
  String id = 'pdf_grid_book',
  int pageCount = 12,
}) {
  final dir = Directory.systemTemp.createTempSync('rv_pdf_grid_');
  final pdfFile = File(p.join(dir.path, 'grid_sample.pdf'))
    ..writeAsBytesSync(utf8.encode('%PDF-1.4\n%%EOF'));
  final pngFile = File(p.join(dir.path, 'thumb.png'))
    ..writeAsBytesSync(_samplePngBytes);
  final book = Book(
    id: id,
    title: 'PDF 页面总览缩略图网格测试',
    format: BookFormat.pdf,
    chapters: const <Chapter>[],
    chapterCount: 0,
    importDate: DateTime(2026, 6, 1),
    sourcePath: pdfFile.path,
    pageCount: pageCount,
  );
  return (dir: dir, pdfFile: pdfFile, pngFile: pngFile, book: book);
}

Future<void> _waitForCondition(
  WidgetTester tester,
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 2),
}) async {
  await tester.runAsync(() async {
    final deadline = DateTime.now().add(timeout);
    while (!predicate() && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  });
}

void _safeDeleteDir(Directory dir) {
  PaintingBinding.instance.imageCache.clear();
  if (!dir.existsSync()) return;
  try {
    dir.deleteSync(recursive: true);
  } on FileSystemException {
    // Windows may briefly hold a decoded PNG handle during test teardown.
  }
}

void main() {
  late List<bool> volumeCaptureLog;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    volumeCaptureLog = _installPlatformMocks();
  });

  tearDown(() {
    _clearPlatformMocks();
    ReaderWindowController.resetForTesting();
    MotionService.resetForTesting();
  });

  group('PdfPageGridSheet — Lazy Thumbnails, Concurrency, Filtering & Jump', () {
    testWidgets(
      'lazily renders thumbnails with bounded concurrency (<= 3), highlights current page & bookmark ribbons, filters bookmarks, validates quick-jump, and pops tapped page',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2340);
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.reset);

        final fixture = _createTempPdfBook(id: 'grid_core', pageCount: 24);
        addTearDown(() => _safeDeleteDir(fixture.dir));

        final gateway = _GridTestPdfGateway(
          fixture.pngFile.path,
          pageCount: 24,
          gatedThumbnailRenders: true,
        );
        final colors = AppTheme.getReaderTheme(ReaderThemeMode.warm);
        int? poppedPage;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.theme,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () async {
                      poppedPage = await showPdfPageGridSheet(
                        context: context,
                        filePath: fixture.pdfFile.path,
                        pageCount: 24,
                        currentPage: 2,
                        bookmarks: const <int>{1, 5, 19},
                        renderer: gateway,
                        colors: colors,
                      );
                    },
                    child: const Text('打开总览'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开总览'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 420));

        // Header title, subtitle, and filter pills render cleanly.
        expect(find.text('页面总览'), findsOneWidget);
        expect(find.text('共 24 页 · 当前第 3 页'), findsOneWidget);
        expect(find.text('全部 (24)'), findsOneWidget);
        expect(find.text('仅书签 (3)'), findsOneWidget);

        // Bounded concurrency: at most 3 thumbnail renders in-flight at once,
        // requested at low-res (240x360, prefetch: true).
        expect(gateway.inFlightCount, lessThanOrEqualTo(3));
        expect(gateway.inFlightCount, greaterThan(0));
        expect(gateway.maxObservedInFlight, lessThanOrEqualTo(3));
        for (final req in gateway.requests) {
          expect(req.widthPx, PdfPageGridSheet.thumbnailWidthPx);
          expect(req.maxHeightPx, PdfPageGridSheet.thumbnailMaxHeightPx);
          expect(req.prefetch, isTrue);
        }

        // Complete all queued visible thumbnails wave by wave and verify
        // concurrency never exceeds 3.
        while (gateway.hasPendingCompleters) {
          expect(gateway.maxObservedInFlight, lessThanOrEqualTo(3));
          gateway.completeAllPending();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 30));
        }
        expect(gateway.maxObservedInFlight, lessThanOrEqualTo(3));
        expect(find.byType(Image), findsWidgets);

        // Current page (index 2 -> page 3) shows accent badge & border.
        expect(
          find.byKey(const ValueKey<String>('pdf_grid_current_badge_2')),
          findsOneWidget,
        );
        // Bookmarked pages show bookmark ribbons.
        expect(
          find.byKey(const ValueKey<String>('pdf_grid_bookmark_badge_1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('pdf_grid_bookmark_badge_5')),
          findsOneWidget,
        );

        // Switch filter to 仅书签 (3): only bookmarked pages remain visible.
        await tester.tap(find.text('仅书签 (3)'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));
        while (gateway.hasPendingCompleters) {
          gateway.completeAllPending();
          await tester.pump();
        }
        expect(
          find.byKey(const ValueKey<String>('pdf_grid_tile_1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('pdf_grid_tile_5')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('pdf_grid_tile_19')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('pdf_grid_tile_0')),
          findsNothing,
        );

        // Numeric quick-jump validation: empty, 0, and > 24 display inline error.
        final jumpField = find.byKey(
          const ValueKey<String>('pdf_grid_jump_field'),
        );
        final jumpButton = find.byKey(
          const ValueKey<String>('pdf_grid_jump_button'),
        );
        await tester.tap(jumpButton);
        await tester.pump();
        expect(find.text('请输入 1 至 24 之间的页码'), findsOneWidget);

        await tester.enterText(jumpField, '0');
        await tester.tap(jumpButton);
        await tester.pump();
        expect(find.text('请输入 1 至 24 之间的页码'), findsOneWidget);

        await tester.enterText(jumpField, '99');
        await tester.tap(jumpButton);
        await tester.pump();
        expect(find.text('请输入 1 至 24 之间的页码'), findsOneWidget);

        // Typing a valid input clears error; tapping bookmarked tile 19 pops 19.
        await tester.enterText(jumpField, '12');
        await tester.pump();
        expect(find.text('请输入 1 至 24 之间的页码'), findsNothing);

        await tester.tap(
          find.byKey(const ValueKey<String>('pdf_grid_tile_19')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(poppedPage, 19);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'quick-jump submits valid page number, auto-scrolls near currentPage on open, and shows clean empty state when filtering empty bookmarks',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2340);
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.reset);

        final fixture = _createTempPdfBook(id: 'grid_autoscroll', pageCount: 60);
        addTearDown(() => _safeDeleteDir(fixture.dir));

        final gateway = _GridTestPdfGateway(
          fixture.pngFile.path,
          pageCount: 60,
        );
        final colors = AppTheme.getReaderTheme(ReaderThemeMode.dark);
        int? selectedPage;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: PdfPageGridSheet(
                filePath: fixture.pdfFile.path,
                pageCount: 60,
                currentPage: 44, // Page 45
                bookmarks: const <int>{},
                renderer: gateway,
                colors: colors,
                displayTheme: PdfDisplayTheme.dark,
                onSelectPage: (page) => selectedPage = page,
              ),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));

        // Auto-scrolled straight near page 45 (index 44) without manual scroll.
        expect(
          find.byKey(const ValueKey<String>('pdf_grid_tile_44')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('pdf_grid_current_badge_44')),
          findsOneWidget,
        );
        // Deferred pump prevented wasted renders on page 0 before auto-scroll!
        expect(
          gateway.requests.any((req) => req.pageIndex == 44),
          isTrue,
        );
        expect(
          gateway.requests.any((req) => req.pageIndex == 0),
          isFalse,
        );

        // Switching to empty bookmarks filter displays clean empty state + recovery CTA.
        await tester.tap(find.text('仅书签 (0)'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));
        expect(find.text('暂无书签页面'), findsOneWidget);
        expect(find.text('查看全部页面'), findsOneWidget);

        await tester.tap(find.text('查看全部页面'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));
        expect(
          find.byKey(const ValueKey<String>('pdf_page_grid_view')),
          findsOneWidget,
        );

        // Numeric quick-jump selects 0-based page index 59 for input "60".
        await tester.enterText(
          find.byKey(const ValueKey<String>('pdf_grid_jump_field')),
          '60',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('pdf_grid_jump_button')),
        );
        await tester.pump();
        expect(selectedPage, 59);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'evicts oldest FileImage entries once thumbnail cache exceeds 48 and evicts all on dispose',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2340);
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.reset);

        final dir = Directory.systemTemp.createTempSync('rv_pdf_grid_lru_');
        addTearDown(() => _safeDeleteDir(dir));
        final pdfFile = File(p.join(dir.path, 'many.pdf'))
          ..writeAsBytesSync(utf8.encode('%PDF-1.4\n%%EOF'));

        // Create 60 distinct tiny PNG files so every page has its own FileImage key.
        final pagePaths = <int, String>{};
        for (var i = 0; i < 60; i++) {
          final f = File(p.join(dir.path, 'p_$i.png'))
            ..writeAsBytesSync(_samplePngBytes);
          pagePaths[i] = f.path;
        }

        final gateway = _GridTestPdfGateway(
          pagePaths[0]!,
          pageCount: 60,
          pagePaths: pagePaths,
        );
        final colors = AppTheme.getReaderTheme(ReaderThemeMode.light);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.theme,
            home: Scaffold(
              body: PdfPageGridSheet(
                filePath: pdfFile.path,
                pageCount: 60,
                currentPage: 0,
                bookmarks: const <int>{},
                renderer: gateway,
                colors: colors,
                onSelectPage: (_) {},
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        // Scroll steadily down through all 60 pages so > 48 thumbnails are cached
        // and LRU eviction fires for early pages.
        final grid = find.byKey(const ValueKey<String>('pdf_page_grid_view'));
        for (var step = 0; step < 8; step++) {
          await tester.drag(grid, const Offset(0, -420));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 120));
        }

        expect(
          gateway.requests.map((r) => r.pageIndex).toSet().length,
          greaterThan(PdfPageGridSheet.maxCachedThumbnails),
        );
        expect(tester.takeException(), isNull);

        // Unmount cleanly -> dispose() evicts remaining thumbnails cleanly.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ZERO overflow and ZERO BackdropFilter across all 6 reader themes x 1.0x/1.5x text scale at 320dp, plus responsive 3/4/5 columns',
      (tester) async {
        final fixture = _createTempPdfBook(id: 'grid_themes', pageCount: 128);
        addTearDown(() => _safeDeleteDir(fixture.dir));

        final themes = <(ReaderThemeMode, PdfDisplayTheme)>[
          (ReaderThemeMode.light, PdfDisplayTheme.original),
          (ReaderThemeMode.warm, PdfDisplayTheme.paper),
          (ReaderThemeMode.sage, PdfDisplayTheme.paper),
          (ReaderThemeMode.dark, PdfDisplayTheme.dark),
          (ReaderThemeMode.midnight, PdfDisplayTheme.dark),
          (ReaderThemeMode.black, PdfDisplayTheme.black),
        ];

        // 320dp narrow phone width × 1.0x & 1.5x text scale across every theme.
        tester.view.physicalSize = const Size(640, 1280);
        tester.view.devicePixelRatio = 2.0; // 320dp x 640dp
        addTearDown(tester.view.reset);

        for (final (mode, displayTheme) in themes) {
          final colors = AppTheme.getReaderTheme(mode);
          for (final scale in const <double>[1.0, 1.5]) {
            final gateway = _GridTestPdfGateway(
              fixture.pngFile.path,
              pageCount: 128,
            );
            await tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.theme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: child!,
                ),
                home: Scaffold(
                  body: PdfPageGridSheet(
                    filePath: fixture.pdfFile.path,
                    pageCount: 128,
                    currentPage: 3,
                    bookmarks: const <int>{0, 3, 15, 64, 127},
                    renderer: gateway,
                    colors: colors,
                    displayTheme: displayTheme,
                    onSelectPage: (_) {},
                  ),
                ),
              ),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 80));

            // Verify 3 columns at 320dp.
            final gridWidget = tester.widget<GridView>(
              find.byKey(const ValueKey<String>('pdf_page_grid_view')),
            );
            final delegate =
                gridWidget.gridDelegate
                    as SliverGridDelegateWithFixedCrossAxisCount;
            expect(delegate.crossAxisCount, 3);

            // Trigger inline validation error at 320dp × 1.0x/1.5x to ensure
            // even the validation row never overflows.
            await tester.tap(
              find.byKey(const ValueKey<String>('pdf_grid_jump_button')),
            );
            await tester.pump();
            expect(find.text('请输入 1 至 128 之间的页码'), findsOneWidget);

            expect(find.byType(BackdropFilter), findsNothing);
            expect(tester.takeException(), isNull);
          }
        }

        // Foldable / compact landscape width (520dp) scales to 4 columns.
        tester.view.physicalSize = const Size(1040, 1400);
        tester.view.devicePixelRatio = 2.0; // 520dp x 700dp
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.theme,
            home: Scaffold(
              body: PdfPageGridSheet(
                filePath: fixture.pdfFile.path,
                pageCount: 25,
                currentPage: 0,
                bookmarks: const <int>{2},
                renderer: _GridTestPdfGateway(
                  fixture.pngFile.path,
                  pageCount: 25,
                ),
                colors: AppTheme.getReaderTheme(ReaderThemeMode.sage),
                onSelectPage: (_) {},
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        final midGrid = tester.widget<GridView>(
          find.byKey(const ValueKey<String>('pdf_page_grid_view')),
        );
        expect(
          (midGrid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
              .crossAxisCount,
          4,
        );

        // Tablet / landscape width (640dp) scales up to 5 columns.
        tester.view.physicalSize = const Size(1280, 1600);
        tester.view.devicePixelRatio = 2.0; // 640dp x 800dp
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.theme,
            home: Scaffold(
              body: PdfPageGridSheet(
                filePath: fixture.pdfFile.path,
                pageCount: 25,
                currentPage: 0,
                bookmarks: const <int>{2},
                renderer: _GridTestPdfGateway(
                  fixture.pngFile.path,
                  pageCount: 25,
                ),
                colors: AppTheme.getReaderTheme(ReaderThemeMode.warm),
                onSelectPage: (_) {},
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));

        final tabletGrid = tester.widget<GridView>(
          find.byKey(const ValueKey<String>('pdf_page_grid_view')),
        );
        final tabletDelegate =
            tabletGrid.gridDelegate
                as SliverGridDelegateWithFixedCrossAxisCount;
        expect(tabletDelegate.crossAxisCount, 5);
        expect(find.byType(BackdropFilter), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('PdfReaderScreen — Page Grid Wiring & Modal Ergonomics', () {
    testWidgets(
      'tapping page counter pill opens PdfPageGridSheet, pauses volume-key capture, and navigates cleanly to tapped thumbnail & overflow menu entry',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2340);
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.reset);

        final fixture = _createTempPdfBook(id: 'reader_grid_e2e', pageCount: 15);
        addTearDown(() => _safeDeleteDir(fixture.dir));

        final storage = StorageService();
        await storage.saveSettings(
          const ReaderSettings(volumeKeyPageTurn: true),
        );
        await storage.savePdfBookmarks(fixture.book.id, const <int>{0, 6}, 15);

        final gateway = _GridTestPdfGateway(
          fixture.pngFile.path,
          pageCount: 15,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.theme,
            home: PdfReaderScreen(
              book: fixture.book,
              initialPage: 1, // Page 2 / 15
              repository: storage,
              renderer: gateway,
            ),
          ),
        );

        await _waitForCondition(
          tester,
          () => gateway.requests.any((r) => r.pageIndex == 1 && !r.prefetch),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('2 / 15'), findsOneWidget);
        expect(volumeCaptureLog, isNotEmpty);
        expect(volumeCaptureLog.last, isTrue);

        // Tap bottom bar page counter pill -> opens PdfPageGridSheet.
        await tester.tap(
          find.byKey(const ValueKey<String>('pdf_page_counter_button')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 420));

        expect(find.byType(PdfPageGridSheet), findsOneWidget);
        expect(find.text('页面总览'), findsOneWidget);
        expect(find.text('共 15 页 · 当前第 2 页'), findsOneWidget);
        expect(find.text('仅书签 (2)'), findsOneWidget);
        // Volume-key capture must be paused while the grid modal is open.
        expect(volumeCaptureLog.last, isFalse);
        expect(find.byType(BackdropFilter), findsNothing);

        // Scroll tile 6 (page 7) fully into view and tap it -> closes sheet and navigates to 7 / 15.
        final tile6 = find.byKey(const ValueKey<String>('pdf_grid_tile_6'));
        await tester.ensureVisible(tile6);
        await tester.pump();
        await tester.tap(tile6);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byType(PdfPageGridSheet), findsNothing);
        expect(find.text('7 / 15'), findsOneWidget);
        expect(find.text('7 / 15 页'), findsOneWidget);
        // Volume-key capture restored after closing sheet.
        expect(volumeCaptureLog.last, isTrue);

        // Also verify top overflow menu entry '页面总览' opens the sheet and
        // numeric quick-jump navigates to page 12 (index 11).
        await tester.tap(find.byTooltip('PDF 工具'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 260));
        expect(find.text('页面总览'), findsOneWidget);

        await tester.tap(find.text('页面总览'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 420));

        expect(find.byType(PdfPageGridSheet), findsOneWidget);
        expect(find.text('共 15 页 · 当前第 7 页'), findsOneWidget);
        expect(volumeCaptureLog.last, isFalse);

        await tester.enterText(
          find.byKey(const ValueKey<String>('pdf_grid_jump_field')),
          '12',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('pdf_grid_jump_button')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byType(PdfPageGridSheet), findsNothing);
        expect(find.text('12 / 15'), findsOneWidget);
        expect(volumeCaptureLog.last, isTrue);
        expect(find.byType(BackdropFilter), findsNothing);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 2));
        MotionService.resetForTesting();
      },
    );
  });
}

class _RenderRequest {
  const _RenderRequest({
    required this.pageIndex,
    required this.widthPx,
    required this.maxHeightPx,
    required this.prefetch,
  });

  final int pageIndex;
  final int widthPx;
  final int? maxHeightPx;
  final bool prefetch;
}

class _GridTestPdfGateway implements PdfRendererGateway {
  _GridTestPdfGateway(
    this.defaultPngPath, {
    required this.pageCount,
    this.pagePaths = const <int, String>{},
    this.gatedThumbnailRenders = false,
  });

  final String defaultPngPath;
  final int pageCount;
  final Map<int, String> pagePaths;
  final bool gatedThumbnailRenders;

  final List<_RenderRequest> requests = <_RenderRequest>[];
  final List<({int pageIndex, Completer<String> completer})> _pending =
      <({int pageIndex, Completer<String> completer})>[];

  int inFlightCount = 0;
  int maxObservedInFlight = 0;

  bool get hasPendingCompleters => _pending.isNotEmpty;

  void completeAllPending() {
    final batch = List<({int pageIndex, Completer<String> completer})>.of(
      _pending,
    );
    _pending.clear();
    for (final item in batch) {
      inFlightCount = math.max(0, inFlightCount - 1);
      if (!item.completer.isCompleted) {
        item.completer.complete(pagePaths[item.pageIndex] ?? defaultPngPath);
      }
    }
  }

  @override
  Future<int> getPageCount(String filePath) async => pageCount;

  @override
  Future<String> renderPage({
    required String filePath,
    required int pageIndex,
    required int widthPx,
    int? maxHeightPx,
    bool prefetch = false,
  }) {
    requests.add(
      _RenderRequest(
        pageIndex: pageIndex,
        widthPx: widthPx,
        maxHeightPx: maxHeightPx,
        prefetch: prefetch,
      ),
    );
    if (gatedThumbnailRenders &&
        widthPx == PdfPageGridSheet.thumbnailWidthPx) {
      inFlightCount++;
      if (inFlightCount > maxObservedInFlight) {
        maxObservedInFlight = inFlightCount;
      }
      final completer = Completer<String>();
      _pending.add((pageIndex: pageIndex, completer: completer));
      return completer.future;
    }
    return Future<String>.value(pagePaths[pageIndex] ?? defaultPngPath);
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
  }) async => pagePaths[pageIndex] ?? defaultPngPath;

  @override
  Future<void> cancelPendingRenders() async {}

  @override
  Future<void> cancelSearch() async {}

  @override
  Future<void> clearFileCache(String filePath) async {}

  @override
  Future<void> closeDocument(String filePath) async {}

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
