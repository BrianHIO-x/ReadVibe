import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controllers/reader_window_controller.dart';
import '../models/book.dart';
import '../models/reader_bookmark.dart';
import '../models/reader_note.dart';
import '../models/reader_settings.dart';
import '../models/search_match.dart';
import '../repositories/reader_repositories.dart';
import '../services/motion_service.dart';
import '../services/pdf_renderer_service.dart';
import '../services/storage_service.dart';
import '../theme/app_button_styles.dart';
import '../theme/app_motion.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_micro_interactions.dart';
import '../widgets/app_popup_menu.dart';
import '../widgets/app_scrub_slider.dart';
import '../widgets/app_sheet.dart';
import '../widgets/app_toast.dart';
import '../widgets/book_search_sheet.dart';
import '../widgets/pdf_page_text_sheet.dart';
import '../widgets/reader_note_composer_sheet.dart';
import '../widgets/reader_notes_hub_sheet.dart';

class _PdfZoomTile {
  const _PdfZoomTile({
    required this.pageIndex,
    required this.path,
    required this.normalizedCrop,
    required this.generation,
  });

  final int pageIndex;
  final String path;
  final Rect normalizedCrop;
  final int generation;
}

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
    with WidgetsBindingObserver, TickerProviderStateMixin {
  final _windowController = ReaderWindowController();
  int _searchSerial = 0;
  bool _savingBookmark = false;
  bool _savingNote = false;
  bool _retryingPage = false;
  late final PdfReaderRepository _storage;
  late final PdfRendererGateway _renderer;
  final Map<String, Future<String>> _renderTasks = <String, Future<String>>{};
  final Map<String, String> _readyPagePaths = <String, String>{};
  final Map<int, String> _latestPagePaths = <int, String>{};
  final Map<int, double> _pageAspectRatios = <int, double>{};
  final Map<String, Object> _pageErrors = <String, Object>{};
  final Set<String> _autoHealedKeys = <String>{};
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
  ReaderThemeMode _appThemeMode = ReaderThemeMode.system;
  int? _sliderPage;
  String? _fatalError;
  Timer? _autoHideTimer;
  Future<List<PdfOutlineEntry>>? _outlineFuture;

  // Double-tap zoom spring & viewport high-DPI region tile state.
  late final AnimationController _zoomAnimController;
  Animation<Matrix4>? _zoomAnimation;
  TransformationController? _animatingTransformController;
  Offset _lastDoubleTapLocalPosition = Offset.zero;
  Timer? _zoomTileDebounce;
  int _zoomTileSerial = 0;
  _PdfZoomTile? _activeZoomTile;
  Size _lastPageViewportSize = Size.zero;

  static final RegExp _cjkLineWrapPattern = RegExp(
    r'([\u4e00-\u9fff\u3000-\u303f\uff00-\uffef])[ \t]*[\r\n]+[ \t]*([\u4e00-\u9fff\u3000-\u303f\uff00-\uffef])',
  );
  static final RegExp _ocrWhitespacePattern = RegExp(
    r'[\u0009-\u000d\u0020\u0085\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\ufeff]+',
  );

  ReaderThemeColors get _overlayColors => AppTheme.getReaderTheme(
    switch (_displayTheme) {
      PdfDisplayTheme.original => _appThemeMode,
      PdfDisplayTheme.paper => ReaderThemeMode.warm,
      PdfDisplayTheme.dark => ReaderThemeMode.dark,
      PdfDisplayTheme.black => ReaderThemeMode.black,
    },
    systemBrightness: MediaQuery.platformBrightnessOf(context),
  );

  int get _pageCount => _resolvedPageCount ?? widget.book.pageCount ?? 0;
  String? get _sourcePath => widget.book.sourcePath;
  double get _toastBottomOffset => _chromeVisible ? 124.0 : 0.0;

  @override
  void initState() {
    super.initState();
    _storage = widget.repository ?? StorageService();
    _renderer = widget.renderer ?? const PlatformPdfRendererGateway();
    _zoomAnimController =
        AnimationController(vsync: this, duration: AppMotion.normal)
          ..addListener(_tickZoomAnimation);
    _windowController.addListener(_onWindowMetricsChanged);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_windowController.initialize());
    unawaited(_setWakelock(true));
    if (widget.book.isPrivate) {
      unawaited(ReaderWindowController.setSecure(this, true));
    }
    _loadProgress();
  }

  void _onWindowMetricsChanged() {
    if (mounted) setState(() {});
  }

  void _tickZoomAnimation() {
    final controller = _animatingTransformController;
    final animation = _zoomAnimation;
    if (controller == null || animation == null) return;
    controller.value = animation.value;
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
      } on PdfPasswordRequiredException {
        if (!mounted) return;
        setState(() {
          _pageController = PageController();
          _fatalError = '这份 PDF 已加密，请先重新导入并输入密码';
          _ready = true;
        });
        return;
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
    var appThemeMode = ReaderThemeMode.system;
    try {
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
        _storage.getSettings(),
      ]);
      progress = values[0] as PdfReadingProgress?;
      bookmarks = values[1] as Set<int>;
      notes = values[2] as Map<int, String>;
      displayTheme = values[3] as PdfDisplayTheme;
      richNotes = values[4] as List<ReaderNote>;
      appThemeMode = (values[5] as ReaderSettings).theme;
    } on Object catch (error, stackTrace) {
      debugPrint('Failed to load PDF state: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
    final requestedPage = widget.initialPage ?? progress?.pageIndex ?? 0;
    final page = _pageCount > 0 ? requestedPage.clamp(0, _pageCount - 1) : 0;
    if (!mounted) return;
    final metrics = _estimatedViewportMetrics();
    setState(() {
      _currentPage = page;
      _bookmarks = bookmarks;
      _notes = notes;
      _richNotes = richNotes;
      _displayTheme = displayTheme;
      _appThemeMode = appThemeMode;
      _pageController = PageController(initialPage: page);
      _ready = true;
    });
    MotionService.holdFor(const Duration(milliseconds: 320));
    WidgetsBinding.instance.scheduleFrame();
    if (_pageCount > 0) {
      unawaited(
        _ensurePageLoaded(
          page,
          metrics.widthPx,
          maxHeightPx: metrics.maxHeightPx,
          preloadNeighbors: true,
        ).catchError((Object _, StackTrace _) => ''),
      );
    }
    _scheduleChromeAutoHide();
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
    final jumpDistance = (target - _currentPage).abs();
    _resetZoomForPage(_currentPage);
    if (jumpDistance > 2) {
      unawaited(_renderer.cancelPendingRenders());
    }
    final metrics = _estimatedViewportMetrics();
    unawaited(
      _ensurePageLoaded(
        target,
        metrics.widthPx,
        maxHeightPx: metrics.maxHeightPx,
        preloadNeighbors: true,
      ).catchError((Object _) => ''),
    );
    final shouldAnimate = animate && jumpDistance <= 1;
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
    String? errorText;
    final page = await showAppDialog<int>(
      context: context,
      colors: _overlayColors,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          void trySubmit() {
            final parsed = int.tryParse(controller.text.trim());
            if (parsed == null || parsed < 1 || parsed > _pageCount) {
              setDialogState(() => errorText = '请输入 1 至 $_pageCount 之间的页码');
              return;
            }
            Navigator.of(dialogContext).pop(parsed - 1);
          }

          return AppDialog(
            title: const Text('跳转页码'),
            content: TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.digitsOnly,
              ],
              decoration: InputDecoration(
                hintText: '1 - $_pageCount',
                errorText: errorText,
              ),
              onChanged: (_) {
                if (errorText != null) {
                  setDialogState(() => errorText = null);
                }
              },
              onSubmitted: (_) => trySubmit(),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('取消'),
              ),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: controller,
                builder: (_, value, _) => FilledButton(
                  onPressed: value.text.trim().isEmpty ? null : trySubmit,
                  child: const Text('跳转'),
                ),
              ),
            ],
          );
        },
      ),
    );
    controller.dispose();
    if (page != null && mounted) await _goToPage(page);
    if (mounted && _chromeVisible) _scheduleChromeAutoHide();
  }

  Future<void> _restorePdfBookmark(
    int pageIndex, {
    VoidCallback? onRestored,
  }) async {
    if (_bookmarks.contains(pageIndex)) return;
    final previous = Set<int>.of(_bookmarks);
    final updated = Set<int>.of(_bookmarks)..add(pageIndex);
    if (mounted) setState(() => _bookmarks = updated);
    onRestored?.call();
    try {
      await _storage.savePdfBookmarks(widget.book.id, updated, _pageCount);
      if (mounted) {
        AppToast.success(
          context,
          '已恢复书签',
          icon: Icons.bookmark_rounded,
          bottomOffset: _toastBottomOffset,
          colors: _overlayColors,
        );
      }
    } on Object catch (error) {
      debugPrint('PDF bookmark restore failed: $error');
      if (mounted) {
        setState(() => _bookmarks = previous);
        onRestored?.call();
        AppToast.error(
          context,
          '书签恢复失败，请重试',
          bottomOffset: _toastBottomOffset,
          colors: _overlayColors,
        );
      }
    }
  }

  Future<void> _toggleBookmark() async {
    if (_savingBookmark) return;
    _autoHideTimer?.cancel();
    _savingBookmark = true;
    final pageIndex = _currentPage;
    final previous = Set<int>.of(_bookmarks);
    final added = !_bookmarks.contains(pageIndex);
    setState(() {
      if (added) {
        _bookmarks.add(pageIndex);
      } else {
        _bookmarks.remove(pageIndex);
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
          actionLabel: added ? null : '撤销',
          onAction: added
              ? null
              : () => unawaited(_restorePdfBookmark(pageIndex)),
          bottomOffset: _toastBottomOffset,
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
          bottomOffset: _toastBottomOffset,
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
              void safeRefreshSheet() {
                if (sheetContext.mounted) setSheetState(() {});
              }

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
                          ? 1.0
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
                  await _editPageNoteFor(
                    note.chapterIndex,
                    existing: note,
                    onAfterMutation: safeRefreshSheet,
                  );
                  safeRefreshSheet();
                },
                onDeleteNote: (note) {
                  unawaited(
                    _deleteRichNote(
                      note,
                      onRestored: safeRefreshSheet,
                    ).whenComplete(safeRefreshSheet),
                  );
                  safeRefreshSheet();
                },
                onSelectBookmark: (bookmark) {
                  selectedPage = bookmark.chapterIndex;
                  Navigator.of(sheetContext).pop();
                },
                onDeleteBookmark: (bookmark) {
                  unawaited(
                    _deletePdfBookmarkFromHub(
                      bookmark.chapterIndex,
                      onChanged: safeRefreshSheet,
                    ),
                  );
                },
                onAddNoteFromHub: () async {
                  await _editPageNoteFor(
                    _currentPage,
                    onAfterMutation: safeRefreshSheet,
                  );
                  safeRefreshSheet();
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

  Future<void> _deletePdfBookmarkFromHub(
    int pageIndex, {
    VoidCallback? onChanged,
  }) async {
    final previous = Set<int>.of(_bookmarks);
    final updated = Set<int>.of(_bookmarks)..remove(pageIndex);
    if (mounted) setState(() => _bookmarks = updated);
    onChanged?.call();
    try {
      await _storage.savePdfBookmarks(widget.book.id, updated, _pageCount);
      if (mounted) {
        AppToast.info(
          context,
          '已删除第 ${pageIndex + 1} 页书签',
          icon: Icons.bookmark_remove_outlined,
          actionLabel: '撤销',
          onAction: () => unawaited(
            _restorePdfBookmark(pageIndex, onRestored: onChanged),
          ),
          colors: _overlayColors,
        );
      }
    } on Object catch (error) {
      debugPrint('PDF bookmark delete failed: $error');
      if (mounted) {
        setState(() => _bookmarks = previous);
        onChanged?.call();
        AppToast.error(context, '书签删除失败，请重试', colors: _overlayColors);
      }
    }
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
    VoidCallback? onAfterMutation,
  }) async {
    if (_savingNote) return;
    _autoHideTimer?.cancel();
    final draft = await showReaderNoteComposerSheet(
      context: context,
      colors: _overlayColors,
      title: existing != null
          ? '编辑第 ${pageIndex + 1} 页笔记'
          : '添加第 ${pageIndex + 1} 页笔记',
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
      final deletedNote = draft.deleted ? existing : null;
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
            chapterProgress: _pageCount <= 1
                ? 1.0
                : pageIndex / (_pageCount - 1),
            isPdf: true,
            createdAt: now,
            updatedAt: now,
          ),
        );
      }
      final saved = await _commitPdfRichNotes(
        nextRich,
        syncPageIndex: pageIndex,
      );
      if (saved && mounted) {
        if (deletedNote != null) {
          AppToast.info(
            context,
            '已删除笔记',
            icon: Icons.delete_outline_rounded,
            actionLabel: '撤销',
            onAction: () => unawaited(
              _restoreRichNote(deletedNote, onRestored: onAfterMutation),
            ),
            bottomOffset: _toastBottomOffset,
            colors: _overlayColors,
          );
        } else {
          AppToast.success(
            context,
            existing != null ? '已更新笔记' : '已保存笔记',
            icon: Icons.note_alt_rounded,
            bottomOffset: _toastBottomOffset,
            colors: _overlayColors,
          );
        }
      }
    } finally {
      _savingNote = false;
    }
    if (mounted && _chromeVisible) _scheduleChromeAutoHide();
  }

  Future<void> _deleteRichNote(
    ReaderNote note, {
    VoidCallback? onRestored,
  }) async {
    final nextRich = _richNotes.where((n) => n.id != note.id).toList();
    final saved = await _commitPdfRichNotes(
      nextRich,
      syncPageIndex: note.chapterIndex,
    );
    if (saved && mounted) {
      AppToast.info(
        context,
        '已删除笔记',
        icon: Icons.delete_outline_rounded,
        actionLabel: '撤销',
        onAction: () =>
            unawaited(_restoreRichNote(note, onRestored: onRestored)),
        colors: _overlayColors,
      );
    }
  }

  Future<void> _restoreRichNote(
    ReaderNote note, {
    VoidCallback? onRestored,
  }) async {
    if (_richNotes.any((n) => n.id == note.id)) return;
    final nextRich = List<ReaderNote>.of(_richNotes)..add(note);
    final saved = await _commitPdfRichNotes(
      nextRich,
      syncPageIndex: note.chapterIndex,
    );
    onRestored?.call();
    if (saved && mounted) {
      AppToast.success(
        context,
        '已恢复笔记',
        icon: Icons.note_alt_rounded,
        colors: _overlayColors,
      );
    }
  }

  Future<bool> _commitPdfRichNotes(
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
      return true;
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
          bottomOffset: _toastBottomOffset,
          colors: _overlayColors,
        );
      }
      return false;
    }
  }

  Future<List<PdfTextSearchResult>> _searchPdf(String query) async {
    final sourcePath = _sourcePath;
    if (sourcePath == null) return const <PdfTextSearchResult>[];
    unawaited(_renderer.cancelSearch());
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

  /// Joins CJK line wraps produced by OCR without inserting artificial spaces,
  /// then collapses remaining horizontal/vertical whitespace for clean search.
  String _normalizeOcrText(String value) {
    var current = value;
    while (true) {
      final joined = current.replaceAllMapped(
        _cjkLineWrapPattern,
        (match) => '${match[1]}${match[2]}',
      );
      if (joined == current) break;
      current = joined;
    }
    return current.replaceAll(_ocrWhitespacePattern, ' ').trim();
  }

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
    unawaited(_renderer.cancelSearch());
    if (selected != null && mounted) await _goToPage(selected.pageIndex);
    if (mounted && _chromeVisible) _scheduleChromeAutoHide();
  }

  Future<({String text, PdfPageTextSource source})> _loadPageTextForSheet(
    String sourcePath,
    int pageIndex, {
    required bool forceOcr,
  }) async {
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
    return (text: text, source: source);
  }

  /// Opens the current page's text sheet immediately with a loading indicator
  /// while embedded text extraction or on-device OCR runs asynchronously.
  Future<void> _showCurrentPageText({bool forceOcr = false}) async {
    final sourcePath = _sourcePath;
    if (sourcePath == null) return;
    _autoHideTimer?.cancel();
    final pageIndex = _currentPage;
    final colors = _overlayColors;
    final selectedQuote = await showAppSheet<String>(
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
            colors: colors,
            scrollController: scrollController,
            initialForceOcr: forceOcr,
            allowAddNote: true,
            loadText: ({required bool forceOcr}) => _loadPageTextForSheet(
              sourcePath,
              pageIndex,
              forceOcr: forceOcr,
            ),
          ),
        ),
      ),
    );
    if (selectedQuote != null && selectedQuote.trim().isNotEmpty && mounted) {
      await _editPageNoteFor(pageIndex, initialQuote: selectedQuote.trim());
    }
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
        subtitle: '支持双指或双击缩放局部高分渲染；深色与纯黑模式保留彩图色相。',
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
    final outline = _outlineFuture ??= _renderer.getOutline(sourcePath);
    final selected = await showAppSheet<int>(
      context: context,
      colors: colors,
      builder: (sheetContext) => AppSheetSurface(
        colors: colors,
        animateSize: false,
        child: SafeArea(
          top: false,
          bottom: false,
          child: FractionallySizedBox(
            heightFactor: 0.78,
            child: Column(
              children: [
                const AppSheetHeader(title: 'PDF 大纲'),
                Divider(height: 1, color: colors.border),
                Expanded(
                  child: FutureBuilder<List<PdfOutlineEntry>>(
                    future: outline,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        _outlineFuture = null;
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
                      var activeIndex = -1;
                      for (var i = 0; i < entries.length; i++) {
                        final p = entries[i].pageIndex;
                        if (p >= 0 && p <= _currentPage) {
                          activeIndex = i;
                        }
                      }
                      return AppScrollEdgeFade(
                        color: colors.headerBg,
                        fadeTop: true,
                        fadeBottom: true,
                        child: ListView.builder(
                          padding: EdgeInsets.only(
                            top: AppSpacing.xs,
                            bottom:
                                MediaQuery.paddingOf(sheetContext).bottom +
                                AppSpacing.md,
                          ),
                          itemCount: entries.length,
                          itemBuilder: (context, index) {
                            final entry = entries[index];
                            final hasTarget = entry.pageIndex >= 0;
                            final isCurrent = index == activeIndex;
                            return ListTile(
                              enabled: hasTarget,
                              selected: isCurrent,
                              selectedTileColor: colors.accent.withValues(
                                alpha: 0.08,
                              ),
                              contentPadding: EdgeInsets.only(
                                left: 20 + entry.depth.clamp(0, 8) * 14,
                                right: 16,
                              ),
                              title: Text(
                                entry.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: isCurrent || !hasTarget
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: isCurrent
                                      ? colors.accent
                                      : (hasTarget
                                            ? colors.text
                                            : colors.secondary),
                                ),
                              ),
                              trailing: hasTarget
                                  ? Text(
                                      '${entry.pageIndex + 1}',
                                      style: TextStyle(
                                        color: isCurrent
                                            ? colors.accent
                                            : colors.secondary,
                                        fontWeight: isCurrent
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                      ),
                                    )
                                  : null,
                              onTap: hasTarget
                                  ? () => Navigator.of(
                                      sheetContext,
                                    ).pop(entry.pageIndex)
                                  : null,
                            );
                          },
                        ),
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

  int _normalizeRenderDimension(int px, {int minPx = 480, int maxPx = 4096}) =>
      ((px.clamp(minPx, maxPx)) / 120).round() * 120;

  ({int widthPx, int maxHeightPx}) _estimatedViewportMetrics() {
    final mq = MediaQuery.maybeOf(context);
    if (mq != null &&
        mq.size.width.isFinite &&
        mq.size.width > 0 &&
        mq.size.height.isFinite &&
        mq.size.height > 0) {
      final dpr = mq.devicePixelRatio;
      final widthPx = _normalizeRenderDimension((mq.size.width * dpr).round());
      final maxHeightPx = _normalizeRenderDimension(
        (mq.size.height * dpr * 1.15).round(),
      );
      return (widthPx: widthPx, maxHeightPx: maxHeightPx);
    }
    final view = View.maybeOf(context);
    if (view != null &&
        view.physicalSize.width > 0 &&
        view.physicalSize.height > 0) {
      final widthPx = _normalizeRenderDimension(
        view.physicalSize.width.round(),
      );
      final maxHeightPx = _normalizeRenderDimension(
        (view.physicalSize.height * 1.15).round(),
      );
      return (widthPx: widthPx, maxHeightPx: maxHeightPx);
    }
    return (widthPx: 1440, maxHeightPx: 2640);
  }

  String _pageCacheKey(int pageIndex, int widthPx, int maxHeightPx) =>
      '$pageIndex:$widthPx:$maxHeightPx';

  void _warmPageImage(int pageIndex, String path) {
    if (!mounted) return;
    final stream = FileImage(File(path)).resolve(
      createLocalImageConfiguration(context),
    );
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (imageInfo, synchronousCall) {
        stream.removeListener(listener);
        final img = imageInfo.image;
        if (img.width > 0 && img.height > 0) {
          _pageAspectRatios[pageIndex] = img.width / img.height;
        }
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
    int? maxHeightPx,
    bool preloadNeighbors = false,
    bool prefetch = false,
  }) {
    final sourcePath = _sourcePath;
    if (sourcePath == null) {
      return Future<String>.error(const FormatException('PDF 文件路径无效'));
    }
    if (pageIndex < 0 || pageIndex >= _pageCount) {
      return Future<String>.value('');
    }
    final normalizedWidth = _normalizeRenderDimension(widthPx);
    final normalizedMaxHeight = _normalizeRenderDimension(
      maxHeightPx ?? (normalizedWidth * 2),
    );
    final key = _pageCacheKey(pageIndex, normalizedWidth, normalizedMaxHeight);
    final generation = _cacheGeneration;
    final ready = _readyPagePaths.remove(key);
    if (ready != null) {
      _readyPagePaths[key] = ready;
      if (preloadNeighbors) {
        _preloadNeighbors(pageIndex, normalizedWidth, normalizedMaxHeight);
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
                _preloadNeighbors(
                  pageIndex,
                  normalizedWidth,
                  normalizedMaxHeight,
                );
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
          maxHeightPx: normalizedMaxHeight,
          prefetch: prefetch,
        );
        if (!mounted || generation != _cacheGeneration) return path;
        _readyPagePaths.remove(key);
        _readyPagePaths[key] = path;
        _latestPagePaths[pageIndex] = path;
        while (_readyPagePaths.length > 18) {
          final evictedKey = _readyPagePaths.keys.first;
          final evictedPath = _readyPagePaths.remove(evictedKey);
          if (evictedPath != null &&
              !_readyPagePaths.values.contains(evictedPath)) {
            unawaited(FileImage(File(evictedPath)).evict());
          }
        }
        _warmPageImage(pageIndex, path);
        MotionService.holdFor(const Duration(milliseconds: 240));
        setState(() {});
        WidgetsBinding.instance.scheduleFrame();
        if (preloadNeighbors) {
          _preloadNeighbors(pageIndex, normalizedWidth, normalizedMaxHeight);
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

  void _preloadNeighbors(
    int pageIndex,
    int normalizedWidth,
    int normalizedMaxHeight,
  ) {
    if (!mounted || _pageCount <= 1) return;
    final next = pageIndex + 1;
    final prev = pageIndex - 1;
    Future<void> chain = Future<void>.value();
    if (next < _pageCount) {
      chain = chain.then(
        (_) => _ensurePageLoaded(
          next,
          normalizedWidth,
          maxHeightPx: normalizedMaxHeight,
          prefetch: true,
        ).then<void>((_) {}, onError: (Object _) {}),
      );
    }
    if (prev >= 0) {
      unawaited(
        chain.then(
          (_) => _ensurePageLoaded(
            prev,
            normalizedWidth,
            maxHeightPx: normalizedMaxHeight,
            prefetch: true,
          ).then<void>((_) {}, onError: (Object _) {}),
        ),
      );
    }
  }

  void _clearZoomTile() {
    _zoomTileDebounce?.cancel();
    _zoomTileSerial++;
    final tile = _activeZoomTile;
    if (tile != null) {
      unawaited(FileImage(File(tile.path)).evict());
      _activeZoomTile = null;
    }
  }

  void _resetZoomForPage(int pageIndex) {
    _zoomAnimController.stop();
    _animatingTransformController = null;
    _clearZoomTile();
    final controller = _transformControllers[pageIndex];
    if (controller != null && controller.value != Matrix4.identity()) {
      controller.value = Matrix4.identity();
    }
    _zoomedPages.remove(pageIndex);
  }

  void _invalidateRenderedPages() {
    _clearZoomTile();
    for (final path in _readyPagePaths.values) {
      unawaited(FileImage(File(path)).evict());
    }
    for (final path in _latestPagePaths.values) {
      unawaited(FileImage(File(path)).evict());
    }
    _cacheGeneration++;
    _readyPagePaths.clear();
    _latestPagePaths.clear();
    _autoHealedKeys.clear();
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
      final scale = controller.value.getMaxScaleOnAxis();
      final zoomed = scale > 1.01;
      if (!zoomed && _activeZoomTile?.pageIndex == pageIndex) {
        _clearZoomTile();
        if (mounted) setState(() {});
      }
      if (zoomed == _zoomedPages.contains(pageIndex)) return;
      if (mounted) {
        setState(() {
          if (zoomed) {
            _zoomedPages.add(pageIndex);
          } else {
            _zoomedPages.remove(pageIndex);
          }
        });
      }
    });
    _transformControllers[pageIndex] = controller;
    while (_transformControllers.length > 9) {
      final oldest = _transformControllers.keys.first;
      if (oldest == pageIndex) break;
      if (_animatingTransformController == _transformControllers[oldest]) {
        _zoomAnimController.stop();
        _animatingTransformController = null;
      }
      _transformControllers.remove(oldest)?.dispose();
      _zoomedPages.remove(oldest);
    }
    return controller;
  }

  static const double _pageInset = AppSpacing.xs;

  Rect _fittedImageRect(Size viewportSize, double imageAspect) {
    final availW = viewportSize.width - _pageInset * 2;
    final availH = viewportSize.height - _pageInset * 2;
    if (availW <= 0 || availH <= 0 || imageAspect <= 0) {
      return Rect.zero;
    }
    final viewAspect = availW / availH;
    if (viewAspect > imageAspect) {
      final height = availH;
      final width = height * imageAspect;
      return Rect.fromLTWH(
        _pageInset + (availW - width) / 2,
        _pageInset,
        width,
        height,
      );
    }
    final width = availW;
    final height = width / imageAspect;
    return Rect.fromLTWH(
      _pageInset,
      _pageInset + (availH - height) / 2,
      width,
      height,
    );
  }

  void _handleDoubleTapZoom(int pageIndex, Size viewportSize) {
    if (viewportSize.width <= 0 || viewportSize.height <= 0) return;
    _autoHideTimer?.cancel();
    final controller = _transformControllerFor(pageIndex);
    final currentScale = controller.value.getMaxScaleOnAxis();
    final Matrix4 target;
    if (currentScale > 1.15) {
      target = Matrix4.identity();
      _clearZoomTile();
    } else {
      const targetScale = 2.5;
      final focal = _lastDoubleTapLocalPosition;
      final tx = (viewportSize.width / 2 - focal.dx * targetScale).clamp(
        -viewportSize.width * (targetScale - 1),
        0.0,
      );
      final ty = (viewportSize.height / 2 - focal.dy * targetScale).clamp(
        -viewportSize.height * (targetScale - 1),
        0.0,
      );
      target = Matrix4.identity()
        ..translateByDouble(tx, ty, 0.0, 1.0)
        ..scaleByDouble(targetScale, targetScale, 1.0, 1.0);
    }
    _zoomAnimController.stop();
    _animatingTransformController = controller;
    _zoomAnimation = Matrix4Tween(begin: controller.value.clone(), end: target)
        .animate(
          CurvedAnimation(
            parent: _zoomAnimController,
            curve: AppMotion.emphasized,
          ),
        );
    unawaited(
      _zoomAnimController.forward(from: 0).whenComplete(() {
        if (!mounted) return;
        _animatingTransformController = null;
        _scheduleZoomTileRender(pageIndex, viewportSize);
      }),
    );
  }

  void _scheduleZoomTileRender(int pageIndex, Size viewportSize) {
    _zoomTileDebounce?.cancel();
    final controller = _transformControllers[pageIndex];
    if (controller == null) return;
    final scale = controller.value.getMaxScaleOnAxis();
    if (scale <= 1.28) {
      if (_activeZoomTile != null) {
        _clearZoomTile();
        if (mounted) setState(() {});
      }
      return;
    }
    _zoomTileDebounce = Timer(const Duration(milliseconds: 220), () {
      unawaited(_renderHighDpiZoomTile(pageIndex, viewportSize));
    });
  }

  Future<void> _renderHighDpiZoomTile(int pageIndex, Size viewportSize) async {
    final sourcePath = _sourcePath;
    if (!mounted ||
        sourcePath == null ||
        pageIndex != _currentPage ||
        viewportSize.width <= 0 ||
        viewportSize.height <= 0) {
      return;
    }
    final controller = _transformControllers[pageIndex];
    if (controller == null) return;
    final matrix = controller.value;
    final scale = matrix.getMaxScaleOnAxis();
    if (scale <= 1.28) return;

    final imageAspect = _pageAspectRatios[pageIndex];
    if (imageAspect == null || imageAspect <= 0) return;
    final imageRect = _fittedImageRect(viewportSize, imageAspect);
    if (imageRect.isEmpty) return;

    final inverse = Matrix4.tryInvert(matrix);
    if (inverse == null) return;
    final topLeft = MatrixUtils.transformPoint(inverse, Offset.zero);
    final bottomRight = MatrixUtils.transformPoint(
      inverse,
      Offset(viewportSize.width, viewportSize.height),
    );
    final visible = Rect.fromLTRB(
      math.min(topLeft.dx, bottomRight.dx),
      math.min(topLeft.dy, bottomRight.dy),
      math.max(topLeft.dx, bottomRight.dx),
      math.max(topLeft.dy, bottomRight.dy),
    ).intersect(imageRect);
    if (visible.width <= 4 || visible.height <= 4) return;

    var cropLeft = ((visible.left - imageRect.left) / imageRect.width).clamp(
      0.0,
      1.0,
    );
    var cropTop = ((visible.top - imageRect.top) / imageRect.height).clamp(
      0.0,
      1.0,
    );
    var cropRight = ((visible.right - imageRect.left) / imageRect.width).clamp(
      0.0,
      1.0,
    );
    var cropBottom = ((visible.bottom - imageRect.top) / imageRect.height)
        .clamp(0.0, 1.0);
    // Add modest overscan so small drags remain crisp before the next re-tile.
    final padX = (cropRight - cropLeft) * 0.08;
    final padY = (cropBottom - cropTop) * 0.08;
    cropLeft = (cropLeft - padX).clamp(0.0, 1.0);
    cropTop = (cropTop - padY).clamp(0.0, 1.0);
    cropRight = (cropRight + padX).clamp(0.0, 1.0);
    cropBottom = (cropBottom + padY).clamp(0.0, 1.0);
    final cropWidth = cropRight - cropLeft;
    final cropHeight = cropBottom - cropTop;
    if (cropWidth < 0.04 || cropHeight < 0.04) return;

    final dpr = MediaQuery.devicePixelRatioOf(context);
    final targetWidthPx = (cropWidth * imageRect.width * scale * dpr)
        .round()
        .clamp(512, 2400);
    final targetHeightPx = (cropHeight * imageRect.height * scale * dpr)
        .round()
        .clamp(512, 2400);

    final serial = ++_zoomTileSerial;
    final generation = _cacheGeneration;
    try {
      final path = await _renderer.renderPageRegion(
        filePath: sourcePath,
        pageIndex: pageIndex,
        widthPx: targetWidthPx,
        heightPx: targetHeightPx,
        cropLeft: cropLeft,
        cropTop: cropTop,
        cropWidth: cropWidth,
        cropHeight: cropHeight,
      );
      if (!mounted ||
          serial != _zoomTileSerial ||
          generation != _cacheGeneration ||
          pageIndex != _currentPage ||
          path == null ||
          path.isEmpty) {
        return;
      }
      final prevPath = _activeZoomTile?.path;
      if (prevPath != null && prevPath != path) {
        unawaited(FileImage(File(prevPath)).evict());
      }
      setState(() {
        _activeZoomTile = _PdfZoomTile(
          pageIndex: pageIndex,
          path: path,
          normalizedCrop: Rect.fromLTWH(
            cropLeft,
            cropTop,
            cropWidth,
            cropHeight,
          ),
          generation: generation,
        );
      });
    } on Object {
      // High-DPI zoom tiling is purely progressive; base page stays visible.
    }
  }

  void _autoHealMissingCacheFile(
    int pageIndex,
    String key,
    int widthPx,
    int maxHeightPx,
  ) {
    final healToken = '$key:$_cacheGeneration';
    if (!_autoHealedKeys.add(healToken)) return;
    final badPath = _readyPagePaths.remove(key);
    if (badPath != null) {
      unawaited(FileImage(File(badPath)).evict());
      if (_latestPagePaths[pageIndex] == badPath) {
        _latestPagePaths.remove(pageIndex);
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        _ensurePageLoaded(
          pageIndex,
          widthPx,
          maxHeightPx: maxHeightPx,
          preloadNeighbors: pageIndex == _currentPage,
        ).catchError((Object _) => ''),
      );
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _windowController.removeListener(_onWindowMetricsChanged);
    _searchSerial++;
    _autoHideTimer?.cancel();
    _zoomTileDebounce?.cancel();
    _zoomAnimController.dispose();
    AppToast.hideCurrent();
    if (_ready && _fatalError == null && _pageCount > 0) {
      unawaited(_savePage(_currentPage));
    }
    unawaited(_setWakelock(false));
    if (widget.book.isPrivate) {
      unawaited(ReaderWindowController.setSecure(this, false));
    }
    _clearZoomTile();
    for (final path in _readyPagePaths.values) {
      unawaited(FileImage(File(path)).evict());
    }
    for (final path in _latestPagePaths.values) {
      unawaited(FileImage(File(path)).evict());
    }
    final sourcePath = _sourcePath;
    if (sourcePath != null) {
      unawaited(_renderer.closeDocument(sourcePath));
    }
    unawaited(_renderer.cancelSearch());
    _cacheGeneration++;
    _readyPagePaths.clear();
    _latestPagePaths.clear();
    _pageAspectRatios.clear();
    _autoHealedKeys.clear();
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
        final metrics = _estimatedViewportMetrics();
        unawaited(
          _ensurePageLoaded(
            pageIndex,
            metrics.widthPx,
            maxHeightPx: metrics.maxHeightPx,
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
    PdfDisplayTheme.original => const Color(0xFF161618),
    PdfDisplayTheme.paper => const Color(0xFFE6DCC8),
    PdfDisplayTheme.dark => const Color(0xFF141517),
    PdfDisplayTheme.black => const Color(0xFF000000),
  };

  Widget _applyPdfDisplayTheme(Widget child) {
    final matrix = switch (_displayTheme) {
      PdfDisplayTheme.original => null,
      // Non-clipping warm cream tint: pure white maps to #F6EDDB, black stays deep charcoal.
      PdfDisplayTheme.paper => const <double>[
        0.86, 0.04, 0.00, 0, 17,
        0.02, 0.83, 0.02, 0, 15,
        0.01, 0.04, 0.76, 0, 12,
        0, 0, 0, 1, 0,
      ],
      // Hue-preserving smart luminance inversion (invert + 180 deg hue-rotate):
      // maps white -> #1B1B1B, black -> #E2E2E2 while keeping color figures natural.
      PdfDisplayTheme.dark => const <double>[
        0.448, -1.115, -0.112, 0, 226,
        -0.332, -0.335, -0.112, 0, 226,
        -0.332, -1.115, 0.668, 0, 226,
        0, 0, 0, 1, 0,
      ],
      // Hue-preserving true OLED black inversion:
      // maps white -> #000000 pure OLED off-pixel, black -> soft #DBDBDB ink.
      PdfDisplayTheme.black => const <double>[
        0.494, -1.230, -0.124, 0, 219,
        -0.366, -0.370, -0.124, 0, 219,
        -0.366, -1.230, 0.736, 0, 219,
        0, 0, 0, 1, 0,
      ],
    };
    return matrix == null
        ? child
        : ColorFiltered(colorFilter: ColorFilter.matrix(matrix), child: child);
  }

  @override
  Widget build(BuildContext context) {
    final controller = _pageController;
    final mediaPadding = MediaQuery.paddingOf(context);
    final contentInsets = _windowController.contentInsets(mediaPadding);
    final chromeInsets = _windowController.chromeInsets(mediaPadding);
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
        backgroundColor: _pdfPageBackground,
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
                    final prev = _currentPage;
                    _resetZoomForPage(prev);
                    setState(() => _currentPage = page);
                    unawaited(_savePage(page));
                    final metrics = _estimatedViewportMetrics();
                    unawaited(
                      _ensurePageLoaded(
                        page,
                        metrics.widthPx,
                        maxHeightPx: metrics.maxHeightPx,
                        preloadNeighbors: true,
                      ).catchError((Object _) => ''),
                    );
                  },
                  itemBuilder: (context, pageIndex) => AnimatedContainer(
                    duration: AppMotion.normal,
                    curve: AppMotion.standard,
                    color: _pdfPageBackground,
                    padding: EdgeInsets.only(
                      left: contentInsets.left,
                      top: contentInsets.top,
                      right: contentInsets.right,
                      bottom: contentInsets.bottom,
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        if (!constraints.maxWidth.isFinite ||
                            constraints.maxWidth <= 0 ||
                            !constraints.maxHeight.isFinite ||
                            constraints.maxHeight <= 0) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        final viewportSize = Size(
                          constraints.maxWidth,
                          constraints.maxHeight,
                        );
                        if (_lastPageViewportSize != Size.zero &&
                            (_lastPageViewportSize.width - viewportSize.width)
                                    .abs() >
                                12 &&
                            _zoomedPages.contains(pageIndex)) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) _resetZoomForPage(pageIndex);
                          });
                        }
                        _lastPageViewportSize = viewportSize;

                        final dpr = MediaQuery.devicePixelRatioOf(context);
                        final normalizedWidth = _normalizeRenderDimension(
                          (constraints.maxWidth * dpr).round(),
                        );
                        final normalizedMaxHeight = _normalizeRenderDimension(
                          (constraints.maxHeight * dpr * 1.15).round(),
                        );
                        final key = _pageCacheKey(
                          pageIndex,
                          normalizedWidth,
                          normalizedMaxHeight,
                        );
                        final readyPath =
                            _readyPagePaths[key] ?? _latestPagePaths[pageIndex];
                        final pageError = _pageErrors[key];
                        if (!_readyPagePaths.containsKey(key) &&
                            pageError == null &&
                            !_renderTasks.containsKey(key)) {
                          unawaited(
                            _ensurePageLoaded(
                              pageIndex,
                              normalizedWidth,
                              maxHeightPx: normalizedMaxHeight,
                              preloadNeighbors: pageIndex == _currentPage,
                            ).catchError((Object _) => ''),
                          );
                        }
                        if (pageError != null && readyPath == null) {
                          return _buildError(
                            '第 ${pageIndex + 1} 页无法渲染',
                            allowDelete: true,
                            onRetry: () => _retryPage(pageIndex),
                          );
                        }
                        if (readyPath == null) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }

                        final zoomTile =
                            _activeZoomTile != null &&
                                _activeZoomTile!.pageIndex == pageIndex &&
                                _activeZoomTile!.generation == _cacheGeneration
                            ? _activeZoomTile
                            : null;
                        final imageAspect = _pageAspectRatios[pageIndex];
                        final imageRect = imageAspect != null
                            ? _fittedImageRect(viewportSize, imageAspect)
                            : Rect.zero;

                        return GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onDoubleTapDown: (details) {
                            _lastDoubleTapLocalPosition = details.localPosition;
                          },
                          onDoubleTap: () =>
                              _handleDoubleTapZoom(pageIndex, viewportSize),
                          child: InteractiveViewer(
                            transformationController: _transformControllerFor(
                              pageIndex,
                            ),
                            minScale: 1,
                            maxScale: 5,
                            boundaryMargin: EdgeInsets.zero,
                            onInteractionStart: (_) {
                              _zoomAnimController.stop();
                              _animatingTransformController = null;
                              _zoomTileDebounce?.cancel();
                            },
                            onInteractionEnd: (_) {
                              _scheduleZoomTileRender(pageIndex, viewportSize);
                            },
                            child: SizedBox(
                              width: viewportSize.width,
                              height: viewportSize.height,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.all(
                                      AppSpacing.xs,
                                    ),
                                    child: Center(
                                      child: Image.file(
                                        File(readyPath),
                                        key: ValueKey<String>(
                                          '$readyPath:$_cacheGeneration',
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
                                          if (wasSynchronouslyLoaded ||
                                              frame != null) {
                                            return _applyPdfDisplayTheme(child);
                                          }
                                          return const Center(
                                            child: CircularProgressIndicator(),
                                          );
                                        },
                                        errorBuilder: (_, _, _) {
                                          if (!File(readyPath).existsSync() &&
                                              !_autoHealedKeys.contains(
                                                '$key:$_cacheGeneration',
                                              )) {
                                            _autoHealMissingCacheFile(
                                              pageIndex,
                                              key,
                                              normalizedWidth,
                                              normalizedMaxHeight,
                                            );
                                            return const Center(
                                              child:
                                                  CircularProgressIndicator(),
                                            );
                                          }
                                          return _buildError(
                                            '页面图像读取失败',
                                            onRetry: () =>
                                                _retryPage(pageIndex),
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                  if (zoomTile != null && !imageRect.isEmpty)
                                    Positioned(
                                      left:
                                          imageRect.left +
                                          zoomTile.normalizedCrop.left *
                                              imageRect.width,
                                      top:
                                          imageRect.top +
                                          zoomTile.normalizedCrop.top *
                                              imageRect.height,
                                      width:
                                          zoomTile.normalizedCrop.width *
                                          imageRect.width,
                                      height:
                                          zoomTile.normalizedCrop.height *
                                          imageRect.height,
                                      child: IgnorePointer(
                                        child: Image.file(
                                          File(zoomTile.path),
                                          key: ValueKey<String>(zoomTile.path),
                                          fit: BoxFit.fill,
                                          gaplessPlayback: true,
                                          filterQuality: FilterQuality.medium,
                                          frameBuilder: (
                                            _,
                                            child,
                                            frame,
                                            wasSync,
                                          ) => (wasSync || frame != null)
                                              ? _applyPdfDisplayTheme(child)
                                              : const SizedBox.shrink(),
                                          errorBuilder: (_, _, _) =>
                                              const SizedBox.shrink(),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),

              // ── Top chrome ────────────────────────────────
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: _buildTopBar(chromeInsets),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _buildBottomBar(chromeInsets),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(EdgeInsets chromeInsets) {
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
                    Colors.black.withValues(alpha: 0.86),
                    Colors.black.withValues(alpha: 0.72),
                  ],
                ),
              ),
              padding: EdgeInsets.only(
                top: chromeInsets.top,
                left: chromeInsets.left,
                right: chromeInsets.right,
              ),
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
                            numericValue: _pageCount > 0
                                ? displayPage + 1
                                : null,
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.white.withValues(alpha: 0.72),
                            ),
                          ),
                        ],
                      ),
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
                        AppMenuEntry(
                          value: 'theme',
                          label: '显示主题',
                          icon: Icons.brightness_6_outlined,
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
    );
  }

  Widget _buildBottomBar(EdgeInsets chromeInsets) {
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
                    Colors.black.withValues(alpha: 0.72),
                    Colors.black.withValues(alpha: 0.92),
                  ],
                ),
              ),
              padding: EdgeInsets.fromLTRB(
                12 + chromeInsets.left,
                8,
                12 + chromeInsets.right,
                8 + chromeInsets.bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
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
                          calloutBorderColor: Colors.white.withValues(
                            alpha: 0.16,
                          ),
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
                      const SizedBox(width: 6),
                      TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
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
                  const SizedBox(height: 2),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _PdfBarAction(
                        tooltip: 'PDF 大纲',
                        label: '大纲',
                        icon: const Icon(
                          Icons.toc_rounded,
                          color: Colors.white70,
                          size: 22,
                        ),
                        onTap: _showPdfOutline,
                      ),
                      _PdfBarAction(
                        tooltip: '书签列表',
                        label: '书签',
                        icon: const Icon(
                          Icons.bookmarks_outlined,
                          color: Colors.white70,
                          size: 21,
                        ),
                        onTap: _showBookmarks,
                      ),
                      _PdfBarAction(
                        tooltip: hasBookmark ? '取消书签' : '添加书签',
                        label: hasBookmark ? '已收藏' : '收藏',
                        active: hasBookmark,
                        activeColor: Colors.amberAccent,
                        icon: AnimatedPopIcon(
                          active: hasBookmark,
                          activeIcon: Icons.bookmark_rounded,
                          inactiveIcon: Icons.bookmark_border_rounded,
                          activeColor: Colors.amberAccent,
                          inactiveColor: Colors.white70,
                          size: 22,
                        ),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          unawaited(_toggleBookmark());
                        },
                      ),
                      _PdfBarAction(
                        tooltip: hasPageNote ? '编辑本页笔记' : '添加本页笔记',
                        label: '笔记',
                        active: hasPageNote,
                        activeColor: Colors.lightBlueAccent,
                        icon: AnimatedPopIcon(
                          active: hasPageNote,
                          activeIcon: Icons.note_alt_rounded,
                          inactiveIcon: Icons.note_add_outlined,
                          activeColor: Colors.lightBlueAccent,
                          inactiveColor: Colors.white70,
                          size: 21,
                        ),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          unawaited(_editPageNote());
                        },
                      ),
                      _PdfBarAction(
                        tooltip: '显示主题',
                        label: _displayTheme.label.replaceAll(' (OLED)', ''),
                        icon: const Icon(
                          Icons.brightness_6_outlined,
                          color: Colors.white70,
                          size: 21,
                        ),
                        onTap: _showDisplayThemeSheet,
                      ),
                    ],
                  ),
                ],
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
    final onBg = _displayTheme == PdfDisplayTheme.paper
        ? const Color(0xFF43382C)
        : Colors.white70;
    final buttonFg = _displayTheme == PdfDisplayTheme.paper
        ? const Color(0xFF2C241B)
        : Colors.white;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.picture_as_pdf_outlined, color: onBg, size: 48),
            const SizedBox(height: AppSpacing.md),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: onBg),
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
                  foregroundColor: buttonFg,
                  borderColor: buttonFg.withValues(alpha: 0.32),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PdfBarAction extends StatelessWidget {
  const _PdfBarAction({
    required this.tooltip,
    required this.label,
    required this.icon,
    required this.onTap,
    this.active = false,
    this.activeColor,
  });

  final String tooltip;
  final String label;
  final Widget icon;
  final VoidCallback onTap;
  final bool active;
  final Color? activeColor;

  @override
  Widget build(BuildContext context) {
    final textColor = active
        ? (activeColor ?? Colors.white)
        : Colors.white.withValues(alpha: 0.76);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 52, minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                icon,
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: textColor,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
