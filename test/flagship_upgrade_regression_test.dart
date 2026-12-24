import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:archive/archive_io.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:readvibe/controllers/reader_window_controller.dart';
import 'package:readvibe/models/book.dart';
import 'package:readvibe/models/reader_bookmark.dart';
import 'package:readvibe/models/reader_note.dart';
import 'package:readvibe/models/reader_settings.dart';
import 'package:readvibe/models/search_match.dart';
import 'package:readvibe/repositories/reader_repositories.dart';
import 'package:readvibe/screens/library_notes_screen.dart';
import 'package:readvibe/screens/pdf_reader_screen.dart';
import 'package:readvibe/screens/reader/reader_justified_text.dart';
import 'package:readvibe/services/archive_safety.dart';
import 'package:readvibe/services/motion_service.dart';
import 'package:readvibe/services/pdf_renderer_service.dart';
import 'package:readvibe/services/storage/chapter_disk_store.dart';
import 'package:readvibe/services/storage/chapter_payload_codec.dart';
import 'package:readvibe/services/storage_service.dart';
import 'package:readvibe/services/txt_parser.dart';
import 'package:readvibe/services/update_service.dart';
import 'package:readvibe/services/word_parser.dart';
import 'package:readvibe/theme/app_overlay_theme.dart';
import 'package:readvibe/theme/app_theme.dart';
import 'package:readvibe/widgets/app_scrub_slider.dart';
import 'package:readvibe/widgets/app_sheet.dart';
import 'package:readvibe/widgets/app_update_dialog.dart';
import 'package:readvibe/widgets/book_search_sheet.dart';
import 'package:readvibe/widgets/chapter_list.dart';
import 'package:readvibe/widgets/pdf_page_text_sheet.dart';
import 'package:readvibe/widgets/reader_note_composer_sheet.dart';
import 'package:readvibe/widgets/reader_notes_hub_sheet.dart';
import 'package:readvibe/widgets/reader_quote_card_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

double _contrastRatio(Color foreground, Color background) {
  final l1 = foreground.computeLuminance();
  final l2 = background.computeLuminance();
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

Widget _wrapApp({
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

void _installMocks() {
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

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    _installMocks();
  });

  tearDown(() {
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
    clearJustifiedTextCache();
  });

  group('Wave 1 — Archive safety, privacy serialization & isolate sendability', () {
    test('BoundedArchiveFileOutput blocks zip-bomb inflation in real time', () {
      final tempDir = Directory.systemTemp.createTempSync('rv_archive_guard_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final outPath = p.join(tempDir.path, 'entry.bin');
      final budget = ArchiveExtractionBudget(maxTotalBytes: 256);
      final output = BoundedArchiveFileOutput(
        outPath,
        budget: budget,
        maxEntryBytes: 128,
      );
      try {
        output.writeBytes(List<int>.filled(64, 65));
        expect(
          () => output.writeBytes(List<int>.filled(80, 66)),
          throwsA(isA<FormatException>()),
        );
      } finally {
        output.closeSync();
      }

      // Path traversal entries are rejected immediately.
      expect(
        () => assertSafeArchiveEntry(ArchiveFile('../escape.txt', 4, [1, 2, 3, 4])),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => assertSafeArchiveEntry(ArchiveFile('/abs/path.txt', 4, [1, 2, 3, 4])),
        throwsA(isA<FormatException>()),
      );
    });

    test('LazyChapterStore remains Isolate.run sendable even with warm cache', () async {
      final tempDir = Directory.systemTemp.createTempSync('rv_lazy_iso_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      const chapter = Chapter(
        index: 0,
        title: '第一章 隔离测试',
        content: '这是写入磁盘并在主 Isolate 预热缓存后的正文。',
      );
      final payload = jsonEncode(encodeChapterPayload(chapter));
      final fileName = '000000.json';
      File(p.join(tempDir.path, fileName)).writeAsStringSync(payload);

      final store = LazyChapterStore(
        chaptersDirectoryPath: tempDir.path,
        contentRevision: 1,
        fileNames: <String>[fileName],
        expectedBytes: <int?>[utf8.encode(payload).length],
        expectedDigests: const <String?>[null],
      );

      // Warm cache & verified set on the main isolate.
      final loadedOnMain = store.load(0);
      expect(loadedOnMain.content, chapter.content);

      // Send the exact same store instance across Isolate.run — must not throw.
      final workerText = await Isolate.run(() => store.load(0).content);
      expect(workerText, chapter.content);
    });

    test('Book metadata preserves isPrivate and txtParserVersion across JSON & copyWith', () {
      final original = Book(
        id: 'priv_1',
        title: '隐私测试书',
        format: BookFormat.txt,
        chapters: const <Chapter>[],
        chapterCount: 3,
        importDate: DateTime(2026, 4, 1),
        isPrivate: true,
        txtParserVersion: 4,
      );
      final json = original.toJson();
      expect(json['private'], isTrue);
      expect(json['txtParserVersion'], 4);

      final restored = Book.fromJson(json, const <Chapter>[]);
      expect(restored.isPrivate, isTrue);
      expect(restored.txtParserVersion, 4);

      final bumped = restored.copyWith(txtParserVersion: 5);
      expect(bumped.txtParserVersion, 5);
      expect(bumped.isPrivate, isTrue);
    });
  });

  group('Wave 2 — DOCX strict filtering & TXT parser compatibility', () {
    test('parseWordDocument ignores non-document metadata XML such as docProps/app.xml', () async {
      final tempDir = Directory.systemTemp.createTempSync('rv_docx_filter_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final archive = Archive()
        ..addFile(
          ArchiveFile(
            'word/document.xml',
            0,
            utf8.encode(
              '<?xml version="1.0" encoding="UTF-8"?>'
              '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
              '<w:body><w:p><w:r><w:t>真实正文段落内容</w:t></w:r></w:p></w:body>'
              '</w:document>',
            ),
          ),
        )
        ..addFile(
          ArchiveFile(
            'docProps/app.xml',
            0,
            utf8.encode(
              '<?xml version="1.0" encoding="UTF-8"?>'
              '<Properties><Application>ShouldNotAppear</Application></Properties>',
            ),
          ),
        );
      final docxFile = File(p.join(tempDir.path, 'sample.docx'))
        ..writeAsBytesSync(ZipEncoder().encode(archive));
      final parsed = await parseWordDocument(
        docxFile.path,
        'sample.docx',
        _TempAppDataDirProvider(tempDir),
      );
      final combined = parsed.chapters.map((c) => c.content).join('\n');
      expect(combined, contains('真实正文段落内容'));
      expect(combined, isNot(contains('ShouldNotAppear')));
    });

    test('buildBookFromText handles Roman numeral chapter headings cleanly', () {
      final raw = [
        'Chapter I. The Beginning',
        'First chapter body text with enough content to form a real chapter.',
        'More narrative lines here so chapter detection is unambiguous.',
        '',
        'Chapter II. The Journey',
        'Second chapter body text continuing the story cleanly.',
        'Closing paragraph of the second chapter.',
      ].join('\n');
      final book = buildBookFromText(
        content: raw,
        fileName: 'roman.txt',
        format: BookFormat.txt,
        fileSize: utf8.encode(raw).length,
      );
      expect(book.chapters.length, greaterThanOrEqualTo(2));
      expect(book.chapters.first.title, contains('Chapter I'));
    });
  });

  group('Wave 3 — Flagship PDF themes, lifecycle & immediate text sheet', () {
    test('StorageService persists all 4 PdfDisplayTheme values including OLED black', () async {
      final storage = StorageService();
      for (final theme in PdfDisplayTheme.values) {
        await storage.savePdfDisplayTheme('pdf_theme_book', theme);
        expect(await storage.getPdfDisplayTheme('pdf_theme_book'), theme);
      }
    });

    testWidgets('PdfReaderScreen calls closeDocument and cancelSearch on dispose', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      addTearDown(ReaderWindowController.resetForTesting);
      addTearDown(MotionService.resetForTesting);

      final tempDir = Directory.systemTemp.createTempSync('rv_pdf_dispose_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final pdfFile = File(p.join(tempDir.path, 'doc.pdf'))
        ..writeAsBytesSync(utf8.encode('%PDF-1.4\n%%EOF'));
      final pngFile = File(p.join(tempDir.path, 'page.png'))
        ..writeAsBytesSync(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2dIAAAAASUVORK5CYII=',
          ),
        );
      final gateway = _TrackingPdfGateway(pngFile.path);
      final book = Book(
        id: 'pdf_lifecycle',
        title: 'PDF 生命周期验证',
        format: BookFormat.pdf,
        chapters: const <Chapter>[],
        chapterCount: 0,
        importDate: DateTime(2026),
        sourcePath: pdfFile.path,
        pageCount: 3,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: PdfReaderScreen(
            book: book,
            initialPage: 0,
            repository: StorageService(),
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
      await tester.pump();

      // Dispose the reader and ensure native handle & search cancellation run.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
      MotionService.resetForTesting();
      expect(gateway.closedPaths, contains(pdfFile.path));
      expect(gateway.cancelSearchCalls, greaterThanOrEqualTo(1));
    });

    testWidgets('PdfPageTextSheet opens immediately with loading state and supports inline re-OCR', (
      tester,
    ) async {
      final colors = AppTheme.getReaderTheme(ReaderThemeMode.dark);
      final firstLoad = Completer<({String text, PdfPageTextSource source})>();
      var ocrRuns = 0;

      await tester.pumpWidget(
        _wrapApp(
          colors: colors,
          child: PdfPageTextSheet(
            pageNumber: 3,
            colors: colors,
            scrollController: ScrollController(),
            loadText: ({required bool forceOcr}) {
              if (!forceOcr) return firstLoad.future;
              ocrRuns++;
              return Future.value((
                text: 'OCR 识别后的干净中文文本。',
                source: PdfPageTextSource.ocr,
              ));
            },
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      firstLoad.complete((
        text: '页面文字层初始内容',
        source: PdfPageTextSource.textLayer,
      ));
      await tester.pumpAndSettle();
      expect(find.text('页面文字层初始内容'), findsOneWidget);

      await tester.tap(find.byTooltip('使用本机 OCR 重新识别'));
      await tester.pumpAndSettle();
      expect(ocrRuns, 1);
      expect(find.text('OCR 识别后的干净中文文本。'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Wave 4 — CJK Typography & AppScrubSlider drag cancel', () {
    testWidgets('ReaderJustifiedText handles CJK punctuation pairs and cache clear cleanly', (
      tester,
    ) async {
      final colors = AppTheme.getReaderTheme(ReaderThemeMode.warm);
      const cjkSample =
          '　　“你说真的吗？！”他（略带迟疑）地追问道——“其实，这件事早就定下来了……真的！”\n'
          '　　说完，他合上书卷（《山海经》），转身步入微雨中。';

      await tester.pumpWidget(
        _wrapApp(
          colors: colors,
          child: SizedBox(
            width: 280,
            child: ReaderJustifiedText(
              const TextSpan(text: cjkSample),
              style: TextStyle(
                color: colors.text,
                fontSize: 18,
                height: 1.8,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      clearJustifiedTextCache();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('AppScrubSlider restores original value on drag cancel without calling onChangeEnd', (
      tester,
    ) async {
      final colors = AppTheme.getReaderTheme(ReaderThemeMode.light);
      var current = 2;
      int? committed;

      await tester.pumpWidget(
        _wrapApp(
          colors: colors,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: StatefulBuilder(
                builder: (context, setInner) => AppScrubSlider(
                  value: current,
                  min: 0,
                  max: 10,
                  colors: colors,
                  onChanged: (v) => setInner(() => current = v),
                  onChangeEnd: (v) => committed = v,
                  calloutTitleBuilder: (v) => '${v + 1} / 11',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final center = tester.getCenter(find.byType(AppScrubSlider));
      final gesture = await tester.startGesture(center);
      await tester.pump();
      await gesture.moveBy(const Offset(100, 0));
      await tester.pump();
      expect(current, greaterThan(2));

      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(current, 2);
      expect(committed, isNull);
    });
  });

  group('Wave 5 — 6-Theme WCAG AA contrast, upgraded sheets & Undo restore', () {
    test('All 6 themes meet WCAG AA (>= 4.5:1) for primary and secondary text', () {
      for (final mode in const <ReaderThemeMode>[
        ReaderThemeMode.light,
        ReaderThemeMode.warm,
        ReaderThemeMode.sage,
        ReaderThemeMode.dark,
        ReaderThemeMode.midnight,
        ReaderThemeMode.black,
      ]) {
        final c = AppTheme.getReaderTheme(mode);
        expect(
          _contrastRatio(c.text, c.background),
          greaterThanOrEqualTo(7.0),
          reason: '$mode primary text on background',
        );
        expect(
          _contrastRatio(c.secondary, c.background),
          greaterThanOrEqualTo(4.5),
          reason: '$mode secondary text on background',
        );
        expect(
          _contrastRatio(c.secondary, c.headerBg),
          greaterThanOrEqualTo(4.5),
          reason: '$mode secondary text on headerBg',
        );
        expect(
          _contrastRatio(c.accent, c.background),
          greaterThanOrEqualTo(4.5),
          reason: '$mode accent on background',
        );
        expect(
          _contrastRatio(AppOverlayTheme.onAccent(c), c.accent),
          greaterThanOrEqualTo(4.5),
          reason: '$mode onAccent on accent',
        );
      }
    });

    testWidgets('Upgraded sheets render with zero overflow across all 4 themes at 1.5x text scale', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      final sampleNote = ReaderNote(
        id: 'n_quote',
        bookId: 'b1',
        chapterIndex: 0,
        chapterTitle: '第一章 超长章节标题用来验证高缩放下的折行与截断',
        paragraphIndex: 0,
        startOffset: 0,
        endOffset: 16,
        quote: '凡是过去，皆为序章；行至水穷处，坐看云起时。',
        content: '这是一段用于测试金句卡片和笔记中心在 1.5x 缩放下不溢出的想法批注。',
        tags: const <String>['经典', '摘录'],
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final sampleBookmark = ReaderBookmark(
        id: 'bm1',
        chapterIndex: 0,
        chapterTitle: '第一章',
        paragraphIndex: 0,
        characterOffset: 0,
        excerpt: '书签摘要测试文本',
        note: '',
        chapterProgress: 0.35,
        createdAt: DateTime(2026),
      );
      final wordCount = ValueNotifier<int?>(54321);
      final chapterCounts = ValueNotifier<List<int>?>(const <int>[2100, 3200]);
      addTearDown(wordCount.dispose);
      addTearDown(chapterCounts.dispose);

      for (final mode in const <ReaderThemeMode>[
        ReaderThemeMode.light,
        ReaderThemeMode.warm,
        ReaderThemeMode.dark,
        ReaderThemeMode.black,
      ]) {
        final colors = AppTheme.getReaderTheme(mode);

        // BookSearchSheet + ChapterListSheet + ReaderNotesHubSheet
        await tester.pumpWidget(
          _wrapApp(
            colors: colors,
            textScale: 1.5,
            child: BookSearchSheet<BookSearchResult>(
              colors: colors,
              onSearch: (q) async => const <BookSearchResult>[
                BookSearchResult(
                  chapterIndex: 0,
                  paragraphIndex: 0,
                  characterOffset: 6,
                  chapterTitle: '第一章 序幕',
                  snippet: '这是一段包含关键词的全文检索上下文摘要片段。',
                  matchedText: '关键词',
                  snippetMatchStart: 6,
                  snippetMatchEnd: 9,
                ),
              ],
              onSelect: (_) {},
            ),
          ),
        );
        await tester.pump();
        await tester.enterText(find.byType(TextField), '关键词');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          _wrapApp(
            colors: colors,
            textScale: 1.5,
            child: ChapterListSheet(
              chapters: const <Chapter>[
                Chapter(index: 0, title: '第一章 卷首语', content: '正文一'),
                Chapter(index: 1, title: '第二章 漫长旅途', content: '正文二'),
              ],
              currentChapter: 0,
              onSelect: (_) {},
              scrollController: ScrollController(),
              colors: colors,
              wordCountListenable: wordCount,
              chapterWordCountsListenable: chapterCounts,
              collapsedGroupIds: const <String>{},
              onGroupExpansionChanged: (_, _) {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          _wrapApp(
            colors: colors,
            textScale: 1.5,
            child: ReaderNotesHubSheet(
              bookTitle: '回归测试示例书',
              author: '测试作者',
              notes: <ReaderNote>[sampleNote],
              bookmarks: <ReaderBookmark>[sampleBookmark],
              colors: colors,
              scrollController: ScrollController(),
              onSelectNote: (_) {},
              onEditNote: (_) async {},
              onDeleteNote: (_) {},
              onSelectBookmark: (_) {},
              onDeleteBookmark: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Quote card sheet + Note composer sheet + AppActionSheet + AppUpdateDialog
        await tester.pumpWidget(
          _wrapApp(
            colors: colors,
            textScale: 1.5,
            child: Builder(
              builder: (context) => Column(
                children: [
                  TextButton(
                    onPressed: () => showReaderQuoteCardSheet(
                      context: context,
                      colors: colors,
                      bookTitle: '回归测试示例书',
                      author: '测试作者',
                      note: sampleNote,
                    ),
                    child: const Text('quote'),
                  ),
                  TextButton(
                    onPressed: () => showReaderNoteComposerSheet(
                      context: context,
                      colors: colors,
                      title: '编辑笔记',
                      locationLabel: '第一章',
                      initialQuote: sampleNote.quote,
                      initialContent: sampleNote.content,
                      allowDelete: true,
                    ),
                    child: const Text('composer'),
                  ),
                  TextButton(
                    onPressed: () => showAppSheet<void>(
                      context: context,
                      colors: colors,
                      builder: (_) => AppActionSheet(
                        colors: colors,
                        title: '操作菜单标题',
                        subtitle: '操作菜单副标题说明文字',
                        children: const <Widget>[
                          ListTile(title: Text('操作一')),
                          ListTile(title: Text('操作二')),
                        ],
                      ),
                    ),
                    child: const Text('action'),
                  ),
                ],
              ),
            ),
          ),
        );

        for (final trigger in const <String>['quote', 'composer', 'action']) {
          await tester.tap(find.text(trigger));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));
          expect(tester.takeException(), isNull);
          Navigator.of(tester.element(find.byType(AppSheetSurface))).pop();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
        }

        await tester.pumpWidget(
          _wrapApp(
            colors: colors,
            textScale: 1.5,
            child: AppUpdateDialog(
              colors: colors,
              info: const AppUpdateInfo(
                version: '0.8.11',
                notes: '### 更新亮点\n- 优化全屏阅读与 OLED 主题\n- 增强 PDF 高清缩放与离线 OCR',
                apkUrl: 'https://example.com/app.apk',
                apkName: 'ReadVibe-Android-v0.8.11-arm64-v8a.apk',
                apkSize: 28 * 1024 * 1024,
                releasePageUrl:
                    'https://github.com/BrianHIO-x/ReadVibe/releases/tag/v0.8.11',
                sha256:
                    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('LibraryNotesScreen delete shows Undo toast and restores note cleanly', (
      tester,
    ) async {
      final storage = StorageService();
      final book = Book(
        id: 'undo_book',
        title: '撤销测试书',
        format: BookFormat.txt,
        chapters: const <Chapter>[
          Chapter(index: 0, title: '第一章', content: '正文'),
        ],
        importDate: DateTime(2026),
      );
      final note = ReaderNote(
        id: 'undo_note',
        bookId: book.id,
        chapterIndex: 0,
        chapterTitle: '第一章',
        paragraphIndex: 0,
        startOffset: 0,
        endOffset: 2,
        quote: '待删除的摘录',
        content: '待删除的想法',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      await storage.saveNotes(book.id, <ReaderNote>[note]);

      final colors = AppTheme.getReaderTheme(ReaderThemeMode.light);
      await tester.pumpWidget(
        _wrapApp(
          colors: colors,
          child: LibraryNotesScreen(
            storage: storage,
            books: <Book>[book],
            colors: colors,
            privateMode: false,
            onOpenNote: (_, _) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('待删除的想法'), findsOneWidget);

      await tester.tap(find.byTooltip('删除'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('待删除的想法'), findsNothing);
      expect(find.text('撤销'), findsOneWidget);

      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();
      expect(find.text('待删除的想法'), findsOneWidget);
      final persisted = await storage.getNotes(book.id);
      expect(persisted.length, 1);
      expect(persisted.first.id, note.id);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    });
  });
}

class _TempAppDataDirProvider implements AppDataDirectoryProvider {
  _TempAppDataDirProvider(this._dir);

  final Directory _dir;

  @override
  Future<Directory> getAppDataDirectory() async => _dir;
}

class _TrackingPdfGateway implements PdfRendererGateway {
  _TrackingPdfGateway(this.pngPath);

  final String pngPath;
  final List<int> renderedPages = <int>[];
  final List<String> closedPaths = <String>[];
  int cancelSearchCalls = 0;

  @override
  Future<void> clearFileCache(String filePath) async {}

  @override
  Future<String> extractPageText({
    required String filePath,
    required int pageIndex,
  }) async => '';

  @override
  Future<List<PdfOutlineEntry>> getOutline(String filePath) async =>
      const <PdfOutlineEntry>[];

  @override
  Future<int> getPageCount(String filePath) async => 3;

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
  Future<void> closeDocument(String filePath) async {
    closedPaths.add(filePath);
  }

  @override
  Future<void> cancelSearch() async {
    cancelSearchCalls++;
  }

  @override
  Future<void> cancelPendingRenders() async {}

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
  }) async => 3;
}
