import 'package:shared_preferences/shared_preferences.dart';

import '../models/book.dart';
import '../models/library_filter.dart';
import '../models/reader_settings.dart';
import 'chinese_text.dart';

/// Persisted display preferences for the bookshelf layout and sort order.
class ShelfViewSettings {
  const ShelfViewSettings({
    this.viewMode = ShelfViewMode.grid,
    this.sortOrder = ShelfSortOrder.custom,
  });

  final ShelfViewMode viewMode;
  final ShelfSortOrder sortOrder;

  ShelfViewSettings copyWith({
    ShelfViewMode? viewMode,
    ShelfSortOrder? sortOrder,
  }) => ShelfViewSettings(
    viewMode: viewMode ?? this.viewMode,
    sortOrder: sortOrder ?? this.sortOrder,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ShelfViewSettings &&
          other.viewMode == viewMode &&
          other.sortOrder == sortOrder;

  @override
  int get hashCode => Object.hash(viewMode, sortOrder);
}

/// Lightweight [SharedPreferences] store for bookshelf view mode and sort order.
class ShelfViewPrefs {
  const ShelfViewPrefs();

  static const _viewModeKey = 'shelf_view_mode';
  static const _sortOrderKey = 'shelf_sort_order';

  Future<ShelfViewSettings> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawView = prefs.getString(_viewModeKey);
      final rawSort = prefs.getString(_sortOrderKey);
      final viewMode = ShelfViewMode.values.firstWhere(
        (mode) => mode.name == rawView,
        orElse: () => ShelfViewMode.grid,
      );
      final sortOrder = ShelfSortOrder.values.firstWhere(
        (order) => order.name == rawSort,
        orElse: () => ShelfSortOrder.custom,
      );
      return ShelfViewSettings(viewMode: viewMode, sortOrder: sortOrder);
    } on Object {
      return const ShelfViewSettings();
    }
  }

  Future<void> saveViewMode(ShelfViewMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_viewModeKey, mode.name);
  }

  Future<void> saveSortOrder(ShelfSortOrder order) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sortOrderKey, order.name);
  }

  Future<void> save(ShelfViewSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_viewModeKey, settings.viewMode.name);
    await prefs.setString(_sortOrderKey, settings.sortOrder.name);
  }
}

/// Computes normalized reading progress (`0.0..1.0`) for a shelf book entry.
double computeShelfBookProgress(Book book, ReadingProgress? progress) {
  if (progress == null) return 0.0;
  final totalUnits = book.isPdf ? (book.pageCount ?? 0) : book.chapterCount;
  if (book.isPdf) {
    final currentPage = totalUnits > 0
        ? progress.chapterIndex.clamp(0, totalUnits - 1)
        : 0;
    final raw = progress.scrollProgress.isFinite
        ? progress.scrollProgress
        : (totalUnits > 1 ? currentPage / (totalUnits - 1) : 0.0);
    return raw.clamp(0.0, 1.0).toDouble();
  }
  if (totalUnits <= 0) return 0.0;
  final currentChapter = progress.chapterIndex.clamp(0, totalUnits - 1);
  final localProgress =
      progress.chapterProgress[currentChapter] ?? progress.scrollProgress;
  final safeLocal = localProgress.isFinite
      ? localProgress.clamp(0.0, 1.0).toDouble()
      : 0.0;
  return ((currentChapter + safeLocal) / totalUnits).clamp(0.0, 1.0).toDouble();
}

/// Pure, stable sorting helper for bookshelf items.
///
/// Returns a newly allocated list without mutating [books]. Ties always fall
/// back deterministically to the book's original position in [books].
List<Book> sortShelfBooks(
  List<Book> books,
  ShelfSortOrder order,
  Map<String, ReadingProgress> progressMap,
) {
  final result = List<Book>.of(books);
  if (order == ShelfSortOrder.custom || result.length <= 1) {
    return result;
  }

  final originalIndex = <String, int>{
    for (var i = 0; i < books.length; i++) books[i].id: i,
  };
  int tieBreak(Book a, Book b) =>
      (originalIndex[a.id] ?? 0).compareTo(originalIndex[b.id] ?? 0);

  switch (order) {
    case ShelfSortOrder.custom:
      return result;
    case ShelfSortOrder.recentRead:
      result.sort((a, b) {
        final aDate = progressMap[a.id]?.lastReadDate;
        final bDate = progressMap[b.id]?.lastReadDate;
        if (aDate != null && bDate != null) {
          final cmp = bDate.compareTo(aDate);
          if (cmp != 0) return cmp;
        } else if (aDate != null) {
          return -1;
        } else if (bDate != null) {
          return 1;
        }
        final importCmp = b.importDate.compareTo(a.importDate);
        if (importCmp != 0) return importCmp;
        return tieBreak(a, b);
      });
    case ShelfSortOrder.recentImport:
      result.sort((a, b) {
        final cmp = b.importDate.compareTo(a.importDate);
        if (cmp != 0) return cmp;
        return tieBreak(a, b);
      });
    case ShelfSortOrder.title:
      final normalizedTitles = <String, String>{
        for (final book in books)
          book.id: foldFullWidth(book.title).trim().toLowerCase(),
      };
      final normalizedAuthors = <String, String>{
        for (final book in books)
          book.id: foldFullWidth(book.author).trim().toLowerCase(),
      };
      result.sort((a, b) {
        final titleCmp = (normalizedTitles[a.id] ?? '').compareTo(
          normalizedTitles[b.id] ?? '',
        );
        if (titleCmp != 0) return titleCmp;
        final authorCmp = (normalizedAuthors[a.id] ?? '').compareTo(
          normalizedAuthors[b.id] ?? '',
        );
        if (authorCmp != 0) return authorCmp;
        return tieBreak(a, b);
      });
    case ShelfSortOrder.progress:
      final progressValues = <String, double>{
        for (final book in books)
          book.id: computeShelfBookProgress(book, progressMap[book.id]),
      };
      result.sort((a, b) {
        final aProgress = progressValues[a.id] ?? 0.0;
        final bProgress = progressValues[b.id] ?? 0.0;
        final cmp = bProgress.compareTo(aProgress);
        if (cmp != 0) return cmp;
        final aStarted = progressMap.containsKey(a.id);
        final bStarted = progressMap.containsKey(b.id);
        if (aStarted != bStarted) return aStarted ? -1 : 1;
        final aDate = progressMap[a.id]?.lastReadDate;
        final bDate = progressMap[b.id]?.lastReadDate;
        if (aDate != null && bDate != null) {
          final dateCmp = bDate.compareTo(aDate);
          if (dateCmp != 0) return dateCmp;
        }
        return tieBreak(a, b);
      });
  }

  return result;
}
