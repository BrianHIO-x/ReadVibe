import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/reader_settings.dart';
import '../services/pdf_renderer_service.dart';
import '../theme/app_motion.dart';
import '../theme/app_overlay_theme.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import 'app_segmented_control.dart';
import 'app_sheet.dart';
import 'pressable_scale.dart';

/// Opens the visual PDF thumbnail page grid & quick-jump sheet.
///
/// Returns the zero-based `pageIndex` chosen by the user (either by tapping a
/// thumbnail card or submitting the inline quick-jump bar), or `null` when
/// dismissed.
Future<int?> showPdfPageGridSheet({
  required BuildContext context,
  required String filePath,
  required int pageCount,
  required int currentPage,
  required Set<int> bookmarks,
  required PdfRendererGateway renderer,
  required ReaderThemeColors colors,
  PdfDisplayTheme displayTheme = PdfDisplayTheme.original,
}) => showAppSheet<int>(
  context: context,
  colors: colors,
  builder: (sheetContext) => Padding(
    padding: EdgeInsets.only(
      bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
    ),
    child: DraggableScrollableSheet(
      initialChildSize: 0.82,
      maxChildSize: 0.94,
      minChildSize: 0.45,
      expand: false,
      builder: (_, scrollController) => PdfPageGridSheet(
        filePath: filePath,
        pageCount: pageCount,
        currentPage: currentPage,
        bookmarks: bookmarks,
        renderer: renderer,
        colors: colors,
        displayTheme: displayTheme,
        scrollController: scrollController,
      ),
    ),
  ),
);

/// Visual thumbnail page grid & numeric quick-jump sheet for PDF navigation.
///
/// Lazily renders low-resolution thumbnails (`widthPx: 240`, `maxHeightPx: 360`,
/// `prefetch: true`) via [PdfRendererGateway.renderPage] with bounded render
/// concurrency (`<= 3` in-flight) and a bounded LRU cache (`<= 48` thumbnails)
/// that cleanly evicts [FileImage] entries on eviction and [dispose].
class PdfPageGridSheet extends StatefulWidget {
  const PdfPageGridSheet({
    super.key,
    required this.filePath,
    required this.pageCount,
    required this.currentPage,
    required this.bookmarks,
    required this.renderer,
    required this.colors,
    this.displayTheme = PdfDisplayTheme.original,
    this.scrollController,
    this.onSelectPage,
  });

  static const int thumbnailWidthPx = 240;
  static const int thumbnailMaxHeightPx = 360;
  static const int maxConcurrentRenders = 3;
  static const int maxCachedThumbnails = 48;

  final String filePath;
  final int pageCount;
  final int currentPage;
  final Set<int> bookmarks;
  final PdfRendererGateway renderer;
  final ReaderThemeColors colors;
  final PdfDisplayTheme displayTheme;
  final ScrollController? scrollController;
  final ValueChanged<int>? onSelectPage;

  @override
  State<PdfPageGridSheet> createState() => _PdfPageGridSheetState();
}

class _PdfPageGridSheetState extends State<PdfPageGridSheet> {
  static const double _gridTopPadding = 12.0;
  static const double _mainAxisSpacing = 14.0;
  static const double _thumbnailAspectRatio = 0.72;

  final TextEditingController _jumpController = TextEditingController();
  final LinkedHashMap<int, String> _thumbnailPaths =
      LinkedHashMap<int, String>();
  final Set<int> _inFlight = <int>{};
  final List<int> _pendingQueue = <int>[];
  final Set<int> _visiblePages = <int>{};
  final Set<int> _failedPages = <int>{};

  ScrollController? _ownedScrollController;
  late Set<int> _validBookmarks;
  late List<int> _sortedBookmarks;
  bool _bookmarksOnly = false;
  String? _jumpError;
  bool _didInitialAutoScroll = false;
  bool _deferQueuePump = false;
  int _lastCrossAxisCount = 3;
  double _lastRowExtent = 0.0;
  double _lastViewportHeight = 0.0;

  ScrollController get _scrollController =>
      widget.scrollController ?? (_ownedScrollController ??= ScrollController());

  int get _safeCurrentPage => widget.pageCount > 0
      ? widget.currentPage.clamp(0, widget.pageCount - 1)
      : 0;

  @override
  void initState() {
    super.initState();
    _syncBookmarks();
    if (_safeCurrentPage == 0 || widget.pageCount <= 0) {
      _didInitialAutoScroll = true;
      _deferQueuePump = false;
    } else {
      _deferQueuePump = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _performInitialAutoScroll();
      });
    }
  }

  @override
  void didUpdateWidget(covariant PdfPageGridSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bookmarks != widget.bookmarks ||
        oldWidget.pageCount != widget.pageCount) {
      _syncBookmarks();
    }
  }

  void _syncBookmarks() {
    _validBookmarks = widget.bookmarks
        .where((page) => page >= 0 && page < widget.pageCount)
        .toSet();
    _sortedBookmarks = _validBookmarks.toList()..sort();
  }

  void _performInitialAutoScroll() {
    if (!mounted || _didInitialAutoScroll) return;
    _didInitialAutoScroll = true;
    var jumped = false;
    if (!_bookmarksOnly &&
        widget.pageCount > 0 &&
        _lastRowExtent > 0 &&
        _lastCrossAxisCount > 0 &&
        _scrollController.hasClients) {
      final position = _scrollController.position;
      if (position.hasContentDimensions && position.hasViewportDimension) {
        final row = _safeCurrentPage ~/ _lastCrossAxisCount;
        final viewportH = _lastViewportHeight > 0
            ? _lastViewportHeight
            : position.viewportDimension;
        final rawOffset =
            _gridTopPadding + row * _lastRowExtent - viewportH * 0.22;
        final target = rawOffset
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble();
        if ((position.pixels - target).abs() > 1.0) {
          _pendingQueue.clear();
          _scrollController.jumpTo(target);
          jumped = true;
        }
      }
    }
    if (jumped) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _deferQueuePump = false;
        _pumpQueue();
      });
    } else {
      _deferQueuePump = false;
      _pumpQueue();
    }
  }

  void _onTileAttached(int pageIndex) {
    _visiblePages.add(pageIndex);
    _requestThumbnail(pageIndex);
  }

  void _onTileDetached(int pageIndex) {
    _visiblePages.remove(pageIndex);
    _pendingQueue.remove(pageIndex);
  }

  void _requestThumbnail(int pageIndex) {
    if (pageIndex < 0 || pageIndex >= widget.pageCount) return;
    final cached = _thumbnailPaths.remove(pageIndex);
    if (cached != null) {
      _thumbnailPaths[pageIndex] = cached;
      return;
    }
    if (_failedPages.contains(pageIndex) ||
        _inFlight.contains(pageIndex) ||
        _pendingQueue.contains(pageIndex)) {
      return;
    }
    _pendingQueue.add(pageIndex);
    if (!_deferQueuePump) {
      _pumpQueue();
    }
  }

  void _pumpQueue() {
    if (!mounted) return;
    while (_inFlight.length < PdfPageGridSheet.maxConcurrentRenders &&
        _pendingQueue.isNotEmpty) {
      final nextIndex = _takeNextVisibleOrQueued();
      if (nextIndex == null) break;
      if (_thumbnailPaths.containsKey(nextIndex) ||
          _inFlight.contains(nextIndex)) {
        continue;
      }
      _startRender(nextIndex);
    }
  }

  int? _takeNextVisibleOrQueued() {
    for (var i = 0; i < _pendingQueue.length; i++) {
      final candidate = _pendingQueue[i];
      if (_visiblePages.contains(candidate)) {
        return _pendingQueue.removeAt(i);
      }
    }
    return null;
  }

  void _startRender(int pageIndex) {
    _inFlight.add(pageIndex);
    unawaited(
      widget.renderer
          .renderPage(
            filePath: widget.filePath,
            pageIndex: pageIndex,
            widthPx: PdfPageGridSheet.thumbnailWidthPx,
            maxHeightPx: PdfPageGridSheet.thumbnailMaxHeightPx,
            prefetch: true,
          )
          .then(
            (path) {
              _inFlight.remove(pageIndex);
              if (!mounted) {
                if (path.isNotEmpty) {
                  unawaited(FileImage(File(path)).evict());
                }
                return;
              }
              if (path.isEmpty) {
                _failedPages.add(pageIndex);
              } else {
                _recordThumbnail(pageIndex, path);
              }
              setState(() {});
              _pumpQueue();
            },
            onError: (Object error, StackTrace _) {
              _inFlight.remove(pageIndex);
              if (!mounted) return;
              final cancelled =
                  error is PlatformException && error.code == 'PDF_CANCELLED';
              if (!cancelled) {
                _failedPages.add(pageIndex);
                setState(() {});
              }
              _pumpQueue();
            },
          ),
    );
  }

  void _recordThumbnail(int pageIndex, String path) {
    _failedPages.remove(pageIndex);
    final previousPath = _thumbnailPaths.remove(pageIndex);
    if (previousPath != null &&
        previousPath != path &&
        !_thumbnailPaths.values.contains(previousPath)) {
      unawaited(FileImage(File(previousPath)).evict());
    }
    _thumbnailPaths[pageIndex] = path;
    while (_thumbnailPaths.length > PdfPageGridSheet.maxCachedThumbnails) {
      final evictedPage = _thumbnailPaths.keys.first;
      final evictedPath = _thumbnailPaths.remove(evictedPage);
      if (evictedPath != null && !_thumbnailPaths.values.contains(evictedPath)) {
        unawaited(FileImage(File(evictedPath)).evict());
      }
    }
  }

  void _handleThumbnailDecodeError(int pageIndex, String badPath) {
    if (!mounted) return;
    final current = _thumbnailPaths[pageIndex];
    if (current == badPath) {
      _thumbnailPaths.remove(pageIndex);
      if (!_thumbnailPaths.values.contains(badPath)) {
        unawaited(FileImage(File(badPath)).evict());
      }
    }
    if (_failedPages.add(pageIndex)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
  }

  void _handleFilterChanged(bool bookmarksOnly) {
    if (_bookmarksOnly == bookmarksOnly) return;
    setState(() => _bookmarksOnly = bookmarksOnly);
    if (_scrollController.hasClients &&
        _scrollController.position.hasContentDimensions) {
      _scrollController.jumpTo(0.0);
    }
  }

  void _submitQuickJump() {
    if (widget.pageCount <= 0) return;
    final parsed = int.tryParse(_jumpController.text.trim());
    if (parsed == null || parsed < 1 || parsed > widget.pageCount) {
      setState(() {
        _jumpError = '请输入 1 至 ${widget.pageCount} 之间的页码';
      });
      return;
    }
    HapticFeedback.selectionClick();
    _selectPage(parsed - 1);
  }

  void _selectPage(int pageIndex) {
    final target = pageIndex.clamp(0, math.max(0, widget.pageCount - 1)).toInt();
    final callback = widget.onSelectPage;
    if (callback != null) {
      callback(target);
    } else {
      Navigator.of(context).pop<int>(target);
    }
  }

  int _columnCountForWidth(double width) {
    if (width >= 600) return 5;
    if (width >= 480) return 4;
    return 3;
  }

  @override
  void dispose() {
    final hadInFlight = _inFlight.isNotEmpty;
    _pendingQueue.clear();
    _visiblePages.clear();
    _inFlight.clear();
    _failedPages.clear();
    for (final path in _thumbnailPaths.values.toSet()) {
      unawaited(FileImage(File(path)).evict());
    }
    _thumbnailPaths.clear();
    if (hadInFlight) {
      unawaited(widget.renderer.cancelPendingRenders());
    }
    _jumpController.dispose();
    _ownedScrollController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final pageCount = widget.pageCount;
    final subtitle = pageCount > 0
        ? '共 $pageCount 页 · 当前第 ${_safeCurrentPage + 1} 页'
        : '暂无可浏览页面';
    final displayedCount = _bookmarksOnly ? _sortedBookmarks.length : pageCount;

    return AppSheetSurface(
      colors: colors,
      animateSize: false,
      child: SafeArea(
        top: false,
        bottom: false,
        child: LayoutBuilder(
          builder: (context, outerConstraints) {
            final horizontalPad = outerConstraints.maxWidth < 360 ? 12.0 : 16.0;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppSheetHeader(
                  title: '页面总览',
                  subtitle: subtitle,
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    horizontalPad,
                    0,
                    horizontalPad,
                    10,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildQuickJumpBar(colors, pageCount),
                      if (_jumpError != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6, left: 4),
                          child: Row(
                            children: [
                              Icon(
                                Icons.error_outline_rounded,
                                size: 14,
                                color: AppOverlayTheme.danger(colors),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  _jumpError!,
                                  key: const ValueKey<String>(
                                    'pdf_grid_jump_error',
                                  ),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppOverlayTheme.danger(colors),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    horizontalPad,
                    0,
                    horizontalPad,
                    10,
                  ),
                  child: AppSegmentedControl<bool>(
                    key: const ValueKey<String>('pdf_grid_filter_control'),
                    options: [
                      AppSegmentOption<bool>(
                        value: false,
                        label: '全部 ($pageCount)',
                      ),
                      AppSegmentOption<bool>(
                        value: true,
                        label: '仅书签 (${_sortedBookmarks.length})',
                      ),
                    ],
                    value: _bookmarksOnly,
                    colors: colors,
                    variant: AppSegmentedVariant.elevated,
                    height: 40,
                    fontSize: 13,
                    onChanged: _handleFilterChanged,
                  ),
                ),
                Divider(
                  height: 1,
                  color: colors.border.withValues(alpha: 0.7),
                ),
                Expanded(
                  child: AppScrollEdgeFade(
                    color: colors.headerBg,
                    fadeTop: true,
                    fadeBottom: true,
                    topHeight: 16,
                    bottomHeight: 18,
                    child: displayedCount == 0
                        ? _buildEmptyState(colors, bottomInset)
                        : _buildThumbnailGrid(
                            colors: colors,
                            displayedCount: displayedCount,
                            horizontalPad: horizontalPad,
                            bottomInset: bottomInset,
                          ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildQuickJumpBar(ReaderThemeColors colors, int pageCount) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            key: const ValueKey<String>('pdf_grid_jump_field'),
            controller: _jumpController,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.go,
            enabled: pageCount > 0,
            inputFormatters: <TextInputFormatter>[
              FilteringTextInputFormatter.digitsOnly,
            ],
            style: TextStyle(
              fontSize: 14,
              color: colors.text,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            decoration: InputDecoration(
              isDense: true,
              hintText: pageCount > 0 ? '输入页码 (1–$pageCount)' : '暂无页码',
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              prefixIcon: Icon(
                Icons.shortcut_rounded,
                size: 18,
                color: colors.secondary,
              ),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 36,
                minHeight: 36,
              ),
            ),
            onChanged: (_) {
              if (_jumpError != null) {
                setState(() => _jumpError = null);
              }
            },
            onSubmitted: (_) => _submitQuickJump(),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        FilledButton(
          key: const ValueKey<String>('pdf_grid_jump_button'),
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            minimumSize: const Size(0, 42),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: pageCount > 0 ? _submitQuickJump : null,
          child: const Text('跳转'),
        ),
      ],
    );
  }

  Widget _buildEmptyState(ReaderThemeColors colors, double bottomInset) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.xl,
          AppSpacing.xl,
          AppSpacing.xl + bottomInset,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (constraints.maxHeight - AppSpacing.xl * 2 - bottomInset)
                .clamp(0.0, double.infinity),
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _bookmarksOnly
                      ? Icons.bookmark_border_rounded
                      : Icons.picture_as_pdf_outlined,
                  size: 40,
                  color: colors.secondary.withValues(alpha: 0.72),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  _bookmarksOnly ? '暂无书签页面' : '暂无可浏览页面',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.text,
                  ),
                ),
                if (_bookmarksOnly) ...[
                  const SizedBox(height: 6),
                  Text(
                    '阅读时点击顶部书签图标即可收藏重要页面',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colors.secondary,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextButton(
                    onPressed: () => _handleFilterChanged(false),
                    child: const Text('查看全部页面'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildThumbnailGrid({
    required ReaderThemeColors colors,
    required int displayedCount,
    required double horizontalPad,
    required double bottomInset,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final gridWidth = constraints.maxWidth.isFinite &&
                constraints.maxWidth > 0
            ? constraints.maxWidth
            : 360.0;
        final crossAxisCount = _columnCountForWidth(gridWidth);
        final crossAxisSpacing = gridWidth < 360 ? 10.0 : 12.0;
        final usableWidth = math.max(
          120.0,
          gridWidth -
              horizontalPad * 2 -
              crossAxisSpacing * (crossAxisCount - 1),
        );
        final tileWidth = usableWidth / crossAxisCount;
        final thumbHeight = tileWidth / _thumbnailAspectRatio;
        final scaler = MediaQuery.textScalerOf(context);
        final captionHeight = math.max(22.0, scaler.scale(12.0) * 1.35 + 6.0);
        final mainAxisExtent = thumbHeight + 6.0 + captionHeight + 2.0;

        _lastCrossAxisCount = crossAxisCount;
        _lastRowExtent = mainAxisExtent + _mainAxisSpacing;
        _lastViewportHeight = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 0.0;

        return GridView.builder(
          key: const ValueKey<String>('pdf_page_grid_view'),
          controller: _scrollController,
          padding: EdgeInsets.fromLTRB(
            horizontalPad,
            _gridTopPadding,
            horizontalPad,
            bottomInset + AppSpacing.lg,
          ),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: crossAxisSpacing,
            mainAxisSpacing: _mainAxisSpacing,
            mainAxisExtent: mainAxisExtent,
          ),
          itemCount: displayedCount,
          itemBuilder: (context, index) {
            final pageIndex = _bookmarksOnly ? _sortedBookmarks[index] : index;
            final isCurrent = pageIndex == _safeCurrentPage;
            final isBookmarked = _validBookmarks.contains(pageIndex);
            final path = _thumbnailPaths[pageIndex];
            final failed = _failedPages.contains(pageIndex);

            return _PdfThumbnailTile(
              key: ValueKey<int>(pageIndex),
              pageIndex: pageIndex,
              thumbnailPath: path,
              failed: failed,
              isCurrent: isCurrent,
              isBookmarked: isBookmarked,
              captionHeight: captionHeight,
              colors: colors,
              displayTheme: widget.displayTheme,
              onAttach: _onTileAttached,
              onDetach: _onTileDetached,
              onImageError: _handleThumbnailDecodeError,
              onTap: () {
                HapticFeedback.selectionClick();
                _selectPage(pageIndex);
              },
            );
          },
        );
      },
    );
  }
}

class _PdfThumbnailTile extends StatefulWidget {
  const _PdfThumbnailTile({
    super.key,
    required this.pageIndex,
    required this.thumbnailPath,
    required this.failed,
    required this.isCurrent,
    required this.isBookmarked,
    required this.captionHeight,
    required this.colors,
    required this.displayTheme,
    required this.onAttach,
    required this.onDetach,
    required this.onImageError,
    required this.onTap,
  });

  final int pageIndex;
  final String? thumbnailPath;
  final bool failed;
  final bool isCurrent;
  final bool isBookmarked;
  final double captionHeight;
  final ReaderThemeColors colors;
  final PdfDisplayTheme displayTheme;
  final ValueChanged<int> onAttach;
  final ValueChanged<int> onDetach;
  final void Function(int pageIndex, String badPath) onImageError;
  final VoidCallback onTap;

  @override
  State<_PdfThumbnailTile> createState() => _PdfThumbnailTileState();
}

class _PdfThumbnailTileState extends State<_PdfThumbnailTile> {
  @override
  void initState() {
    super.initState();
    widget.onAttach(widget.pageIndex);
  }

  @override
  void didUpdateWidget(covariant _PdfThumbnailTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageIndex != widget.pageIndex) {
      widget.onDetach(oldWidget.pageIndex);
      widget.onAttach(widget.pageIndex);
    }
  }

  @override
  void dispose() {
    widget.onDetach(widget.pageIndex);
    super.dispose();
  }

  Color get _paperCanvasColor => switch (widget.displayTheme) {
    PdfDisplayTheme.original => Colors.white,
    PdfDisplayTheme.paper => const Color(0xFFF6EDDB),
    PdfDisplayTheme.dark => const Color(0xFF1B1B1B),
    PdfDisplayTheme.black => const Color(0xFF000000),
  };

  Widget _applyDisplayTheme(Widget child) {
    final matrix = switch (widget.displayTheme) {
      PdfDisplayTheme.original => null,
      PdfDisplayTheme.paper => const <double>[
        0.86, 0.04, 0.00, 0, 17,
        0.02, 0.83, 0.02, 0, 15,
        0.01, 0.04, 0.76, 0, 12,
        0, 0, 0, 1, 0,
      ],
      PdfDisplayTheme.dark => const <double>[
        0.448, -1.115, -0.112, 0, 226,
        -0.332, -0.335, -0.112, 0, 226,
        -0.332, -1.115, 0.668, 0, 226,
        0, 0, 0, 1, 0,
      ],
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
    final colors = widget.colors;
    final dark = AppOverlayTheme.isDark(colors);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final pageNumber = widget.pageIndex + 1;
    final path = widget.thumbnailPath;
    final borderColor = widget.isCurrent
        ? colors.accent
        : colors.border.withValues(alpha: dark ? 0.85 : 0.95);

    return Semantics(
      button: true,
      selected: widget.isCurrent,
      label:
          '第 $pageNumber 页'
          '${widget.isCurrent ? '，当前页' : ''}'
          '${widget.isBookmarked ? '，已加书签' : ''}',
      child: PressableScale(
        pressedScale: 0.96,
        child: GestureDetector(
          key: ValueKey<String>('pdf_grid_tile_${widget.pageIndex}'),
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: AnimatedContainer(
                  duration: reduced ? Duration.zero : AppMotion.fast,
                  curve: AppMotion.controlCurve,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    border: Border.all(
                      color: borderColor,
                      width: widget.isCurrent ? 2.2 : 0.9,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: widget.isCurrent
                            ? colors.accent.withValues(
                                alpha: dark ? 0.28 : 0.18,
                              )
                            : Colors.black.withValues(
                                alpha: dark ? 0.24 : 0.06,
                              ),
                        blurRadius: widget.isCurrent ? 8 : 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(
                      math.max(0.0, AppRadius.sm - (widget.isCurrent ? 1.8 : 0.8)),
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _PdfThumbnailPlaceholder(
                          failed: widget.failed,
                          colors: colors,
                        ),
                        if (path != null)
                          ColoredBox(
                            color: _paperCanvasColor,
                            child: Image.file(
                              File(path),
                              key: ValueKey<String>(
                                'pdf_grid_img_${widget.pageIndex}:$path',
                              ),
                              fit: BoxFit.contain,
                              gaplessPlayback: true,
                              filterQuality: FilterQuality.medium,
                              frameBuilder: (
                                context,
                                child,
                                frame,
                                wasSynchronouslyLoaded,
                              ) {
                                final ready =
                                    wasSynchronouslyLoaded || frame != null;
                                final themed = _applyDisplayTheme(child);
                                if (wasSynchronouslyLoaded || reduced) {
                                  return ready
                                      ? themed
                                      : const SizedBox.shrink();
                                }
                                return AnimatedOpacity(
                                  opacity: ready ? 1.0 : 0.0,
                                  duration: AppMotion.fast,
                                  curve: AppMotion.gentle,
                                  child: themed,
                                );
                              },
                              errorBuilder: (_, _, _) {
                                widget.onImageError(widget.pageIndex, path);
                                return _PdfThumbnailPlaceholder(
                                  failed: true,
                                  colors: colors,
                                );
                              },
                            ),
                          ),
                        if (widget.isBookmarked)
                          Positioned(
                            top: 0,
                            right: 6,
                            child: Container(
                              key: ValueKey<String>(
                                'pdf_grid_bookmark_badge_${widget.pageIndex}',
                              ),
                              padding: const EdgeInsets.fromLTRB(3.5, 2, 3.5, 4),
                              decoration: BoxDecoration(
                                color: colors.accent,
                                borderRadius: const BorderRadius.vertical(
                                  bottom: Radius.circular(5),
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.22),
                                    blurRadius: 4,
                                    offset: const Offset(0, 1.5),
                                  ),
                                ],
                              ),
                              child: Icon(
                                Icons.bookmark_rounded,
                                size: 12,
                                color: AppOverlayTheme.onAccent(colors),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: widget.captionHeight,
                child: Center(
                  child: widget.isCurrent
                      ? Container(
                          key: ValueKey<String>(
                            'pdf_grid_current_badge_${widget.pageIndex}',
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: colors.accent,
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                          ),
                          child: Text(
                            '$pageNumber',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppOverlayTheme.onAccent(colors),
                              height: 1.2,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        )
                      : Text(
                          '$pageNumber',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: colors.secondary,
                            height: 1.2,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PdfThumbnailPlaceholder extends StatelessWidget {
  const _PdfThumbnailPlaceholder({
    required this.failed,
    required this.colors,
  });

  final bool failed;
  final ReaderThemeColors colors;

  @override
  Widget build(BuildContext context) {
    final dark = AppOverlayTheme.isDark(colors);
    final surface = Color.alphaBlend(
      colors.text.withValues(alpha: dark ? 0.07 : 0.045),
      colors.headerBg,
    );
    final lineColor = colors.text.withValues(alpha: dark ? 0.11 : 0.08);
    final subtleLineColor = colors.text.withValues(alpha: dark ? 0.08 : 0.055);

    return ColoredBox(
      color: surface,
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (failed || constraints.maxHeight < 64) {
            return Center(
              child: Icon(
                Icons.description_outlined,
                size: 20,
                color: colors.secondary.withValues(alpha: 0.52),
              ),
            );
          }
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FractionallySizedBox(
                  widthFactor: 0.58,
                  child: Container(
                    height: 5,
                    decoration: BoxDecoration(
                      color: lineColor,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                FractionallySizedBox(
                  widthFactor: 0.92,
                  child: Container(
                    height: 4,
                    decoration: BoxDecoration(
                      color: lineColor,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                FractionallySizedBox(
                  widthFactor: 0.84,
                  child: Container(
                    height: 4,
                    decoration: BoxDecoration(
                      color: subtleLineColor,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                FractionallySizedBox(
                  widthFactor: 0.66,
                  child: Container(
                    height: 4,
                    decoration: BoxDecoration(
                      color: subtleLineColor,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
