import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../controllers/reader_window_controller.dart';
import '../models/book.dart';
import '../models/reader_bookmark.dart';
import '../models/reader_note.dart';
import '../models/reader_settings.dart';
import '../models/search_match.dart';
import '../repositories/reader_repositories.dart';
import '../services/motion_service.dart';
import '../services/pdf_comfort_prefs.dart';
import '../services/pdf_renderer_service.dart';
import '../services/reader_ergonomics_service.dart';
import '../services/reading_stats_service.dart';
import '../services/storage_service.dart';
import '../theme/app_button_styles.dart';
import '../theme/app_motion.dart';
import '../theme/app_overlay_theme.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_micro_interactions.dart';
import '../widgets/app_popup_menu.dart';
import '../widgets/app_scrub_slider.dart';
import '../widgets/app_segmented_control.dart';
import '../widgets/app_sheet.dart';
import '../widgets/app_switch.dart';
import '../widgets/app_toast.dart';
import '../widgets/book_search_sheet.dart';
import '../widgets/pdf_page_grid_sheet.dart';
import '../widgets/pdf_page_text_sheet.dart';
import '../widgets/pressable_scale.dart';
import '../widgets/reader_brightness_overlay.dart';
import '../widgets/reader_note_composer_sheet.dart';
import '../widgets/reader_notes_hub_sheet.dart';
import '../widgets/reader_status_footer.dart';

class _PdfZoomTile {
  const _PdfZoomTile({
    required this.pageIndex,
    required this.path,
    required this.normalizedCrop,
    required this.generation,
    required this.cropped,
  });

  final int pageIndex;
  final String path;
  final Rect normalizedCrop;
  final int generation;
  final bool cropped;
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
  final Object _orientationOwner = Object();
  final _comfortPrefs = const PdfComfortPrefs();
  int _searchSerial = 0;
  bool _savingBookmark = false;
  bool _savingNote = false;
  bool _retryingPage = false;
  late final PdfReaderRepository _storage;
  late final PdfRendererGateway _renderer;
  final Map<String, Future<String>> _renderTasks = <String, Future<String>>{};
  final Map<String, String> _readyPagePaths = <String, String>{};
  final Map<int, String> _latestFullPagePaths = <int, String>{};
  final Map<int, String> _latestCroppedPagePaths = <int, String>{};
  final Map<int, PdfContentBounds> _pageContentBounds =
      <int, PdfContentBounds>{};
  final Map<int, Future<PdfContentBounds>> _boundsTasks =
      <int, Future<PdfContentBounds>>{};
  final Map<String, double> _pageAspectRatios = <String, double>{};
  final Map<String, Object> _pageErrors = <String, Object>{};
  final Set<String> _autoHealedKeys = <String>{};
  final Map<int, TransformationController> _transformControllers =
      <int, TransformationController>{};
  final Set<int> _zoomedPages = <int>{};
  PageController? _pageController;
  ScrollController? _verticalScrollController;
  double _verticalContentWidth = 0.0;
  bool _programmaticVerticalJump = false;
  Timer? _verticalProgressDebounce;
  int? _resolvedPageCount;
  int _cacheGeneration = 0;
  int _currentPage = 0;
  bool _ready = false;
  bool _chromeVisible = true;
  bool _deleting = false;
  bool _autoCropMargins = false;
  bool _verticalScroll = false;
  Set<int> _bookmarks = <int>{};
  Map<int, String> _notes = <int, String>{};
  List<ReaderNote> _richNotes = const <ReaderNote>[];
  PdfDisplayTheme _displayTheme = PdfDisplayTheme.original;
  ReaderSettings _readerSettings = const ReaderSettings();
  ReaderThemeMode get _appThemeMode => _readerSettings.theme;
  StreamSubscription<VolumeKeyDirection>? _volumeKeySub;
  ReadingSessionTracker? _sessionTracker;
  int _openModalCount = 0;
  double? _readerBrightness;
  double _systemBaselineBrightness = 0.5;
  double _brightnessHudValue = 0.5;
  bool _brightnessHudVisible = false;
  bool _brightnessDragging = false;
  int? _brightnessPointer;
  Offset? _brightnessStartPos;
  double _brightnessStartValue = 0.5;
  bool _brightnessGestureLocked = false;
  bool _suppressNextChromeTap = false;
  int? _sliderPage;
  String? _fatalError;
  Timer? _autoHideTimer;
  Future<List<PdfOutlineEntry>>? _outlineFuture;

  static const double _verticalPageGap = 8.0;
  static const double _defaultPageAspectRatio = 0.72;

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

  ReaderThemeColors get _statusFooterColors => switch (_displayTheme) {
    PdfDisplayTheme.original => AppTheme.getReaderTheme(ReaderThemeMode.dark),
    PdfDisplayTheme.paper => AppTheme.getReaderTheme(ReaderThemeMode.warm),
    PdfDisplayTheme.dark => AppTheme.getReaderTheme(ReaderThemeMode.dark),
    PdfDisplayTheme.black => AppTheme.getReaderTheme(ReaderThemeMode.black),
  };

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
    _volumeKeySub = ReaderErgonomicsService.volumeKeyStream.listen(
      _handleVolumeKey,
    );
    _loadProgress();
  }

  Future<void> _loadInitialBrightnessBaseline() async {
    final value = await ReaderErgonomicsService.getBrightness();
    if (!mounted) return;
    if (value >= 0.0 && value <= 1.0) {
      _systemBaselineBrightness = value;
      if (_readerBrightness == null) {
        _brightnessHudValue = value;
      }
    }
  }

  void _syncVolumeKeyCapture() {
    final enabled =
        mounted &&
        _ready &&
        _fatalError == null &&
        _pageCount > 0 &&
        _openModalCount == 0 &&
        _readerSettings.volumeKeyPageTurn;
    unawaited(ReaderErgonomicsService.setVolumeKeyCapture(enabled));
  }

  Future<T> _runWithPdfModal<T>(Future<T> Function() action) async {
    _openModalCount++;
    _clearBrightnessGesture(hideHud: true);
    _syncVolumeKeyCapture();
    try {
      return await action();
    } finally {
      _openModalCount = math.max(0, _openModalCount - 1);
      if (mounted) _syncVolumeKeyCapture();
    }
  }

  void _handleVolumeKey(VolumeKeyDirection direction) {
    if (!mounted ||
        !_ready ||
        _fatalError != null ||
        _pageCount <= 0 ||
        _openModalCount > 0 ||
        !_readerSettings.volumeKeyPageTurn) {
      return;
    }
    _sessionTracker?.recordUserActivity();
    final forward = direction == VolumeKeyDirection.down;
    if (_chromeVisible) {
      _autoHideTimer?.cancel();
      _setChromeVisible(false);
    }
    if (_verticalScroll) {
      final scroll = _verticalScrollController;
      if (scroll != null &&
          scroll.hasClients &&
          scroll.position.hasContentDimensions) {
        final pos = scroll.position;
        final step = math.max(1.0, pos.viewportDimension * 0.85);
        final dest = (pos.pixels + (forward ? step : -step))
            .clamp(pos.minScrollExtent, pos.maxScrollExtent)
            .toDouble();
        if ((dest - pos.pixels).abs() >= 1.0) {
          if (MediaQuery.disableAnimationsOf(context)) {
            scroll.jumpTo(dest);
          } else {
            unawaited(
              scroll.animateTo(
                dest,
                duration: const Duration(milliseconds: 220),
                curve: AppMotion.controlCurve,
              ),
            );
          }
        }
        return;
      }
    }
    final next = forward ? _currentPage + 1 : _currentPage - 1;
    if (next >= 0 && next < _pageCount) {
      unawaited(_goToPage(next));
    }
  }

  void _handleEyeRestReminder(int continuousMinutes) {
    if (!mounted) return;
    AppToast.info(
      context,
      '已连续阅读 $continuousMinutes 分钟，眺望远方放松双眸片刻吧',
      icon: Icons.visibility_outlined,
      bottomOffset: _toastBottomOffset,
      colors: _overlayColors,
    );
  }

  void _clearBrightnessGesture({required bool hideHud}) {
    final wasDragging = _brightnessDragging;
    _brightnessPointer = null;
    _brightnessStartPos = null;
    _brightnessGestureLocked = false;
    if (wasDragging || (hideHud && _brightnessHudVisible)) {
      if (mounted) {
        setState(() {
          _brightnessDragging = false;
          if (hideHud) _brightnessHudVisible = false;
        });
      }
    }
  }

  void _handlePdfPointerDown(PointerDownEvent event) {
    _sessionTracker?.recordUserActivity();
    if (!_readerSettings.leftEdgeBrightnessGesture ||
        _chromeVisible ||
        _openModalCount > 0 ||
        _zoomedPages.isNotEmpty ||
        !_ready ||
        _fatalError != null ||
        event.localPosition.dx > 40.0) {
      return;
    }
    _brightnessPointer = event.pointer;
    _brightnessStartPos = event.localPosition;
    _brightnessGestureLocked = false;
    _brightnessStartValue = _readerBrightness ?? _systemBaselineBrightness;
  }

  void _handlePdfPointerMove(PointerMoveEvent event, double height) {
    if (event.pointer != _brightnessPointer || _brightnessStartPos == null) {
      return;
    }
    if (_chromeVisible || _openModalCount > 0 || _zoomedPages.isNotEmpty) {
      _clearBrightnessGesture(hideHud: true);
      return;
    }
    final delta = event.localPosition - _brightnessStartPos!;
    if (!_brightnessGestureLocked) {
      if (delta.dy.abs() >= 10.0 && delta.dy.abs() > delta.dx.abs() * 1.35) {
        _brightnessGestureLocked = true;
        _suppressNextChromeTap = true;
        setState(() {
          _brightnessDragging = true;
          _brightnessHudVisible = true;
        });
      } else if (delta.dx.abs() >= 10.0 && delta.dx.abs() >= delta.dy.abs()) {
        _clearBrightnessGesture(hideHud: false);
        return;
      }
    }
    if (_brightnessGestureLocked) {
      final span = math.max(180.0, height * 0.55);
      final next = (_brightnessStartValue - delta.dy / span)
          .clamp(
            ReaderErgonomicsService.minBrightness,
            ReaderErgonomicsService.maxBrightness,
          )
          .toDouble();
      _readerBrightness = next;
      _brightnessHudValue = next;
      _brightnessHudVisible = true;
      unawaited(ReaderErgonomicsService.setBrightness(next));
      setState(() {});
    }
  }

  void _handlePdfPointerEnd(int pointer) {
    if (pointer != _brightnessPointer) return;
    final wasLocked = _brightnessGestureLocked;
    _clearBrightnessGesture(hideHud: false);
    if (wasLocked) {
      _suppressNextChromeTap = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _suppressNextChromeTap = false;
      });
    }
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
    var readerSettings = const ReaderSettings();
    var comfort = const PdfComfortSettings();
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
        _comfortPrefs.load(widget.book.id),
      ]);
      progress = values[0] as PdfReadingProgress?;
      bookmarks = values[1] as Set<int>;
      notes = values[2] as Map<int, String>;
      displayTheme = values[3] as PdfDisplayTheme;
      richNotes = values[4] as List<ReaderNote>;
      readerSettings = values[5] as ReaderSettings;
      comfort = values[6] as PdfComfortSettings;
    } on Object catch (error, stackTrace) {
      debugPrint('Failed to load PDF state: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
    final requestedPage = widget.initialPage ?? progress?.pageIndex ?? 0;
    final page = _pageCount > 0 ? requestedPage.clamp(0, _pageCount - 1) : 0;
    if (!mounted) return;
    final metrics = _estimatedViewportMetrics();
    final initialContentWidth = _resolveInitialVerticalContentWidth();
    setState(() {
      _currentPage = page;
      _bookmarks = bookmarks;
      _notes = notes;
      _richNotes = richNotes;
      _displayTheme = displayTheme;
      _readerSettings = readerSettings;
      _autoCropMargins = comfort.autoCropMargins;
      _verticalScroll = comfort.verticalScroll;
      _pageController = PageController(initialPage: page);
      if (_verticalScroll) {
        _verticalContentWidth = initialContentWidth;
        _verticalScrollController = ScrollController(
          initialScrollOffset: _verticalOffsetForPage(
            page,
            initialContentWidth,
          ),
        );
      }
      _ready = true;
    });
    if (_pageCount > 0) {
      _sessionTracker = ReadingSessionTracker(
        bookId: widget.book.id,
        eyeRestIntervalMinutes: readerSettings.eyeRestReminderMinutes,
        onEyeRestReminder: _handleEyeRestReminder,
      )..start();
    }
    _syncOrientationLock(readerSettings.orientationMode);
    _syncVolumeKeyCapture();
    unawaited(_loadInitialBrightnessBaseline());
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

  void _syncOrientationLock([ReaderOrientationMode? mode]) {
    final target = mode ?? _readerSettings.orientationMode;
    unawaited(
      ReaderWindowController.setOrientationLock(
        _orientationOwner,
        ReaderOrientationLock.fromWireName(target.wireName),
      ),
    );
  }

  Future<void> _setOrientationMode(ReaderOrientationMode mode) async {
    if (_readerSettings.orientationMode == mode) return;
    final updated = _readerSettings.copyWith(orientationMode: mode);
    setState(() => _readerSettings = updated);
    _syncOrientationLock(mode);
    final storage = _storage;
    if (storage case final ReaderRepository readerRepo) {
      try {
        await readerRepo.saveSettings(updated);
      } on Object catch (error, stackTrace) {
        debugPrint('PDF orientation preference save failed: $error');
        debugPrintStack(stackTrace: stackTrace);
      }
    } else if (storage case final LibraryRepository libraryRepo) {
      try {
        await libraryRepo.saveSettings(updated);
      } on Object catch (error, stackTrace) {
        debugPrint('PDF orientation preference save failed: $error');
        debugPrintStack(stackTrace: stackTrace);
      }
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
    if (_pageCount <= 0) return;
    _sessionTracker?.recordUserActivity();
    final target = page.clamp(0, _pageCount - 1);
    final jumpDistance = (target - _currentPage).abs();
    _resetAllZooms();
    if (jumpDistance > 2) {
      unawaited(_renderer.cancelPendingRenders());
      _boundsTasks.clear();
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
    if (_verticalScroll) {
      final scrollController = _verticalScrollController;
      if (mounted) {
        setState(() {
          _currentPage = target;
          _sliderPage = null;
        });
      }
      unawaited(_savePage(target));
      if (scrollController != null && scrollController.hasClients) {
        final contentWidth = _verticalContentWidth > 0
            ? _verticalContentWidth
            : _resolveInitialVerticalContentWidth();
        final rawOffset = _verticalOffsetForPage(target, contentWidth);
        final maxExtent = scrollController.position.maxScrollExtent;
        final clamped = rawOffset
            .clamp(0.0, math.max(0.0, maxExtent))
            .toDouble();
        _programmaticVerticalJump = true;
        try {
          if (animate && jumpDistance <= 2) {
            await scrollController.animateTo(
              clamped,
              duration: AppMotion.normal,
              curve: AppMotion.standard,
            );
          } else {
            scrollController.jumpTo(clamped);
          }
        } finally {
          _programmaticVerticalJump = false;
        }
      }
      return;
    }
    final controller = _pageController;
    if (controller == null) return;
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

  double _resolveInitialVerticalContentWidth() {
    final mq = MediaQuery.maybeOf(context);
    if (mq != null && mq.size.width.isFinite && mq.size.width > 0) {
      final contentInsets = _windowController.contentInsets(mq.padding);
      return math.max(
        120.0,
        mq.size.width - contentInsets.horizontal - _pageInset * 2,
      );
    }
    return 360.0;
  }

  String _aspectRatioKey(int pageIndex, {required bool cropped}) =>
      '$pageIndex:${cropped ? 'crop' : 'full'}';

  double? _aspectRatioFor(int pageIndex, {required bool cropped}) =>
      _pageAspectRatios[_aspectRatioKey(pageIndex, cropped: cropped)];

  double _verticalPageHeightForRatio(double? ratio, double contentWidth) {
    final effectiveRatio = (ratio != null && ratio > 0.15 && ratio < 6.0)
        ? ratio
        : _defaultPageAspectRatio;
    return (contentWidth / effectiveRatio).clamp(180.0, contentWidth * 2.4);
  }

  double _verticalPageHeight(int pageIndex, double contentWidth) =>
      _verticalPageHeightForRatio(
        _aspectRatioFor(pageIndex, cropped: _autoCropMargins),
        contentWidth,
      );

  double _verticalItemExtent(int pageIndex, double contentWidth) {
    final pageHeight = _verticalPageHeight(pageIndex, contentWidth);
    final gap = pageIndex < _pageCount - 1 ? _verticalPageGap : 0.0;
    return pageHeight + gap;
  }

  double _verticalOffsetForPage(int pageIndex, double contentWidth) {
    if (pageIndex <= 0 || _pageCount <= 0) return 0.0;
    final clamped = pageIndex.clamp(0, _pageCount - 1);
    var offset = 0.0;
    for (var i = 0; i < clamped; i++) {
      offset += _verticalItemExtent(i, contentWidth);
    }
    return offset;
  }

  int _pageForVerticalOffset(
    double scrollOffset,
    double viewportHeight,
    double contentWidth,
  ) {
    if (_pageCount <= 1 || scrollOffset <= 0) return 0;
    final anchorY = scrollOffset + viewportHeight * 0.42;
    var cursor = 0.0;
    for (var i = 0; i < _pageCount; i++) {
      final extent = _verticalItemExtent(i, contentWidth);
      if (anchorY < cursor + extent) return i;
      cursor += extent;
    }
    return _pageCount - 1;
  }

  Future<void> _setDisplayTheme(PdfDisplayTheme theme) async {
    if (theme == _displayTheme) return;
    final previous = _displayTheme;
    setState(() => _displayTheme = theme);
    try {
      await _storage.savePdfDisplayTheme(widget.book.id, theme);
    } on Object catch (error) {
      debugPrint('PDF theme save failed: $error');
      if (mounted) {
        setState(() => _displayTheme = previous);
        AppToast.error(
          context,
          '主题保存失败，请重试',
          bottomOffset: _toastBottomOffset,
          colors: _overlayColors,
        );
      }
    }
  }

  Future<void> _setAutoCropMargins(
    bool enabled, {
    bool showFeedbackToast = false,
  }) async {
    if (_autoCropMargins == enabled) return;
    _resetAllZooms();
    unawaited(_renderer.cancelPendingRenders());
    _boundsTasks.clear();
    setState(() => _autoCropMargins = enabled);
    try {
      await _comfortPrefs.saveAutoCrop(widget.book.id, enabled);
    } on Object catch (error) {
      debugPrint('PDF auto-crop preference save failed: $error');
    }
    if (!mounted) return;
    final metrics = _estimatedViewportMetrics();
    unawaited(
      _ensurePageLoaded(
        _currentPage,
        metrics.widthPx,
        maxHeightPx: metrics.maxHeightPx,
        preloadNeighbors: true,
        cropped: enabled,
      ).catchError((Object _) => ''),
    );
    if (_verticalScroll) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_verticalScroll) return;
        final controller = _verticalScrollController;
        if (controller == null || !controller.hasClients) return;
        final contentWidth = _verticalContentWidth > 0
            ? _verticalContentWidth
            : _resolveInitialVerticalContentWidth();
        final targetOffset = _verticalOffsetForPage(_currentPage, contentWidth)
            .clamp(0.0, math.max(0.0, controller.position.maxScrollExtent))
            .toDouble();
        _programmaticVerticalJump = true;
        try {
          controller.jumpTo(targetOffset);
        } finally {
          _programmaticVerticalJump = false;
        }
      });
    }
    if (showFeedbackToast) {
      AppToast.info(
        context,
        enabled ? '已开启自动裁白边' : '已关闭自动裁白边',
        icon: Icons.crop_rounded,
        bottomOffset: _toastBottomOffset,
        colors: _overlayColors,
      );
    }
  }

  Future<void> _setVerticalScroll(
    bool enabled, {
    bool showFeedbackToast = false,
  }) async {
    if (_verticalScroll == enabled) return;
    _resetAllZooms();
    final targetPage = _currentPage
        .clamp(0, math.max(0, _pageCount - 1))
        .toInt();
    if (enabled) {
      final contentWidth = _verticalContentWidth > 0
          ? _verticalContentWidth
          : _resolveInitialVerticalContentWidth();
      final initialOffset = _verticalOffsetForPage(targetPage, contentWidth);
      _verticalScrollController?.dispose();
      _verticalScrollController = ScrollController(
        initialScrollOffset: initialOffset,
      );
      setState(() {
        _verticalContentWidth = contentWidth;
        _verticalScroll = true;
      });
    } else {
      _verticalProgressDebounce?.cancel();
      _verticalScrollController?.dispose();
      _verticalScrollController = null;
      _pageController?.dispose();
      _pageController = PageController(initialPage: targetPage);
      setState(() => _verticalScroll = false);
    }
    try {
      await _comfortPrefs.saveVerticalScroll(widget.book.id, enabled);
    } on Object catch (error) {
      debugPrint('PDF layout preference save failed: $error');
    }
    if (!mounted) return;
    final metrics = _estimatedViewportMetrics();
    unawaited(
      _ensurePageLoaded(
        targetPage,
        metrics.widthPx,
        maxHeightPx: metrics.maxHeightPx,
        preloadNeighbors: true,
      ).catchError((Object _) => ''),
    );
    if (showFeedbackToast) {
      AppToast.info(
        context,
        enabled ? '已切换为连续滚动' : '已切换为单页翻页',
        icon: enabled ? Icons.view_day_outlined : Icons.auto_stories_outlined,
        bottomOffset: _toastBottomOffset,
        colors: _overlayColors,
      );
    }
  }

  void _handleVerticalScrollNotification(ScrollNotification notification) {
    if (_programmaticVerticalJump || _pageCount <= 0) return;
    if (notification is ScrollUpdateNotification) {
      _sessionTracker?.recordUserActivity();
      final contentWidth = _verticalContentWidth > 0
          ? _verticalContentWidth
          : _resolveInitialVerticalContentWidth();
      final nextPage = _pageForVerticalOffset(
        notification.metrics.pixels,
        notification.metrics.viewportDimension,
        contentWidth,
      );
      if (nextPage != _currentPage) {
        final jump = (nextPage - _currentPage).abs();
        setState(() => _currentPage = nextPage);
        if (jump > 2) {
          unawaited(_renderer.cancelPendingRenders());
          _boundsTasks.clear();
        }
        final metrics = _estimatedViewportMetrics();
        unawaited(
          _ensurePageLoaded(
            nextPage,
            metrics.widthPx,
            maxHeightPx: metrics.maxHeightPx,
            preloadNeighbors: true,
          ).catchError((Object _) => ''),
        );
        _verticalProgressDebounce?.cancel();
        _verticalProgressDebounce = Timer(
          const Duration(milliseconds: 350),
          () {
            if (mounted && _ready && _fatalError == null) {
              unawaited(_savePage(_currentPage));
            }
          },
        );
      }
    } else if (notification is ScrollEndNotification) {
      _verticalProgressDebounce?.cancel();
      if (_ready && _fatalError == null && _pageCount > 0) {
        unawaited(_savePage(_currentPage));
      }
    }
  }

  Future<void> _showPageGridSheet() => _runWithPdfModal(() async {
    final sourcePath = _sourcePath;
    if (sourcePath == null || _pageCount <= 0) return;
    _autoHideTimer?.cancel();
    final page = await showPdfPageGridSheet(
      context: context,
      filePath: sourcePath,
      pageCount: _pageCount,
      currentPage: _currentPage,
      bookmarks: _bookmarks,
      renderer: _renderer,
      colors: _overlayColors,
      displayTheme: _displayTheme,
    );
    if (page != null && mounted) await _goToPage(page);
    if (mounted && _chromeVisible) _scheduleChromeAutoHide();
  });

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

  Future<void> _showBookmarks() => _runWithPdfModal(() async {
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
  });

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
  }) => _runWithPdfModal(() async {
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
  });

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

  Future<void> _showPdfSearch({bool useOcr = false}) => _runWithPdfModal(() async {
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
  });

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
  Future<void> _showCurrentPageText({bool forceOcr = false}) =>
      _runWithPdfModal(() async {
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
  });

  Future<void> _showPdfComfortSheet() => _runWithPdfModal(() async {
    _autoHideTimer?.cancel();
    await showAppSheet<void>(
      context: context,
      colors: _overlayColors,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final colors = _overlayColors;
          final dark = AppOverlayTheme.isDark(colors);
          final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.82;

          void refreshSheet() {
            if (sheetContext.mounted) setSheetState(() {});
          }

          return ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: AppSheetSurface(
              colors: colors,
              child: SafeArea(
                top: false,
                bottom: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const AppSheetHeader(
                      title: '阅读设置',
                      subtitle: '支持双指与双击局部高清缩放，设置按当前 PDF 自动记住',
                    ),
                    Divider(
                      height: 1,
                      color: colors.border.withValues(alpha: 0.7),
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(
                          20,
                          16,
                          20,
                          20 + MediaQuery.paddingOf(sheetContext).bottom,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '显示主题',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: colors.secondary,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                for (
                                  var i = 0;
                                  i < PdfDisplayTheme.values.length;
                                  i++
                                ) ...[
                                  if (i > 0) const SizedBox(width: 8),
                                  Expanded(
                                    child: _PdfThemeChip(
                                      theme: PdfDisplayTheme.values[i],
                                      selected:
                                          _displayTheme ==
                                          PdfDisplayTheme.values[i],
                                      colors: colors,
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        unawaited(
                                          _setDisplayTheme(
                                            PdfDisplayTheme.values[i],
                                          ).whenComplete(refreshSheet),
                                        );
                                        refreshSheet();
                                      },
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 18),
                            Text(
                              '阅读方式',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: colors.secondary,
                              ),
                            ),
                            const SizedBox(height: 10),
                            AppSegmentedControl<PdfLayoutMode>(
                              options: const [
                                AppSegmentOption(
                                  value: PdfLayoutMode.paged,
                                  label: '单页翻页',
                                  icon: Icons.auto_stories_outlined,
                                ),
                                AppSegmentOption(
                                  value: PdfLayoutMode.verticalScroll,
                                  label: '连续滚动',
                                  icon: Icons.view_day_outlined,
                                ),
                              ],
                              value: _verticalScroll
                                  ? PdfLayoutMode.verticalScroll
                                  : PdfLayoutMode.paged,
                              colors: colors,
                              variant: AppSegmentedVariant.accent,
                              onChanged: (mode) {
                                final nextVertical =
                                    mode == PdfLayoutMode.verticalScroll;
                                unawaited(
                                  _setVerticalScroll(
                                    nextVertical,
                                  ).whenComplete(refreshSheet),
                                );
                                refreshSheet();
                              },
                            ),
                            const SizedBox(height: 18),
                            Text(
                              '屏幕方向',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: colors.secondary,
                              ),
                            ),
                            const SizedBox(height: 10),
                            AppSegmentedControl<ReaderOrientationMode>(
                              options: const [
                                AppSegmentOption(
                                  value: ReaderOrientationMode.auto,
                                  label: '跟随系统',
                                ),
                                AppSegmentOption(
                                  value: ReaderOrientationMode.portrait,
                                  label: '锁定竖屏',
                                ),
                                AppSegmentOption(
                                  value: ReaderOrientationMode.landscape,
                                  label: '锁定横屏',
                                ),
                              ],
                              value: _readerSettings.orientationMode,
                              colors: colors,
                              variant: AppSegmentedVariant.accent,
                              onChanged: (mode) {
                                unawaited(
                                  _setOrientationMode(
                                    mode,
                                  ).whenComplete(refreshSheet),
                                );
                                refreshSheet();
                              },
                            ),
                            const SizedBox(height: 16),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: Color.alphaBlend(
                                  colors.text.withValues(
                                    alpha: dark ? 0.06 : 0.03,
                                  ),
                                  colors.headerBg,
                                ),
                                borderRadius: BorderRadius.circular(
                                  AppRadius.md,
                                ),
                                border: Border.all(
                                  color: colors.border.withValues(alpha: 0.8),
                                  width: 0.85,
                                ),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  AppRadius.md,
                                ),
                                child: AppSwitchTile(
                                  value: _autoCropMargins,
                                  colors: colors,
                                  secondary: const Icon(Icons.crop_rounded),
                                  title: const Text('自动裁白边'),
                                  subtitle: const Text(
                                    '智能裁去四周空白边距，手机阅读字号更大更清晰',
                                  ),
                                  onChanged: (enabled) {
                                    unawaited(
                                      _setAutoCropMargins(
                                        enabled,
                                      ).whenComplete(refreshSheet),
                                    );
                                    refreshSheet();
                                  },
                                ),
                              ),
                            ),
                          ],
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
    );
    if (mounted && _chromeVisible) _scheduleChromeAutoHide();
  });

  Future<void> _showPdfOutline() => _runWithPdfModal(() async {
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
  });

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
      unawaited(_comfortPrefs.clearForBook(widget.book.id));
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

  String _pageCacheKey(
    int pageIndex,
    int widthPx,
    int maxHeightPx, {
    required bool cropped,
  }) => '$pageIndex:$widthPx:$maxHeightPx:${cropped ? 'crop' : 'full'}';

  PdfContentBounds _effectiveBoundsFor(int pageIndex) {
    if (!_autoCropMargins) return PdfContentBounds.full;
    final bounds = _pageContentBounds[pageIndex];
    if (bounds == null || !bounds.hasMeaningfulCrop) {
      return PdfContentBounds.full;
    }
    return bounds;
  }

  Future<PdfContentBounds> _resolveContentBounds(
    int pageIndex, {
    bool prefetch = false,
  }) {
    final cached = _pageContentBounds[pageIndex];
    if (cached != null) return Future<PdfContentBounds>.value(cached);
    final Object gateway = _renderer;
    final sourcePath = _sourcePath;
    if (sourcePath == null) {
      return Future<PdfContentBounds>.value(PdfContentBounds.full);
    }
    if (gateway is! PdfContentBoundsGateway) {
      return Future<PdfContentBounds>.value(PdfContentBounds.full);
    }
    final PdfContentBoundsGateway boundsGateway = gateway;
    final existing = _boundsTasks[pageIndex];
    if (existing != null) return existing;
    final generation = _cacheGeneration;
    late final Future<PdfContentBounds> task;
    task = () async {
      try {
        final bounds = await boundsGateway.detectPageContentBounds(
          filePath: sourcePath,
          pageIndex: pageIndex,
          prefetch: prefetch,
        );
        if (mounted && generation == _cacheGeneration) {
          _pageContentBounds[pageIndex] = bounds;
          while (_pageContentBounds.length > 256) {
            _pageContentBounds.remove(_pageContentBounds.keys.first);
          }
        }
        return bounds;
      } on PlatformException catch (error) {
        if (error.code == 'PDF_CANCELLED') rethrow;
        return PdfContentBounds.full;
      } on Object {
        return PdfContentBounds.full;
      } finally {
        if (identical(_boundsTasks[pageIndex], task)) {
          _boundsTasks.remove(pageIndex);
        }
      }
    }();
    _boundsTasks[pageIndex] = task;
    return task;
  }

  void _warmPageImage(
    int pageIndex,
    String path, {
    required bool cropped,
  }) {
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
          final aspectKey = _aspectRatioKey(pageIndex, cropped: cropped);
          final oldRatio = _pageAspectRatios[aspectKey];
          final newRatio = img.width / img.height;
          if (_verticalScroll &&
              cropped == _autoCropMargins &&
              pageIndex < _currentPage &&
              _verticalContentWidth > 0 &&
              _verticalScrollController != null &&
              _verticalScrollController!.hasClients) {
            final oldH = _verticalPageHeightForRatio(
              oldRatio,
              _verticalContentWidth,
            );
            final newH = _verticalPageHeightForRatio(
              newRatio,
              _verticalContentWidth,
            );
            final delta = newH - oldH;
            _pageAspectRatios[aspectKey] = newRatio;
            if (delta.abs() > 1.0 && !_programmaticVerticalJump) {
              final controller = _verticalScrollController!;
              final maxExtent = controller.position.maxScrollExtent;
              final nextOffset = (controller.offset + delta)
                  .clamp(0.0, math.max(0.0, maxExtent + math.max(0.0, delta)))
                  .toDouble();
              _programmaticVerticalJump = true;
              try {
                controller.jumpTo(nextOffset);
              } finally {
                _programmaticVerticalJump = false;
              }
            }
          } else {
            _pageAspectRatios[aspectKey] = newRatio;
          }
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
    bool? cropped,
  }) {
    final sourcePath = _sourcePath;
    if (sourcePath == null) {
      return Future<String>.error(const FormatException('PDF 文件路径无效'));
    }
    if (pageIndex < 0 || pageIndex >= _pageCount) {
      return Future<String>.value('');
    }
    final useCrop = cropped ?? _autoCropMargins;
    final normalizedWidth = _normalizeRenderDimension(widthPx);
    final normalizedMaxHeight = _normalizeRenderDimension(
      maxHeightPx ?? (normalizedWidth * 2),
    );
    final key = _pageCacheKey(
      pageIndex,
      normalizedWidth,
      normalizedMaxHeight,
      cropped: useCrop,
    );
    final generation = _cacheGeneration;
    final ready = _readyPagePaths.remove(key);
    if (ready != null) {
      _readyPagePaths[key] = ready;
      if (preloadNeighbors) {
        _preloadNeighbors(
          pageIndex,
          normalizedWidth,
          normalizedMaxHeight,
          cropped: useCrop,
        );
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
                  cropped: useCrop,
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
        late final String path;
        if (useCrop) {
          final bounds = await _resolveContentBounds(
            pageIndex,
            prefetch: prefetch,
          );
          if (!mounted || generation != _cacheGeneration) return '';
          if (bounds.hasMeaningfulCrop) {
            final croppedPath = await _renderer.renderPageRegion(
              filePath: sourcePath,
              pageIndex: pageIndex,
              widthPx: normalizedWidth,
              heightPx: normalizedMaxHeight,
              cropLeft: bounds.left,
              cropTop: bounds.top,
              cropWidth: bounds.width,
              cropHeight: bounds.height,
            );
            if (croppedPath != null && croppedPath.isNotEmpty) {
              path = croppedPath;
            } else {
              path = await _renderer.renderPage(
                filePath: sourcePath,
                pageIndex: pageIndex,
                widthPx: normalizedWidth,
                maxHeightPx: normalizedMaxHeight,
                prefetch: prefetch,
              );
            }
          } else {
            path = await _renderer.renderPage(
              filePath: sourcePath,
              pageIndex: pageIndex,
              widthPx: normalizedWidth,
              maxHeightPx: normalizedMaxHeight,
              prefetch: prefetch,
            );
          }
        } else {
          path = await _renderer.renderPage(
            filePath: sourcePath,
            pageIndex: pageIndex,
            widthPx: normalizedWidth,
            maxHeightPx: normalizedMaxHeight,
            prefetch: prefetch,
          );
        }
        if (!mounted || generation != _cacheGeneration) return path;
        _readyPagePaths.remove(key);
        _readyPagePaths[key] = path;
        if (useCrop) {
          _latestCroppedPagePaths[pageIndex] = path;
        } else {
          _latestFullPagePaths[pageIndex] = path;
        }
        while (_readyPagePaths.length > 18) {
          final evictedKey = _readyPagePaths.keys.first;
          final evictedPath = _readyPagePaths.remove(evictedKey);
          if (evictedPath != null &&
              !_readyPagePaths.values.contains(evictedPath)) {
            unawaited(FileImage(File(evictedPath)).evict());
          }
        }
        _warmPageImage(pageIndex, path, cropped: useCrop);
        MotionService.holdFor(const Duration(milliseconds: 240));
        setState(() {});
        WidgetsBinding.instance.scheduleFrame();
        if (preloadNeighbors) {
          _preloadNeighbors(
            pageIndex,
            normalizedWidth,
            normalizedMaxHeight,
            cropped: useCrop,
          );
        }
        return path;
      } on Object catch (error) {
        final cancelled =
            error is PlatformException && error.code == 'PDF_CANCELLED';
        if (!cancelled && mounted && generation == _cacheGeneration) {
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
    int normalizedMaxHeight, {
    required bool cropped,
  }) {
    if (!mounted || _pageCount <= 1) return;
    final next = pageIndex + 1;
    final prev = pageIndex - 1;
    final nextTwo = pageIndex + 2;
    Future<void> chain = Future<void>.value();
    if (next < _pageCount) {
      chain = chain.then(
        (_) => _ensurePageLoaded(
          next,
          normalizedWidth,
          maxHeightPx: normalizedMaxHeight,
          prefetch: true,
          cropped: cropped,
        ).then<void>((_) {}, onError: (Object _) {}),
      );
    }
    if (prev >= 0) {
      chain = chain.then(
        (_) => _ensurePageLoaded(
          prev,
          normalizedWidth,
          maxHeightPx: normalizedMaxHeight,
          prefetch: true,
          cropped: cropped,
        ).then<void>((_) {}, onError: (Object _) {}),
      );
    }
    if (_verticalScroll && nextTwo < _pageCount) {
      chain = chain.then(
        (_) => _ensurePageLoaded(
          nextTwo,
          normalizedWidth,
          maxHeightPx: normalizedMaxHeight,
          prefetch: true,
          cropped: cropped,
        ).then<void>((_) {}, onError: (Object _) {}),
      );
    }
    unawaited(chain);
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
    if (_activeZoomTile?.pageIndex == pageIndex) {
      _clearZoomTile();
    }
    final controller = _transformControllers[pageIndex];
    if (controller != null && controller.value != Matrix4.identity()) {
      controller.value = Matrix4.identity();
    }
    _zoomedPages.remove(pageIndex);
  }

  void _resetAllZooms() {
    _zoomAnimController.stop();
    _animatingTransformController = null;
    _clearZoomTile();
    for (final controller in _transformControllers.values) {
      if (controller.value != Matrix4.identity()) {
        controller.value = Matrix4.identity();
      }
    }
    _zoomedPages.clear();
  }

  void _invalidateRenderedPages() {
    _clearZoomTile();
    for (final path in _readyPagePaths.values) {
      unawaited(FileImage(File(path)).evict());
    }
    for (final path in _latestFullPagePaths.values) {
      unawaited(FileImage(File(path)).evict());
    }
    for (final path in _latestCroppedPagePaths.values) {
      unawaited(FileImage(File(path)).evict());
    }
    _cacheGeneration++;
    _readyPagePaths.clear();
    _latestFullPagePaths.clear();
    _latestCroppedPagePaths.clear();
    _pageContentBounds.clear();
    _boundsTasks.clear();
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

  Rect _fittedImageRect(
    Size viewportSize,
    double imageAspect, {
    double verticalInset = _pageInset,
  }) {
    final availW = viewportSize.width - _pageInset * 2;
    final availH = viewportSize.height - verticalInset * 2;
    if (availW <= 0 || availH <= 0 || imageAspect <= 0) {
      return Rect.zero;
    }
    final viewAspect = availW / availH;
    if (viewAspect > imageAspect) {
      final height = availH;
      final width = height * imageAspect;
      return Rect.fromLTWH(
        _pageInset + (availW - width) / 2,
        verticalInset,
        width,
        height,
      );
    }
    final width = availW;
    final height = width / imageAspect;
    return Rect.fromLTWH(
      _pageInset,
      verticalInset + (availH - height) / 2,
      width,
      height,
    );
  }

  void _handleDoubleTapZoom(
    int pageIndex,
    Size viewportSize, {
    double verticalInset = _pageInset,
  }) {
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
        _scheduleZoomTileRender(
          pageIndex,
          viewportSize,
          verticalInset: verticalInset,
        );
      }),
    );
  }

  void _scheduleZoomTileRender(
    int pageIndex,
    Size viewportSize, {
    double verticalInset = _pageInset,
  }) {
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
      unawaited(
        _renderHighDpiZoomTile(
          pageIndex,
          viewportSize,
          verticalInset: verticalInset,
        ),
      );
    });
  }

  Future<void> _renderHighDpiZoomTile(
    int pageIndex,
    Size viewportSize, {
    double verticalInset = _pageInset,
  }) async {
    final sourcePath = _sourcePath;
    if (!mounted ||
        sourcePath == null ||
        (!_verticalScroll && pageIndex != _currentPage) ||
        viewportSize.width <= 0 ||
        viewportSize.height <= 0) {
      return;
    }
    final controller = _transformControllers[pageIndex];
    if (controller == null) return;
    final matrix = controller.value;
    final scale = matrix.getMaxScaleOnAxis();
    if (scale <= 1.28) return;

    final cropped = _autoCropMargins;
    final imageAspect = _aspectRatioFor(pageIndex, cropped: cropped);
    if (imageAspect == null || imageAspect <= 0) return;
    final imageRect = _fittedImageRect(
      viewportSize,
      imageAspect,
      verticalInset: verticalInset,
    );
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

    var localLeft = ((visible.left - imageRect.left) / imageRect.width).clamp(
      0.0,
      1.0,
    );
    var localTop = ((visible.top - imageRect.top) / imageRect.height).clamp(
      0.0,
      1.0,
    );
    var localRight = ((visible.right - imageRect.left) / imageRect.width).clamp(
      0.0,
      1.0,
    );
    var localBottom = ((visible.bottom - imageRect.top) / imageRect.height)
        .clamp(0.0, 1.0);
    // Add modest overscan so small drags remain crisp before the next re-tile.
    final padX = (localRight - localLeft) * 0.08;
    final padY = (localBottom - localTop) * 0.08;
    localLeft = (localLeft - padX).clamp(0.0, 1.0);
    localTop = (localTop - padY).clamp(0.0, 1.0);
    localRight = (localRight + padX).clamp(0.0, 1.0);
    localBottom = (localBottom + padY).clamp(0.0, 1.0);
    final localWidth = localRight - localLeft;
    final localHeight = localBottom - localTop;
    if (localWidth < 0.04 || localHeight < 0.04) return;

    final dpr = MediaQuery.devicePixelRatioOf(context);
    final targetWidthPx = (localWidth * imageRect.width * scale * dpr)
        .round()
        .clamp(512, 2400);
    final targetHeightPx = (localHeight * imageRect.height * scale * dpr)
        .round()
        .clamp(512, 2400);

    // Map local cropped-image coordinates back into full-page [0..1] space.
    final baseBounds = _effectiveBoundsFor(pageIndex);
    final pageCropLeft = (baseBounds.left + localLeft * baseBounds.width)
        .clamp(0.0, 0.99);
    final pageCropTop = (baseBounds.top + localTop * baseBounds.height).clamp(
      0.0,
      0.99,
    );
    final pageCropWidth = (localWidth * baseBounds.width).clamp(
      0.01,
      1.0 - pageCropLeft,
    );
    final pageCropHeight = (localHeight * baseBounds.height).clamp(
      0.01,
      1.0 - pageCropTop,
    );

    final serial = ++_zoomTileSerial;
    final generation = _cacheGeneration;
    try {
      final path = await _renderer.renderPageRegion(
        filePath: sourcePath,
        pageIndex: pageIndex,
        widthPx: targetWidthPx,
        heightPx: targetHeightPx,
        cropLeft: pageCropLeft,
        cropTop: pageCropTop,
        cropWidth: pageCropWidth,
        cropHeight: pageCropHeight,
      );
      if (!mounted ||
          serial != _zoomTileSerial ||
          generation != _cacheGeneration ||
          cropped != _autoCropMargins ||
          (!_verticalScroll && pageIndex != _currentPage) ||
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
            localLeft,
            localTop,
            localWidth,
            localHeight,
          ),
          generation: generation,
          cropped: cropped,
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
    int maxHeightPx, {
    required bool cropped,
  }) {
    final healToken = '$key:$_cacheGeneration';
    if (!_autoHealedKeys.add(healToken)) return;
    final badPath = _readyPagePaths.remove(key);
    if (badPath != null) {
      unawaited(FileImage(File(badPath)).evict());
      if (cropped) {
        if (_latestCroppedPagePaths[pageIndex] == badPath) {
          _latestCroppedPagePaths.remove(pageIndex);
        }
      } else {
        if (_latestFullPagePaths[pageIndex] == badPath) {
          _latestFullPagePaths.remove(pageIndex);
        }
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
          cropped: cropped,
        ).catchError((Object _) => ''),
      );
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_volumeKeySub?.cancel());
    _volumeKeySub = null;
    unawaited(ReaderErgonomicsService.setVolumeKeyCapture(false));
    unawaited(ReaderErgonomicsService.setBrightness(null));
    unawaited(_sessionTracker?.dispose());
    _sessionTracker = null;
    _windowController.removeListener(_onWindowMetricsChanged);
    _searchSerial++;
    _autoHideTimer?.cancel();
    _verticalProgressDebounce?.cancel();
    _zoomTileDebounce?.cancel();
    _zoomAnimController.dispose();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppToast.hideCurrent();
    });
    if (_ready && _fatalError == null && _pageCount > 0) {
      unawaited(_savePage(_currentPage));
    }
    unawaited(_setWakelock(false));
    unawaited(
      ReaderWindowController.setOrientationLock(
        _orientationOwner,
        ReaderOrientationLock.auto,
      ),
    );
    if (widget.book.isPrivate) {
      unawaited(ReaderWindowController.setSecure(this, false));
    }
    _clearZoomTile();
    for (final path in _readyPagePaths.values) {
      unawaited(FileImage(File(path)).evict());
    }
    for (final path in _latestFullPagePaths.values) {
      unawaited(FileImage(File(path)).evict());
    }
    for (final path in _latestCroppedPagePaths.values) {
      unawaited(FileImage(File(path)).evict());
    }
    final sourcePath = _sourcePath;
    if (sourcePath != null) {
      unawaited(_renderer.closeDocument(sourcePath));
    }
    unawaited(_renderer.cancelSearch());
    _cacheGeneration++;
    _readyPagePaths.clear();
    _latestFullPagePaths.clear();
    _latestCroppedPagePaths.clear();
    _pageContentBounds.clear();
    _boundsTasks.clear();
    _pageAspectRatios.clear();
    _autoHealedKeys.clear();
    _pageErrors.clear();
    _renderTasks.clear();
    for (final controller in _transformControllers.values) {
      controller.dispose();
    }
    _transformControllers.clear();
    _pageController?.dispose();
    _verticalScrollController?.dispose();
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
      unawaited(ReaderErgonomicsService.setVolumeKeyCapture(false));
      if (_ready && _fatalError == null) unawaited(_savePage(_currentPage));
    } else {
      _syncVolumeKeyCapture();
      if (_chromeVisible && ModalRoute.of(context)?.isCurrent == true) {
        _scheduleChromeAutoHide();
      }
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
      child: ReaderEyeShieldOverlay(
        extraDimLevel: _readerSettings.extraDimLevel,
        warmEyeShield: _readerSettings.warmEyeShield,
        child: Scaffold(
          backgroundColor: _pdfPageBackground,
          resizeToAvoidBottomInset: false,
          body: LayoutBuilder(
            builder: (context, constraints) => Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: _handlePdfPointerDown,
              onPointerMove: (event) =>
                  _handlePdfPointerMove(event, constraints.maxHeight),
              onPointerUp: (event) => _handlePdfPointerEnd(event.pointer),
              onPointerCancel: (event) => _handlePdfPointerEnd(event.pointer),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (_suppressNextChromeTap) {
                    _suppressNextChromeTap = false;
                    return;
                  }
                  _sessionTracker?.recordUserActivity();
                  _toggleChrome();
                },
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (!_ready || controller == null)
                      const Center(child: CircularProgressIndicator())
                    else if (_fatalError != null)
                      _buildError(_fatalError!, allowDelete: true)
                    else if (_pageCount <= 0 || _sourcePath == null)
                      _buildError('PDF 文件数据不完整', allowDelete: true)
                    else if (_verticalScroll)
                      _buildContinuousVerticalReader(contentInsets)
                    else
                      _buildHorizontalPagedReader(controller, contentInsets),

                    // ── Whisper-quiet micro status footer (when chrome hidden) ──
                    if (_ready &&
                        _fatalError == null &&
                        _pageCount > 0 &&
                        !_chromeVisible &&
                        _readerSettings.showReadingStatusBar)
                      _buildMicroProgressIndicator(contentInsets, mediaPadding),

                    // ── Transient left-edge brightness HUD ──
                    Positioned(
                      left: contentInsets.left + 16,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: ReaderBrightnessHud(
                          colors: _overlayColors,
                          brightness: _readerBrightness ?? _brightnessHudValue,
                          visible: _brightnessHudVisible,
                          isDragging: _brightnessDragging,
                          isSystemAuto: _readerBrightness == null,
                          onAutoHide: () {
                            if (mounted &&
                                !_brightnessDragging &&
                                _brightnessHudVisible) {
                              setState(() => _brightnessHudVisible = false);
                            }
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
          ),
        ),
      ),
    );
  }

  Widget _buildHorizontalPagedReader(
    PageController controller,
    EdgeInsets contentInsets,
  ) {
    return PageView.builder(
      key: const ValueKey<String>('pdf_paged_view'),
      controller: controller,
      itemCount: _pageCount,
      physics: _zoomedPages.contains(_currentPage)
          ? const NeverScrollableScrollPhysics()
          : null,
      onPageChanged: (page) {
        final prev = _currentPage;
        _resetZoomForPage(prev);
        _sessionTracker?.recordUserActivity();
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
              return const Center(child: CircularProgressIndicator());
            }
            final viewportSize = Size(
              constraints.maxWidth,
              constraints.maxHeight,
            );
            if (_lastPageViewportSize != Size.zero &&
                (_lastPageViewportSize.width - viewportSize.width).abs() > 12 &&
                _zoomedPages.contains(pageIndex)) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _resetZoomForPage(pageIndex);
              });
            }
            _lastPageViewportSize = viewportSize;

            return _buildPageCanvas(
              pageIndex: pageIndex,
              viewportSize: viewportSize,
              verticalInset: _pageInset,
              allowUnzoomedPan: true,
            );
          },
        ),
      ),
    );
  }

  Widget _buildContinuousVerticalReader(EdgeInsets contentInsets) {
    final scrollController = _verticalScrollController ??= ScrollController(
      initialScrollOffset: _verticalOffsetForPage(
        _currentPage,
        _resolveInitialVerticalContentWidth(),
      ),
    );
    return AnimatedContainer(
      duration: AppMotion.normal,
      curve: AppMotion.standard,
      color: _pdfPageBackground,
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (!constraints.maxWidth.isFinite ||
              constraints.maxWidth <= 0 ||
              !constraints.maxHeight.isFinite ||
              constraints.maxHeight <= 0) {
            return const Center(child: CircularProgressIndicator());
          }
          final viewportWidth = constraints.maxWidth - contentInsets.horizontal;
          final contentWidth = math.max(120.0, viewportWidth - _pageInset * 2);
          if ((_verticalContentWidth - contentWidth).abs() > 12 &&
              _zoomedPages.isNotEmpty) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _resetAllZooms();
            });
          }
          _verticalContentWidth = contentWidth;

          return NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              _handleVerticalScrollNotification(notification);
              return false;
            },
            child: ListView.builder(
              key: const ValueKey<String>('pdf_vertical_scroll_view'),
              controller: scrollController,
              padding: EdgeInsets.only(
                left: contentInsets.left,
                top: contentInsets.top + _pageInset,
                right: contentInsets.right,
                bottom: contentInsets.bottom + 36,
              ),
              scrollCacheExtent: ScrollCacheExtent.pixels(
                constraints.maxHeight * 0.9,
              ),
              physics: _zoomedPages.isNotEmpty || _brightnessDragging
                  ? const NeverScrollableScrollPhysics()
                  : null,
              itemCount: _pageCount,
              itemExtentBuilder: (index, _) =>
                  _verticalItemExtent(index, contentWidth),
              itemBuilder: (context, pageIndex) {
                final pageHeight = _verticalPageHeight(pageIndex, contentWidth);
                final gap = pageIndex < _pageCount - 1 ? _verticalPageGap : 0.0;
                final slotSize = Size(viewportWidth, pageHeight);
                return Padding(
                  padding: EdgeInsets.only(bottom: gap),
                  child: _buildPageCanvas(
                    pageIndex: pageIndex,
                    viewportSize: slotSize,
                    verticalInset: 0.0,
                    allowUnzoomedPan: false,
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Widget _buildPageCanvas({
    required int pageIndex,
    required Size viewportSize,
    required double verticalInset,
    required bool allowUnzoomedPan,
  }) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cropped = _autoCropMargins;
    final normalizedWidth = _normalizeRenderDimension(
      (viewportSize.width * dpr).round(),
    );
    final normalizedMaxHeight = _normalizeRenderDimension(
      (viewportSize.height * dpr * 1.15).round(),
    );
    final key = _pageCacheKey(
      pageIndex,
      normalizedWidth,
      normalizedMaxHeight,
      cropped: cropped,
    );
    final latestMap = cropped ? _latestCroppedPagePaths : _latestFullPagePaths;
    final readyPath = _readyPagePaths[key] ?? latestMap[pageIndex];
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
          cropped: cropped,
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
      return const Center(child: CircularProgressIndicator());
    }

    final zoomTile =
        _activeZoomTile != null &&
            _activeZoomTile!.pageIndex == pageIndex &&
            _activeZoomTile!.generation == _cacheGeneration &&
            _activeZoomTile!.cropped == cropped
        ? _activeZoomTile
        : null;
    final imageAspect = _aspectRatioFor(pageIndex, cropped: cropped);
    final imageRect = imageAspect != null
        ? _fittedImageRect(
            viewportSize,
            imageAspect,
            verticalInset: verticalInset,
          )
        : Rect.zero;
    final isZoomed = _zoomedPages.contains(pageIndex);

    final pageChild = SizedBox(
      width: viewportSize.width,
      height: viewportSize.height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: _pageInset,
              vertical: verticalInset,
            ),
            child: Center(
              child: Image.file(
                File(readyPath),
                key: ValueKey<String>('$readyPath:$_cacheGeneration'),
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
                  return const Center(child: CircularProgressIndicator());
                },
                errorBuilder: (_, _, _) {
                  if (!File(readyPath).existsSync() &&
                      !_autoHealedKeys.contains('$key:$_cacheGeneration')) {
                    _autoHealMissingCacheFile(
                      pageIndex,
                      key,
                      normalizedWidth,
                      normalizedMaxHeight,
                      cropped: cropped,
                    );
                    return const Center(child: CircularProgressIndicator());
                  }
                  return _buildError(
                    '页面图像读取失败',
                    onRetry: () => _retryPage(pageIndex),
                  );
                },
              ),
            ),
          ),
          if (zoomTile != null && !imageRect.isEmpty)
            Positioned(
              left:
                  imageRect.left +
                  zoomTile.normalizedCrop.left * imageRect.width,
              top:
                  imageRect.top +
                  zoomTile.normalizedCrop.top * imageRect.height,
              width: zoomTile.normalizedCrop.width * imageRect.width,
              height: zoomTile.normalizedCrop.height * imageRect.height,
              child: IgnorePointer(
                child: Image.file(
                  File(zoomTile.path),
                  key: ValueKey<String>(zoomTile.path),
                  fit: BoxFit.fill,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.medium,
                  frameBuilder: (_, child, frame, wasSync) =>
                      (wasSync || frame != null)
                      ? _applyPdfDisplayTheme(child)
                      : const SizedBox.shrink(),
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
        ],
      ),
    );

    if (!allowUnzoomedPan) {
      return _PdfPinchToZoomGate(
        controller: _transformControllerFor(pageIndex),
        isZoomed: isZoomed,
        viewportSize: viewportSize,
        onDoubleTapDown: (details) {
          _lastDoubleTapLocalPosition = details.localPosition;
        },
        onDoubleTap: () => _handleDoubleTapZoom(
          pageIndex,
          viewportSize,
          verticalInset: verticalInset,
        ),
        onInteractionStart: () {
          _zoomAnimController.stop();
          _animatingTransformController = null;
          _zoomTileDebounce?.cancel();
        },
        onInteractionEnd: () {
          _scheduleZoomTileRender(
            pageIndex,
            viewportSize,
            verticalInset: verticalInset,
          );
        },
        child: pageChild,
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onDoubleTapDown: (details) {
        _lastDoubleTapLocalPosition = details.localPosition;
      },
      onDoubleTap: () => _handleDoubleTapZoom(
        pageIndex,
        viewportSize,
        verticalInset: verticalInset,
      ),
      child: InteractiveViewer(
        transformationController: _transformControllerFor(pageIndex),
        minScale: 1,
        maxScale: 5,
        boundaryMargin: EdgeInsets.zero,
        onInteractionStart: (_) {
          _zoomAnimController.stop();
          _animatingTransformController = null;
          _zoomTileDebounce?.cancel();
        },
        onInteractionEnd: (_) {
          _scheduleZoomTileRender(
            pageIndex,
            viewportSize,
            verticalInset: verticalInset,
          );
        },
        child: pageChild,
      ),
    );
  }

  Widget _buildMicroProgressIndicator(
    EdgeInsets contentInsets,
    EdgeInsets mediaPadding,
  ) {
    final safeBottom = math.max(contentInsets.bottom, mediaPadding.bottom);
    final pageNumber = (_currentPage + 1).clamp(1, _pageCount);
    final percent = ((pageNumber / _pageCount) * 100).round().clamp(0, 100);
    final label = '$pageNumber / $_pageCount · $percent%';

    return Positioned(
      left: 0,
      right: 0,
      bottom: safeBottom + 2,
      child: ReaderStatusFooter(
        colors: _statusFooterColors,
        progressText: label,
        bookProgressFraction: _pageCount > 0
            ? (_currentPage + 1) / _pageCount
            : 0.0,
        horizontalPadding: math.max(16.0, contentInsets.left + 12.0),
      ),
    );
  }

  Widget _buildTopBar(EdgeInsets chromeInsets) {
    final displayPage = (_sliderPage ?? _currentPage).clamp(
      0,
      math.max(0, _pageCount - 1),
    );
    final hasBookmark = _bookmarks.contains(_currentPage);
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
                    if (_fatalError == null && _pageCount > 0)
                      IconButton(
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
                          inactiveColor: Colors.white,
                          size: 22,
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
                          case 'page-grid':
                            unawaited(_showPageGridSheet());
                          case 'bookmarks':
                            unawaited(_showBookmarks());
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
                          value: 'page-grid',
                          label: '页面总览',
                          icon: Icons.grid_view_rounded,
                        ),
                        AppMenuEntry(
                          value: 'bookmarks',
                          label: '书签与笔记',
                          icon: Icons.bookmarks_outlined,
                        ),
                        AppMenuEntry(
                          value: 'page-text',
                          label: '选择本页文字',
                          icon: Icons.text_fields_rounded,
                          dividerBefore: true,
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
                      Tooltip(
                        message: '页面总览',
                        child: TextButton(
                          key: const ValueKey<String>(
                            'pdf_page_counter_button',
                          ),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            minimumSize: const Size(0, 36),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            backgroundColor: Colors.white.withValues(
                              alpha: 0.10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                AppRadius.pill,
                              ),
                              side: BorderSide(
                                color: Colors.white.withValues(alpha: 0.16),
                                width: 0.8,
                              ),
                            ),
                          ),
                          onPressed: _showPageGridSheet,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.grid_view_rounded,
                                color: Colors.white70,
                                size: 14,
                              ),
                              const SizedBox(width: 5),
                              AnimatedRollingText(
                                '${sliderPage + 1} / $_pageCount',
                                numericValue: sliderPage + 1,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Expanded(
                        child: _PdfBarAction(
                          tooltip: 'PDF 大纲',
                          label: '大纲',
                          icon: const Icon(
                            Icons.toc_rounded,
                            color: Colors.white70,
                            size: 22,
                          ),
                          onTap: _showPdfOutline,
                        ),
                      ),
                      Expanded(
                        child: _PdfBarAction(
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
                      ),
                      Expanded(
                        child: _PdfBarAction(
                          tooltip: _autoCropMargins ? '关闭自动裁白边' : '开启自动裁白边',
                          label: '裁白边',
                          active: _autoCropMargins,
                          activeColor: Colors.amberAccent,
                          icon: Icon(
                            Icons.crop_rounded,
                            color: _autoCropMargins
                                ? Colors.amberAccent
                                : Colors.white70,
                            size: 21,
                          ),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            _autoHideTimer?.cancel();
                            unawaited(
                              _setAutoCropMargins(
                                !_autoCropMargins,
                                showFeedbackToast: true,
                              ),
                            );
                            if (_chromeVisible) _scheduleChromeAutoHide();
                          },
                        ),
                      ),
                      Expanded(
                        child: _PdfBarAction(
                          tooltip: _verticalScroll ? '切换为单页翻页' : '切换为连续滚动',
                          label: _verticalScroll ? '滚动' : '翻页',
                          active: _verticalScroll,
                          activeColor: Colors.lightBlueAccent,
                          icon: Icon(
                            _verticalScroll
                                ? Icons.view_day_outlined
                                : Icons.auto_stories_outlined,
                            color: _verticalScroll
                                ? Colors.lightBlueAccent
                                : Colors.white70,
                            size: 21,
                          ),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            _autoHideTimer?.cancel();
                            unawaited(
                              _setVerticalScroll(
                                !_verticalScroll,
                                showFeedbackToast: true,
                              ),
                            );
                            if (_chromeVisible) _scheduleChromeAutoHide();
                          },
                        ),
                      ),
                      Expanded(
                        child: _PdfBarAction(
                          tooltip: '阅读设置',
                          label: '设置',
                          icon: const Icon(
                            Icons.tune_rounded,
                            color: Colors.white70,
                            size: 21,
                          ),
                          onTap: _showPdfComfortSheet,
                        ),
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
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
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

class _PdfThemeChip extends StatelessWidget {
  const _PdfThemeChip({
    required this.theme,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final PdfDisplayTheme theme;
  final bool selected;
  final ReaderThemeColors colors;
  final VoidCallback onTap;

  String get _shortLabel => switch (theme) {
    PdfDisplayTheme.original => '原色',
    PdfDisplayTheme.paper => '纸张',
    PdfDisplayTheme.dark => '深色',
    PdfDisplayTheme.black => '纯黑',
  };

  Color get _swatchFill => switch (theme) {
    PdfDisplayTheme.original => const Color(0xFFFFFFFF),
    PdfDisplayTheme.paper => const Color(0xFFF3E7CF),
    PdfDisplayTheme.dark => const Color(0xFF232528),
    PdfDisplayTheme.black => const Color(0xFF000000),
  };

  Color get _swatchBorder => switch (theme) {
    PdfDisplayTheme.original => const Color(0xFFB8B0A6),
    PdfDisplayTheme.paper => const Color(0xFFCBBBA0),
    PdfDisplayTheme.dark => const Color(0xFF555960),
    PdfDisplayTheme.black => const Color(0xFF5E5852),
  };

  @override
  Widget build(BuildContext context) {
    final dark = AppOverlayTheme.isDark(colors);
    final bg = selected
        ? colors.accent.withValues(alpha: dark ? 0.16 : 0.10)
        : Color.alphaBlend(
            colors.text.withValues(alpha: dark ? 0.06 : 0.03),
            colors.headerBg,
          );
    final borderColor = selected
        ? colors.accent
        : colors.border.withValues(alpha: 0.85);
    final labelColor = selected ? colors.accent : colors.text;

    return Semantics(
      button: true,
      selected: selected,
      label: theme.label,
      child: PressableScale(
        pressedScale: 0.95,
        child: Material(
          color: bg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
            side: BorderSide(
              color: borderColor,
              width: selected ? 1.6 : 0.85,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: _swatchFill,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected ? colors.accent : _swatchBorder,
                        width: selected ? 2.0 : 1.2,
                      ),
                    ),
                    child: selected
                        ? Icon(
                            Icons.check_rounded,
                            size: 14,
                            color: theme == PdfDisplayTheme.original ||
                                    theme == PdfDisplayTheme.paper
                                ? const Color(0xFF3D3229)
                                : Colors.white,
                          )
                        : null,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _shortLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: labelColor,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lets single-finger vertical drags pass straight to an enclosing [ListView]
/// while unzoomed (`isZoomed == false`), yet still enables both double-tap 2.5x
/// zoom and 2-finger pinch-to-zoom with zero gesture-arena conflict.
class _PdfPinchToZoomGate extends StatefulWidget {
  const _PdfPinchToZoomGate({
    required this.controller,
    required this.isZoomed,
    required this.viewportSize,
    required this.onDoubleTapDown,
    required this.onDoubleTap,
    required this.onInteractionStart,
    required this.onInteractionEnd,
    required this.child,
  });

  final TransformationController controller;
  final bool isZoomed;
  final Size viewportSize;
  final GestureTapDownCallback onDoubleTapDown;
  final VoidCallback onDoubleTap;
  final VoidCallback onInteractionStart;
  final VoidCallback onInteractionEnd;
  final Widget child;

  @override
  State<_PdfPinchToZoomGate> createState() => _PdfPinchToZoomGateState();
}

class _PdfPinchToZoomGateState extends State<_PdfPinchToZoomGate> {
  final Map<int, Offset> _pointers = <int, Offset>{};
  double? _pinchStartDistance;
  Offset? _pinchStartFocal;
  bool _pinchActive = false;

  void _endPinchIfNeeded() {
    if (_pinchActive && _pointers.length < 2) {
      _pinchActive = false;
      _pinchStartDistance = null;
      _pinchStartFocal = null;
      widget.onInteractionEnd();
    }
  }

  @override
  Widget build(BuildContext context) {
    final useInteractiveViewer = widget.isZoomed && !_pinchActive;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        _pointers[event.pointer] = event.localPosition;
        if (!widget.isZoomed && _pointers.length == 2) {
          final pts = _pointers.values.toList(growable: false);
          final dist = (pts[0] - pts[1]).distance;
          if (dist > 12.0) {
            _pinchStartDistance = dist;
            _pinchStartFocal = (pts[0] + pts[1]) * 0.5;
            _pinchActive = true;
            widget.onInteractionStart();
          }
        }
      },
      onPointerMove: (event) {
        if (!_pointers.containsKey(event.pointer)) return;
        _pointers[event.pointer] = event.localPosition;
        if (_pinchActive && _pointers.length == 2) {
          final startDist = _pinchStartDistance;
          final focal = _pinchStartFocal;
          if (startDist != null && startDist > 12.0 && focal != null) {
            final pts = _pointers.values.toList(growable: false);
            final scale = ((pts[0] - pts[1]).distance / startDist)
                .clamp(1.0, 5.0)
                .toDouble();
            if (scale > 1.03 || widget.isZoomed) {
              final w = widget.viewportSize.width;
              final h = widget.viewportSize.height;
              final tx = (focal.dx * (1.0 - scale))
                  .clamp(-w * (scale - 1.0), 0.0)
                  .toDouble();
              final ty = (focal.dy * (1.0 - scale))
                  .clamp(-h * (scale - 1.0), 0.0)
                  .toDouble();
              widget.controller.value = Matrix4.identity()
                ..translateByDouble(tx, ty, 0.0, 1.0)
                ..scaleByDouble(scale, scale, 1.0, 1.0);
            }
          }
        }
      },
      onPointerUp: (event) {
        _pointers.remove(event.pointer);
        if (_pinchActive && _pointers.length < 2) {
          setState(_endPinchIfNeeded);
        }
      },
      onPointerCancel: (event) {
        _pointers.remove(event.pointer);
        if (_pinchActive && _pointers.length < 2) {
          setState(_endPinchIfNeeded);
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onDoubleTapDown: widget.onDoubleTapDown,
        onDoubleTap: widget.onDoubleTap,
        child: useInteractiveViewer
            ? InteractiveViewer(
                transformationController: widget.controller,
                minScale: 1,
                maxScale: 5,
                boundaryMargin: EdgeInsets.zero,
                onInteractionStart: (_) => widget.onInteractionStart(),
                onInteractionEnd: (_) => widget.onInteractionEnd(),
                child: widget.child,
              )
            : ClipRect(
                child: AnimatedBuilder(
                  animation: widget.controller,
                  child: widget.child,
                  builder: (_, child) => Transform(
                    transform: widget.controller.value,
                    child: child,
                  ),
                ),
              ),
      ),
    );
  }
}
