import 'package:shared_preferences/shared_preferences.dart';

/// Reading layout mode for PDF documents.
enum PdfLayoutMode {
  paged,
  verticalScroll,
}

extension PdfLayoutModeInfo on PdfLayoutMode {
  String get label => switch (this) {
    PdfLayoutMode.paged => '翻页',
    PdfLayoutMode.verticalScroll => '滚动',
  };

  String get fullLabel => switch (this) {
    PdfLayoutMode.paged => '单页翻页',
    PdfLayoutMode.verticalScroll => '连续滚动',
  };

  String get description => switch (this) {
    PdfLayoutMode.paged => '左右滑动整页翻阅',
    PdfLayoutMode.verticalScroll => '上下连续顺畅浏览',
  };
}

/// Comfort preferences persisted for PDF reading.
class PdfComfortSettings {
  const PdfComfortSettings({
    this.autoCropMargins = false,
    this.verticalScroll = false,
  });

  final bool autoCropMargins;
  final bool verticalScroll;

  PdfLayoutMode get layoutMode =>
      verticalScroll ? PdfLayoutMode.verticalScroll : PdfLayoutMode.paged;

  PdfComfortSettings copyWith({
    bool? autoCropMargins,
    bool? verticalScroll,
  }) => PdfComfortSettings(
    autoCropMargins: autoCropMargins ?? this.autoCropMargins,
    verticalScroll: verticalScroll ?? this.verticalScroll,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PdfComfortSettings &&
          other.autoCropMargins == autoCropMargins &&
          other.verticalScroll == verticalScroll;

  @override
  int get hashCode => Object.hash(autoCropMargins, verticalScroll);
}

/// Stores per-book PDF comfort preferences in [SharedPreferences] with a
/// global fallback so newly opened PDFs inherit the user's preferred style
/// without modifying [ReaderPreferencesStore].
class PdfComfortPrefs {
  const PdfComfortPrefs();

  static const _globalAutoCropKey = 'pdf_comfort_global_auto_crop';
  static const _globalVerticalScrollKey = 'pdf_comfort_global_vertical_scroll';

  static String _bookAutoCropKey(String bookId) =>
      'pdf_comfort_book_${bookId}_auto_crop';

  static String _bookVerticalScrollKey(String bookId) =>
      'pdf_comfort_book_${bookId}_vertical_scroll';

  Future<PdfComfortSettings> load(String bookId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final autoCrop =
          prefs.getBool(_bookAutoCropKey(bookId)) ??
          prefs.getBool(_globalAutoCropKey) ??
          false;
      final verticalScroll =
          prefs.getBool(_bookVerticalScrollKey(bookId)) ??
          prefs.getBool(_globalVerticalScrollKey) ??
          false;
      return PdfComfortSettings(
        autoCropMargins: autoCrop,
        verticalScroll: verticalScroll,
      );
    } on Object {
      return const PdfComfortSettings();
    }
  }

  Future<void> saveAutoCrop(
    String bookId,
    bool enabled, {
    bool updateGlobal = true,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_bookAutoCropKey(bookId), enabled);
    if (updateGlobal) {
      await prefs.setBool(_globalAutoCropKey, enabled);
    }
  }

  Future<void> saveVerticalScroll(
    String bookId,
    bool enabled, {
    bool updateGlobal = true,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_bookVerticalScrollKey(bookId), enabled);
    if (updateGlobal) {
      await prefs.setBool(_globalVerticalScrollKey, enabled);
    }
  }

  Future<void> save(
    String bookId,
    PdfComfortSettings settings, {
    bool updateGlobal = true,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_bookAutoCropKey(bookId), settings.autoCropMargins);
    await prefs.setBool(
      _bookVerticalScrollKey(bookId),
      settings.verticalScroll,
    );
    if (updateGlobal) {
      await prefs.setBool(_globalAutoCropKey, settings.autoCropMargins);
      await prefs.setBool(
        _globalVerticalScrollKey,
        settings.verticalScroll,
      );
    }
  }

  Future<void> clearForBook(String bookId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_bookAutoCropKey(bookId));
      await prefs.remove(_bookVerticalScrollKey(bookId));
    } on Object {
      // Best-effort cleanup on book deletion.
    }
  }
}
