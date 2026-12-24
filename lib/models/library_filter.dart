import 'package:flutter/material.dart';

enum ShelfFilter { all, recent, unread, txt, epub, kindle, word, pdf }

extension ShelfFilterInfo on ShelfFilter {
  String get label => switch (this) {
    ShelfFilter.all => '全部',
    ShelfFilter.recent => '最近阅读',
    ShelfFilter.unread => '未读',
    ShelfFilter.txt => 'TXT',
    ShelfFilter.epub => 'EPUB',
    ShelfFilter.kindle => 'MOBI/AZW',
    ShelfFilter.word => 'Word',
    ShelfFilter.pdf => 'PDF',
  };
}

/// Visual layout mode for the bookshelf body.
enum ShelfViewMode { grid, list }

extension ShelfViewModeInfo on ShelfViewMode {
  String get label => switch (this) {
    ShelfViewMode.grid => '封面网格',
    ShelfViewMode.list => '舒展列表',
  };

  IconData get icon => switch (this) {
    ShelfViewMode.grid => Icons.grid_view_rounded,
    ShelfViewMode.list => Icons.view_agenda_outlined,
  };
}

/// Ordering rule applied to visible books on the shelf.
enum ShelfSortOrder { recentRead, custom, recentImport, title, progress }

extension ShelfSortOrderInfo on ShelfSortOrder {
  String get label => switch (this) {
    ShelfSortOrder.recentRead => '最近阅读',
    ShelfSortOrder.custom => '自定义顺序',
    ShelfSortOrder.recentImport => '最近导入',
    ShelfSortOrder.title => '书名',
    ShelfSortOrder.progress => '阅读进度',
  };

  IconData get icon => switch (this) {
    ShelfSortOrder.recentRead => Icons.history_rounded,
    ShelfSortOrder.custom => Icons.drag_indicator_rounded,
    ShelfSortOrder.recentImport => Icons.schedule_rounded,
    ShelfSortOrder.title => Icons.sort_by_alpha_rounded,
    ShelfSortOrder.progress => Icons.donut_large_rounded,
  };
}

