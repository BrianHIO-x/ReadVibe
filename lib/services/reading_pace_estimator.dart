import 'dart:math' as math;
import 'dart:ui' show Brightness;

import 'package:flutter/foundation.dart' show immutable;

import '../models/reader_settings.dart';

/// Immutable offline reading-time estimate for a single chapter's body text.
@immutable
class ReadingPaceEstimate {
  const ReadingPaceEstimate({
    required this.cjkCharCount,
    required this.latinWordCount,
    required this.chapterTotalMinutes,
    this.cjkCharsPerMinute = ReadingPaceEstimator.defaultCjkCharsPerMinute,
    this.latinWordsPerMinute = ReadingPaceEstimator.defaultLatinWordsPerMinute,
  });

  static const ReadingPaceEstimate empty = ReadingPaceEstimate(
    cjkCharCount: 0,
    latinWordCount: 0,
    chapterTotalMinutes: 0.0,
  );

  /// Count of CJK ideographs, kana, hangul, and bopomofo characters.
  final int cjkCharCount;

  /// Count of Latin/alphabetic/numeric word tokens.
  final int latinWordCount;

  /// Total estimated reading duration for the full chapter in minutes.
  final double chapterTotalMinutes;

  final double cjkCharsPerMinute;
  final double latinWordsPerMinute;

  bool get isEmpty => cjkCharCount == 0 && latinWordCount == 0;

  /// Remaining minutes in this chapter at [chapterProgress] (`0.0..1.0`).
  double chapterRemainingMinutes(double chapterProgress) {
    if (chapterTotalMinutes <= 0 || !chapterTotalMinutes.isFinite) return 0.0;
    final safeProgress = chapterProgress.isFinite
        ? chapterProgress.clamp(0.0, 1.0).toDouble()
        : 0.0;
    return chapterTotalMinutes * (1.0 - safeProgress);
  }

  /// Remaining reading minutes for the rest of the book given
  /// [remainingWordCount] visible characters (as produced by `WordCountService`).
  double bookRemainingMinutes(
    int remainingWordCount, {
    double? charsPerMinute,
  }) => ReadingPaceEstimator.bookRemainingMinutes(
    remainingWordCount,
    charsPerMinute: charsPerMinute ?? cjkCharsPerMinute,
  );

  /// Concise human-readable duration for the whole chapter.
  String get chapterTotalLabel =>
      ReadingPaceEstimator.formatDurationMinutes(chapterTotalMinutes);

  /// Concise human-readable remaining duration in the current chapter.
  String chapterRemainingLabel(double chapterProgress) =>
      ReadingPaceEstimator.formatDurationMinutes(
        chapterRemainingMinutes(chapterProgress),
      );

  /// Concise human-readable remaining duration for the book.
  String bookRemainingLabel(
    int remainingWordCount, {
    double? charsPerMinute,
  }) => ReadingPaceEstimator.formatDurationMinutes(
    bookRemainingMinutes(remainingWordCount, charsPerMinute: charsPerMinute),
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ReadingPaceEstimate &&
        other.cjkCharCount == cjkCharCount &&
        other.latinWordCount == latinWordCount &&
        other.chapterTotalMinutes == chapterTotalMinutes &&
        other.cjkCharsPerMinute == cjkCharsPerMinute &&
        other.latinWordsPerMinute == latinWordsPerMinute;
  }

  @override
  int get hashCode => Object.hash(
    cjkCharCount,
    latinWordCount,
    chapterTotalMinutes,
    cjkCharsPerMinute,
    latinWordsPerMinute,
  );

  @override
  String toString() =>
      'ReadingPaceEstimate(cjk=$cjkCharCount, latinWords=$latinWordCount, '
      'chapterTotalMinutes=${chapterTotalMinutes.toStringAsFixed(2)})';
}

/// 100% local, zero-allocation-per-rune reading pace & time-left estimator.
///
/// Uses comfortable human reading rates:
/// - CJK ideographs / kana / hangul: `450 chars/min`
/// - Latin / alphabetic / numeric words: `220 words/min`
class ReadingPaceEstimator {
  const ReadingPaceEstimator._();

  static const double defaultCjkCharsPerMinute = 450.0;
  static const double defaultLatinWordsPerMinute = 220.0;

  /// Scans [text] once to count CJK characters and Latin/numeric words,
  /// returning a [ReadingPaceEstimate] for the chapter.
  static ReadingPaceEstimate estimateChapter(
    String text, {
    double cjkCharsPerMinute = defaultCjkCharsPerMinute,
    double latinWordsPerMinute = defaultLatinWordsPerMinute,
  }) {
    final safeCjkRate =
        cjkCharsPerMinute.isFinite && cjkCharsPerMinute > 0
        ? cjkCharsPerMinute
        : defaultCjkCharsPerMinute;
    final safeLatinRate =
        latinWordsPerMinute.isFinite && latinWordsPerMinute > 0
        ? latinWordsPerMinute
        : defaultLatinWordsPerMinute;

    if (text.isEmpty) {
      return ReadingPaceEstimate(
        cjkCharCount: 0,
        latinWordCount: 0,
        chapterTotalMinutes: 0.0,
        cjkCharsPerMinute: safeCjkRate,
        latinWordsPerMinute: safeLatinRate,
      );
    }

    var cjkChars = 0;
    var latinWords = 0;
    var inWord = false;
    var pendingConnector = false;
    var pendingDecimalDot = false;
    var lastWasDigit = false;

    for (final rune in text.runes) {
      if (_isCjkReadingChar(rune)) {
        cjkChars++;
        inWord = false;
        pendingConnector = false;
        pendingDecimalDot = false;
        lastWasDigit = false;
        continue;
      }

      final isDigit = _isDigit(rune);
      final isLetter = !isDigit && _isAlphaWordChar(rune);
      if (isDigit || isLetter) {
        if (!inWord) {
          latinWords++;
          inWord = true;
        } else if (pendingDecimalDot && !isDigit) {
          // A dot followed by letters (e.g. `3.abc`) starts a new token.
          latinWords++;
        }
        pendingConnector = false;
        pendingDecimalDot = false;
        lastWasDigit = isDigit;
        continue;
      }

      if (inWord && !pendingConnector && !pendingDecimalDot) {
        if (_isIntraWordConnector(rune)) {
          pendingConnector = true;
          lastWasDigit = false;
          continue;
        }
        if (rune == 0x2E && lastWasDigit) {
          // Decimal point inside numbers like `3.14` or `0.8`.
          pendingDecimalDot = true;
          lastWasDigit = false;
          continue;
        }
      }

      inWord = false;
      pendingConnector = false;
      pendingDecimalDot = false;
      lastWasDigit = false;
    }

    final totalMinutes = cjkChars / safeCjkRate + latinWords / safeLatinRate;
    return ReadingPaceEstimate(
      cjkCharCount: cjkChars,
      latinWordCount: latinWords,
      chapterTotalMinutes: totalMinutes,
      cjkCharsPerMinute: safeCjkRate,
      latinWordsPerMinute: safeLatinRate,
    );
  }

  /// Convenience shorthand returning only the chapter's total reading minutes.
  static double estimateMinutes(
    String text, {
    double cjkCharsPerMinute = defaultCjkCharsPerMinute,
    double latinWordsPerMinute = defaultLatinWordsPerMinute,
  }) => estimateChapter(
    text,
    cjkCharsPerMinute: cjkCharsPerMinute,
    latinWordsPerMinute: latinWordsPerMinute,
  ).chapterTotalMinutes;

  /// Estimates remaining book reading minutes from [remainingWordCount]
  /// (visible characters counted by `WordCountService`).
  static double bookRemainingMinutes(
    int remainingWordCount, {
    double charsPerMinute = defaultCjkCharsPerMinute,
  }) {
    if (remainingWordCount <= 0) return 0.0;
    final safeRate = charsPerMinute.isFinite && charsPerMinute > 0
        ? charsPerMinute
        : defaultCjkCharsPerMinute;
    return remainingWordCount / safeRate;
  }

  /// Computes remaining visible characters in a book from per-chapter counts,
  /// [currentChapterIndex], and [chapterProgress] (`0.0..1.0`).
  static int computeRemainingBookWordCount({
    required List<int> chapterWordCounts,
    required int currentChapterIndex,
    required double chapterProgress,
  }) {
    if (chapterWordCounts.isEmpty) return 0;
    final safeIndex = currentChapterIndex.clamp(
      0,
      chapterWordCounts.length - 1,
    );
    final safeProgress = chapterProgress.isFinite
        ? chapterProgress.clamp(0.0, 1.0).toDouble()
        : 0.0;
    final currentCount = math.max(0, chapterWordCounts[safeIndex]);
    var remaining = (currentCount * (1.0 - safeProgress)).round();
    for (var i = safeIndex + 1; i < chapterWordCounts.length; i++) {
      remaining += math.max(0, chapterWordCounts[i]);
    }
    return remaining;
  }

  /// Formats [minutes] into calm, clutter-free Chinese reading-time labels:
  /// - `< 1 分钟` for anything under 1 minute (including 0)
  /// - `约 4 分钟` for 1–59 minutes
  /// - `约 1 小时` / `约 1 小时 15 分` for 60+ minutes
  static String formatDurationMinutes(double minutes) {
    if (!minutes.isFinite || minutes < 1.0) return '< 1 分钟';
    final totalMinutes = minutes.round();
    if (totalMinutes < 1) return '< 1 分钟';
    if (totalMinutes < 60) return '约 $totalMinutes 分钟';
    final hours = totalMinutes ~/ 60;
    final remMinutes = totalMinutes % 60;
    if (remMinutes == 0) return '约 $hours 小时';
    return '约 $hours 小时 $remMinutes 分';
  }

  static bool _isCjkReadingChar(int rune) {
    return (rune >= 0x4E00 && rune <= 0x9FFF) || // CJK Unified Ideographs
        (rune >= 0x3400 && rune <= 0x4DBF) || // CJK Extension A
        (rune >= 0x20000 && rune <= 0x323AF) || // CJK Extensions B–I
        (rune >= 0xF900 && rune <= 0xFAFF) || // CJK Compatibility Ideographs
        (rune >= 0x2F800 && rune <= 0x2FA1F) || // CJK Compatibility Supplement
        (rune >= 0x3040 && rune <= 0x30FF) || // Hiragana & Katakana
        (rune >= 0x31F0 && rune <= 0x31FF) || // Katakana Phonetic Extensions
        (rune >= 0x3100 && rune <= 0x312F) || // Bopomofo
        (rune >= 0x31A0 && rune <= 0x31BF) || // Bopomofo Extended
        (rune >= 0xAC00 && rune <= 0xD7AF) || // Hangul Syllables
        (rune >= 0x1100 && rune <= 0x11FF) || // Hangul Jamo
        (rune >= 0x3130 && rune <= 0x318F) || // Hangul Compatibility Jamo
        (rune >= 0xFF66 && rune <= 0xFF9D); // Halfwidth Katakana
  }

  static bool _isDigit(int rune) =>
      (rune >= 0x30 && rune <= 0x39) || // ASCII 0–9
      (rune >= 0xFF10 && rune <= 0xFF19); // Fullwidth ０–９

  static bool _isAlphaWordChar(int rune) {
    return (rune >= 0x41 && rune <= 0x5A) || // ASCII A–Z
        (rune >= 0x61 && rune <= 0x7A) || // ASCII a–z
        (rune >= 0x00C0 && rune <= 0x024F) || // Latin Extended
        (rune >= 0x0370 && rune <= 0x052F) || // Greek & Cyrillic
        (rune >= 0x1E00 && rune <= 0x1EFF) || // Latin Extended Additional
        (rune >= 0xFF21 && rune <= 0xFF3A) || // Fullwidth A–Z
        (rune >= 0xFF41 && rune <= 0xFF5A); // Fullwidth a–z
  }

  static bool _isIntraWordConnector(int rune) =>
      rune == 0x27 || // ASCII apostrophe '
      rune == 0x2019 || // Right single quotation mark ’
      rune == 0x2D; // Hyphen-minus -
}

/// Pure Day/Night theme memory helpers so 1-tap theme switching preserves both
/// the user's favorite light paper (`light`/`warm`/`sage`) and favorite night
/// theme (`dark`/`midnight`/`black`).
class DayNightThemeHelper {
  const DayNightThemeHelper._();

  static const ReaderThemeMode defaultLightTheme = ReaderThemeMode.warm;
  static const ReaderThemeMode defaultDarkTheme = ReaderThemeMode.midnight;

  /// Returns `true` when [mode] resolves to a dark/night reading surface under
  /// [systemBrightness].
  static bool isDarkReaderTheme(
    ReaderThemeMode mode,
    Brightness systemBrightness,
  ) {
    return switch (mode) {
      ReaderThemeMode.system => systemBrightness == Brightness.dark,
      ReaderThemeMode.light ||
      ReaderThemeMode.warm ||
      ReaderThemeMode.sage => false,
      ReaderThemeMode.dark ||
      ReaderThemeMode.midnight ||
      ReaderThemeMode.black => true,
    };
  }

  /// Ensures [mode] is one of the 3 concrete light papers (`light`/`warm`/`sage`),
  /// falling back to [defaultLightTheme] (`warm`).
  static ReaderThemeMode normalizeLightTheme(ReaderThemeMode mode) =>
      switch (mode) {
        ReaderThemeMode.light ||
        ReaderThemeMode.warm ||
        ReaderThemeMode.sage => mode,
        _ => defaultLightTheme,
      };

  /// Ensures [mode] is one of the 3 concrete night themes (`dark`/`midnight`/`black`),
  /// falling back to [defaultDarkTheme] (`midnight`).
  static ReaderThemeMode normalizeDarkTheme(ReaderThemeMode mode) =>
      switch (mode) {
        ReaderThemeMode.dark ||
        ReaderThemeMode.midnight ||
        ReaderThemeMode.black => mode,
        _ => defaultDarkTheme,
      };

  /// Computes the next theme and updated remembered favorites when toggling
  /// between Day and Night in 1 tap.
  static ({
    ReaderThemeMode nextTheme,
    ReaderThemeMode nextLastLight,
    ReaderThemeMode nextLastDark,
  }) resolveDayNightToggle(
    ReaderThemeMode current, {
    required ReaderThemeMode lastLight,
    required ReaderThemeMode lastDark,
    required Brightness systemBrightness,
  }) {
    final safeLight = normalizeLightTheme(lastLight);
    final safeDark = normalizeDarkTheme(lastDark);
    final currentlyDark = isDarkReaderTheme(current, systemBrightness);

    if (currentlyDark) {
      final rememberedDark = current == ReaderThemeMode.system
          ? safeDark
          : normalizeDarkTheme(current);
      return (
        nextTheme: safeLight,
        nextLastLight: safeLight,
        nextLastDark: rememberedDark,
      );
    }

    final rememberedLight = current == ReaderThemeMode.system
        ? safeLight
        : normalizeLightTheme(current);
    return (
      nextTheme: safeDark,
      nextLastLight: rememberedLight,
      nextLastDark: safeDark,
    );
  }

  /// Updates remembered light/dark favorites when a user manually picks a
  /// concrete theme from the theme selector.
  static ({ReaderThemeMode lastLight, ReaderThemeMode lastDark})
  rememberThemeChoice(
    ReaderThemeMode selected, {
    required ReaderThemeMode lastLight,
    required ReaderThemeMode lastDark,
  }) {
    final safeLight = normalizeLightTheme(lastLight);
    final safeDark = normalizeDarkTheme(lastDark);
    return switch (selected) {
      ReaderThemeMode.light ||
      ReaderThemeMode.warm ||
      ReaderThemeMode.sage => (lastLight: selected, lastDark: safeDark),
      ReaderThemeMode.dark ||
      ReaderThemeMode.midnight ||
      ReaderThemeMode.black => (lastLight: safeLight, lastDark: selected),
      ReaderThemeMode.system => (lastLight: safeLight, lastDark: safeDark),
    };
  }
}
