import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:readvibe/controllers/reader_window_controller.dart';
import 'package:readvibe/models/book.dart';
import 'package:readvibe/models/reader_settings.dart';
import 'package:readvibe/screens/pdf_reader_screen.dart';
import 'package:readvibe/services/motion_service.dart';
import 'package:readvibe/services/pdf_comfort_prefs.dart';
import 'package:readvibe/services/pdf_renderer_service.dart';
import 'package:readvibe/services/storage_service.dart';
import 'package:readvibe/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Valid 60x80 white PNG (0.75 portrait aspect) for real Image.file decoding.
final List<int> _samplePngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAADwAAABQCAIAAADKqIEEAAAAaUlEQVR4nO3OQQ0AIAwAsfk3DR72KCG5KuicD83rwEZppbRSWimtlFZKK6WV0kpppbRSWimtlFZKK6WV0kpppbRSWimtlFZKK6WV0kpppbRSWimtlFZKK6WV0kpppbRSWimtlFZKK6WVC0UYCwlgJmoRAAAAAElFTkSuQmCC',
);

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
    const MethodChannel('com.readvibe.app/pdf_renderer'),
    null,
  );
}

({Directory dir, File pdfFile, File pngFile, Book book}) _createTempPdfBook({
  String id = 'pdf_comfort_book',
  int pageCount = 8,
}) {
  final dir = Directory.systemTemp.createTempSync('rv_pdf_comfort_');
  final pdfFile = File(p.join(dir.path, 'comfort.pdf'))
    ..writeAsBytesSync(utf8.encode('%PDF-1.4\n%%EOF'));
  final pngFile = File(p.join(dir.path, 'page.png'))
    ..writeAsBytesSync(_samplePngBytes);
  final book = Book(
    id: id,
    title: '手机端 PDF 舒适阅读体验测试样本（长标题截断验证）',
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
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    _installPlatformMocks();
  });

  tearDown(() {
    _clearPlatformMocks();
    ReaderWindowController.resetForTesting();
    MotionService.resetForTesting();
  });

  group('PdfContentBounds & MethodChannel gateway', () {
    test('parses valid bounds, clamps bad inputs, and flags meaningful crops', () {
      final valid = PdfContentBounds.fromMap(const {
        'left': 0.14,
        'top': 0.10,
        'right': 0.86,
        'bottom': 0.90,
      });
      expect(valid.left, closeTo(0.14, 0.0001));
      expect(valid.width, closeTo(0.72, 0.0001));
      expect(valid.height, closeTo(0.80, 0.0001));
      expect(valid.hasMeaningfulCrop, isTrue);

      // Tiny margins (< 3% on every side) should not trigger unnecessary crop.
      final tiny = PdfContentBounds.fromMap(const {
        'left': 0.02,
        'top': 0.01,
        'right': 0.985,
        'bottom': 0.99,
      });
      expect(tiny.hasMeaningfulCrop, isFalse);

      // Bounds narrower than 0.35 or invalid values fall back cleanly to full.
      expect(
        PdfContentBounds.fromMap(const {
          'left': 0.40,
          'top': 0.10,
          'right': 0.60,
          'bottom': 0.90,
        }),
        PdfContentBounds.full,
      );
      expect(
        PdfContentBounds.fromMap(const {
          'left': double.nan,
          'top': 0.0,
          'right': 1.0,
          'bottom': 1.0,
        }),
        PdfContentBounds.full,
      );
      expect(PdfContentBounds.fromMap(null), PdfContentBounds.full);
    });

    test('PdfRendererService.detectPageContentBounds handles success, errors & cancellation', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      String mode = 'ok';
      messenger.setMockMethodCallHandler(
        const MethodChannel('com.readvibe.app/pdf_renderer'),
        (call) async {
          expect(call.method, 'detectPageContentBounds');
          return switch (mode) {
            'ok' => <String, double>{
              'left': 0.12,
              'top': 0.08,
              'right': 0.88,
              'bottom': 0.92,
            },
            'cancelled' => throw PlatformException(code: 'PDF_CANCELLED'),
            _ => throw PlatformException(code: 'PDF_RENDER_FAILED'),
          };
        },
      );

      final bounds = await PdfRendererService.detectPageContentBounds(
        filePath: '/tmp/a.pdf',
        pageIndex: 0,
      );
      expect(bounds.hasMeaningfulCrop, isTrue);
      expect(bounds.left, closeTo(0.12, 0.0001));

      mode = 'failed';
      final fallback = await PdfRendererService.detectPageContentBounds(
        filePath: '/tmp/a.pdf',
        pageIndex: 1,
      );
      expect(fallback, PdfContentBounds.full);

      mode = 'cancelled';
      await expectLater(
        () => PdfRendererService.detectPageContentBounds(
          filePath: '/tmp/a.pdf',
          pageIndex: 2,
          prefetch: true,
        ),
        throwsA(isA<PlatformException>()),
      );
    });
  });

  group('PdfComfortPrefs persistence', () {
    test('persists per-book settings with global fallback and clean clearForBook', () async {
      const prefs = PdfComfortPrefs();

      expect(await prefs.load('book_a'), const PdfComfortSettings());

      await prefs.saveAutoCrop('book_a', true);
      await prefs.saveVerticalScroll('book_a', true);

      // Book A recalls its exact preferences.
      expect(
        await prefs.load('book_a'),
        const PdfComfortSettings(autoCropMargins: true, verticalScroll: true),
      );
      // Newly opened Book B inherits the global default.
      expect(
        await prefs.load('book_b'),
        const PdfComfortSettings(autoCropMargins: true, verticalScroll: true),
      );

      // Per-book override without changing global stays isolated to Book B.
      await prefs.saveAutoCrop('book_b', false, updateGlobal: false);
      expect((await prefs.load('book_b')).autoCropMargins, isFalse);
      expect((await prefs.load('book_a')).autoCropMargins, isTrue);

      // Clearing Book B reverts it to global fallback.
      await prefs.clearForBook('book_b');
      expect((await prefs.load('book_b')).autoCropMargins, isTrue);
    });
  });

  group('PdfReaderScreen — Auto-Crop, Continuous Scroll & Comfort Sheet', () {
    testWidgets(
      '1-tap Auto-Crop detects bounds, renders cropped high-DPI region, supports double-tap zoom on top, and handles blank pages safely',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2340);
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.reset);

        final fixture = _createTempPdfBook(id: 'crop_book', pageCount: 6);
        addTearDown(() => _safeDeleteDir(fixture.dir));

        final gateway = _ComfortPdfGateway(
          fixture.pngFile.path,
          pageCount: 6,
          boundsByPage: const {
            1: PdfContentBounds(left: 0.14, top: 0.10, right: 0.86, bottom: 0.90),
            2: PdfContentBounds.full, // Blank / full-bleed page fallback
          },
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.theme,
            home: PdfReaderScreen(
              book: fixture.book,
              initialPage: 1,
              repository: StorageService(),
              renderer: gateway,
            ),
          ),
        );

        await _waitForCondition(tester, () => gateway.renderedPages.contains(1));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));

        // Default is uncropped: renderPage used, bounds detection not invoked.
        expect(gateway.boundsDetectedPages, isEmpty);
        expect(gateway.regionCalls, isEmpty);

        // Use a dedicated cropped PNG file and precache it cleanly in runAsync
        // before toggling Auto-Crop so FileImage decodes in the root zone
        // without FakeAsync/ImageCache zone contention.
        final croppedPngFile = File(p.join(fixture.dir.path, 'cropped.png'))
          ..writeAsBytesSync(_samplePngBytes);
        gateway.regionPngPath = croppedPngFile.path;
        await tester.runAsync(
          () => precacheImage(
            FileImage(croppedPngFile),
            tester.element(find.byType(PdfReaderScreen)),
          ),
        );

        // Tap 1-tap 裁白边 toggle in the bottom bar.
        await tester.tap(find.byTooltip('开启自动裁白边'));
        await _waitForCondition(
          tester,
          () => gateway.regionCalls.any((call) => call.pageIndex == 1),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(gateway.boundsDetectedPages, contains(1));
        final cropCall = gateway.regionCalls.firstWhere(
          (call) => call.pageIndex == 1,
        );
        expect(cropCall.cropLeft, closeTo(0.14, 0.001));
        expect(cropCall.cropTop, closeTo(0.10, 0.001));
        expect(cropCall.cropWidth, closeTo(0.72, 0.001));
        expect(cropCall.cropHeight, closeTo(0.80, 0.001));
        expect(cropCall.widthPx, greaterThanOrEqualTo(960));

        // Persisted in PdfComfortPrefs.
        expect((await const PdfComfortPrefs().load('crop_book')).autoCropMargins, isTrue);

        // Page 2 has PdfContentBounds.full (blank / full-bleed) -> falls back
        // to renderPage rather than calling renderPageRegion.
        await _waitForCondition(
          tester,
          () => gateway.boundsDetectedPages.contains(2),
        );
        expect(
          gateway.regionCalls.where((call) => call.pageIndex == 2),
          isEmpty,
        );
        expect(gateway.renderedPages, contains(2));

        // Double-tap on the cropped page zooms 2.5x and requests a sub-region
        // strictly nested inside the cropped bounds (0.14..0.86, 0.10..0.90).
        final regionCountBeforeZoom = gateway.regionCalls.length;
        final viewerFinder = find.byType(InteractiveViewer).first;
        final viewerCenter = tester.getCenter(viewerFinder);
        await tester.tapAt(viewerCenter);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tapAt(viewerCenter);
        // Frame 1 starts the AnimationController ticker; frame 2 finishes the
        // 240ms zoom spring; frame 3 fires the 220ms high-DPI tile debounce.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump(const Duration(milliseconds: 300));
        await _waitForCondition(
          tester,
          () => gateway.regionCalls.length > regionCountBeforeZoom,
        );
        await tester.pump();

        expect(gateway.regionCalls.length, greaterThan(regionCountBeforeZoom));
        final zoomTileCall = gateway.regionCalls.last;
        expect(zoomTileCall.pageIndex, 1);
        expect(zoomTileCall.cropLeft, greaterThanOrEqualTo(0.14 - 0.001));
        expect(
          zoomTileCall.cropLeft + zoomTileCall.cropWidth,
          lessThanOrEqualTo(0.86 + 0.001),
        );
        expect(zoomTileCall.cropWidth, lessThan(0.72));

        // Toggle Auto-Crop back OFF cleanly.
        await tester.tap(find.byTooltip('关闭自动裁白边'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect((await const PdfComfortPrefs().load('crop_book')).autoCropMargins, isFalse);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 2));
        MotionService.resetForTesting();
      },
    );

    testWidgets(
      'cancelled Auto-Crop prefetch never caches an uncropped image or records a page error',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2340);
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.reset);

        final fixture = _createTempPdfBook(id: 'cancel_crop_book', pageCount: 5);
        addTearDown(() => _safeDeleteDir(fixture.dir));

        await const PdfComfortPrefs().saveAutoCrop(fixture.book.id, true);

        final gateway = _ComfortPdfGateway(
          fixture.pngFile.path,
          pageCount: 5,
          boundsByPage: const {
            1: PdfContentBounds(left: 0.14, top: 0.10, right: 0.86, bottom: 0.90),
            2: PdfContentBounds(left: 0.16, top: 0.12, right: 0.84, bottom: 0.88),
          },
          cancelPrefetchBoundsPages: const <int>{2},
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.theme,
            home: PdfReaderScreen(
              book: fixture.book,
              initialPage: 1,
              repository: StorageService(),
              renderer: gateway,
            ),
          ),
        );

        // Wait for page 1 cropped render + cancelled neighbor prefetch of page 2.
        await _waitForCondition(
          tester,
          () =>
              gateway.regionCalls.any((c) => c.pageIndex == 1) &&
              gateway.cancelledPrefetchBoundsPages.contains(2),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Page 2 prefetch was cancelled: must NOT have fallen back to renderPage
        // or cached an uncropped image under the :crop key.
        expect(gateway.renderedPages, isNot(contains(2)));
        expect(gateway.regionCalls.where((c) => c.pageIndex == 2), isEmpty);

        // Swipe to page 2 (interactive prefetch=false): must NOT show error UI
        // and must detect bounds + render cropped cleanly via renderPageRegion.
        await tester.drag(
          find.byKey(const ValueKey<String>('pdf_paged_view')),
          const Offset(-300, 0),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await _waitForCondition(
          tester,
          () => gateway.regionCalls.any((c) => c.pageIndex == 2),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.textContaining('无法渲染'), findsNothing);
        final page2Crop = gateway.regionCalls.firstWhere((c) => c.pageIndex == 2);
        expect(page2Crop.cropLeft, closeTo(0.16, 0.001));
        expect(page2Crop.cropWidth, closeTo(0.68, 0.001));
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 2));
        MotionService.resetForTesting();
      },
    );

    testWidgets(
      'Continuous Vertical Scroll preserves exact page across mode switches, tracks active page on drag, and prefetches neighbors',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2340);
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.reset);

        final fixture = _createTempPdfBook(id: 'scroll_book', pageCount: 10);
        addTearDown(() => _safeDeleteDir(fixture.dir));

        final gateway = _ComfortPdfGateway(fixture.pngFile.path, pageCount: 10);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.theme,
            home: PdfReaderScreen(
              book: fixture.book,
              initialPage: 3,
              repository: StorageService(),
              renderer: gateway,
            ),
          ),
        );

        await _waitForCondition(tester, () => gateway.renderedPages.contains(3));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));

        // Starts in horizontal paged mode on page 4 (index 3).
        expect(find.byKey(const ValueKey<String>('pdf_paged_view')), findsOneWidget);
        expect(find.text('4 / 10 页'), findsOneWidget);

        // Switch to Continuous Vertical Scroll via 1-tap toggle.
        await tester.tap(find.byTooltip('切换为连续滚动'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(
          find.byKey(const ValueKey<String>('pdf_vertical_scroll_view')),
          findsOneWidget,
        );
        // Must land on the exact same page 4 / 10.
        expect(find.text('4 / 10 页'), findsOneWidget);
        expect((await const PdfComfortPrefs().load('scroll_book')).verticalScroll, isTrue);

        // Drag vertically to scroll further down through pages (verifies zero
        // gesture conflict between ListView and per-page InteractiveViewer).
        final listFinder = find.byKey(
          const ValueKey<String>('pdf_vertical_scroll_view'),
        );
        await tester.drag(listFinder, const Offset(0, -1000));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pump(const Duration(milliseconds: 300));

        // Active page advanced past page 4 (index 3) and prefetched neighbors.
        expect(find.text('4 / 10 页'), findsNothing);
        expect(
          gateway.renderedPages.any((page) => page >= 5),
          isTrue,
        );

        // Capture current label before switching back to Paged mode.
        final scrolledPageHeader = tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data ?? '')
            .firstWhere((text) => text.endsWith('/ 10 页'));

        // Switch back to Horizontal Paged mode -> lands on the exact same page.
        await tester.tap(find.byTooltip('切换为单页翻页'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(find.byKey(const ValueKey<String>('pdf_paged_view')), findsOneWidget);
        expect(find.text(scrolledPageHeader), findsOneWidget);
        expect((await const PdfComfortPrefs().load('scroll_book')).verticalScroll, isFalse);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 2));
        MotionService.resetForTesting();
      },
    );

    testWidgets(
      'Unified PDF Comfort Sheet, micro progress pill, and reader chrome render with ZERO BackdropFilter and ZERO overflow across all 4 themes and 1.5x text scale',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2340);
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.reset);

        final fixture = _createTempPdfBook(id: 'themes_book', pageCount: 128);
        addTearDown(() => _safeDeleteDir(fixture.dir));

        final storage = StorageService();

        for (final theme in PdfDisplayTheme.values) {
          await storage.savePdfDisplayTheme(fixture.book.id, theme);
          for (final scale in const <double>[1.0, 1.5]) {
            final gateway = _ComfortPdfGateway(
              fixture.pngFile.path,
              pageCount: 128,
              boundsByPage: const {
                3: PdfContentBounds(
                  left: 0.12,
                  top: 0.08,
                  right: 0.88,
                  bottom: 0.92,
                ),
              },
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
                home: PdfReaderScreen(
                  book: fixture.book,
                  initialPage: 3, // page 4 / 128 -> 3%
                  repository: storage,
                  renderer: gateway,
                ),
              ),
            );
            await _waitForCondition(
              tester,
              () => gateway.renderedPages.contains(3),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));

            // Zero BackdropFilter anywhere in the reader.
            expect(find.byType(BackdropFilter), findsNothing);
            expect(tester.takeException(), isNull);

            // Open unified PDF Comfort Sheet (阅读设置).
            await tester.tap(find.byTooltip('阅读设置'));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 420));

            expect(find.text('阅读设置'), findsOneWidget);
            expect(find.text('显示主题'), findsOneWidget);
            expect(find.text('阅读方式'), findsOneWidget);
            expect(find.text('自动裁白边'), findsOneWidget);
            expect(find.byType(BackdropFilter), findsNothing);
            expect(tester.takeException(), isNull);

            // Live-interact inside the consolidated sheet on the last pass to
            // confirm OLED Black + Continuous Scroll + Auto-Crop persist cleanly.
            if (theme == PdfDisplayTheme.black && scale == 1.5) {
              await tester.tap(find.text('纯黑'));
              await tester.pump();
              await tester.tap(find.text('连续滚动'));
              await tester.pump();
              await tester.tap(find.text('自动裁白边'));
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 200));
              expect(
                await storage.getPdfDisplayTheme(fixture.book.id),
                PdfDisplayTheme.black,
              );
              expect(
                await const PdfComfortPrefs().load(fixture.book.id),
                const PdfComfortSettings(
                  autoCropMargins: true,
                  verticalScroll: true,
                ),
              );
              expect(tester.takeException(), isNull);
            }

            // Close the sheet cleanly.
            await tester.tap(find.byTooltip('关闭'));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 350));

            // Tap center of page to hide chrome -> micro progress pill reveals "4 / 128 · 3%".
            await tester.tapAt(const Offset(180, 360));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 350));
            expect(find.text('4 / 128 · 3%'), findsOneWidget);
            expect(tester.takeException(), isNull);

            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump(const Duration(seconds: 2));
            MotionService.resetForTesting();
          }
        }
      },
    );
  });
}

class _RegionCall {
  const _RegionCall({
    required this.pageIndex,
    required this.widthPx,
    required this.heightPx,
    required this.cropLeft,
    required this.cropTop,
    required this.cropWidth,
    required this.cropHeight,
  });

  final int pageIndex;
  final int widthPx;
  final int heightPx;
  final double cropLeft;
  final double cropTop;
  final double cropWidth;
  final double cropHeight;
}

class _ComfortPdfGateway
    implements PdfRendererGateway, PdfContentBoundsGateway {
  _ComfortPdfGateway(
    this.pngPath, {
    required this.pageCount,
    this.boundsByPage = const <int, PdfContentBounds>{},
    this.cancelPrefetchBoundsPages = const <int>{},
  });

  final String pngPath;
  String? regionPngPath;
  final int pageCount;
  final Map<int, PdfContentBounds> boundsByPage;
  final Set<int> cancelPrefetchBoundsPages;
  final List<int> renderedPages = <int>[];
  final List<int> boundsDetectedPages = <int>[];
  final List<int> cancelledPrefetchBoundsPages = <int>[];
  final List<_RegionCall> regionCalls = <_RegionCall>[];

  @override
  Future<PdfContentBounds> detectPageContentBounds({
    required String filePath,
    required int pageIndex,
    bool prefetch = false,
  }) async {
    if (prefetch && cancelPrefetchBoundsPages.contains(pageIndex)) {
      cancelledPrefetchBoundsPages.add(pageIndex);
      throw PlatformException(code: 'PDF_CANCELLED', message: '渲染已取消');
    }
    boundsDetectedPages.add(pageIndex);
    return boundsByPage[pageIndex] ?? PdfContentBounds.full;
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
  }) async {
    renderedPages.add(pageIndex);
    return regionPngPath ?? pngPath;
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
  }) async {
    regionCalls.add(
      _RegionCall(
        pageIndex: pageIndex,
        widthPx: widthPx,
        heightPx: heightPx,
        cropLeft: cropLeft,
        cropTop: cropTop,
        cropWidth: cropWidth,
        cropHeight: cropHeight,
      ),
    );
    return regionPngPath ?? pngPath;
  }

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
