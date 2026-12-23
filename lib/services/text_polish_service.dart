import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// User-defined local text replacement or word-block rule applied non-destructively
/// at reading render time.
@immutable
class TextReplaceRule {
  const TextReplaceRule({
    this.id = '',
    required this.pattern,
    this.replacement = '',
    this.enabled = true,
    this.isRegex = false,
  });

  final String id;
  final String pattern;
  final String replacement;
  final bool enabled;
  final bool isRegex;

  /// True when matching text is stripped completely rather than substituted.
  bool get isBlockRule => replacement.isEmpty;

  TextReplaceRule copyWith({
    String? id,
    String? pattern,
    String? replacement,
    bool? enabled,
    bool? isRegex,
  }) {
    return TextReplaceRule(
      id: id ?? this.id,
      pattern: pattern ?? this.pattern,
      replacement: replacement ?? this.replacement,
      enabled: enabled ?? this.enabled,
      isRegex: isRegex ?? this.isRegex,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'pattern': pattern,
    'replacement': replacement,
    'enabled': enabled,
    'isRegex': isRegex,
  };

  factory TextReplaceRule.fromJson(Map<String, dynamic> json) {
    final rawPattern = json['pattern'];
    final rawReplacement = json['replacement'];
    final rawId = json['id'];
    return TextReplaceRule(
      id: rawId is String ? rawId : '',
      pattern: rawPattern is String ? rawPattern : '',
      replacement: rawReplacement is String ? rawReplacement : '',
      enabled: json['enabled'] != false,
      isRegex: json['isRegex'] == true,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TextReplaceRule &&
        other.id == id &&
        other.pattern == pattern &&
        other.replacement == replacement &&
        other.enabled == enabled &&
        other.isRegex == isRegex;
  }

  @override
  int get hashCode => Object.hash(id, pattern, replacement, enabled, isRegex);
}

/// Non-destructive reading polish & typography cleanup preferences.
///
/// All options default to `false` so raw imported books render untouched until
/// the reader explicitly enables cleanup.
@immutable
class TextPolishConfig {
  const TextPolishConfig({
    this.removeAdLines = false,
    this.collapseExcessBlankLines = false,
    this.normalizeCjkPunctuation = false,
    this.rules = const <TextReplaceRule>[],
  });

  static const int schemaVersion = 1;

  final bool removeAdLines;
  final bool collapseExcessBlankLines;
  final bool normalizeCjkPunctuation;
  final List<TextReplaceRule> rules;

  int get enabledRuleCount =>
      rules.where((rule) => rule.enabled && rule.pattern.isNotEmpty).length;

  bool get isActive =>
      removeAdLines ||
      collapseExcessBlankLines ||
      normalizeCjkPunctuation ||
      enabledRuleCount > 0;

  int get activeFeatureCount =>
      (removeAdLines ? 1 : 0) +
      (collapseExcessBlankLines ? 1 : 0) +
      (normalizeCjkPunctuation ? 1 : 0) +
      enabledRuleCount;

  TextPolishConfig copyWith({
    bool? removeAdLines,
    bool? collapseExcessBlankLines,
    bool? normalizeCjkPunctuation,
    List<TextReplaceRule>? rules,
  }) {
    return TextPolishConfig(
      removeAdLines: removeAdLines ?? this.removeAdLines,
      collapseExcessBlankLines:
          collapseExcessBlankLines ?? this.collapseExcessBlankLines,
      normalizeCjkPunctuation:
          normalizeCjkPunctuation ?? this.normalizeCjkPunctuation,
      rules: rules ?? this.rules,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'schemaVersion': schemaVersion,
    'removeAdLines': removeAdLines,
    'collapseExcessBlankLines': collapseExcessBlankLines,
    'normalizeCjkPunctuation': normalizeCjkPunctuation,
    'rules': rules.map((r) => r.toJson()).toList(growable: false),
  };

  factory TextPolishConfig.fromJson(Map<String, dynamic> json) {
    final rawRules = json['rules'];
    final parsedRules = <TextReplaceRule>[];
    if (rawRules is List) {
      for (final item in rawRules) {
        if (item is Map) {
          final rule = TextReplaceRule.fromJson(
            item.map((key, value) => MapEntry(key.toString(), value)),
          );
          if (rule.pattern.isNotEmpty) {
            parsedRules.add(rule);
          }
        }
      }
    }
    return TextPolishConfig(
      removeAdLines: json['removeAdLines'] == true,
      collapseExcessBlankLines: json['collapseExcessBlankLines'] == true,
      normalizeCjkPunctuation: json['normalizeCjkPunctuation'] == true,
      rules: List<TextReplaceRule>.unmodifiable(parsedRules),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TextPolishConfig &&
        other.removeAdLines == removeAdLines &&
        other.collapseExcessBlankLines == collapseExcessBlankLines &&
        other.normalizeCjkPunctuation == normalizeCjkPunctuation &&
        listEquals(other.rules, rules);
  }

  @override
  int get hashCode => Object.hash(
    removeAdLines,
    collapseExcessBlankLines,
    normalizeCjkPunctuation,
    Object.hashAll(rules),
  );
}

/// 100% local, non-destructive reading polish and typography cleanup engine.
///
/// Original book files on disk are never altered; every transformation runs
/// purely in memory against paragraphs or chapter text right before display.
class TextPolishService {
  const TextPolishService();

  static const String storageKey = 'readvibe_text_polish_v1';

  static String bookStorageKey(String bookId) => '${storageKey}_book_$bookId';

  /// Validates a user rule pattern before saving. Returns an error message when
  /// invalid, or `null` when valid.
  static String? validateRulePattern(String pattern, {bool isRegex = false}) {
    if (pattern.isEmpty) return '请输入需要匹配的原词';
    if (!isRegex) return null;
    try {
      RegExp(pattern);
      return null;
    } on FormatException {
      return '正则表达式语法无效，请检查括号或转义符';
    }
  }

  /// Loads the persisted [TextPolishConfig] from [SharedPreferences].
  ///
  /// When [bookId] is provided and a per-book override exists, that override
  /// takes precedence over the global config.
  Future<TextPolishConfig> loadConfig({String? bookId}) async {
    final prefs = await SharedPreferences.getInstance();
    if (bookId != null && bookId.trim().isNotEmpty) {
      final rawBook = prefs.getString(bookStorageKey(bookId.trim()));
      if (rawBook != null) {
        return _decodeConfig(rawBook);
      }
    }
    final rawGlobal = prefs.getString(storageKey);
    if (rawGlobal == null) return const TextPolishConfig();
    return _decodeConfig(rawGlobal);
  }

  /// Returns whether [bookId] has an explicit per-book override stored.
  Future<bool> hasBookOverride(String bookId) async {
    if (bookId.trim().isEmpty) return false;
    final prefs = await SharedPreferences.getInstance();
    return prefs.containsKey(bookStorageKey(bookId.trim()));
  }

  /// Persists [config] globally, or as a per-book override when [bookId] is set.
  Future<void> saveConfig(TextPolishConfig config, {String? bookId}) async {
    final prefs = await SharedPreferences.getInstance();
    final key = (bookId != null && bookId.trim().isNotEmpty)
        ? bookStorageKey(bookId.trim())
        : storageKey;
    await prefs.setString(key, jsonEncode(config.toJson()));
  }

  /// Removes a per-book override so the book falls back to the global config.
  Future<void> clearBookOverride(String bookId) async {
    if (bookId.trim().isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(bookStorageKey(bookId.trim()));
  }

  /// Clears the persisted global config back to defaults.
  Future<void> resetGlobalConfig() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(storageKey);
  }

  static TextPolishConfig _decodeConfig(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return TextPolishConfig.fromJson(
          decoded.map((key, value) => MapEntry(key.toString(), value)),
        );
      }
    } on Object {
      // Corrupt preference JSON should never block opening a book.
    }
    return const TextPolishConfig();
  }

  /// Applies [config] cleanly to a list of display paragraphs.
  static List<String> applyToParagraphs(
    List<String> paragraphs,
    TextPolishConfig config,
  ) {
    if (!config.isActive || paragraphs.isEmpty) {
      return List<String>.unmodifiable(paragraphs);
    }

    final compiledRules = _compileRules(config.rules);
    final result = <String>[];

    for (final raw in paragraphs) {
      if (config.removeAdLines && isLikelyAdLine(raw)) {
        continue;
      }

      var line = raw;
      if (config.normalizeCjkPunctuation) {
        line = normalizeCjkPunctuationInText(line);
      }
      if (compiledRules.isNotEmpty) {
        line = _applyCompiledRules(line, compiledRules);
      }

      if (config.collapseExcessBlankLines) {
        line = _trimHorizontalWhitespace(line);
        if (line.isEmpty) continue;
      } else if (compiledRules.isNotEmpty &&
          raw.trim().isNotEmpty &&
          line.trim().isEmpty) {
        // A user block rule intentionally cleared this entire paragraph.
        continue;
      }

      result.add(line);
    }

    return result;
  }

  /// Applies [config] cleanly to multi-line chapter text.
  static String applyToText(String text, TextPolishConfig config) {
    if (!config.isActive || text.isEmpty) return text;

    final compiledRules = _compileRules(config.rules);
    final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final rawLines = normalized.split('\n');
    final keptLines = <String>[];

    for (final rawLine in rawLines) {
      if (config.removeAdLines && isLikelyAdLine(rawLine)) {
        continue;
      }

      var line = rawLine;
      if (config.normalizeCjkPunctuation) {
        line = normalizeCjkPunctuationInText(line);
      }
      if (compiledRules.isNotEmpty) {
        line = _applyCompiledRules(line, compiledRules);
        if (rawLine.trim().isNotEmpty && line.trim().isEmpty) {
          continue;
        }
      }
      if (config.collapseExcessBlankLines) {
        line = _trimHorizontalWhitespace(line);
      }
      keptLines.add(line);
    }

    if (!config.collapseExcessBlankLines) {
      return keptLines.join('\n');
    }

    // Trim leading/trailing empty lines and collapse runs of 2+ blank lines
    // down to a single clean paragraph break.
    final collapsed = <String>[];
    var previousBlank = true;
    for (final line in keptLines) {
      final isBlank = line.isEmpty;
      if (isBlank) {
        if (!previousBlank) {
          collapsed.add('');
          previousBlank = true;
        }
      } else {
        collapsed.add(line);
        previousBlank = false;
      }
    }
    while (collapsed.isNotEmpty && collapsed.last.isEmpty) {
      collapsed.removeLast();
    }
    return collapsed.join('\n');
  }

  // ── Conservative ad & site-clutter detection ──────────────────────────────

  static final RegExp _dialogueQuotes = RegExp(r'[“”「」『』]');

  static final RegExp _bareUrlLine = RegExp(
    r'^[\s\(\)（）\[\]【】《》<>·—\-_=*]*'
    r'(?:https?:\/\/)?'
    r'(?:(?:www|m|wap)\.[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+|[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)*\.(?:com|cn|net|org|cc|la|tw|info|vip|xyz|top|me|co|io|tv|icu))'
    r'(?:\/[^\s]*)?'
    r'[\s\(\)（）\[\]【】《》<>·—\-_=*。，,.!！]*$',
    caseSensitive: false,
  );

  static final RegExp _strongSiteClutter = RegExp(
    r'天才一秒记住'
    r'|一秒记住.{0,12}(?:本站|域名|网址|小说|更新|最快|免费)'
    r'|手机(?:用户|阅读|端)?请?访问'
    r'|请(?:收藏|记住|牢记)本站(?:域名|网址)?'
    r'|(?:最新章节|无弹窗|免费阅读).{0,12}(?:请访问|尽在|就在|首发|网址|域名|www\.|https?:\/\/)'
    r'|章节报错|报错点此|点此报错|直达底部|返回书页'
    r'|上一章.{0,6}目录.{0,6}下一章'
    r'|记住(?:本站)?网址|本站域名',
    caseSensitive: false,
  );

  static final RegExp _beggingToken = RegExp(
    r'求收藏|求推荐票?|求月票|求订阅|求打赏|求鲜花|求评价票?|求追读|求票票?|求红票|求关注|求点赞|求支持|求点击|投推荐票',
  );

  static final RegExp _authorNotePrefix = RegExp(
    r'^(?:p\.?s\.?[:：\s]|作者有话说|作者的话|【|\(|（|——|\*{2,}|~{2,})',
    caseSensitive: false,
  );

  static final RegExp _onlyBeggingFiller = RegExp(
    r'^(?:求收藏|求推荐票?|求月票|求订阅|求打赏|求鲜花|求评价票?|求追读|求票票?|求红票|求关注|求点赞|求支持|求点击|投推荐票|各种求|谢谢大家|感谢支持|拜托了|[\s，,。\.！!？?、；;：:~～\-—\(\)（）\[\]【】])+$',
  );

  /// Returns true only when [line] is confidently a standalone web-novel ad,
  /// bare URL, or pirate-site clutter notice.
  ///
  /// Deliberately guards against removing quoted story dialogue or long
  /// narrative paragraphs.
  static bool isLikelyAdLine(String line) {
    final trimmed = _trimHorizontalWhitespace(line);
    if (trimmed.isEmpty) return false;

    // 1. Bare URL / domain-only line (no surrounding story prose).
    if (_bareUrlLine.hasMatch(trimmed)) {
      return true;
    }

    // 2. Preserve quoted story dialogue so character lines are never eaten.
    final hasDialogue = _dialogueQuotes.hasMatch(trimmed);
    if (hasDialogue) return false;

    // 3. Unmistakable aggregator / site boilerplate on short-to-medium lines.
    if (trimmed.length <= 120 && _strongSiteClutter.hasMatch(trimmed)) {
      return true;
    }

    // 4. Standalone vote / bookmark begging notices (conservative length cap).
    if (trimmed.length <= 65) {
      final matches = _beggingToken.allMatches(trimmed).toList(growable: false);
      if (matches.isNotEmpty) {
        if (matches.length >= 2) return true;
        if (_authorNotePrefix.hasMatch(trimmed)) return true;
        if (_onlyBeggingFiller.hasMatch(trimmed)) return true;
      }
    }

    return false;
  }

  // ── CJK half-width punctuation cleanup ────────────────────────────────────

  static final RegExp _urlSpanPattern = RegExp(
    r'(?:https?:\/\/|www\.)[^\s\u4e00-\u9fff]+',
    caseSensitive: false,
  );

  /// Converts stray half-width `,?!:;()` used inside CJK prose to full-width
  /// `，？！：；（）`, while keeping URLs, decimals (`3.14`), versions (`v0.8`),
  /// thousand separators (`1,000`), clock times (`12:30`), and English phrases
  /// intact.
  static String normalizeCjkPunctuationInText(String input) {
    if (input.isEmpty) return input;

    // Fast path: if none of the target half-width marks appear, skip allocation.
    var hasCandidate = false;
    for (var i = 0; i < input.length; i++) {
      final c = input.codeUnitAt(i);
      if (c == 0x2C || // ,
          c == 0x3F || // ?
          c == 0x21 || // !
          c == 0x3A || // :
          c == 0x3B || // ;
          c == 0x28 || // (
          c == 0x29) {
        // )
        hasCandidate = true;
        break;
      }
    }
    if (!hasCandidate) return input;

    // Identify URL spans so query parameters like `?a=1&b=2` stay untouched.
    final protectedMask = List<bool>.filled(input.length, false);
    for (final match in _urlSpanPattern.allMatches(input)) {
      for (var i = match.start; i < match.end; i++) {
        protectedMask[i] = true;
      }
    }

    // Pre-pair balanced parentheses so `(注释)` converts symmetrically while
    // `(v0.8)` or `(USD)` remains half-width.
    final convertParen = List<bool>.filled(input.length, false);
    final openStack = <int>[];
    for (var i = 0; i < input.length; i++) {
      if (protectedMask[i]) continue;
      final c = input.codeUnitAt(i);
      if (c == 0x28) {
        openStack.add(i);
      } else if (c == 0x29) {
        if (openStack.isNotEmpty) {
          final openIdx = openStack.removeLast();
          if (_shouldConvertParenPair(input, openIdx, i)) {
            convertParen[openIdx] = true;
            convertParen[i] = true;
          }
        } else {
          final prev = _prevNonSpaceCodeUnit(input, i);
          if (prev != null && _isCjkContext(prev)) {
            convertParen[i] = true;
          }
        }
      }
    }
    for (final unmatchedOpen in openStack) {
      final next = _nextNonSpaceCodeUnit(input, unmatchedOpen);
      if (next != null && _isCjkLetter(next)) {
        convertParen[unmatchedOpen] = true;
      }
    }

    final buffer = StringBuffer();
    var skipSingleSpaceAfterConverted = false;

    for (var i = 0; i < input.length; i++) {
      final ch = input.codeUnitAt(i);
      if (skipSingleSpaceAfterConverted) {
        skipSingleSpaceAfterConverted = false;
        if (ch == 0x20) {
          final next = _nextNonSpaceCodeUnit(input, i);
          if (next != null && _isCjkContext(next)) {
            continue;
          }
        }
      }

      if (protectedMask[i]) {
        buffer.writeCharCode(ch);
        continue;
      }

      if (ch == 0x28 && convertParen[i]) {
        buffer.write('（');
        continue;
      }
      if (ch == 0x29 && convertParen[i]) {
        buffer.write('）');
        continue;
      }

      final mapped = _mapInlinePunctuation(input, i, ch, convertParen);
      if (mapped != null) {
        buffer.write(mapped);
        skipSingleSpaceAfterConverted = true;
      } else {
        buffer.writeCharCode(ch);
      }
    }

    return buffer.toString();
  }

  static bool _shouldConvertParenPair(String input, int openIdx, int closeIdx) {
    // If anything inside the parentheses is CJK, use full-width pair.
    for (var i = openIdx + 1; i < closeIdx; i++) {
      if (_isCjkLetter(input.codeUnitAt(i))) {
        return true;
      }
    }
    return false;
  }

  static String? _mapInlinePunctuation(
    String input,
    int index,
    int codeUnit,
    List<bool> convertedParens,
  ) {
    final replacement = switch (codeUnit) {
      0x2C => '，',
      0x3F => '？',
      0x21 => '！',
      0x3A => '：',
      0x3B => '；',
      _ => null,
    };
    if (replacement == null) return null;

    final prevIdx = _prevNonSpaceIndex(input, index);
    final nextIdx = _nextNonSpaceIndex(input, index);
    final prev = prevIdx != null ? input.codeUnitAt(prevIdx) : null;
    final next = nextIdx != null ? input.codeUnitAt(nextIdx) : null;

    // Protect thousand separators (`1,000`) and ratios / timestamps (`12:30`).
    if ((codeUnit == 0x2C || codeUnit == 0x3A) &&
        prev != null &&
        next != null &&
        _isAsciiDigit(prev) &&
        _isAsciiDigit(next)) {
      return null;
    }

    // Primary case: directly follows CJK prose, CJK closing punctuation, or a
    // parenthesis that was just promoted to full-width CJK `）`.
    if (prevIdx != null &&
        (_isCjkContext(prev!) || convertedParens[prevIdx])) {
      return replacement;
    }

    // Secondary case: immediately precedes CJK prose after a digit or symbol
    // (e.g. `v0.8, 很好用` or `3.14, 然后`) while keeping pure English like
    // `Hello, world!` completely untouched.
    if (next != null &&
        _isCjkLetter(next) &&
        prev != null &&
        !_isAsciiLetter(prev)) {
      return replacement;
    }

    return null;
  }

  static int? _prevNonSpaceIndex(String input, int index) {
    for (var i = index - 1; i >= 0; i--) {
      final c = input.codeUnitAt(i);
      if (c != 0x20 && c != 0x09 && c != 0x3000) return i;
    }
    return null;
  }

  static int? _nextNonSpaceIndex(String input, int index) {
    for (var i = index + 1; i < input.length; i++) {
      final c = input.codeUnitAt(i);
      if (c != 0x20 && c != 0x09 && c != 0x3000) return i;
    }
    return null;
  }

  static int? _prevNonSpaceCodeUnit(String input, int index) {
    final idx = _prevNonSpaceIndex(input, index);
    return idx != null ? input.codeUnitAt(idx) : null;
  }

  static int? _nextNonSpaceCodeUnit(String input, int index) {
    final idx = _nextNonSpaceIndex(input, index);
    return idx != null ? input.codeUnitAt(idx) : null;
  }

  static bool _isAsciiDigit(int c) => c >= 0x30 && c <= 0x39;

  static bool _isAsciiLetter(int c) =>
      (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);

  static bool _isCjkLetter(int c) =>
      (c >= 0x4E00 && c <= 0x9FFF) ||
      (c >= 0x3400 && c <= 0x4DBF) ||
      (c >= 0xF900 && c <= 0xFAFF) ||
      (c >= 0x3040 && c <= 0x30FF);

  static bool _isCjkContext(int c) =>
      _isCjkLetter(c) ||
      (c >= 0x3001 && c <= 0x303F) ||
      (c >= 0xFF01 && c <= 0xFF5E) ||
      c == 0x201C || // “
      c == 0x201D || // ”
      c == 0x2018 || // ‘
      c == 0x2019 || // ’
      c == 0x2014 || // —
      c == 0x2026; // …

  // ── Whitespace & custom rule helpers ──────────────────────────────────────

  static final RegExp _leadingEdgeWhitespace = RegExp(r'^[ \t\u00A0\u3000]+');
  static final RegExp _trailingEdgeWhitespace = RegExp(r'[ \t\u00A0\u3000]+$');

  static String _trimHorizontalWhitespace(String line) {
    return line
        .replaceFirst(_leadingEdgeWhitespace, '')
        .replaceFirst(_trailingEdgeWhitespace, '');
  }

  static List<_CompiledReplaceRule> _compileRules(List<TextReplaceRule> rules) {
    final compiled = <_CompiledReplaceRule>[];
    for (final rule in rules) {
      if (!rule.enabled || rule.pattern.isEmpty) continue;
      if (rule.isRegex) {
        try {
          compiled.add(
            _CompiledReplaceRule.regex(
              RegExp(rule.pattern),
              rule.replacement,
            ),
          );
        } on FormatException {
          // Skip invalid user regexes rather than throwing during rendering.
        }
      } else {
        compiled.add(
          _CompiledReplaceRule.literal(rule.pattern, rule.replacement),
        );
      }
    }
    return compiled;
  }

  static String _applyCompiledRules(
    String input,
    List<_CompiledReplaceRule> rules,
  ) {
    var current = input;
    for (final rule in rules) {
      if (current.isEmpty) break;
      current = rule.apply(current);
    }
    return current;
  }
}

class _CompiledReplaceRule {
  const _CompiledReplaceRule.literal(this._literal, this._replacement)
    : _regex = null;

  const _CompiledReplaceRule.regex(this._regex, this._replacement)
    : _literal = null;

  final String? _literal;
  final RegExp? _regex;
  final String _replacement;

  String apply(String input) {
    if (_regex != null) {
      return input.replaceAll(_regex, _replacement);
    }
    return input.replaceAll(_literal!, _replacement);
  }
}
