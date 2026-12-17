import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:readvibe/controllers/private_shelf_controller.dart';
import 'package:readvibe/controllers/reader_window_controller.dart';
import 'package:readvibe/models/book.dart';
import 'package:readvibe/models/reader_note.dart';
import 'package:readvibe/models/reader_settings.dart';
import 'package:readvibe/screens/pdf_reader_screen.dart';
import 'package:readvibe/services/data_safety_vault_service.dart';
import 'package:readvibe/services/library_backup_service.dart';
import 'package:readvibe/services/motion_service.dart';
import 'package:readvibe/services/pdf_renderer_service.dart';
import 'package:readvibe/services/private_shelf_lock.dart';
import 'package:readvibe/services/reading_session_store.dart';
import 'package:readvibe/services/storage_service.dart';
import 'package:readvibe/theme/app_overlay_theme.dart';
import 'package:readvibe/theme/app_theme.dart';
import 'package:readvibe/screens/library_notes_screen.dart';
import 'package:readvibe/widgets/app_dialog.dart';
import 'package:readvibe/widgets/app_micro_interactions.dart';
import 'package:readvibe/widgets/app_popup_menu.dart';
import 'package:readvibe/widgets/app_scrub_slider.dart';
import 'package:readvibe/widgets/app_segmented_control.dart';
import 'package:readvibe/widgets/app_switch.dart';
import 'package:readvibe/widgets/app_toast.dart';
import 'package:readvibe/widgets/book_card.dart';
import 'package:readvibe/widgets/chapter_editor_sheet.dart';
import 'package:readvibe/widgets/data_safety_sheet.dart';
import 'package:readvibe/widgets/library_batch_bar.dart';
import 'package:readvibe/widgets/private_shelf_sheets.dart';
import 'package:readvibe/widgets/reader_note_quick_sheet.dart';
import 'package:readvibe/widgets/reader_selection_toolbar.dart';
import 'package:readvibe/widgets/reader_settings_sheet.dart';
import 'package:readvibe/widgets/vault_directory_picker_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void _installChannelMocks() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.readvibe.app/storage_vault'),
    (call) async {
      return switch (call.method) {
        'deviceFreeBytes' => 1024 * 1024 * 1024,
        'allFilesAccessStatus' => <String, Object?>{
          'supported': true,
          'granted': true,
          'rootPath': '/storage/emulated/0',
          'defaultPath': '/storage/emulated/0/Documents',
        },
        'listLocalDirectories' => <String, Object?>{
          'currentPath': '/storage/emulated/0/Documents',
          'parentPath': '/storage/emulated/0',
          'relativePath': 'Documents',
          'displayName': 'Documents',
          'hasVault': false,
          'directories': <Map<String, Object?>>[
            <String, Object?>{
              'path': '/storage/emulated/0/Documents/ReadVibe_Vault',
              'name': 'ReadVibe_Vault',
              'hasVault': true,
            },
          ],
        },
        _ => null,
      };
    },
  );
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.readvibe.app/reader_window'),
    (_) async => null,
  );
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.readvibe.app/motion'),
    (_) async => false,
  );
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

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    _installChannelMocks();
  });

  tearDown(() async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.readvibe.app/storage_vault'),
      null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.readvibe.app/reader_window'),
      null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.readvibe.app/motion'),
      null,
    );
  });

  testWidgets('key widgets and sheets render with zero overflow across themes & 1.5x text scale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final themes = <ReaderThemeColors>[
      AppTheme.getReaderTheme(ReaderThemeMode.light),
      AppTheme.getReaderTheme(ReaderThemeMode.warm),
      AppTheme.getReaderTheme(ReaderThemeMode.dark),
      AppTheme.getReaderTheme(ReaderThemeMode.black),
    ];

    final sampleNote = ReaderNote(
      id: 'n1',
      bookId: 'b1',
      chapterIndex: 0,
      chapterTitle: '第一章 这是一个非常非常长的章节标题用来检测宽度截断效果',
      paragraphIndex: 0,
      startOffset: 0,
      endOffset: 10,
      quote: '这是一段很长的划线摘录正文，用来确认卡片和底部快速栏均不溢出。',
      content: '这是对应的读者想法批注内容。',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    final sampleBook = Book(
      id: 'b1',
      title: '书架极长标题测试：即使三列排布也不得与角标文字发生重叠',
      author: '测试作者名称',
      format: BookFormat.epub,
      chapters: const [Chapter(index: 0, title: '第一章', content: '正文')],
      importDate: DateTime(2026),
      wordCount: 12345,
    );

    for (final colors in themes) {
      for (final scale in <double>[1.0, 1.5]) {
        // 1. ReaderSettingsSheet + AppSegmentedControl + AppSwitchTile + BookCard
        await tester.pumpWidget(
          _harness(
            colors: colors,
            textScale: scale,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 104,
                    child: BookCard(
                      book: sampleBook,
                      progress: ReadingProgress(
                        bookId: 'b1',
                        chapterIndex: 0,
                        scrollProgress: 0.42,
                        lastReadDate: DateTime(2026),
                      ),
                      colors: colors,
                      selectionMode: true,
                      selected: false,
                      onTap: () {},
                    ),
                  ),
                  AppSegmentedControl<ReaderThemeMode>(
                    options: const [
                      AppSegmentOption(value: ReaderThemeMode.system, label: '系统'),
                      AppSegmentOption(value: ReaderThemeMode.light, label: '浅色'),
                      AppSegmentOption(value: ReaderThemeMode.warm, label: '暖色'),
                      AppSegmentOption(value: ReaderThemeMode.dark, label: '深色'),
                      AppSegmentOption(value: ReaderThemeMode.black, label: '纯黑'),
                    ],
                    value: ReaderThemeMode.black,
                    colors: colors,
                    variant: AppSegmentedVariant.accent,
                    onChanged: (_) {},
                  ),
                  AppSwitchTile(
                    value: true,
                    onChanged: (_) {},
                    title: const Text('自动检查后台同步并启用防截屏保护'),
                    subtitle: const Text('测试副标题在 1.5x 字号下自动换行'),
                    colors: colors,
                  ),
                  ReaderSettingsSheet(
                    settings: const ReaderSettings(),
                    colors: colors,
                    onChange: (_) {},
                    onImportFont: () async {},
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);

        // 2. ReaderNoteQuickSheet inside modal route
        await tester.pumpWidget(
          _harness(
            colors: colors,
            textScale: scale,
            child: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showReaderNoteQuickSheet(
                  context: context,
                  note: sampleNote,
                  colors: colors,
                  onUpdateAppearance: (_) {},
                ),
                child: const Text('open_quick'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open_quick'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await tester.tap(find.byTooltip('直线'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
        Navigator.of(tester.element(find.byTooltip('直线'))).pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
      }
    }

    // 3. VaultDirectoryPickerSheet, DataSafetySheet, LibraryNotesScreen, ChapterEditorSheet
    final darkColors = AppTheme.getReaderTheme(ReaderThemeMode.black);
    final storage = StorageService();
    final vault = DataSafetyVaultService(storage);
    final backup = LibraryBackupService(storage);
    final lock = PrivateShelfLock();
    final privateShelf = PrivateShelfController(
      lock: lock,
      storage: storage,
      sessionStore: ReadingSessionStore(),
      contextProvider: () => null,
      isMounted: () => true,
      isOpeningBook: () => false,
      allBooksProvider: () => [sampleBook],
      colorsProvider: () => darkColors,
      onPrivateModeChanged: (_) {},
      onConfigChanged: () {},
      onReloadLibrary: () async {},
      onMessage: (_) {},
      onError: (_) {},
    );

    await tester.pumpWidget(
      _harness(
        colors: darkColors,
        textScale: 1.5,
        child: Builder(
          builder: (context) => Column(
            children: [
              ElevatedButton(
                onPressed: () => showDataSafetySheet(
                  context,
                  vaultService: vault,
                  backupService: backup,
                  privateShelf: privateShelf,
                  colors: darkColors,
                  onRestored: () async {},
                ),
                child: const Text('open_safety'),
              ),
              ElevatedButton(
                onPressed: () => showVaultDirectoryPickerSheet(
                  context,
                  privateShelf: privateShelf,
                  colors: darkColors,
                ),
                child: const Text('open_vault_dir'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('open_safety'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(tester.takeException(), isNull);
    Navigator.of(tester.element(find.byType(AppSegmentedControl<int>))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    await tester.tap(find.text('open_vault_dir'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(tester.takeException(), isNull);
    Navigator.of(tester.element(find.text('Documents').first)).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    vault.dispose();
    privateShelf.dispose();

    await tester.pumpWidget(
      _harness(
        colors: darkColors,
        textScale: 1.35,
        child: LibraryNotesScreen(
          storage: storage,
          books: [sampleBook],
          colors: darkColors,
          privateMode: false,
          onOpenNote: (_, _) async {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      _harness(
        colors: darkColors,
        child: ChapterEditorSheet(
          initialTitle: '第一章 编辑标题',
          initialContent: '这是编辑测试正文。\n第二段内容。',
          hasRichContent: false,
          colors: darkColors,
          onSave: (_, _) async {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('PDF password dialog unlock button stays disabled until password is entered', (
    tester,
  ) async {
    final colors = AppTheme.getReaderTheme(ReaderThemeMode.warm);
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    String? submitted;

    await tester.pumpWidget(
      _harness(
        colors: colors,
        child: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () {
              showAppDialog<String>(
                context: context,
                colors: colors,
                builder: (dialogContext) => AppDialog(
                  title: const Text('需要 PDF 密码'),
                  content: TextField(controller: controller),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      child: const Text('取消'),
                    ),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: controller,
                      builder: (_, value, _) => FilledButton(
                        onPressed: value.text.trim().isEmpty
                            ? null
                            : () {
                                submitted = value.text;
                                Navigator.of(dialogContext).pop(value.text);
                              },
                        child: const Text('解锁并导入'),
                      ),
                    ),
                  ],
                ),
              );
            },
            child: const Text('ask_pdf_pw'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('ask_pdf_pw'));
    await tester.pumpAndSettle();
    final disabledButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '解锁并导入'),
    );
    expect(disabledButton.onPressed, isNull);

    await tester.enterText(find.byType(TextField), 'secret123');
    await tester.pump();
    final enabledButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '解锁并导入'),
    );
    expect(enabledButton.onPressed, isNotNull);

    await tester.tap(find.text('解锁并导入'));
    await tester.pumpAndSettle();
    expect(submitted, 'secret123');
  });

  testWidgets(
    'PdfReaderScreen renders initial page immediately without turning page even while annotations load',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      addTearDown(ReaderWindowController.resetForTesting);
      addTearDown(MotionService.resetForTesting);

      final tempDir = Directory.systemTemp.createTempSync('readvibe_pdf_open_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final pdfFile = File(p.join(tempDir.path, 'sample.pdf'))
        ..writeAsBytesSync(utf8.encode('%PDF-1.4\n%%EOF'));
      final pngFile = File(p.join(tempDir.path, 'page.png'))
        ..writeAsBytesSync(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2dIAAAAASUVORK5CYII=',
          ),
        );

      final fakeGateway = _FakePdfRendererGateway(pngFile.path);
      addTearDown(() {
        if (!fakeGateway.annotationsCompleter.isCompleted) {
          fakeGateway.annotationsCompleter.complete(const <PdfTextAnnotation>[]);
        }
      });

      final book = Book(
        id: 'pdf_test_book',
        title: '扫描 PDF 首屏加载测试',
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
            initialPage: 2,
            repository: StorageService(),
            renderer: fakeGateway,
          ),
        ),
      );

      // Pump without any swipe or page turn while annotations remain blocked.
      // Use runAsync so real dart:io File.exists() inside _loadProgress settles.
      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 2));
        while (fakeGateway.renderedPages.length < 3 &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(fakeGateway.annotationsCompleter.isCompleted, isFalse);
      expect(fakeGateway.renderedPages, isNotEmpty);
      expect(fakeGateway.renderedPages.first, 2);
      expect(find.byType(Image), findsOneWidget);
      expect(fakeGateway.renderedPages, containsAllInOrder(<int>[2, 3, 1]));

      fakeGateway.annotationsCompleter.complete(const <PdfTextAnnotation>[]);
      await tester.pump();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
      MotionService.resetForTesting();
    },
  );

  testWidgets(
    'upgraded spring micro-interactions, live scrubber, popover menu, undo toast, and PIN pad work without overflow or pending timers',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      final lightColors = AppTheme.getReaderTheme(ReaderThemeMode.light);
      final darkColors = AppTheme.getReaderTheme(ReaderThemeMode.black);

      // 1. Live scrub slider + rolling number + spring switch + popover menu + copy morph + floating batch bar + selection toolbar
      var scrubVal = 1;
      int? committedVal;
      var switchVal = false;
      String? pickedMenu;
      var undoClicked = false;
      var copiedCount = 0;
      var noteStyle = NoteStyle.highlight;

      await tester.pumpWidget(
        _harness(
          colors: lightColors,
          textScale: 1.5,
          child: StatefulBuilder(
            builder: (context, setInner) => SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AnimatedRollingNumber(
                    value: scrubVal + 1,
                    prefix: '第 ',
                    suffix: ' 章',
                    style: TextStyle(color: lightColors.text, fontSize: 16),
                  ),
                  AppScrubSlider(
                    value: scrubVal,
                    min: 0,
                    max: 9,
                    colors: lightColors,
                    onChanged: (v) => setInner(() => scrubVal = v),
                    onChangeEnd: (v) => setInner(() => committedVal = v),
                    calloutTitleBuilder: (v) => '${v + 1} / 10 章',
                    calloutSubtitleBuilder: (v) => '示例章节 ${v + 1}',
                  ),
                  AppSwitchTile(
                    value: switchVal,
                    onChanged: (v) => setInner(() => switchVal = v),
                    title: const Text('交互弹簧开关'),
                    colors: lightColors,
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      AppPopupMenuButton<String>(
                        colors: lightColors,
                        tooltip: '测试弹出菜单',
                        icon: const Icon(Icons.more_vert),
                        onSelected: (v) => setInner(() => pickedMenu = v),
                        entries: const [
                          AppMenuEntry(
                            value: 'a',
                            label: '选项一',
                            icon: Icons.star_outline_rounded,
                            selected: true,
                          ),
                          AppMenuEntry(
                            value: 'b',
                            label: '选项二',
                            icon: Icons.tune_rounded,
                            dividerBefore: true,
                          ),
                        ],
                      ),
                      AppCopyMorphButton(
                        label: '全部复制',
                        colors: lightColors,
                        onCopy: () async => copiedCount++,
                      ),
                      TextButton(
                        onPressed: () => AppToast.show(
                          context,
                          '已删除书签',
                          colors: lightColors,
                          actionLabel: '撤销',
                          onAction: () => undoClicked = true,
                        ),
                        child: const Text('show_undo_toast'),
                      ),
                    ],
                  ),
                  LibraryBatchBar(
                    colors: darkColors,
                    selectedCount: 3,
                    privateMode: false,
                    onAssignGroups: () {},
                    onTogglePrivate: () {},
                    onDelete: () {},
                  ),
                  SizedBox(
                    height: 240,
                    child: ReaderSelectionToolbar(
                      anchors: const TextSelectionToolbarAnchors(
                        primaryAnchor: Offset(180, 190),
                      ),
                      colors: lightColors,
                      activeStyle: noteStyle,
                      onStyleChanged: (s) => setInner(() => noteStyle = s),
                      onQuickHighlight: (_) {},
                      onCopy: () {},
                      onTranslate: () {},
                      onSearch: () {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.takeException(), isNull);

      // Drag scrub slider across track -> callout appears and commits value
      final sliderCenter = tester.getCenter(find.byType(AppScrubSlider));
      final gesture = await tester.startGesture(sliderCenter);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      await gesture.moveBy(const Offset(110, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.textContaining('/ 10 章'), findsAtLeastNWidgets(1));
      await gesture.up();
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
      expect(committedVal, isNotNull);
      expect(committedVal!, greaterThan(1));

      // Tap switch -> toggles cleanly
      await tester.tap(find.byType(AppSwitch));
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
      expect(switchVal, isTrue);

      // Open custom spring popover menu and pick second entry
      await tester.tap(find.byTooltip('测试弹出菜单'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('选项二'), findsOneWidget);
      await tester.tap(find.text('选项二'));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      expect(pickedMenu, 'b');

      // Copy morph button -> morphs to 已复制 and reverts cleanly
      await tester.tap(find.text('全部复制'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(copiedCount, 1);
      expect(find.text('已复制'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1600));
      expect(find.text('全部复制'), findsOneWidget);

      // Undo toast -> tap Undo invokes callback and dismisses cleanly
      await tester.tap(find.text('show_undo_toast'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('撤销'), findsOneWidget);
      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle(const Duration(milliseconds: 350));
      expect(undoClicked, isTrue);

      // Switch selection toolbar style pill
      await tester.tap(find.byTooltip('直线'));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      expect(noteStyle, NoteStyle.underline);

      // 2. PrivateShelfPinPad renders cleanly in OLED Black theme with zero overflow
      await tester.pumpWidget(
        _harness(
          colors: darkColors,
          child: SingleChildScrollView(
            child: PrivateShelfPinPad(
              lock: PrivateShelfLock(),
              colors: darkColors,
              title: '输入隐私书架密码',
              verifying: true,
              purpose: '进入隐私书架',
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('1'));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tap(find.text('2'));
      await tester.pumpAndSettle(const Duration(milliseconds: 350));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
      MotionService.resetForTesting();
    },
  );
}

class _FakePdfRendererGateway implements PdfRendererGateway {
  _FakePdfRendererGateway(this.pngPath);

  final String pngPath;
  final Completer<List<PdfTextAnnotation>> annotationsCompleter =
      Completer<List<PdfTextAnnotation>>();
  final List<int> renderedPages = <int>[];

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
  Future<int> getPageCount(String filePath) async => 5;

  @override
  Future<List<PdfTextAnnotation>> getTextAnnotations(String filePath) =>
      annotationsCompleter.future;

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
  Future<void> closeDocument(String filePath) async {}

  @override
  Future<void> cancelSearch() async {}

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
  }) async => 5;
}
