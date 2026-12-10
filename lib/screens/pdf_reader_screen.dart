import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/book.dart';
import '../controllers/reader_window_controller.dart';
import '../models/reader_bookmark.dart';
import '../models/reader_note.dart';
import '../models/reader_settings.dart';
import '../repositories/reader_repositories.dart';
import '../services/motion_service.dart';
import '../services/pdf_renderer_service.dart';
import '../models/search_match.dart';
import '../services/storage_service.dart';
import '../theme/app_button_styles.dart';
import '../theme/app_theme.dart';
import '../theme/app_motion.dart';
import '../theme/app_spacing.dart';
import '../widgets/book_search_sheet.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_micro_interactions.dart';
import '../widgets/app_scrub_slider.dart';
import '../widgets/app_sheet.dart';
import '../widgets/app_toast.dart';
import '../widgets/app_popup_menu.dart';
import '../widgets/pdf_page_text_sheet.dart';
import '../widgets/reader_note_composer_sheet.dart';
import '../widgets/reader_notes_hub_sheet.dart';

class PdfReaderScreen extends StatefulWidget {
  final Book book;
  final PdfReaderRepository? repository;
  final PdfRendererGateway? renderer;
  final int? initialPage;

  const PdfReaderScreen({
    super.key,
    required this.book,
    this.repository,
    this.renderer,
    this.initialPage,
  });

  @override
  State<PdfReaderScreen> createState() => _PdfReaderScreenState();
}

class _PdfReaderScreenState extends State<PdfReaderScreen>
    with WidgetsBindingObserver {
  final _windowController = ReaderWindowController();
  int _searchSerial = 0;
  bool _savingBookmark = false;
  bool _savingNote = false;
  bool _retryingPage = false;
  late final PdfReaderRepository _storage;
  late final PdfRendererGateway _renderer;
  final Map<String, Future<String>> _renderTasks = <String, Future<String>>{};
  final Map<String, String> _readyPagePaths = <String, String>{};
  final Map<String, Object> _pageErrors = <String, Object>{};
  final Map<int, TransformationController> _transformControllers =
      <int, TransformationController>{};
  final Set<int> _zoomedPages = <int>{};
  PageController? _pageController;
  int? _resolvedPageCount;
  int _cacheGeneration = 0;
  int _currentPage = 0;
  bool _ready = false;
  bool _chromeVisible = true;
  bool _deleting = false;
  Set<int> _bookmarks = <int>{};
  Map<int, String> _notes = <int, String>{};
  List<ReaderNote> _richNotes = const <ReaderNote>[];
  PdfDisplayTheme _displayTheme = PdfDisplayTheme.original;
  int? _sliderPage;
  String? _fatalError;
  Timer? _autoHideTimer;

  ReaderThemeColors get _overlayColors =>
      AppTheme.getReaderTheme(switch (_displayTheme) {
        PdfDisplayTheme.original => ReaderThemeMode.light,
        PdfDisplayTheme.paper => ReaderThemeMode.warm,
        PdfDisplayTheme.dark => ReaderThemeMode.dark,
      });

  int get _pageCount => _resolvedPageCount ?? widget.book.pageCount ?? 0;
  String? get _sourcePath => widget.book.sourcePath;

  @override
  void initState() {
    super.initState();
    _storage = widget.repository ?? StorageService();
    _renderer = widget.renderer ?? const PlatformPdfRendererGateway();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_windowController.initialize());
    unawaited(_setWakelock(true));
    if (widget.book.isPrivate) {
      unawaited(ReaderWindowController.setSecure(this, true));
    }
    _loadProgress();
  }

  Future<void> _loadProgress() async {
    final sourcePath = _sourcePath;
    if (sourcePath == null || !await File(sourcePath).exists()) {
      if (!mounted) return;
      setState(() {
        _pageController = PageController();
        _fatalError = 'PDF 源文件已丢失';
        _ready = true;
      });
      return;
    }
    if (_pageCount <= 0) {
      try {
        final resolved = await _renderer.getPageCount(sourcePath);
        if (!mounted) return;
        _resolvedPageCount = resolved;
      } on Object catch (error, stackTrace) {
        debugPrint('Failed to resolve PDF page count: $error');
        debugPrintStack(stackTrace: stackTrace);
        if (!mounted) return;
        setState(() {
          _pageController = PageController();
          _fatalError = 'PDF 文件无法解析或已损坏';
          _ready = true;
        });
        return;
      }
    }
    PdfReadingProgress? progress;
    Set<int> bookmarks = <int>{};
    Map<int, String> notes = <int, String>{};
    List<ReaderNote> richNotes = const <ReaderNote>[];
    var displayTheme = PdfDisplayTheme.original;
    try {
      // Only fast local preferences gate the initial frame. Embedded PDFBox
      // annotations are merged asynchronously after the first page renders so
      // large scanned PDFs never stall before showing page content.
      final values = await Future.wait<Object?>([
        _storage.getPdfProgress(widget.book.id, pageCount: _pageCount),
        _storage.getPdfBookmarks(widget.book.id, _pageCount),
        _storage.getPdfNotes(widget.book.id, _pageCount),
        _storage.getPdfDisplayTheme(widget.book.id),
        _storage.getNotes(
          widget.book.id,
          isPdf: true,
          pdfPageCount: _pageCount,
        ),
      ]);
      progress = values[0] as PdfReadingProgress?;
      bookmarks = values[1] as Set<int>;
      notes = values[2] as Map<int, String>;
      displayTheme = values[3] as PdfDisplayTheme;
      richNotes = values[4] as List<ReaderNote>;
    } on Object catch (error, stackTrace) {
      debugPrint('Failed to load PDF state: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
    final requestedPage = widget.initialPage ?? progress?.pageIndex ?? 0;
    final page = _pageCount > 0 ? requestedPage.clamp(0, _pageCount - 1) : 0;
    if (!mounted) return;
    final initialWidthPx = _estimatedViewportWidthPx();
    setState(() {
      _currentPage = page;
      _bookmarks = bookmarks;
      _notes = notes;
      _richNotes = richNotes;
      _displayTheme = displayTheme;
      _pageController = PageController(initialPage: page);
      _ready = true;
    });
    MotionService.holdFor(const Duration(milliseconds: 320));
    WidgetsBinding.instance.scheduleFrame();
    if (_pageCount > 0) {
      final firstPageTask = _ensurePageLoaded(
        page,
        initialWidthPx,
        preloadNeighbors: true,
      );
      unawaited(
        firstPageTask
            .catchError((Object _, StackTrace _) => '')
            .whenComplete(() {
              if (mounted) {
                unawaited(_loadEmbeddedAnnotationsInBackground(sourcePath));
              }
            }),
      );
    }
    _scheduleChromeAutoHide();
  }

  Future<void> _loadEmbeddedAnnotationsInBackground(String sourcePath) async {
    List<PdfTextAnnotation> embeddedAnnotations;
    try {
      embeddedAnnotations = await _renderer.getTextAnnotations(sourcePath);
    } on Object {
      return;
    }
    if (!mounted || _pageCount <= 0 || embeddedAnnotations.isEmpty) return;
    final merged = Map<int, String>.of(_notes);
    var changed = false;
    for (final annotation in embeddedAnnotations) {
      if (annotation.pageIndex < 0 || annotation.pageIndex >= _pageCount) {
        continue;
      }
      final existing = merged[annotation.pageIndex];
      if (existing == null || existing.isEmpty) {
        merged[annotation.pageIndex] = annotation.contents;
        changed = true;
      } else if (!existing.contains(annotation.contents) &&
          !annotation.annotationId.startsWith('ReadVibe:')) {
        merged[annotation.pageIndex] = '$existing\n${annotation.contents}';
        changed = true;
      }
    }
    if (changed && mounted) {
      setState(() => _notes = merged);
    }
  }

  Future<void> _setWakelock(bool enabled) async {
    try {
      await ReaderWindowController.setKeepScreenOn(this, enabled);
    } on Object catch (error, stackTrace) {
      debugPrint(
        'Failed to ${enabled ? 'enable' : 'disable'} PDF wakelock: $error',
      );
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  /// Novel reader parity: a tap on the page toggles the chrome, and the bar
  /// hides itself shortly after opening so reading starts undistracted.
  void _scheduleChromeAutoHide() {
    _autoHideTimer?.cancel();
    _autoHideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        _setChromeVisible(false);
      }
    });
  }

  void _setChromeVisible(bool visible) {
    if (_chromeVisible == visible) return;
    setState(() => _chromeVisible = visible);
    unawaited(_windowController.showChrome(visible));
  }

  void _toggleChrome() {
    _autoHideTimer?.cancel();
    final visible = !_chromeVisible;
    _setChromeVisible(visible);
    if (visible) _scheduleChromeAutoHide();
  }

  Future<void> _savePage(int page) async {
    try {
      final progress = PdfReadingProgress(
        bookId: widget.book.id,
        pageIndex: page,
        pageCount: _pageCount,
        lastReadDate: DateTime.now(),
      );
      await _storage.savePdfProgress(progress);
    } on Object catch (error, stackTrace) {
      debugPrint('Failed to save PDF progress: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> _goToPage(int page, {bool animate = true}) async {
    final controller = _pageController;
    if (controller == null || _pageCount <= 0) return;
    final target = page.clamp(0, _pageCount - 1);
    _transformControllers[_currentPage]?.value = Matrix4.identity();
    unawaited(
      _ensurePageLoaded(
        target,
        _estimatedViewportWidthPx(),
        preloadNeighbors: true,
      ).catchError((Object _) => ''),
    );
    final shouldAnimate = animate && (target - _currentPage).abs() <= 1;
    if (shouldAnimate && controller.hasClients) {
      await controller.animateToPage(
        target,
        duration: AppMotion.normal,
        curve: AppMotion.standard,
      );
    } else if (controller.hasClients) {
      controller.jumpToPage(target);
    }
    if (mounted) setState(() => _sliderPage = null);
  }

  Future<void> _showPageJumpDialog() async {
    _autoHideTimer?.cancel();
    final controller = TextEditingController(text: '${_currentPage + 1}');
    final page = await showAppDialog<int>(
      context: context,
      colors: _overlayColors,
      builder: (dialogContext) => AppDialog(
        title: const Text('跳转页码'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.digitsOnly,
          ],
          decoration: InputDecoration(hintText: '1 - $_pageCount'),
          onSubmitted: (value) {
            final parsed = int.tryParse(value);
            if (parsed != null && parsed >= 1 && parsed <= _pageCount) {
              Navigator.of(dialogContext).pop(parsed - 1);
            }
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final parsed = int.tryParse(controller.text);
              if (parsed != null && parsed >= 1 && parsed <= _pageCount) {
                Navigator.of(dialogContext).pop(parsed - 1);
              }
            },
            child: const Text('跳转'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (page != null && mounted) await _goToPage(page);
    if (mounted && _chromeVisible) _scheduleChromeAutoHide();
  }

  Future<void> _toggleBookmark() async {
    if (_savingBookmark) return;
    _autoHideTimer?.cancel();
    _savingBookmark = true;
    final previous = Set<int>.of(_bookmarks);
    final added = !_bookmarks.contains(_currentPage);
    setState(() {
      if (added) {
        _bookmarks.add(_currentPage);
      } else {
        _bookmarks.remove(_currentPage);
      }
    });
    try {
      await _storage.savePdfBookmarks(
        widget.book.id,
        Set<int>.of(_bookmarks),
        _pageCount,
      );
      if (mounted) {
        AppToast.show(
          context,
          added ? '已添加书签' : '已删除书签',
          tone: added ? AppToastTone.success : AppToastTone.info,
          icon: added
              ? Icons.bookmark_rounded
              : Icons.bookmark_remove_outlined,
          bottomOffset: _chromeVisible ? 84.0 : 0.0,
          colors: _overlayColors,
        );
      }
    } on Object catch (error) {
      debugPrint('PDF bookmark save failed: $error');
      if (mounted) {
        setState(() => _bookmarks = previous);
        AppToast.error(
          context,
          '书签保存失败，请重试',
          bottomOffset: _chromeVisible ? 84.0 : 0.0,
          colors: _overlayColors,
        );
      }
    } finally {
      _savingBookmark = false;
      if (mounted && _chromeVisible) _scheduleChromeAutoHide();
    }
  }

  Future<void> _showBookmarks() async {
    _autoHideTimer?.cancel();
    final colors = _overlayColors;
    int? selectedPage;
    await showAppSheet<void>(
      context: context,
      colors: colors,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: DraggableScrollableSheet(
          initialChildSize: 0.75,
          maxChildSize: 0.95,
          minChildSize: 0.35,
          builder: (_, scrollController) => StatefulBuilder(
            builder: (_, setSheetState) {
              final pageMarks = (_bookmarks.toList()..sort())
                  .map(
                    (page) => ReaderBookmark(
                      id: 'pdf:$page',
                      chapterIndex: page,
                      chapterTitle: '第 ${page + 1} 页',
                      paragraphIndex: 0,
                      characterOffset: 0,
                      excerpt: '',
                      note: '',
                      chapterProgress: _pageCount <= 1
                          ? 0
                          : page / (_pageCount - 1),
                      createdAt: DateTime.now(),
                    ),
                  )
                  .toList(growable: false);
              return ReaderNotesHubSheet(
                bookTitle: widget.book.title,
                author: widget.book.author,
                isPdf: true,
                notes: _richNotes,
                bookmarks: pageMarks,
                colors: colors,
                scrollController: scrollController,
                onSelectNote: (note) {
                  selectedPage = note.chapterIndex;
                  Navigator.of(sheetContext).pop();
                },
                onEditNote: (note) async {
                  await _editPageNoteFor(note.chapterIndex, existing: note);
                  if (sheetContext.mounted) setSheetState(() {});
                },
                onDeleteNote: (note) {
                  unawaited(
                    _deleteRichNote(note).then((_) {
                      if (sheetContext.mounted) setSheetState(() {});
                    }),
                  );
                  setSheetState(() {});
                },
              onSelectBookmark: (bookmark) {
                selectedPage = bookmark.chapterIndex;
                Navigator.of(sheetContext).pop();
              },
              onDeleteBookmark: (bookmark) {
                final updated = Set<int>.of(_bookmarks)
                  ..remove(bookmark.chapterIndex);
                setState(() => _bookmarks = updated);
                unawaited(
                  _storage.savePdfBookmarks(
                    widget.book.id,
                    updated,
                    _pageCount,
                  ),
                );
                setSheetState(() {});
              },
              onAddNoteFromHub: () async {
                await _editPageNoteFor(_currentPage);
                setSheetState(() {});
              },
            );
          },
        ),
        ),
      ),
    );
    if (selectedPage != null && mounted) await _goToPage(selectedPage!);
    if (mounted && _chromeVisible) _scheduleChromeAutoHide();
  }

  Future<void> _editPageNote() async {
    ReaderNote? existing;
    for (final note in _richNotes) {
      if (note.chapterIndex == _currentPage) {
        existing = note;
        break;
      }
    }
    await _editPageNoteFor(_currentPage, existing: existing);
  }

  Future<void> _editPageNoteFor(
    int pageIndex, {
    ReaderNote? existing,
    String? initialQuote,
  }) async {
    if (_savingNote) return;
    _autoHideTimer?.cancel();
    final draft = await showReaderNoteComposerSheet(
      context: context,
      colors: _overlayColors,
      title: existing != null ? '编辑第 ${pageIndex + 1} 页笔记' : '添加第 ${pageIndex + 1} 页笔记',
      locationLabel: '第 ${pageIndex + 1} 页 · 共 $_pageCount 页',
      initialQuote: existing?.quote ?? (initialQuote ?? ''),
      initialContent: existing?.content ?? '',
      initialColor: existing?.color ?? NoteColor.amber,
      initialStyle: existing?.style ?? NoteStyle.highlight,
      initialCategory: existing?.category ?? NoteCategory.thought,
      initialTags: existing?.tags ?? const <String>[],
      allowStyleSelection: false,
      allowEditQuote: true,
      allowDelete: existing != null,
    );
    if (draft == null || !mounted) return;
    _savingNote = true;
    try {
      final nextRich = List<ReaderNote>.of(_richNotes);
      if (draft.deleted && existing != null) {
        nextRich.removeWhere((n) => n.id == existing.id);
      } else if (existing != null) {
        final idx = nextRich.indexWhere((n) => n.id == existing.id);
        if (idx >= 0) {
          nextRich[idx] = nextRich[idx].copyWith(
            quote: draft.quote,
            content: draft.content,
            color: draft.color,
            category: draft.category,
            tags: draft.tags,
            updatedAt: DateTime.now(),
          );
        }
      } else {
        final now = DateTime.now();
        nextRich.add(
          ReaderNote(
            id: 'pdf:${widget.book.id}:$pageIndex:${now.microsecondsSinceEpoch}',
            bookId: widget.book.id,
            chapterIndex: pageIndex,
            chapterTitle: '第 ${pageIndex + 1} 页',
            paragraphIndex: -1,
            quote: draft.quote,
            content: draft.content,
            color: draft.color,
            style: draft.style,
            category: draft.category,
            tags: draft.tags,
            chapterProgress: _pageCount <= 1 ? 0 : pageIndex / (_pageCount - 1),
            isPdf: true,
            createdAt: now,
            updatedAt: now,
          ),
        );
      }
      await _commitPdfRichNotes(nextRich, syncPageIndex: pageIndex);
    } finally {
      _savingNote = false;
    }
    if (mounted && _chromeVisible) _scheduleChromeAutoHide();
  }

  Future<void> _deleteRichNote(ReaderNote note) async {
    final nextRich = _richNotes.where((n) => n.id != note.id).toList();
    await _commitPdfRichNotes(nextRich, syncPageIndex: note.chapterIndex);
  }

  Future<void> _commitPdfRichNotes(
    List<ReaderNote> nextRich, {
    required int syncPageIndex,
  }) async {
    final previousRich = _richNotes;
    final previousLegacy = _notes;
    final sorted = sortedReaderNotes(nextRich);
    final nextLegacy = Map<int, String>.of(_notes);
    final pageNotes = sorted
        .where((n) => n.chapterIndex == syncPageIndex)
        .map((n) => n.hasContent ? n.content : n.quote)
        .where((s) => s.trim().isNotEmpty)
        .toList();
    final combinedSummary = pageNotes.join('\n');
    if (combinedSummary.isEmpty) {
      nextLegacy.remove(syncPageIndex);
    } else {
      nextLegacy[syncPageIndex] = combinedSummary;
    }
    if (mounted) {
      setState(() {
        _richNotes = sorted;
        _notes = nextLegacy;
      });
    }
    try {
      await Future.wait([
        _storage.saveNotes(widget.book.id, sorted),
        _storage.savePdfNotes(widget.book.id, nextLegacy, _pageCount),
      ]);
    } on Object catch (error) {
      debugPrint('PDF note save failed: $error');
      if (mounted) {
        setState(() {
          _richNotes = previousRich;
          _notes = previousLegacy;
        });
        AppToast.error(
          context,
          '笔记保存失败，请重试',
          bottomOffset: _chromeVisible ? 84.0 : 0.0,
          colors: _overlayColors,
        );
      }
      return;
    }
    final sourcePath = _sourcePath;
    if (sourcePath != null) {
      try {
        await _renderer.syncTextNote(
          filePath: sourcePath,
          pageIndex: syncPageIndex,
          noteId: 'ReadVibe:${widget.book.id}:$syncPageIndex',
          contents: combinedSummary,
        );
        _invalidateRenderedPages();
        if (mounted) {
          setState(() {});
          if (_pageCount > 0) {
            unawaited(
              _ensurePageLoaded(
                _currentPage,
                _estimatedViewportWidthPx(),
                preloadNeighbors: true,
              ).catchError((Object _) => ''),
            );
          }
        }
      } on Object catch (error, stackTrace) {
        debugPrint('Failed to embed PDF text annotation: $error');
        debugPrintStack(stackTrace: stackTrace);
      }
    }
  }

  Future<List<PdfTextSearchResult>> _searchPdf(String query) async {
    final sourcePath = _sourcePath;
    if (sourcePath == null) return const <PdfTextSearchResult>[];
    return _renderer.searchText(filePath: sourcePath, query: query);
  }

  Future<List<PdfTextSearchResult>> _searchPdfWithOcr(String rawQuery) async {
    final serial = ++_searchSerial;
    final sourcePath = _sourcePath;
    final query = _normalizeOcrText(rawQuery).toLowerCase();
    if (sourcePath == null || query.isEmpty) {
      return const <PdfTextSearchResult>[];
    }
    final results = <PdfTextSearchResult>[];
    for (var pageIndex = 0; pageIndex < _pageCount; pageIndex++) {
      if (!mounted || serial != _searchSerial) return const [];
      final source = await _renderer.recognizePageText(
        filePath: sourcePath,
        pageIndex: pageIndex,
      );
      if (!mounted || serial != _searchSerial) return const [];
      final normalized = _normalizeOcrText(source);
      final folded = normalized.toLowerCase();
      final searchable = folded.length == normalized.length
          ? folded
          : normalized;
      final needle = folded.length == normalized.length
          ? query
          : _normalizeOcrText(rawQuery);
      var offset = searchable.indexOf(needle);
      while (offset >= 0 && results.length < maxDocumentSearchResults) {
        final end = offset + needle.length;
        final snippetStart = math.max(0, offset - 30);
        final snippetEnd = math.min(normalized.length, end + 48);
        final leading = snippetStart > 0;
        final trailing = snippetEnd < normalized.length;
        final snippet =
            '${leading ? '…' : ''}${normalized.substring(snippetStart, snippetEnd)}${trailing ? '…' : ''}';
        final matchStart = (leading ? 1 : 0) + offset - snippetStart;
        results.add(
          PdfTextSearchResult(
            pageIndex: pageIndex,
            isOcr: true,
            snippet: snippet,
            matchedText: normalized.substring(offset, end),
            snippetMatchStart: matchStart,
            snippetMatchEnd: matchStart + end - offset,
          ),
        );
        offset = searchable.indexOf(needle, end);
      }
      if (results.length >= maxDocumentSearchResults) break;
    }
    return results;
  }

  String _normalizeOcrText(String value) => value
      .replaceAll(
        RegExp(
          r'[\u0009-\u000d\u0020\u0085\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\ufeff]+',
        ),
        ' ',
      )
      .trim();

  Future<void> _showPdfSearch({bool useOcr = false}) async {
    _autoHideTimer?.cancel();
    final colors = _overlayColors;
    final selected = await showAppSheet<PdfTextSearchResult>(
      context: context,
      colors: _overlayColors,
      builder: (sheetContext) => AnimatedPadding(
        duration: AppMotion.normal,
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: FractionallySizedBox(
          heightFactor: 0.88,
          child: BookSearchSheet<PdfTextSearchResult>(
            colors: colors,
            onSearch: useOcr ? _searchPdfWithOcr : _searchPdf,
            onSelect: (result) =>
                Navigator.of(sheetContext).pop<PdfTextSearchResult>(result),
          ),
        ),
      ),
    );
    _searchSerial++;
    if (selected != null && mounted) await _goToPage(selected.pageIndex);
    if (mounted && _chromeVisible) _scheduleChromeAutoHide();
  }

  /// Opens the current page's text for selection.
  ///
  /// The embedded layer is tried first because it is exact and instant. Only a
  /// page without one falls back to recognition, so a born-digital PDF never
  /// pays for OCR just to let the reader copy a sentence.
  Future<void> _showCurrentPageText({bool forceOcr = false}) async {
    final sourcePath = _sourcePath;
    if (sourcePath == null) return;
    _autoHideTimer?.cancel();
    final pageIndex = _currentPage;
    var text = '';
    var source = PdfPageTextSource.textLayer;
    if (!forceOcr) {
      try {
        text = await _renderer.extractPageText(
          filePath: sourcePath,
          pageIndex: pageIndex,
        );
      } on Object catch (error, stackTrace) {
        debugPrint('Failed to read the PDF page text layer: $error');
        debugPrintStack(stackTrace: stackTrace);
      }
    }
    if (!mounted) return;
    if (text.trim().isEmpty) {
      source = PdfPageTextSource.ocr;
      try {
        text = await _renderer.recognizePageText(
          filePath: sourcePath,
          pageIndex: pageIndex,
        );
      } on Object catch (error, stackTrace) {
        debugPrint('Failed to OCR PDF page: $error');
        debugPrintStack(stackTrace: stackTrace);
      }
    }
    if (!mounted) return;
    final colors = _overlayColors;
    await showAppSheet<void>(
      context: context,
      colors: colors,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: DraggableScrollableSheet(
          initialChildSize: 0.75,
          maxChildSize: 0.95,
          minChildSize: 0.35,
          builder: (_, scrollController) => PdfPageTextSheet(
            pageNumber: pageIndex + 1,
            text: text,
            source: source,
            colors: colors,
            scrollController: scrollController,
            onAddNote: (selectedQuote) =>
                _editPageNoteFor(pageIndex, initialQuote: selectedQuote),
          ),
        ),
      ),
    );
    if (mounted && _chromeVisible) _scheduleChromeAutoHide();
  }

  Future<void> _showDisplayThemeSheet() async {
    _autoHideTimer?.cancel();
    final selected = await showAppSheet<PdfDisplayTheme>(
      context: context,
      colors: _overlayColors,
      builder: (sheetContext) => AppActionSheet(
        colors: _overlayColors,
        title: 'PDF 显示主题',
        subtitle: 'PDF 是固定版式；字号由原文件决定，可用双指缩放阅读。',
        children: [
          for (final theme in PdfDisplayTheme.values)
            ListTile(
              leading: Icon(
                theme == _displayTheme
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: theme == _displayTheme
                    ? _overlayColors.accent
                    : _overlayColors.secondary,
              ),
              title: Text(theme.label),
              onTap: () => Navigator.pop(sheetContext, theme),
            ),
        ],
      ),
    );
    if (selected != null && selected != _displayTheme && mounted) {
      try {
        await _storage.savePdfDisplayTheme(widget.book.id, selected);
        if (mounted) setState(() => _displayTheme = selected);
      } on Object catch (error) {
        debugPrint('PDF theme save failed: $error');
        if (mounted) {
          AppToast.error(context, '主题保存失败，请重试', colors: _overlayColors);
        }
      }
    }
    if (mounted && _chromeVisible) _scheduleChromeAutoHide();
  }

  Future<void> _showPdfOutline() async {
    final sourcePath = _sourcePath;
    if (sourcePath == null) return;
    _autoHideTimer?.cancel();
    final colors = _overlayColors;
    final outline = _renderer.getOutline(sourcePath);
    final selected = await showAppSheet<int>(
      context: context,
      colors: colors,
      builder: (sheetContext) => AppSheetSurface(
        colors: colors,
        child: SafeArea(
          top: false,
          bottom: false,
          child: FractionallySizedBox(
            heightFactor: 0.75,
            child: Column(
              children: [
                const AppSheetHeader(title: 'PDF 大纲'),
                const Divider(),
                Expanded(
                  child: FutureBuilder<List<PdfOutlineEntry>>(
                    future: outline,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return Center(
                          child: Text(
                            '无法读取 PDF 大纲',
                            style: TextStyle(color: colors.secondary),
                          ),
                        );
                      }
                      final entries = snapshot.data;
                      if (entries == null) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (entries.isEmpty) {
                        return Center(
                          child: Text(
                            '这份 PDF 没有可用大纲',
                            style: TextStyle(color: colors.secondary),
                          ),
                        );
                      }
                      return ListView.builder(
                        padding: EdgeInsets.only(
                          bottom: MediaQuery.paddingOf(sheetContext).bottom,
                        ),
                        itemCount: entries.length,
                        itemBuilder: (context, index) {
                          final entry = entries[index];
                          return ListTile(
                            contentPadding: EdgeInsets.only(
                              left: 20 + entry.depth.clamp(0, 8) * 14,
                              right: 16,
                            ),
                            title: Text(
                              entry.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: Text(
                              '${entry.pageIndex + 1}',
                              style: TextStyle(color: colors.secondary),
                            ),
                            onTap: () =>
                                Navigator.of(sheetContext).pop(entry.pageIndex),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (selected != null && mounted) await _goToPage(selected);
    if (mounted && _chromeVisible) _scheduleChromeAutoHide();
  }

  Future<void> _deleteUnavailablePdf() async {
    if (_deleting) return;
    final confirmed = await showAppDialog<bool>(
      context: context,
      colors: _overlayColors,
      builder: (dialogContext) => AppDialog(
        title: const Text('删除这本 PDF？'),
        content: Text('「${widget.book.title}」的源文件已经丢失或无法渲染。可以从书架中移除它。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          AppDestructiveButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    try {
      await _storage.deleteBook(widget.book.id);
      if (mounted) Navigator.of(context).pop();
    } on Object catch (error) {
      debugPrint('PDF deletion failed: $error');
      if (mounted) {
        setState(() => _deleting = false);
        AppToast.error(context, '删除失败，请重试', colors: _overlayColors);
      }
    }
  }

  int _normalizeRenderWidth(int widthPx) =>
      ((widthPx.clamp(480, 4096)) / 120).round() * 120;

  int _estimatedViewportWidthPx() {
    final mq = MediaQuery.maybeOf(context);
    if (mq != null && mq.size.width.isFinite && mq.size.width > 0) {
      return _normalizeRenderWidth((mq.size.width * mq.devicePixelRatio).round());
    }
    final view = View.maybeOf(context);
    if (view != null && view.physicalSize.width > 0) {
      return _normalizeRenderWidth(view.physicalSize.width.round());
    }
    return 1440;
  }

  void _warmPageImage(String path) {
    if (!mounted) return;
    final stream = FileImage(File(path)).resolve(
      createLocalImageConfiguration(context),
    );
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (_, synchronousCall) {
        stream.removeListener(listener);
        if (!synchronousCall && mounted) {
          MotionService.holdFor(const Duration(milliseconds: 240));
          setState(() {});
          WidgetsBinding.instance.scheduleFrame();
        }
      },
      onError: (_, _) {
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);
  }

  Future<String> _ensurePageLoaded(
    int pageIndex,
    int widthPx, {
    bool preloadNeighbors = false,
  }) {
    final sourcePath = _sourcePath;
    if (sourcePath == null) {
      return Future<String>.error(const FormatException('PDF 文件路径无效'));
    }
    if (pageIndex < 0 || pageIndex >= _pageCount) {
      return Future<String>.value('');
    }
    final normalizedWidth = _normalizeRenderWidth(widthPx);
    final key = '$pageIndex:$normalizedWidth';
    final generation = _cacheGeneration;
    final ready = _readyPagePaths.remove(key);
    if (ready != null) {
      _readyPagePaths[key] = ready;
      if (preloadNeighbors) {
        _preloadNeighbors(pageIndex, normalizedWidth);
      }
      return Future<String>.value(ready);
    }
    final existing = _renderTasks.remove(key);
    if (existing != null) {
      _renderTasks[key] = existing;
      if (preloadNeighbors) {
        unawaited(
          existing.then(
            (_) {
              if (mounted && generation == _cacheGeneration) {
                _preloadNeighbors(pageIndex, normalizedWidth);
              }
            },
            onError: (Object _) {},
          ),
        );
      }
      return existing;
    }

    _pageErrors.remove(key);
    late final Future<String> task;
    task = () async {
      try {
        final path = await _renderer.renderPage(
          filePath: sourcePath,
          pageIndex: pageIndex,
          widthPx: normalizedWidth,
        );
        if (!mounted || generation != _cacheGeneration) return path;
        _readyPagePaths.remove(key);
        _readyPagePaths[key] = path;
        while (_readyPagePaths.length > 18) {
          _readyPagePaths.remove(_readyPagePaths.keys.first);
        }
        _warmPageImage(path);
        MotionService.holdFor(const Duration(milliseconds: 240));
        setState(() {});
        WidgetsBinding.instance.scheduleFrame();
        if (preloadNeighbors) {
          _preloadNeighbors(pageIndex, normalizedWidth);
        }
        return path;
      } on Object catch (error) {
        if (mounted && generation == _cacheGeneration) {
          _pageErrors[key] = error;
          setState(() {});
          WidgetsBinding.instance.scheduleFrame();
        }
        rethrow;
      } finally {
        if (identical(_renderTasks[key], task)) {
          _renderTasks.remove(key);
        }
      }
    }();
    _renderTasks[key] = task;
    while (_renderTasks.length > 18) {
      _renderTasks.remove(_renderTasks.keys.first);
    }
    return task;
  }

  void _preloadNeighbors(int pageIndex, int normalizedWidth) {
    if (!mounted || _pageCount <= 1) return;
    final next = pageIndex + 1;
    final prev = pageIndex - 1;
    Future<void> chain = Future<void>.value();
    if (next < _pageCount) {
      chain = chain.then(
        (_) => _ensurePageLoaded(
          next,
          normalizedWidth,
        ).then<void>((_) {}, onError: (Object _) {}),
      );
    }
    if (prev >= 0) {
      unawaited(
        chain.then(
          (_) => _ensurePageLoaded(
            prev,
            normalizedWidth,
          ).then<void>((_) {}, onError: (Object _) {}),
        ),
      );
    }
  }

  void _invalidateRenderedPages() {
    for (final path in _readyPagePaths.values) {
      unawaited(FileImage(File(path)).evict());
    }
    _cacheGeneration++;
    _readyPagePaths.clear();
    _pageErrors.clear();
    _renderTasks.clear();
  }

  /// Per-page zoom tracking. While a page is zoomed in, horizontal drags must
  /// pan the image instead of turning the page, so the PageView's scroll is
  /// locked for exactly that page.
  TransformationController _transformControllerFor(int pageIndex) {
    final existing = _transformControllers[pageIndex];
    if (existing != null) return existing;
    final controller = TransformationController();
    controller.addListener(() {
      final zoomed = controller.value.getMaxScaleOnAxis() > 1.01;
      if (zoomed == _zoomedPages.contains(pageIndex)) return;
      setState(() {
        if (zoomed) {
          _zoomedPages.add(pageIndex);
        } else {
          _zoomedPages.remove(pageIndex);
        }
      });
    });
    _transformControllers[pageIndex] = controller;
    while (_transformControllers.length > 9) {
      final oldest = _transformControllers.keys.first;
      if (oldest == pageIndex) break;
      _transformControllers.remove(oldest)?.dispose();
      _zoomedPages.remove(oldest);
    }
    return controller;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchSerial++;
    _autoHideTimer?.cancel();
    if (_ready && _fatalError == null && _pageCount > 0) {
      unawaited(_savePage(_currentPage));
    }
    unawaited(_setWakelock(false));
    if (widget.book.isPrivate) {
      unawaited(ReaderWindowController.setSecure(this, false));
    }
    _cacheGeneration++;
    _readyPagePaths.clear();
    _pageErrors.clear();
    _renderTasks.clear();
    for (final controller in _transformControllers.values) {
      controller.dispose();
    }
    _transformControllers.clear();
    _pageController?.dispose();
    unawaited(_windowController.showChrome(true));
    _windowController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    unawaited(_setWakelock(resumed));
    if (!resumed) {
      _autoHideTimer?.cancel();
      if (_ready && _fatalError == null) unawaited(_savePage(_currentPage));
    } else if (_chromeVisible && ModalRoute.of(context)?.isCurrent == true) {
      _scheduleChromeAutoHide();
    }
  }

  Future<void> _retryPage(int pageIndex) async {
    if (_retryingPage || _sourcePath == null) return;
    setState(() => _retryingPage = true);
    try {
      await _renderer.clearFileCache(_sourcePath!);
      _invalidateRenderedPages();
      if (mounted && _pageCount > 0) {
        unawaited(
          _ensurePageLoaded(
            pageIndex,
            _estimatedViewportWidthPx(),
            preloadNeighbors: pageIndex == _currentPage,
          ).catchError((Object _) => ''),
        );
      }
    } on Object catch (error) {
      debugPrint('PDF render retry failed: $error');
      if (mounted) {
        AppToast.error(context, '页面缓存无法重建，请稍后重试', colors: _overlayColors);
      }
    } finally {
      if (mounted) setState(() => _retryingPage = false);
    }
  }

  Color get _pdfPageBackground => switch (_displayTheme) {
    PdfDisplayTheme.original => const Color(0xFF111111),
    PdfDisplayTheme.paper => const Color(0xFFB8AD94),
    PdfDisplayTheme.dark => const Color(0xFF080808),
  };

  Widget _applyPdfDisplayTheme(Widget child) {
    final matrix = switch (_displayTheme) {
      PdfDisplayTheme.original => null,
      PdfDisplayTheme.paper => const <double>[
        0.86,
        0.10,
        0.02,
        0,
        12,
        0.05,
        0.82,
        0.05,
        0,
        8,
        0.02,
        0.08,
        0.72,
        0,
        0,
        0,
        0,
        0,
        1,
        0,
      ],
      PdfDisplayTheme.dark => const <double>[
        -0.86,
        0,
        0,
        0,
        232,
        0,
        -0.86,
        0,
        0,
        232,
        0,
        0,
        -0.86,
        0,
        232,
        0,
        0,
        0,
        1,
        0,
      ],
    };
    return matrix == null
        ? child
        : ColorFiltered(colorFilter: ColorFilter.matrix(matrix), child: child);
  }

  @override
  Widget build(BuildContext context) {
    final controller = _pageController;
    final darkStatusIcons =
        !_chromeVisible && _displayTheme == PdfDisplayTheme.paper;
    final overlayStyle =
        (darkStatusIcons
                ? SystemUiOverlayStyle.dark
                : SystemUiOverlayStyle.light)
            .copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: Colors.transparent,
              systemNavigationBarDividerColor: Colors.transparent,
            );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: Scaffold(
        backgroundColor: const Color(0xFF111111),
        resizeToAvoidBottomInset: false,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggleChrome,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (!_ready || controller == null)
                const Center(child: CircularProgressIndicator())
              else if (_fatalError != null)
                _buildError(_fatalError!, allowDelete: true)
              else if (_pageCount <= 0 || _sourcePath == null)
                _buildError('PDF 文件数据不完整', allowDelete: true)
              else
                PageView.builder(
                  controller: controller,
                  itemCount: _pageCount,
                  physics: _zoomedPages.contains(_currentPage)
                      ? const NeverScrollableScrollPhysics()
                      : null,
                  onPageChanged: (page) {
                    setState(() => _currentPage = page);
                    unawaited(_savePage(page));
                    unawaited(
                      _ensurePageLoaded(
                        page,
                        _estimatedViewportWidthPx(),
                        preloadNeighbors: true,
                      ).catchError((Object _) => ''),
                    );
                  },
                  itemBuilder: (context, pageIndex) => LayoutBuilder(
                    builder: (context, constraints) {
                      if (!constraints.maxWidth.isFinite ||
                          constraints.maxWidth <= 0) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final normalizedWidth = _normalizeRenderWidth(
                        (constraints.maxWidth *
                                MediaQuery.devicePixelRatioOf(context))
                            .round(),
                      );
                      final key = '$pageIndex:$normalizedWidth';
                      final readyPath = _readyPagePaths[key];
                      final pageError = _pageErrors[key];
                      if (readyPath == null &&
                          pageError == null &&
                          !_renderTasks.containsKey(key)) {
                        unawaited(
                          _ensurePageLoaded(
                            pageIndex,
                            normalizedWidth,
                            preloadNeighbors: pageIndex == _currentPage,
                          ).catchError((Object _) => ''),
                        );
                      }
                      if (pageError != null) {
                        return _buildError(
                          '第 ${pageIndex + 1} 页无法渲染',
                          allowDelete: true,
                          onRetry: () => _retryPage(pageIndex),
                        );
                      }
                      if (readyPath == null) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      return AnimatedContainer(
                        duration: AppMotion.normal,
                        curve: AppMotion.standard,
                        color: _pdfPageBackground,
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          child: InteractiveViewer(
                            transformationController: _transformControllerFor(
                              pageIndex,
                            ),
                            minScale: 1,
                            maxScale: 5,
                            boundaryMargin: const EdgeInsets.all(80),
                            child: Center(
                              child: Image.file(
                                File(readyPath),
                                key: ValueKey<String>(
                                  '$key:$_cacheGeneration',
                                ),
                                gaplessPlayback: true,
                                fit: BoxFit.contain,
                                filterQuality: FilterQuality.high,
                                frameBuilder: (
                                  context,
                                  child,
                                  frame,
                                  wasSynchronouslyLoaded,
                                ) {
                                  if (wasSynchronouslyLoaded || frame != null) {
                                    return _applyPdfDisplayTheme(child);
                                  }
                                  return const Center(
                                    child: CircularProgressIndicator(),
                                  );
                                },
                                errorBuilder: (_, _, _) => _buildError(
                                  '页面图像读取失败',
                                  onRetry: () => _retryPage(pageIndex),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),

              // ── Top chrome ────────────────────────────────
              Positioned(top: 0, left: 0, right: 0, child: _buildTopBar()),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _buildBottomBar(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    final displayPage = (_sliderPage ?? _currentPage).clamp(
      0,
      math.max(0, _pageCount - 1),
    );
    return IgnorePointer(
      ignoring: !_chromeVisible,
      child: AnimatedSlide(
        offset: _chromeVisible ? Offset.zero : const Offset(0, -1),
        duration: AppMotion.menu,
        curve: AppMotion.sheetCurve,
        child: AnimatedOpacity(
          opacity: _chromeVisible ? 1.0 : 0.0,
          duration: AppMotion.menu,
          curve: AppMotion.gentle,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.85),
                    Colors.black.withValues(alpha: 0.70),
                  ],
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: Row(
                  children: [
                    IconButton(
                      tooltip: '返回',
                      onPressed: () async {
                        if (_ready && _fatalError == null && _pageCount > 0) {
                          await _savePage(_currentPage);
                        }
                        if (mounted) Navigator.of(context).maybePop();
                      },
                      icon: const Icon(
                        Icons.arrow_back_ios,
                        color: Colors.white,
                      ),
                    ),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.book.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                          AnimatedRollingText(
                            _pageCount > 0
                                ? '${displayPage + 1} / $_pageCount 页'
                                : 'PDF',
                            numericValue: _pageCount > 0 ? displayPage + 1 : null,
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.white.withValues(alpha: 0.68),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'PDF 大纲',
                      onPressed: _fatalError == null && _pageCount > 0
                          ? _showPdfOutline
                          : null,
                      icon: const Icon(Icons.toc_rounded, color: Colors.white),
                    ),
                    IconButton(
                      tooltip: '搜索 PDF',
                      onPressed: _fatalError == null && _pageCount > 0
                          ? _showPdfSearch
                          : null,
                      icon: const Icon(
                        Icons.search_rounded,
                        color: Colors.white,
                      ),
                    ),
                    AppPopupMenuButton<String>(
                      colors: _overlayColors,
                      tooltip: 'PDF 工具',
                      enabled: _fatalError == null && _pageCount > 0,
                      icon: const Icon(Icons.more_vert, color: Colors.white),
                      onSelected: (value) {
                        switch (value) {
                          case 'theme':
                            unawaited(_showDisplayThemeSheet());
                          case 'page-text':
                            unawaited(_showCurrentPageText());
                          case 'ocr-page':
                            unawaited(_showCurrentPageText(forceOcr: true));
                          case 'ocr-search':
                            unawaited(_showPdfSearch(useOcr: true));
                        }
                      },
                      entries: const [
                        AppMenuEntry(
                          value: 'theme',
                          label: '显示主题',
                          icon: Icons.brightness_6_outlined,
                        ),
                        AppMenuEntry(
                          value: 'page-text',
                          label: '选择本页文字',
                          icon: Icons.text_fields_rounded,
                        ),
                        AppMenuEntry(
                          value: 'ocr-page',
                          label: '识别当前页',
                          icon: Icons.document_scanner_outlined,
                        ),
                        AppMenuEntry(
                          value: 'ocr-search',
                          label: '扫描件全文搜索',
                          icon: Icons.manage_search_rounded,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomBar() {
    if (!_ready || _fatalError != null || _pageCount <= 0) {
      return const SizedBox.shrink();
    }
    final sliderPage = (_sliderPage ?? _currentPage).clamp(
      0,
      math.max(0, _pageCount - 1),
    );
    final hasBookmark = _bookmarks.contains(_currentPage);
    final hasPageNote = _richNotes.any((n) => n.chapterIndex == _currentPage);
    return IgnorePointer(
      ignoring: !_chromeVisible,
      child: AnimatedSlide(
        offset: _chromeVisible ? Offset.zero : const Offset(0, 1),
        duration: AppMotion.menu,
        curve: AppMotion.sheetCurve,
        child: AnimatedOpacity(
          opacity: _chromeVisible ? 1 : 0,
          duration: AppMotion.menu,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.68),
                    Colors.black.withValues(alpha: 0.90),
                  ],
                ),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                  child: Row(
                    children: [
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 38,
                          minHeight: 38,
                        ),
                        tooltip: '书签列表',
                        onPressed: _showBookmarks,
                        icon: const Icon(
                          Icons.bookmarks_outlined,
                          color: Colors.white70,
                        ),
                      ),
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 38,
                          minHeight: 38,
                        ),
                        tooltip: hasBookmark ? '取消书签' : '添加书签',
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          unawaited(_toggleBookmark());
                        },
                        icon: AnimatedPopIcon(
                          active: hasBookmark,
                          activeIcon: Icons.bookmark_rounded,
                          inactiveIcon: Icons.bookmark_border_rounded,
                          activeColor: Colors.amberAccent,
                          inactiveColor: Colors.white70,
                          size: 23,
                        ),
                      ),
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 38,
                          minHeight: 38,
                        ),
                        tooltip: hasPageNote ? '编辑本页笔记' : '添加本页笔记',
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          unawaited(_editPageNote());
                        },
                        icon: AnimatedPopIcon(
                          active: hasPageNote,
                          activeIcon: Icons.note_alt_rounded,
                          inactiveIcon: Icons.note_add_outlined,
                          activeColor: Colors.lightBlueAccent,
                          inactiveColor: Colors.white70,
                          size: 22,
                        ),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: AppScrubSlider(
                            value: sliderPage.toInt(),
                            min: 0,
                            max: math.max(0, _pageCount - 1),
                            enabled: _pageCount > 1,
                            colors: _overlayColors,
                            activeTrackColor: Colors.white,
                            inactiveTrackColor: Colors.white24,
                            thumbColor: Colors.white,
                            calloutSurfaceColor: const Color(0xFF1F1D1B),
                            calloutTextColor: Colors.white,
                            calloutSecondaryColor: Colors.white70,
                            calloutBorderColor:
                                Colors.white.withValues(alpha: 0.16),
                            onChangeStart: () => _autoHideTimer?.cancel(),
                            onChanged: (page) =>
                                setState(() => _sliderPage = page),
                            onChangeEnd: (page) async {
                              await _goToPage(page);
                              if (mounted && _chromeVisible) {
                                _scheduleChromeAutoHide();
                              }
                            },
                            calloutTitleBuilder: (page) =>
                                '第 ${page + 1} / $_pageCount 页',
                            calloutSubtitleBuilder: (page) {
                              final pct = _pageCount <= 1
                                  ? 100
                                  : ((page / (_pageCount - 1)) * 100).round();
                              return '阅读进度 $pct%';
                            },
                          ),
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          minimumSize: const Size(0, 36),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: _showPageJumpDialog,
                        child: AnimatedRollingText(
                          '${sliderPage + 1} / $_pageCount',
                          numericValue: sliderPage + 1,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildError(
    String message, {
    bool allowDelete = false,
    VoidCallback? onRetry,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.picture_as_pdf_outlined,
              color: Colors.white70,
              size: 48,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: AppSpacing.md),
              FilledButton.icon(
                onPressed: _retryingPage ? null : onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(_retryingPage ? '正在重新加载…' : '重新加载此页'),
              ),
            ],
            if (allowDelete) ...[
              const SizedBox(height: AppSpacing.lg),
              OutlinedButton.icon(
                onPressed: _deleting ? null : _deleteUnavailablePdf,
                icon: const Icon(Icons.delete_outline_rounded),
                label: Text(_deleting ? '正在删除…' : '从书架删除'),
                style: AppButtonStyles.outlinedOverride(
                  _overlayColors,
                  foregroundColor: Colors.white,
                  borderColor: Colors.white30,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
