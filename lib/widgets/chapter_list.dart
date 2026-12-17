import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable, setEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/book.dart';
import '../theme/app_motion.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import 'app_micro_interactions.dart';
import 'app_sheet.dart';
import '../services/word_count_service.dart';
import '../services/chinese_text.dart';

typedef TocGroupExpansionChanged = void Function(String groupId, bool expanded);

// Small type keeps a typical chapter title on one line beside its word count.
const double _tocTitleSize = 14;
const double _tocVolumeTitleSize = 15;
const double _tocCountSize = 11;

/// Full-screen chapter list modal.
///
/// Books with explicit volume markers use a two-level directory. Books without
/// a volume stay as the original flat chapter list. Collapsed volume IDs are
/// supplied by the reader so expansion state survives closing the sheet and
/// reopening the app.
class ChapterListSheet extends StatefulWidget {
  final List<Chapter> chapters;
  final int currentChapter;
  final ValueChanged<int> onSelect;
  final ScrollController scrollController;
  final ReaderThemeColors colors;
  final ValueListenable<int?> wordCountListenable;
  final ValueListenable<List<int>?> chapterWordCountsListenable;
  final Set<String> collapsedGroupIds;
  final TocGroupExpansionChanged onGroupExpansionChanged;

  const ChapterListSheet({
    super.key,
    required this.chapters,
    required this.currentChapter,
    required this.onSelect,
    required this.scrollController,
    required this.colors,
    required this.wordCountListenable,
    required this.chapterWordCountsListenable,
    required this.collapsedGroupIds,
    required this.onGroupExpansionChanged,
  });

  @override
  State<ChapterListSheet> createState() => _ChapterListSheetState();
}

class _ChapterListSheetState extends State<ChapterListSheet> {
  late Set<String> _collapsedGroupIds;
  bool _initialScrollScheduled = false;
  // Every row has a fixed height, so the offset of any chapter is exact
  // arithmetic instead of an estimate over rows that were never laid out.
  late _TocExtents _extents;
  late _TocDirectory _directory;
  final _searchController = TextEditingController();
  String _query = '';
  List<int> _searchResults = const [];

  @override
  void initState() {
    super.initState();
    _collapsedGroupIds = Set<String>.from(widget.collapsedGroupIds);
    _directory = _TocDirectory.fromChapters(widget.chapters);
  }

  @override
  void didUpdateWidget(covariant ChapterListSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.chapters, widget.chapters)) {
      _directory = _TocDirectory.fromChapters(widget.chapters);
      _updateSearch(_searchController.text);
    }
    if (!setEquals(oldWidget.collapsedGroupIds, widget.collapsedGroupIds)) {
      _collapsedGroupIds = Set<String>.from(widget.collapsedGroupIds);
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _updateSearch(String value) {
    final query = foldFullWidth(value).trim().toLowerCase();
    final ordinal = int.tryParse(query);
    setState(() {
      _query = query;
      _searchResults = query.isEmpty
          ? const []
          : [
              for (var i = 0; i < widget.chapters.length; i++)
                if (ordinal == i + 1 ||
                    foldFullWidth(
                      widget.chapters[i].title,
                    ).toLowerCase().contains(query) ||
                    foldFullWidth(
                      widget.chapters[i].volumeTitle ?? '',
                    ).toLowerCase().contains(query))
                  i,
            ];
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.scrollController.hasClients) {
        widget.scrollController.jumpTo(0);
      }
    });
  }

  void _revealCurrentChapter() {
    _searchController.clear();
    for (final entry in _directory.entries.whereType<_TocVolumeEntry>()) {
      if (entry.chapterIndexes.contains(widget.currentChapter) &&
          _collapsedGroupIds.remove(entry.id)) {
        widget.onGroupExpansionChanged(entry.id, true);
      }
    }
    setState(() {
      _query = '';
      _searchResults = const [];
      _initialScrollScheduled = false;
    });
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    _extents = _TocExtents.of(context);
    if (_query.isEmpty) _scheduleInitialScroll(_directory);

    return AppSheetSurface(
      colors: widget.colors,
      animateSize: false,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Column(
          children: [
            AppSheetDragHandle(colors: widget.colors),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                20,
                AppSpacing.sm,
                AppSpacing.sm,
                AppSpacing.md,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '目录',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: widget.colors.text,
                          ),
                        ),
                        const SizedBox(height: 4),
                        ValueListenableBuilder<int?>(
                          valueListenable: widget.wordCountListenable,
                          builder: (context, wordCount, _) => Text(
                            '${widget.chapters.length} 章 · ${formatBookWordCount(wordCount)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: widget.colors.secondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '回到当前章',
                    onPressed: _revealCurrentChapter,
                    icon: Icon(
                      Icons.my_location_rounded,
                      color: widget.colors.accent,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: '关闭',
                    icon: Icon(Icons.close, color: widget.colors.secondary),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, AppSpacing.md),
              child: TextField(
                controller: _searchController,
                onChanged: _updateSearch,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => FocusScope.of(context).unfocus(),
                decoration: InputDecoration(
                  hintText: '搜索章节名、卷名或序号',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: AnimatedSwitcher(
                    duration: AppMotion.fast,
                    switchInCurve: AppMotion.controlCurve,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, anim) => FadeTransition(
                      opacity: anim,
                      child: ScaleTransition(
                        scale: Tween<double>(begin: 0.72, end: 1.0)
                            .animate(anim),
                        child: child,
                      ),
                    ),
                    child: _query.isEmpty
                        ? const SizedBox.shrink(key: ValueKey<bool>(false))
                        : IconButton(
                            key: const ValueKey<bool>(true),
                            tooltip: '清除目录搜索',
                            onPressed: () {
                              _searchController.clear();
                              _updateSearch('');
                            },
                            icon: const Icon(Icons.close_rounded),
                          ),
                  ),
                ),
              ),
            ),
            AppReveal(
              visible: _query.isNotEmpty,
              child: Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: _searchResults.isEmpty
                    ? Text(
                        '没有匹配的章节',
                        style: TextStyle(
                          color: widget.colors.secondary,
                          fontSize: 12,
                        ),
                      )
                    : AnimatedRollingNumber(
                        value: _searchResults.length,
                        prefix: '找到 ',
                        suffix: ' 章',
                        style: TextStyle(
                          color: widget.colors.secondary,
                          fontSize: 12,
                        ),
                      ),
              ),
            ),
            Divider(height: 1, color: widget.colors.border),
            Expanded(
              child: AppScrollEdgeFade(
                color: widget.colors.headerBg,
                fadeTop: true,
                fadeBottom: true,
                child: CustomScrollView(
                  controller: widget.scrollController,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    if (_query.isEmpty)
                      ..._buildDirectorySlivers(_directory)
                    else
                      SliverFixedExtentList.builder(
                        itemExtent: _extents.row,
                        itemCount: _searchResults.length,
                        itemBuilder: (_, index) =>
                            _buildChapterRow(_searchResults[index]),
                      ),
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: MediaQuery.paddingOf(context).bottom,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildDirectorySlivers(_TocDirectory directory) {
    final slivers = <Widget>[];
    var direct = <int>[];
    void flush() {
      if (direct.isEmpty) return;
      final indexes = direct;
      slivers.add(
        SliverFixedExtentList.builder(
          itemExtent: _extents.row,
          itemCount: indexes.length,
          itemBuilder: (_, index) => _buildChapterRow(
            indexes[index],
            isTopLevel: directory.hasVolumes,
          ),
        ),
      );
      direct = <int>[];
    }

    for (final entry in directory.entries) {
      switch (entry) {
        case _TocDirectEntry(:final chapterIndex):
          direct.add(chapterIndex);
        case _TocVolumeEntry():
          flush();
          slivers.add(_buildVolumeSection(entry));
      }
    }
    flush();
    return slivers;
  }

  Widget _buildVolumeSection(_TocVolumeEntry entry) {
    final expanded = !_collapsedGroupIds.contains(entry.id);
    return SliverMainAxisGroup(
      slivers: [
        SliverPersistentHeader(
          pinned: true,
          delegate: _TocVolumeHeaderDelegate(
            extent: _extents.header,
            child: _buildVolumeRow(entry, expanded),
          ),
        ),
        if (expanded)
          SliverFixedExtentList.builder(
            itemExtent: _extents.row,
            itemCount: entry.chapterIndexes.length,
            itemBuilder: (context, index) => _buildChapterRow(
              entry.chapterIndexes[index],
              volumeTitle: entry.title,
            ),
          ),
      ],
    );
  }

  Widget _buildVolumeRow(_TocVolumeEntry entry, bool expanded) {
    final containsActive = entry.chapterIndexes.contains(widget.currentChapter);
    final background = Color.alphaBlend(
      containsActive
          ? widget.colors.text.withValues(alpha: 0.06)
          : Colors.transparent,
      widget.colors.headerBg,
    );
    return AnimatedContainer(
      duration: AppMotion.normal,
      curve: AppMotion.standard,
      color: background,
      child: Material(
        color: Colors.transparent,
        child: ListTile(
          contentPadding: const EdgeInsets.only(left: 16, right: 16),
          horizontalTitleGap: 8,
          leading: AnimatedRotation(
            turns: expanded ? 0.25 : 0,
            duration: AppMotion.control,
            curve: AppSpringCurve.bouncy,
            child: Icon(
              Icons.chevron_right,
              color: containsActive
                  ? widget.colors.accent
                  : widget.colors.secondary,
            ),
          ),
          title: Text(
            entry.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: _tocVolumeTitleSize,
              fontWeight: FontWeight.w600,
              color: containsActive ? widget.colors.accent : widget.colors.text,
            ),
          ),
          trailing: Text(
            '${entry.chapterIndexes.length} 项',
            style: TextStyle(
              fontSize: _tocCountSize,
              color: widget.colors.secondary,
            ),
          ),
          onTap: () {
            HapticFeedback.selectionClick();
            _toggleVolume(entry.id, expanded);
          },
        ),
      ),
    );
  }

  Widget _buildChapterRow(
    int chapterIndex, {
    bool isTopLevel = false,
    String? volumeTitle,
  }) {
    final chapter = widget.chapters[chapterIndex];
    final isActive = chapterIndex == widget.currentChapter;
    final isVolumeLanding =
        volumeTitle != null &&
        isVolumeChapterTitle(chapter.title) &&
        chapter.title.trim() == volumeTitle.trim();
    final displayTitle = isVolumeLanding ? '卷首' : chapter.title;

    return AnimatedContainer(
      duration: AppMotion.normal,
      curve: AppMotion.standard,
      color: isActive
          ? widget.colors.text.withValues(alpha: 0.06)
          : Colors.transparent,
      child: Material(
        color: Colors.transparent,
        child: ListTile(
          minTileHeight: _extents.row,
          // Volume chapters line up with the volume title, which starts
          // right after the header's chevron.
          contentPadding: EdgeInsets.only(
            left: isTopLevel || volumeTitle == null ? 16 : 34,
            right: 16,
          ),
          minLeadingWidth: isTopLevel ? 18 : 6,
          horizontalTitleGap: isTopLevel ? 10 : 8,
          leading: isTopLevel
              ? Icon(
                  Icons.description_outlined,
                  size: 18,
                  color: isActive
                      ? widget.colors.accent
                      : widget.colors.secondary,
                )
              : const SizedBox(width: 6),
          title: Text(
            displayTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: _tocTitleSize,
              color: isActive ? widget.colors.accent : widget.colors.text,
              fontWeight: isTopLevel || isActive
                  ? FontWeight.w500
                  : FontWeight.normal,
            ),
          ),
          trailing: SizedBox(
            width: MediaQuery.textScalerOf(context).scale(64).clamp(64.0, 108.0),
            child: ValueListenableBuilder<List<int>?>(
              valueListenable: widget.chapterWordCountsListenable,
              builder: (context, chapterWordCounts, _) {
                final wordCount =
                    chapterWordCounts != null &&
                        chapterIndex < chapterWordCounts.length
                    ? chapterWordCounts[chapterIndex]
                    : null;
                return Text(
                  formatChapterWordCount(wordCount),
                  maxLines: 1,
                  overflow: TextOverflow.fade,
                  softWrap: false,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    fontSize: _tocCountSize,
                    color: isActive
                        ? widget.colors.accent
                        : widget.colors.secondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                );
              },
            ),
          ),
          onTap: () {
            widget.onSelect(chapterIndex);
            Navigator.of(context).pop();
          },
        ),
      ),
    );
  }

  void _toggleVolume(String groupId, bool currentlyExpanded) {
    final expanded = !currentlyExpanded;
    setState(() {
      if (expanded) {
        _collapsedGroupIds.remove(groupId);
      } else {
        _collapsedGroupIds.add(groupId);
      }
    });
    widget.onGroupExpansionChanged(groupId, expanded);
  }

  /// Brings the current chapter to the top of the list. A collapsed volume
  /// shows its header in place of the chapter.
  void _scheduleInitialScroll(_TocDirectory directory) {
    if (_initialScrollScheduled) return;
    _initialScrollScheduled = true;
    final extents = _extents;
    final rowTop = directory.offsetForChapter(
      widget.currentChapter,
      _collapsedGroupIds,
      extents,
    );
    // Inside an expanded volume the pinned header covers the top of the
    // list, so the chapter settles just below it.
    final covered =
        directory.isChapterInExpandedVolume(
          widget.currentChapter,
          _collapsedGroupIds,
        )
        ? extents.header
        : 0.0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.scrollController.hasClients) return;
      final position = widget.scrollController.position;
      position.jumpTo(
        (rowTop - covered)
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble(),
      );
    });
  }
}

/// Fixed row heights for the directory. They grow with the system font size
/// so a scaled title still fits its row.
class _TocExtents {
  final double row;
  final double header;

  const _TocExtents({required this.row, required this.header});

  factory _TocExtents.of(BuildContext context) {
    // A title line is 1.5 times its font size under the overlay theme.
    final line = MediaQuery.textScalerOf(context).scale(_tocTitleSize) * 1.5;
    final row = math.max(48.0, line + 24);
    return _TocExtents(row: row, header: row + 4);
  }
}

class _TocVolumeHeaderDelegate extends SliverPersistentHeaderDelegate {
  final double extent;
  final Widget child;

  const _TocVolumeHeaderDelegate({required this.extent, required this.child});

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => SizedBox.expand(child: child);

  @override
  bool shouldRebuild(covariant _TocVolumeHeaderDelegate oldDelegate) =>
      oldDelegate.child != child || oldDelegate.extent != extent;
}

sealed class _TocEntry {
  const _TocEntry();
}

class _TocDirectEntry extends _TocEntry {
  final int chapterIndex;

  const _TocDirectEntry(this.chapterIndex);
}

class _TocVolumeEntry extends _TocEntry {
  final String id;
  final String title;
  final List<int> chapterIndexes;

  const _TocVolumeEntry({
    required this.id,
    required this.title,
    required this.chapterIndexes,
  });
}

class _TocDirectory {
  final bool hasVolumes;
  final List<_TocEntry> entries;

  const _TocDirectory({required this.hasVolumes, required this.entries});

  factory _TocDirectory.fromChapters(List<Chapter> chapters) {
    final introductory = <_TocDirectEntry>[];
    final ungroupedBeforeVolumes = <_TocDirectEntry>[];
    final ungroupedAfterVolumes = <_TocDirectEntry>[];
    final volumes = <_MutableTocVolume>[];
    String? inferredVolumeTitle;
    _MutableTocVolume? activeVolume;

    for (var chapterIndex = 0; chapterIndex < chapters.length; chapterIndex++) {
      final chapter = chapters[chapterIndex];
      if (isVolumeChapterTitle(chapter.title)) {
        inferredVolumeTitle = chapter.volumeTitle ?? chapter.title.trim();
      }

      final volumeTitle = isStandaloneChapterTitle(chapter.title)
          ? null
          : chapter.volumeTitle ?? inferredVolumeTitle;
      if (volumeTitle != null && volumeTitle.trim().isNotEmpty) {
        final normalizedTitle = volumeTitle.trim();
        if (activeVolume == null || activeVolume.title != normalizedTitle) {
          activeVolume = _MutableTocVolume(
            id: 'volume:$chapterIndex:$normalizedTitle',
            title: normalizedTitle,
          );
          volumes.add(activeVolume);
        }
        activeVolume.chapterIndexes.add(chapterIndex);
        continue;
      }

      final entry = _TocDirectEntry(chapterIndex);
      if (isIntroductoryChapterTitle(chapter.title)) {
        introductory.add(entry);
      } else if (volumes.isEmpty) {
        ungroupedBeforeVolumes.add(entry);
      } else {
        ungroupedAfterVolumes.add(entry);
      }
    }

    if (volumes.isEmpty) {
      return _TocDirectory(
        hasVolumes: false,
        entries: List<_TocEntry>.generate(
          chapters.length,
          (index) => _TocDirectEntry(index),
        ),
      );
    }

    return _TocDirectory(
      hasVolumes: true,
      entries: <_TocEntry>[
        ...introductory,
        ...ungroupedBeforeVolumes,
        ...volumes.map(
          (volume) => _TocVolumeEntry(
            id: volume.id,
            title: volume.title,
            chapterIndexes: List<int>.unmodifiable(volume.chapterIndexes),
          ),
        ),
        ...ungroupedAfterVolumes,
      ],
    );
  }

  /// Scroll offset of the row that stands for [chapterIndex]: the chapter
  /// itself, or its volume header while that volume is collapsed.
  double offsetForChapter(
    int chapterIndex,
    Set<String> collapsedGroupIds,
    _TocExtents extents,
  ) {
    var offset = 0.0;
    for (final entry in entries) {
      switch (entry) {
        case _TocDirectEntry(chapterIndex: final index):
          if (index == chapterIndex) return offset;
          offset += extents.row;
        case _TocVolumeEntry():
          final collapsed = collapsedGroupIds.contains(entry.id);
          final childIndex = entry.chapterIndexes.indexOf(chapterIndex);
          if (childIndex >= 0) {
            return collapsed
                ? offset
                : offset + extents.header + childIndex * extents.row;
          }
          offset +=
              extents.header +
              (collapsed ? 0 : entry.chapterIndexes.length * extents.row);
      }
    }
    return 0;
  }

  bool isChapterInExpandedVolume(
    int chapterIndex,
    Set<String> collapsedGroupIds,
  ) {
    for (final entry in entries) {
      if (entry is _TocVolumeEntry &&
          entry.chapterIndexes.contains(chapterIndex)) {
        return !collapsedGroupIds.contains(entry.id);
      }
    }
    return false;
  }
}

class _MutableTocVolume {
  final String id;
  final String title;
  final List<int> chapterIndexes = <int>[];

  _MutableTocVolume({required this.id, required this.title});
}
