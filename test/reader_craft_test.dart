import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:readvibe/models/book.dart';
import 'package:readvibe/models/reader_bookmark.dart';
import 'package:readvibe/models/reader_note.dart';
import 'package:readvibe/models/reader_settings.dart';
import 'package:readvibe/models/search_match.dart';
import 'package:readvibe/repositories/reader_repositories.dart';
import 'package:readvibe/screens/library_notes_screen.dart';
import 'package:readvibe/theme/app_overlay_theme.dart';
import 'package:readvibe/theme/app_theme.dart';
import 'package:readvibe/theme/reader_comfort_palettes.dart';
import 'package:readvibe/widgets/book_search_sheet.dart';
import 'package:readvibe/widgets/reader_notes_hub_sheet.dart';
import 'package:readvibe/widgets/reader_selection_toolbar.dart';
import 'package:readvibe/widgets/reader_settings_sheet.dart';

const _allConcreteThemes = <ReaderThemeMode>[
  ReaderThemeMode.light,
  ReaderThemeMode.warm,
  ReaderThemeMode.sage,
  ReaderThemeMode.dark,
  ReaderThemeMode.midnight,
  ReaderThemeMode.black,
];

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

class _FakeMatch implements SearchMatch {
  const _FakeMatch({
    required this.title,
    required this.snippet,
    required this.matchedText,
    required this.snippetMatchStart,
    required this.snippetMatchEnd,
  });

  @override
  final String title;
  @override
  final String snippet;
  @override
  final String matchedText;
  @override
  final int snippetMatchStart;
  @override
  final int snippetMatchEnd;
}

class _MemoryLibraryNotesRepo implements LibraryRepository {
  _MemoryLibraryNotesRepo(Map<String, List<ReaderNote>> initialNotes)
    : _notesByBook = <String, List<ReaderNote>>{
        for (final entry in initialNotes.entries)
          entry.key: List<ReaderNote>.of(entry.value),
      };

  final Map<String, List<ReaderNote>> _notesByBook;

  @override
  Future<List<ReaderNote>> getNotes(
    String bookId, {
    bool isPdf = false,
    int? pdfPageCount,
  }) async => List<ReaderNote>.of(_notesByBook[bookId] ?? const <ReaderNote>[]);

  @override
  Future<void> saveNotes(String bookId, List<ReaderNote> notes) async {
    _notesByBook[bookId] = List<ReaderNote>.of(notes);
  }

  @override
  Future<BookAvailability> checkBookAvailability(
    Book book, {
    bool deep = false,
  }) async => BookAvailability.available;

  @override
  Future<int> clearTemporaryCaches() async => 0;

  @override
  Future<StorageCleanupResult> collectOrphanedData({
    Duration gracePeriod = const Duration(hours: 24),
    DateTime? referenceTime,
  }) async => const StorageCleanupResult(removedFiles: 0, removedDirectories: 0);

  @override
  Future<void> deleteBook(String bookId) async {}

  @override
  Future<void> deleteBooks(Iterable<String> bookIds) async {}

  @override
  Future<void> deleteShelfGroup(String name, {required bool private}) async {}

  @override
  Future<void> discardImportedBook(Book book) async {}

  @override
  Future<Directory> getAppDataDirectory() async => Directory.systemTemp;

  @override
  Future<Book?> getBook(String bookId) async => null;

  @override
  Future<List<Book>> getBookSummaries() async => const <Book>[];

  @override
  Future<ReaderSettings> getSettings() async => const ReaderSettings();

  @override
  Future<List<String>> getShelfGroups({required bool private}) async =>
      const <String>[];

  @override
  Future<ReadingProgress?> getShelfProgress(Book book) async => null;

  @override
  Future<StorageUsageReport> measureStorageUsage() async =>
      const StorageUsageReport();

  @override
  Future<void> renameShelfGroup({
    required String oldName,
    required String newName,
    required bool private,
  }) async {}

  @override
  Future<Book> saveBook(
    Book book, {
    ChapterWriteProgress? onChapterProgress,
  }) async => book;

  @override
  Future<void> saveBookOrder(List<String> bookIds) async {}

  @override
  Future<File> saveImportedFont(String sourcePath, String fileName) async =>
      File(sourcePath);

  @override
  Future<File> saveImportedPdf(String sourcePath, String bookId) async =>
      File(sourcePath);

  @override
  Future<void> saveSettings(ReaderSettings settings) async {}

  @override
  Future<void> saveShelfGroups(
    Iterable<String> groups, {
    required bool private,
  }) async {}

  @override
  Future<void> setBooksGroups(
    Iterable<String> bookIds,
    Iterable<String> groups,
  ) async {}

  @override
  Future<void> setBooksPrivate(
    Iterable<String> bookIds, {
    required bool private,
  }) async {}

  @override
  Future<void> updateBookDetails(
    String bookId, {
    required String title,
    String? author,
  }) async {}

  @override
  Future<void> updateBooksGroups(
    Iterable<String> bookIds, {
    Iterable<String> add = const <String>[],
    Iterable<String> remove = const <String>[],
  }) async {}
}

void main() {
  group('ReaderSettings v9 model, compatibility, clamping & Day/Night memory', () {
    test('v9 JSON roundtrip preserves all new fields, equality & hashCode', () {
      const original = ReaderSettings(
        theme: ReaderThemeMode.sage,
        textAlignment: ReaderTextAlignment.left,
        paragraphIndent: false,
        orientationMode: ReaderOrientationMode.portrait,
        focusRulerEnabled: true,
        focusRulerHeight: 184.0,
        lastLightTheme: ReaderThemeMode.sage,
        lastDarkTheme: ReaderThemeMode.black,
      );

      expect(ReaderSettings.schemaVersion, 9);
      final json = original.toJson();
      expect(json['schemaVersion'], 9);
      expect(json['textAlignment'], 'left');
      expect(json['paragraphIndent'], isFalse);
      expect(json['orientationMode'], 'portrait');
      expect(json['focusRulerEnabled'], isTrue);
      expect(json['focusRulerHeight'], 184.0);
      expect(json['lastLightTheme'], 'sage');
      expect(json['lastDarkTheme'], 'black');

      final restored = ReaderSettings.fromJson(json);
      expect(restored, equals(original));
      expect(restored.hashCode, equals(original.hashCode));
      expect(restored.textAlignment, ReaderTextAlignment.left);
      expect(restored.textAlignment.textAlign, TextAlign.left);
      expect(restored.textAlignment.label, '左对齐');
      expect(ReaderTextAlignment.justify.textAlign, TextAlign.justify);
      expect(ReaderTextAlignment.justify.label, '两端对齐');
      expect(restored.paragraphIndent, isFalse);
      expect(restored.orientationMode, ReaderOrientationMode.portrait);
      expect(restored.orientationMode.label, '锁定竖屏');
      expect(restored.orientationMode.wireName, 'portrait');
      expect(ReaderOrientationMode.auto.label, '跟随系统');
      expect(ReaderOrientationMode.landscape.label, '锁定横屏');
      expect(restored.focusRulerEnabled, isTrue);
      expect(restored.focusRulerHeight, 184.0);
      expect(restored.lastLightTheme, ReaderThemeMode.sage);
      expect(restored.lastDarkTheme, ReaderThemeMode.black);

      // Value equality notices every new v9 field.
      expect(
        original.copyWith(textAlignment: ReaderTextAlignment.justify),
        isNot(equals(original)),
      );
      expect(
        original.copyWith(paragraphIndent: true),
        isNot(equals(original)),
      );
      expect(
        original.copyWith(orientationMode: ReaderOrientationMode.landscape),
        isNot(equals(original)),
      );
      expect(
        original.copyWith(focusRulerEnabled: false),
        isNot(equals(original)),
      );
      expect(
        original.copyWith(focusRulerHeight: 84.0),
        isNot(equals(original)),
      );
      expect(
        original.copyWith(lastLightTheme: ReaderThemeMode.warm),
        isNot(equals(original)),
      );
      expect(
        original.copyWith(lastDarkTheme: ReaderThemeMode.midnight),
        isNot(equals(original)),
      );
    });

    test('v8 and v7 JSON migrate cleanly with safe defaults for all v9 fields', () {
      final legacyV8 = <String, dynamic>{
        'schemaVersion': 8,
        'fontSize': 21.0,
        'lineHeight': 1.9,
        'theme': 'warm',
        'fontWeight': 'regular',
        'fontFamily': 'SourceHanSerifSC',
        'pageMargin': 'wide',
        'paragraphSpacing': 'blankLine',
        'readingMode': 'simulation',
        'simulationPageTurnEffect': 'smooth',
        'volumeKeyPageTurn': true,
        'oneHandedTapMode': 'leftHanded',
        'extraDimLevel': 0.30,
        'warmEyeShield': 0.15,
        'eyeRestReminderMinutes': 30,
      };

      final parsedV8 = ReaderSettings.fromJson(legacyV8);
      expect(parsedV8.fontSize, 21.0);
      expect(parsedV8.theme, ReaderThemeMode.warm);
      expect(parsedV8.textAlignment, ReaderTextAlignment.justify);
      expect(parsedV8.paragraphIndent, isTrue);
      expect(parsedV8.orientationMode, ReaderOrientationMode.auto);
      expect(parsedV8.focusRulerEnabled, isFalse);
      expect(parsedV8.focusRulerHeight, 124.0);
      expect(parsedV8.lastLightTheme, ReaderThemeMode.warm);
      expect(parsedV8.lastDarkTheme, ReaderThemeMode.midnight);

      final legacyV7 = <String, dynamic>{
        'schemaVersion': 7,
        'theme': 'dark',
        'fontSize': 19.0,
      };
      final parsedV7 = ReaderSettings.fromJson(legacyV7);
      expect(parsedV7.theme, ReaderThemeMode.dark);
      expect(parsedV7.textAlignment, ReaderTextAlignment.justify);
      expect(parsedV7.paragraphIndent, isTrue);
      expect(parsedV7.orientationMode, ReaderOrientationMode.auto);
      expect(parsedV7.focusRulerEnabled, isFalse);
      expect(parsedV7.focusRulerHeight, 124.0);
      expect(parsedV7.lastLightTheme, ReaderThemeMode.warm);
      expect(parsedV7.lastDarkTheme, ReaderThemeMode.midnight);
    });

    test('focusRulerHeight clamps to 64..260 and invalid theme memories fall back safely', () {
      final lowJson = ReaderSettings.fromJson(const <String, dynamic>{
        'schemaVersion': 9,
        'focusRulerHeight': 10.0,
        'lastLightTheme': 'dark',
        'lastDarkTheme': 'sage',
      });
      expect(lowJson.focusRulerHeight, 64.0);
      expect(lowJson.lastLightTheme, ReaderThemeMode.warm);
      expect(lowJson.lastDarkTheme, ReaderThemeMode.midnight);

      final highJson = ReaderSettings.fromJson(const <String, dynamic>{
        'schemaVersion': 9,
        'focusRulerHeight': 999.0,
        'lastLightTheme': 'system',
        'lastDarkTheme': 'unknown',
      });
      expect(highJson.focusRulerHeight, 260.0);
      expect(highJson.lastLightTheme, ReaderThemeMode.warm);
      expect(highJson.lastDarkTheme, ReaderThemeMode.midnight);

      final nanCopy = const ReaderSettings().copyWith(
        focusRulerHeight: double.nan,
      );
      expect(nanCopy.focusRulerHeight, 124.0);

      expect(
        const ReaderSettings().copyWith(focusRulerHeight: 20.0).focusRulerHeight,
        64.0,
      );
      expect(
        const ReaderSettings()
            .copyWith(focusRulerHeight: 500.0)
            .focusRulerHeight,
        260.0,
      );
    });

    test('toggleDayNight remembers both light and dark favorites cleanly', () {
      // 1. sage -> midnight -> sage
      const sageStart = ReaderSettings(theme: ReaderThemeMode.sage);
      final toMidnight = sageStart.toggleDayNight(
        systemBrightness: Brightness.light,
      );
      expect(toMidnight.theme, ReaderThemeMode.midnight);
      expect(toMidnight.lastLightTheme, ReaderThemeMode.sage);
      expect(toMidnight.lastDarkTheme, ReaderThemeMode.midnight);

      final backToSage = toMidnight.toggleDayNight(
        systemBrightness: Brightness.light,
      );
      expect(backToSage.theme, ReaderThemeMode.sage);
      expect(backToSage.lastLightTheme, ReaderThemeMode.sage);
      expect(backToSage.lastDarkTheme, ReaderThemeMode.midnight);

      // 2. light -> black -> light (both via preset lastDarkTheme and manual copyWith)
      const lightWithBlack = ReaderSettings(
        theme: ReaderThemeMode.light,
        lastDarkTheme: ReaderThemeMode.black,
      );
      final toBlack = lightWithBlack.toggleDayNight(
        systemBrightness: Brightness.light,
      );
      expect(toBlack.theme, ReaderThemeMode.black);
      expect(toBlack.lastLightTheme, ReaderThemeMode.light);
      expect(toBlack.lastDarkTheme, ReaderThemeMode.black);

      final backToLight = toBlack.toggleDayNight(
        systemBrightness: Brightness.light,
      );
      expect(backToLight.theme, ReaderThemeMode.light);
      expect(backToLight.lastLightTheme, ReaderThemeMode.light);
      expect(backToLight.lastDarkTheme, ReaderThemeMode.black);

      // 3. Manual theme changes via copyWith also update memory smoothly
      final manualFlow = const ReaderSettings()
          .copyWith(theme: ReaderThemeMode.light)
          .copyWith(theme: ReaderThemeMode.black);
      expect(manualFlow.lastLightTheme, ReaderThemeMode.light);
      expect(manualFlow.lastDarkTheme, ReaderThemeMode.black);
      final toggledDay = manualFlow.toggleDayNight(
        systemBrightness: Brightness.dark,
      );
      expect(toggledDay.theme, ReaderThemeMode.light);
      final toggledNight = toggledDay.toggleDayNight(
        systemBrightness: Brightness.dark,
      );
      expect(toggledNight.theme, ReaderThemeMode.black);

      // 4. system theme follows systemBrightness on first toggle
      const systemStart = ReaderSettings(theme: ReaderThemeMode.system);
      expect(
        systemStart.toggleDayNight(systemBrightness: Brightness.light).theme,
        ReaderThemeMode.midnight,
      );
      expect(
        systemStart.toggleDayNight(systemBrightness: Brightness.dark).theme,
        ReaderThemeMode.warm,
      );
    });
  });

  group('ReaderSettingsSheet v9 comfort controls across 6 themes @ 320dp x 1.5x', () {
    testWidgets('updates paragraphIndent, textAlignment, orientationMode, and focusRuler interactively', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      var current = const ReaderSettings();
      final colors = AppTheme.getReaderTheme(ReaderThemeMode.sage);

      await tester.pumpWidget(
        _harness(
          colors: colors,
          child: StatefulBuilder(
            builder: (context, setInner) => Align(
              alignment: Alignment.bottomCenter,
              child: ReaderSettingsSheet(
                settings: current,
                colors: colors,
                onChange: (next) => setInner(() => current = next),
                onImportFont: () async {},
                brightness: 0.5,
                onBrightnessChanged: (_) {},
                onStartAutoScroll: () {},
                onOpenTextPolish: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tab 0 (排版): 段首缩进 & 对齐方式
      await tester.ensureVisible(find.text('顶格'));
      await tester.tap(find.text('顶格'));
      await tester.pumpAndSettle();
      expect(current.paragraphIndent, isFalse);

      await tester.ensureVisible(find.text('左对齐'));
      await tester.tap(find.text('左对齐'));
      await tester.pumpAndSettle();
      expect(current.textAlignment, ReaderTextAlignment.left);

      // Tab 1 (翻页): 屏幕方向
      await tester.tap(find.text('翻页'));
      await tester.pumpAndSettle();
      expect(find.text('屏幕方向'), findsOneWidget);

      await tester.ensureVisible(find.text('锁定竖屏'));
      await tester.tap(find.text('锁定竖屏'));
      await tester.pumpAndSettle();
      expect(current.orientationMode, ReaderOrientationMode.portrait);

      await tester.ensureVisible(find.text('锁定横屏'));
      await tester.tap(find.text('锁定横屏'));
      await tester.pumpAndSettle();
      expect(current.orientationMode, ReaderOrientationMode.landscape);

      // Tab 2 (护眼): 专注阅读行尺 + revealed height pills (84 / 124 / 184)
      await tester.tap(find.text('护眼'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('专注阅读行尺'));
      expect(current.focusRulerEnabled, isFalse);
      await tester.tap(find.text('专注阅读行尺'));
      await tester.pumpAndSettle();
      expect(current.focusRulerEnabled, isTrue);

      await tester.ensureVisible(find.text('窄'));
      await tester.tap(find.text('窄'));
      await tester.pumpAndSettle();
      expect(current.focusRulerHeight, 84.0);

      await tester.tap(find.text('宽'));
      await tester.pumpAndSettle();
      expect(current.focusRulerHeight, 184.0);

      await tester.tap(find.text('中'));
      await tester.pumpAndSettle();
      expect(current.focusRulerHeight, 124.0);

      expect(find.byType(BackdropFilter), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders all 3 tabs across all 6 concrete themes at 320dp x 1.5x with zero overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(960, 2100);
      tester.view.devicePixelRatio = 3.0; // 320x700 logical dp
      addTearDown(tester.view.reset);

      const settings = ReaderSettings(
        readingMode: ReaderReadingMode.simulation,
        focusRulerEnabled: true,
        focusRulerHeight: 124.0,
        orientationMode: ReaderOrientationMode.portrait,
        textAlignment: ReaderTextAlignment.left,
        paragraphIndent: false,
      );

      for (final mode in _allConcreteThemes) {
        final colors = AppTheme.getReaderTheme(mode);
        for (final tab in const <int>[0, 1, 2]) {
          await tester.pumpWidget(
            _harness(
              colors: colors,
              textScale: 1.5,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: ReaderSettingsSheet(
                  settings: settings,
                  colors: colors,
                  initialTab: tab,
                  onChange: (_) {},
                  onImportFont: () async {},
                  brightness: 0.55,
                  onBrightnessChanged: (_) {},
                  onStartAutoScroll: () {},
                  onOpenTextPolish: () {},
                  activeTextPolishCount: 3,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(BackdropFilter), findsNothing);
          expect(
            tester.takeException(),
            isNull,
            reason: 'Overflow or error on $mode tab $tab at 320dp x 1.5x',
          );
        }
      }
    });
  });

  group('ReaderSelectionToolbar 1-tap in-book search & web search distinction', () {
    testWidgets('renders 书内搜 right after 写笔记 & 复制 and 网页搜 for external search', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(960, 2100);
      tester.view.devicePixelRatio = 3.0; // 320dp wide
      addTearDown(tester.view.reset);

      var inBookTapped = 0;
      var webSearchTapped = 0;

      for (final mode in _allConcreteThemes) {
        final colors = AppTheme.getReaderTheme(mode);
        await tester.pumpWidget(
          _harness(
            colors: colors,
            textScale: 1.5,
            child: ReaderSelectionToolbar(
              anchors: const TextSelectionToolbarAnchors(
                primaryAnchor: Offset(160, 260),
              ),
              colors: colors,
              activeStyle: NoteStyle.highlight,
              onStyleChanged: (_) {},
              onQuickHighlight: (_) {},
              onAddNote: () {},
              onCopy: () {},
              onSearchInBook: () => inBookTapped++,
              onQuoteCard: () {},
              onTranslate: () {},
              onSearch: () => webSearchTapped++,
              onShare: () {},
              onSelectAll: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('书内搜'), findsOneWidget);
        expect(find.byIcon(Icons.manage_search_rounded), findsOneWidget);
        expect(find.text('网页搜'), findsOneWidget);
        expect(find.byIcon(Icons.travel_explore_rounded), findsOneWidget);
        expect(find.text('搜索'), findsNothing);
        expect(find.byType(BackdropFilter), findsNothing);
        expect(tester.takeException(), isNull);

        // Verify order: 写笔记 < 复制 < 书内搜
        final noteDx = tester.getCenter(find.text('写笔记')).dx;
        final copyDx = tester.getCenter(find.text('复制')).dx;
        final inBookDx = tester.getCenter(find.text('书内搜')).dx;
        expect(noteDx, lessThan(copyDx));
        expect(copyDx, lessThan(inBookDx));
      }

      await tester.tap(find.text('书内搜'));
      await tester.pumpAndSettle();
      expect(inBookTapped, 1);

      await tester.ensureVisible(find.text('网页搜'));
      await tester.tap(find.text('网页搜'));
      await tester.pumpAndSettle();
      expect(webSearchTapped, 1);

      // Backward compatibility: omitting onSearchInBook hides 书内搜 cleanly.
      await tester.pumpWidget(
        _harness(
          colors: AppTheme.getReaderTheme(ReaderThemeMode.warm),
          child: ReaderSelectionToolbar(
            anchors: const TextSelectionToolbarAnchors(
              primaryAnchor: Offset(160, 260),
            ),
            colors: AppTheme.getReaderTheme(ReaderThemeMode.warm),
            activeStyle: NoteStyle.highlight,
            onStyleChanged: (_) {},
            onQuickHighlight: (_) {},
            onCopy: () {},
            onTranslate: () {},
            onSearch: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('书内搜'), findsNothing);
      expect(find.text('网页搜'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('BookSearchSheet initialQuery auto-search', () {
    testWidgets('auto-executes search exactly once on open and renders highlighted matches', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(960, 2100);
      tester.view.devicePixelRatio = 3.0; // 320dp wide
      addTearDown(tester.view.reset);

      final queries = <String>[];
      _FakeMatch? selected;

      await tester.pumpWidget(
        _harness(
          colors: AppTheme.getReaderTheme(ReaderThemeMode.midnight),
          textScale: 1.5,
          child: BookSearchSheet<_FakeMatch>(
            colors: AppTheme.getReaderTheme(ReaderThemeMode.midnight),
            initialQuery: '  伏笔  ',
            onSearch: (query) async {
              queries.add(query);
              return const <_FakeMatch>[
                _FakeMatch(
                  title: '第七章 暗涌',
                  snippet: '早在序幕里埋下的伏笔终于在此刻浮出水面。',
                  matchedText: '伏笔',
                  snippetMatchStart: 9,
                  snippetMatchEnd: 11,
                ),
                _FakeMatch(
                  title: '第十九章 回响',
                  snippet: '那处伏笔与石碑铭文遥相呼应。',
                  matchedText: '伏笔',
                  snippetMatchStart: 2,
                  snippetMatchEnd: 4,
                ),
              ];
            },
            onSelect: (match) => selected = match,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Ran once with trimmed initialQuery — zero duplicate requests!
      expect(queries, const <String>['伏笔']);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller?.text, '伏笔');
      expect(field.autofocus, isFalse);
      expect(find.text('第七章 暗涌'), findsOneWidget);
      expect(find.text('第十九章 回响'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('第七章 暗涌'));
      await tester.pumpAndSettle();
      expect(selected?.title, '第七章 暗涌');

      // Blank initialQuery on a fresh sheet does not fire spurious search.
      final blankQueries = <String>[];
      await tester.pumpWidget(
        _harness(
          colors: AppTheme.getReaderTheme(ReaderThemeMode.light),
          child: BookSearchSheet<_FakeMatch>(
            key: const ValueKey<String>('blank-search'),
            colors: AppTheme.getReaderTheme(ReaderThemeMode.light),
            initialQuery: '   ',
            onSearch: (q) async {
              blankQueries.add(q);
              return const <_FakeMatch>[];
            },
            onSelect: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(blankQueries, isEmpty);
      expect(tester.widget<TextField>(find.byType(TextField)).autofocus, isTrue);
      expect(tester.takeException(), isNull);

      // Zero overflow across all 6 concrete themes at 320dp x 1.5x.
      for (final mode in _allConcreteThemes) {
        final colors = AppTheme.getReaderTheme(mode);
        await tester.pumpWidget(
          _harness(
            colors: colors,
            textScale: 1.5,
            child: BookSearchSheet<_FakeMatch>(
              key: ValueKey<ReaderThemeMode>(mode),
              colors: colors,
              initialQuery: '伏笔',
              onSearch: (_) async => const <_FakeMatch>[
                _FakeMatch(
                  title: '第一章 序幕',
                  snippet: '这里藏着一处很长的伏笔段落用于校验窄屏高字号缩放。',
                  matchedText: '伏笔',
                  snippetMatchStart: 9,
                  snippetMatchEnd: 11,
                ),
              ],
              onSelect: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(BackdropFilter), findsNothing);
        expect(
          tester.takeException(),
          isNull,
          reason: 'BookSearchSheet overflow/error on $mode at 320dp x 1.5x',
        );
      }
    });
  });

  group('Swipe-to-delete in ReaderNotesHubSheet & LibraryNotesScreen', () {
    test('delete swipe background passes WCAG AA contrast', () {
      expect(meetsWcagAa(Colors.white, AppTheme.error), isTrue);
    });

    testWidgets('ReaderNotesHubSheet swiping note and bookmark fires delete callbacks cleanly', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(960, 2100);
      tester.view.devicePixelRatio = 3.0; // 320dp wide
      addTearDown(tester.view.reset);

      final note = ReaderNote(
        id: 'n_swipe_1',
        bookId: 'book_1',
        chapterIndex: 0,
        chapterTitle: '第一章 雾港',
        paragraphIndex: 1,
        startOffset: 0,
        endOffset: 8,
        quote: '潮水在暮色中悄然退去',
        content: '很安静的开场意象',
        createdAt: DateTime(2026, 4, 1),
        updatedAt: DateTime(2026, 4, 1),
      );
      final bookmark = ReaderBookmark(
        id: 'bm_swipe_1',
        chapterIndex: 2,
        chapterTitle: '第三章 灯塔',
        paragraphIndex: 0,
        characterOffset: 0,
        excerpt: '灯塔的光束扫过海面。',
        note: '',
        chapterProgress: 0.45,
        createdAt: DateTime(2026, 4, 1),
      );

      final notes = <ReaderNote>[note];
      final bookmarks = <ReaderBookmark>[bookmark];
      final deletedNotes = <ReaderNote>[];
      final deletedBookmarks = <ReaderBookmark>[];
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);
      StateSetter? outerSetState;

      final colors = AppTheme.getReaderTheme(ReaderThemeMode.dark);

      await tester.pumpWidget(
        _harness(
          colors: colors,
          textScale: 1.5,
          child: StatefulBuilder(
            builder: (context, setInner) {
              outerSetState = setInner;
              return ReaderNotesHubSheet(
                bookTitle: '海港札记',
                author: '林岚',
                notes: List<ReaderNote>.of(notes),
                bookmarks: List<ReaderBookmark>.of(bookmarks),
                colors: colors,
                scrollController: scrollController,
                onSelectNote: (_) {},
                onEditNote: (_) async {},
                onDeleteNote: (target) {
                  deletedNotes.add(target);
                  setInner(() => notes.removeWhere((n) => n.id == target.id));
                },
                onSelectBookmark: (_) {},
                onDeleteBookmark: (target) {
                  deletedBookmarks.add(target);
                  setInner(
                    () => bookmarks.removeWhere((b) => b.id == target.id),
                  );
                },
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Swipe note card right-to-left -> fires onDeleteNote cleanly
      final noteFinder = find.byKey(ValueKey<String>('note-${note.id}'));
      expect(noteFinder, findsOneWidget);
      await tester.drag(noteFinder, const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(deletedNotes, hasLength(1));
      expect(deletedNotes.single.id, note.id);
      expect(noteFinder, findsNothing);
      expect(tester.takeException(), isNull);

      // Simulate Undo restoring the same note ID -> card reappears cleanly
      outerSetState!(() => notes.add(note));
      await tester.pumpAndSettle();
      expect(noteFinder, findsOneWidget);
      expect(tester.takeException(), isNull);

      // Switch to 书签 tab and swipe bookmark row right-to-left -> fires onDeleteBookmark cleanly
      await tester.tap(find.text('书签 (1)'));
      await tester.pumpAndSettle();
      final bmFinder = find.byKey(ValueKey<String>('bm-${bookmark.id}'));
      expect(bmFinder, findsOneWidget);
      await tester.drag(bmFinder, const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(deletedBookmarks, hasLength(1));
      expect(deletedBookmarks.single.id, bookmark.id);
      expect(bmFinder, findsNothing);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(tester.takeException(), isNull);

      // Stateless/async parent safety: swiping when parent hasn't removed the
      // item synchronously still removes Dismissible without assertion error.
      final asyncDeleted = <String>[];
      final scrollController2 = ScrollController();
      addTearDown(scrollController2.dispose);
      await tester.pumpWidget(
        _harness(
          colors: AppTheme.getReaderTheme(ReaderThemeMode.warm),
          child: ReaderNotesHubSheet(
            key: const ValueKey<String>('async-parent-hub'),
            bookTitle: '异步删除测试',
            notes: <ReaderNote>[note],
            bookmarks: const <ReaderBookmark>[],
            colors: AppTheme.getReaderTheme(ReaderThemeMode.warm),
            scrollController: scrollController2,
            onSelectNote: (_) {},
            onEditNote: (_) async {},
            onDeleteNote: (target) => asyncDeleted.add(target.id),
            onSelectBookmark: (_) {},
            onDeleteBookmark: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.drag(noteFinder, const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(asyncDeleted, const <String>['n_swipe_1']);
      expect(noteFinder, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('LibraryNotesScreen swipe-to-delete removes note and Undo restores it cleanly', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(960, 2100);
      tester.view.devicePixelRatio = 3.0; // 320dp wide
      addTearDown(tester.view.reset);

      final book = Book(
        id: 'book_cross_1',
        title: '跨书笔记滑动删除测试',
        format: BookFormat.txt,
        chapters: const <Chapter>[
          Chapter(index: 0, title: '第一章', content: '正文内容'),
        ],
        importDate: DateTime(2026),
      );
      final note = ReaderNote(
        id: 'cross_note_1',
        bookId: book.id,
        chapterIndex: 0,
        chapterTitle: '第一章',
        paragraphIndex: 0,
        startOffset: 0,
        endOffset: 4,
        quote: '山风穿过松林',
        content: '滑动删除并可一键撤销',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final repo = _MemoryLibraryNotesRepo(<String, List<ReaderNote>>{
        book.id: <ReaderNote>[note],
      });
      final colors = AppTheme.getReaderTheme(ReaderThemeMode.sage);

      await tester.pumpWidget(
        _harness(
          colors: colors,
          textScale: 1.5,
          child: LibraryNotesScreen(
            storage: repo,
            books: <Book>[book],
            colors: colors,
            privateMode: false,
            onOpenNote: (_, _) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final noteFinder = find.byKey(ValueKey<String>('note-${note.id}'));
      expect(noteFinder, findsOneWidget);
      await tester.drag(noteFinder, const Offset(-300, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 100));

      expect(noteFinder, findsNothing);
      expect(await repo.getNotes(book.id), isEmpty);
      expect(find.text('撤销'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Tap Undo -> restores note into UI and storage cleanly
      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();
      expect(noteFinder, findsOneWidget);
      expect(await repo.getNotes(book.id), hasLength(1));
      expect(find.byType(BackdropFilter), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 4));
    });
  });
}
