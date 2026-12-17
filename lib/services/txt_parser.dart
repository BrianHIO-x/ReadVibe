import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:fast_gbk/fast_gbk.dart';
import 'package:dart3_big5/big5.dart';

import '../models/book.dart';
import 'book_id.dart';

const txtParagraphIndent = '　　';
const txtParagraphSeparator = '\n';

// TXT files exported by browsers, office software, and older ebook tools do
// not always use CR/LF. Treat the common Unicode and legacy separators as
// line breaks as well, otherwise a whole novel can become one giant line.
final _txtLineBreakPattern = RegExp(r'\r\n?|\n|\u000B|\f|\u0085|\u2028|\u2029');
final _commonChineseRunes =
    '的一是不了人我在有他這这為为個个們们來来時时說说書书閱讀读第章回卷內容内容簡介简介正文繁體体中文華华與与'.runes.toSet();

// A line such as "第一卷载官股——皇室内帑、户部出资。" or "Partly because she fell."
// is ordinary prose, not a chapter heading.
final _proseEndingPattern = RegExp(
  r'''(?:[。，；！？!?…—,;]|(?<![0-9０-９IVXLCDM])\.)[”’」』）)"']*$''',
  caseSensitive: false,
);

final _markdownHeadingPrefix = RegExp(r'^(?:#{1,6}|＃{1,6})[ \t　]*(.+)$');
final _markdownHeadingSuffix = RegExp(r'[ \t　]+(?:#{1,6}|＃{1,6})[ \t　]*$');

/// Chapter markers are checked only after optional Markdown decoration has
/// been removed. This supports both ordinary TXT novels and Markdown-exported
/// text without treating an arbitrary `# heading` as a novel chapter.
final _chapterPatterns = [
  RegExp(r'^第[一二两兩三四五六七八九十百千万萬零〇０-９0-9]+[章回节節卷集部篇]'),
  RegExp(
    r'^卷[一二两兩三四五六七八九十百千万萬零〇０-９0-9]+(?:$|[\s　:：—–\-（(【\[])',
  ),
  RegExp(
    r'^(?:Chapter|Part)\s+(?:[0-9０-９]+|(?=[IVXLCDM])(?:M{0,3}(?:CM|CD|D?C{0,3})(?:XC|XL|L?X{0,3})(?:IX|IV|V?I{0,3})))(?:$|[\s　:：.．—–\-（(【\[])',
    caseSensitive: false,
  ),
  RegExp(
    r'^(?:内容简介|內容簡介|作品简介|作品簡介|书籍简介|書籍簡介|作者简介|作者簡介|编辑推荐|編輯推薦|内容提要|內容提要|出版说明|出版說明|简介|簡介|序言|序章|楔子|引子|前言|后记|後記|尾声|尾聲|附录|附錄|导读|導讀)(?:$|[\s　:：—（(【\[-])',
  ),
  RegExp(
    r'^番外(?:$|[\s　:：—（(【\[-]|第?[一二两兩三四五六七八九十百千万萬零〇０-９0-9]+[章节節篇]?(?:$|[\s　:：—（(【\[]))',
  ),
];

/// Encodings a plain text file is read as once its bytes rule out strict UTF-8.
enum _TxtEncoding { utf8, gbk, big5, windows1252, utf16le, utf16be }

// An encoding is recognizable from the opening pages, so only this many bytes
// are decoded once per candidate before the winner reads the whole file.
const _encodingProbeBytes = 192 * 1024;

// Bytes handed to the Big5 codec at a time. See [_decodeBig5].
const _big5PieceBytes = 2048;

// Novel-sized TXT files are a few megabytes; anything near a gigabyte would
// exhaust memory when decoded and split inside the worker isolate.
const _maxTxtFileBytes = 256 * 1024 * 1024;

/// Parses a TXT file and detects its UTF-8 or GBK encoding automatically.
Future<Book> parseTxt(String filePath, String fileName) async {
  // Decoding and chapter detection are CPU-heavy for novel-sized files. Keep
  // them off the UI isolate so the import spinner and Android system UI remain
  // responsive.
  return Isolate.run(() => _parseTxtSync(filePath, fileName));
}

Book _parseTxtSync(String filePath, String fileName) {
  final file = File(filePath);
  final length = file.lengthSync();
  if (length <= 0) throw const FormatException('TXT 文件为空或无法读取');
  if (length > _maxTxtFileBytes) {
    throw const FormatException('TXT 文件过大，请选择小于 256 MB 的文件');
  }
  final bytes = file.readAsBytesSync();
  final content = decodeTxtBytes(bytes);
  return buildBookFromText(
    content: content,
    fileName: fileName,
    format: BookFormat.txt,
    fileSize: bytes.length,
  );
}

/// Builds a chaptered local book from plain text extracted by any supported
/// container. DOC and DOCX reuse exactly the same chapter rules as TXT so the
/// directory and reading behavior stay consistent across import formats.
Book buildBookFromText({
  required String content,
  required String fileName,
  required BookFormat format,
  required int fileSize,
  String? title,
  String? author,
}) {
  final normalized = content
      .replaceAll('\u0000', '')
      .replaceAll('\u0007', '\n')
      .replaceAll(RegExp(r'[\u0001\u0008\u0013\u0014\u0015]'), '');
  if (normalized.trim().isEmpty) {
    throw FormatException('${format.name.toUpperCase()} 文件没有可阅读的正文');
  }
  final cleanTitle = fileName
      .replaceAll(
        RegExp(r'\.(?:txt|docx?|epub|mobi|azw3?)$', caseSensitive: false),
        '',
      )
      .trim();
  final inferred = inferPlainTextMetadata(normalized);
  final resolvedTitle = title?.trim();
  final resolvedAuthor = author?.trim();
  final now = DateTime.now();
  return Book(
    id: nextBookId(format.name, now: now),
    title: resolvedTitle != null && resolvedTitle.isNotEmpty
        ? resolvedTitle
        : (cleanTitle.isEmpty ? '未命名书籍' : cleanTitle),
    author: resolvedAuthor != null && resolvedAuthor.isNotEmpty
        ? resolvedAuthor
        : inferred.author,
    format: format,
    chapters: extractTxtChapters(splitTxtLines(normalized)),
    txtParserVersion: currentTxtParserVersion,
    importDate: now,
    fileSize: fileSize,
  );
}

/// Plain text containers do not define a metadata schema. ReadVibe therefore
/// accepts only explicit, conventional labels near the beginning of a file;
/// it never guesses an author from arbitrary prose or from a hyphenated name.
({String author}) inferPlainTextMetadata(String content) {
  // Scan only the first 40 lines directly instead of splitting a 50+ MB novel
  // twice into a list of hundreds of thousands of lines.
  final authorPattern = RegExp(
    r'^(?:作\s*者|作者名|撰写|著者|編者|编者)\s*[:：]\s*(.{1,80})$',
    caseSensitive: false,
  );
  var start = 0;
  var scanned = 0;
  final matches = _txtLineBreakPattern.allMatches(content).iterator;
  while (scanned < 40) {
    final hasBreak = matches.moveNext();
    final end = hasBreak ? matches.current.start : content.length;
    final line = _trimTxtLine(content.substring(start, end));
    final match = authorPattern.firstMatch(line);
    final value = match?.group(1)?.trim() ?? '';
    if (value.isNotEmpty && !RegExp(r'[。！？!?\n\r]').hasMatch(value)) {
      return (author: value);
    }
    scanned++;
    if (!hasBreak) break;
    start = matches.current.end;
  }
  return (author: '');
}

/// Splits all common TXT line endings, including Unicode separators used by
/// copied webpages and some ebook conversion tools.
List<String> splitTxtLines(String content) =>
    content.split(_txtLineBreakPattern);

/// Returns a normalized chapter title when [sourceLine] has a supported novel
/// heading shape, otherwise returns null.
String? detectTxtChapterTitle(String sourceLine) =>
    _parseChapterHeading(sourceLine)?.title;

/// Reconstructs and reparses TXT books saved by an older parser. Legacy
/// chapter titles are included because an earlier false positive may have
/// moved a real body sentence into the title field. Synthetic app titles are
/// excluded because they never existed in the source file.
Book upgradeLegacyTxtBook(Book book) {
  if (book.format != BookFormat.txt ||
      book.txtParserVersion >= currentTxtParserVersion ||
      book.chapters.isEmpty) {
    return book;
  }

  final reconstructedLines = <String>[];
  for (final chapter in book.chapters) {
    final title = _trimTxtLine(chapter.title);
    if (title.isNotEmpty && title != '全文' && title != '开篇') {
      reconstructedLines.add(title);
    }
    reconstructedLines.addAll(splitTxtLines(chapter.content));
  }
  final chapters = extractTxtChapters(reconstructedLines);

  // Parser v2 discarded empty volume-marker lines before persistence, so those
  // exact strings cannot be recreated without the original file. This upgrade
  // still applies every v3 rule to surviving titles and body text instead of
  // leaving recoverable v2 books permanently on the old schema.

  return book.copyWith(
    chapters: chapters,
    txtParserVersion: currentTxtParserVersion,
  );
}

/// Decodes bytes as UTF-8 (including BOM) and falls back to GBK.
///
/// Chinese TXT novels commonly use either encoding. A strict UTF-8 attempt is
/// important: decoding malformed bytes permissively would hide GBK files behind
/// replacement characters instead of trying the correct codec.
String decodeTxtBytes(List<int> bytes) {
  var payload = bytes;
  if (payload.length >= 2 && payload[0] == 0xFF && payload[1] == 0xFE) {
    return _decodeUtf16(payload.sublist(2), Endian.little);
  }
  if (payload.length >= 2 && payload[0] == 0xFE && payload[1] == 0xFF) {
    return _decodeUtf16(payload.sublist(2), Endian.big);
  }
  if (payload.length >= 3 &&
      payload[0] == 0xEF &&
      payload[1] == 0xBB &&
      payload[2] == 0xBF) {
    payload = payload.sublist(3);
  }

  // Latin text in UTF-16 pads every character with a NUL, which is a structural
  // signal no amount of content scoring can beat: both readings of "Chapter 1"
  // decode cleanly, and the byte-swapped one lands in the CJK range where a
  // Chinese-oriented score would happily prefer it.
  final bomlessUtf16 = _detectBomlessUtf16(payload);
  if (bomlessUtf16 != null) return _decodeUtf16(payload, bomlessUtf16);

  String? utf8Text;
  try {
    utf8Text = utf8.decode(payload, allowMalformed: false);
  } on FormatException {
    utf8Text = null;
  }
  // Real UTF-8 prose carries no NUL bytes. Their presence means the file is
  // almost certainly BOM-less UTF-16 that happened to survive a strict UTF-8
  // decode, which is what an ASCII-only UTF-16 file does.
  if (utf8Text != null && !_containsNulByte(payload)) return utf8Text;

  // Which encoding a file uses is settled by its opening pages, so only those
  // are offered to each codec. Decoding a whole novel once per candidate
  // multiplied the cost of an import by the number of encodings considered,
  // and a serialized novel is large enough for that to be the whole import.
  final probe = payload.length <= _encodingProbeBytes
      ? payload
      : payload.sublist(0, _encodingProbeBytes);
  final encodings = _candidateEncodings(probe);
  if (encodings.isEmpty) return utf8.decode(payload, allowMalformed: true);
  var best = encodings.first;
  int? bestScore;
  for (final encoding in encodings) {
    final alignedProbe = _alignedProbeSlice(probe, encoding);
    final text = _decodeWith(encoding, alignedProbe);
    if (text == null) continue;
    final score = _readabilityScore(text);
    if (bestScore == null || score > bestScore) {
      best = encoding;
      bestScore = score;
    }
  }
  return _decodeWith(best, payload) ??
      utf8.decode(payload, allowMalformed: true);
}

List<_TxtEncoding> _candidateEncodings(List<int> probe) {
  final asciiDominant = _isAsciiDominant(probe);
  return <_TxtEncoding>[
    _TxtEncoding.utf8,
    _TxtEncoding.gbk,
    _TxtEncoding.big5,
    _TxtEncoding.windows1252,
    if (!asciiDominant && probe.length >= 4 && probe.length.isEven) ...<_TxtEncoding>[
      _TxtEncoding.utf16le,
      _TxtEncoding.utf16be,
    ],
  ];
}

List<int> _alignedProbeSlice(List<int> probe, _TxtEncoding encoding) {
  if (probe.isEmpty) return probe;
  switch (encoding) {
    case _TxtEncoding.utf8:
      var end = probe.length;
      var cont = 0;
      while (end > 0 && cont < 3 && (probe[end - 1] & 0xC0) == 0x80) {
        end--;
        cont++;
      }
      if (end > 0 && (probe[end - 1] & 0x80) != 0 && (probe[end - 1] & 0xC0) != 0x80) {
        final lead = probe[end - 1];
        final need = (lead & 0xE0) == 0xC0
            ? 2
            : (lead & 0xF0) == 0xE0
            ? 3
            : (lead & 0xF8) == 0xF0
            ? 4
            : 1;
        if (cont + 1 < need) return probe.sublist(0, end - 1);
      }
      return probe;
    case _TxtEncoding.gbk:
    case _TxtEncoding.big5:
      var i = 0;
      while (i < probe.length) {
        final b = probe[i];
        if (b >= 0x81 && b <= 0xFE) {
          if (i + 1 >= probe.length) return probe.sublist(0, i);
          i += 2;
        } else {
          i++;
        }
      }
      return probe;
    case _TxtEncoding.utf16le:
    case _TxtEncoding.utf16be:
      return probe.length.isOdd ? probe.sublist(0, probe.length - 1) : probe;
    case _TxtEncoding.windows1252:
      return probe;
  }
}

bool _isAsciiDominant(List<int> probe) {
  if (probe.isEmpty) return false;
  var ascii = 0;
  for (final byte in probe) {
    if (byte == 0x09 ||
        byte == 0x0A ||
        byte == 0x0D ||
        (byte >= 0x20 && byte <= 0x7E)) {
      ascii++;
    }
  }
  return ascii >= probe.length * 0.72;
}

const _txtWindows1252Map = <int, int>{
  0x80: 0x20AC,
  0x82: 0x201A,
  0x83: 0x0192,
  0x84: 0x201E,
  0x85: 0x2026,
  0x86: 0x2020,
  0x87: 0x2021,
  0x88: 0x02C6,
  0x89: 0x2030,
  0x8A: 0x0160,
  0x8B: 0x2039,
  0x8C: 0x0152,
  0x8E: 0x017D,
  0x91: 0x2018,
  0x92: 0x2019,
  0x93: 0x201C,
  0x94: 0x201D,
  0x95: 0x2022,
  0x96: 0x2013,
  0x97: 0x2014,
  0x98: 0x02DC,
  0x99: 0x2122,
  0x9A: 0x0161,
  0x9B: 0x203A,
  0x9C: 0x0153,
  0x9E: 0x017E,
  0x9F: 0x0178,
};

String _decodeWindows1252(List<int> bytes) {
  final units = List<int>.filled(bytes.length, 0);
  for (var i = 0; i < bytes.length; i++) {
    final b = bytes[i];
    units[i] = _txtWindows1252Map[b] ?? b;
  }
  return String.fromCharCodes(units);
}

/// Reads [bytes] as [encoding], or null when that codec rejects them.
String? _decodeWith(_TxtEncoding encoding, List<int> bytes) {
  try {
    return switch (encoding) {
      _TxtEncoding.utf8 => utf8.decode(bytes, allowMalformed: true),
      _TxtEncoding.gbk => const GbkCodec(allowMalformed: true).decode(bytes),
      _TxtEncoding.big5 => _decodeBig5(bytes),
      _TxtEncoding.windows1252 => _decodeWindows1252(bytes),
      _TxtEncoding.utf16le => _decodeUtf16(bytes, Endian.little),
      _TxtEncoding.utf16be => _decodeUtf16(bytes, Endian.big),
    };
  } on Object {
    // A codec that rejects these bytes simply is not the right one.
    return null;
  }
}

/// Reads Big5 text in bounded pieces.
///
/// The codec appends to a string one character at a time, so its cost grows
/// with the square of the input and a novel-sized file never finishes. Handing
/// it small pieces keeps that quadratic term negligible and makes the whole
/// read grow with the file. A piece never ends between a lead byte and the
/// byte that belongs to it, so where the pieces fall cannot change the text.
String _decodeBig5(List<int> bytes) {
  if (bytes.length <= _big5PieceBytes) return Big5.decode(bytes);
  final text = StringBuffer();
  var start = 0;
  while (start < bytes.length) {
    var end = start;
    while (end < bytes.length && end - start < _big5PieceBytes) {
      final lead = bytes[end];
      final paired = lead >= 0x81 && lead < 0xff && end + 1 < bytes.length;
      end += paired ? 2 : 1;
    }
    text.write(Big5.decode(bytes.sublist(start, end)));
    start = end;
  }
  return text.toString();
}

/// Byte order of a UTF-16 file that carries no byte order mark, or null when
/// the payload shows no such padding. Chinese UTF-16 has no NUL filler and is
/// left to content scoring.
Endian? _detectBomlessUtf16(List<int> payload) {
  if (payload.length < 4 || !payload.length.isEven) return null;
  final limit = (payload.length < 8192 ? payload.length : 8192) & ~1;
  final units = limit ~/ 2;
  if (units < 2) return null;
  var evenNuls = 0;
  var oddNuls = 0;
  for (var index = 0; index < limit; index += 2) {
    if (payload[index] == 0) evenNuls++;
    if (payload[index + 1] == 0) oddNuls++;
  }
  // One side must be almost entirely padding and the other almost entirely
  // free of it, so a file that merely contains a few stray NULs is untouched.
  if (oddNuls >= units * 0.7 && evenNuls <= units * 0.05) return Endian.little;
  if (evenNuls >= units * 0.7 && oddNuls <= units * 0.05) return Endian.big;
  return null;
}

bool _containsNulByte(List<int> payload) {
  final limit = payload.length < 8192 ? payload.length : 8192;
  for (var index = 0; index < limit; index++) {
    if (payload[index] == 0) return true;
  }
  return false;
}

int _readabilityScore(String text) {
  final sample = text.length <= 256 * 1024
      ? text
      : '${text.substring(0, 128 * 1024)}${text.substring(text.length - 128 * 1024)}';
  var score = 0;
  for (final rune in sample.runes) {
    if (rune == 0xfffd) {
      score -= 120;
    } else if (rune >= 0xD800 && rune <= 0xDFFF) {
      score -= 200;
    } else if ((rune < 0x20 && rune != 0x09 && rune != 0x0a && rune != 0x0d) ||
        (rune >= 0xe000 && rune <= 0xf8ff) ||
        (rune >= 0x80 && rune <= 0x9f)) {
      score -= 40;
    } else if (rune >= 0x4e00 && rune <= 0x9fff) {
      score += _commonChineseRunes.contains(rune) ? 5 : 2;
    } else if (rune == 0x3002 ||
        rune == 0xff0c ||
        rune == 0xff1a ||
        rune == 0x3001) {
      score += 2;
    } else if ((rune >= 0x41 && rune <= 0x5a) ||
        (rune >= 0x61 && rune <= 0x7a) ||
        (rune >= 0x30 && rune <= 0x39) ||
        rune == 0x20 ||
        rune == 0x0a ||
        rune == 0x2c ||
        rune == 0x2e ||
        rune == 0x2018 ||
        rune == 0x2019 ||
        rune == 0x201c ||
        rune == 0x201d ||
        rune == 0x2013 ||
        rune == 0x2014 ||
        rune == 0x2026 ||
        (rune >= 0xc0 && rune <= 0xff && rune != 0xd7 && rune != 0xf7)) {
      score += 2;
    }
  }
  score +=
      RegExp(
        r'(?:第.{1,12}[章回卷節节篇]|chapter\s*\d+)',
        caseSensitive: false,
      ).allMatches(sample).length *
      20;
  return score;
}

String _decodeUtf16(List<int> bytes, Endian endian) {
  final raw = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  final data = ByteData.sublistView(raw);
  final count = data.lengthInBytes ~/ 2;
  final codeUnits = Uint16List(count);
  for (var i = 0; i < count; i++) {
    codeUnits[i] = data.getUint16(i * 2, endian);
  }
  return String.fromCharCodes(codeUnits);
}

List<Chapter> extractTxtChapters(List<String> lines) {
  final chapterStarts = <({int index, String title, String marker})>[];

  for (var i = 0; i < lines.length; i++) {
    final heading = _parseChapterHeading(lines[i]);
    if (heading != null) {
      // Lines such as "第一章正文如下" can occur immediately below a real
      // "第一章 标题" and resemble another heading. Suppress only an adjacent
      // duplicate. A later repeated number can be legitimate after a new volume.
      if (chapterStarts.isNotEmpty &&
          heading.marker == chapterStarts.last.marker &&
          !_containsReadableText(
            lines.getRange(chapterStarts.last.index + 1, i),
          )) {
        continue;
      }
      chapterStarts.add((
        index: i,
        title: heading.title,
        marker: heading.marker,
      ));
    }
  }

  if (chapterStarts.isEmpty) {
    return [
      Chapter(index: 0, title: '全文', content: normalizeTxtContent(lines)),
    ];
  }

  final chapters = <Chapter>[];
  String? activeVolumeTitle;
  String? pendingVolumeTitle;

  // Never discard text before the first detected heading. It may be a preface,
  // publication information, or (as in the reported book) real opening prose.
  final openingContent = normalizeTxtContent(
    lines.getRange(0, chapterStarts.first.index),
  );
  if (openingContent.isNotEmpty) {
    chapters.add(
      Chapter(index: chapters.length, title: '开篇', content: openingContent),
    );
  }

  for (var i = 0; i < chapterStarts.length; i++) {
    final start = chapterStarts[i].index;
    final end = i < chapterStarts.length - 1
        ? chapterStarts[i + 1].index
        : lines.length;
    final content = normalizeTxtContent(lines.getRange(start + 1, end));
    final title = chapterStarts[i].title;
    if (isVolumeChapterTitle(title)) {
      if (content.isNotEmpty) {
        activeVolumeTitle = title;
        pendingVolumeTitle = null;
      } else {
        // An empty volume marker may be part of a front-matter TOC listing
        // ("第一卷\n第二卷\n第三卷\n第一章..."). Only promote it if a non-empty
        // chapter immediately follows; consecutive empty volume lines do not
        // leak the last TOC volume onto chapter 1 unless it directly precedes
        // readable chapters.
        final nextHasContent =
            i + 1 < chapterStarts.length &&
            !isVolumeChapterTitle(chapterStarts[i + 1].title) &&
            normalizeTxtContent(
              lines.getRange(
                chapterStarts[i + 1].index + 1,
                i + 2 < chapterStarts.length
                    ? chapterStarts[i + 2].index
                    : lines.length,
              ),
            ).isNotEmpty;
        if (nextHasContent) {
          pendingVolumeTitle = title;
        } else {
          pendingVolumeTitle = null;
        }
        continue;
      }
    }

    // Adjacent table-of-contents entries and duplicate headings used to create
    // selectable chapters with a completely blank page. Empty entries are not
    // useful reading destinations, so omit them.
    if (content.isEmpty) continue;
    if (pendingVolumeTitle != null) {
      activeVolumeTitle = pendingVolumeTitle;
      pendingVolumeTitle = null;
    }
    chapters.add(
      Chapter(
        index: chapters.length,
        title: title,
        content: content,
        volumeTitle: isStandaloneChapterTitle(title) ? null : activeVolumeTitle,
      ),
    );
  }

  // If every apparent heading was empty, preserve the source as one readable
  // chapter instead of returning an empty book.
  return chapters.isEmpty
      ? [Chapter(index: 0, title: '全文', content: normalizeTxtContent(lines))]
      : chapters;
}

({String title, String marker})? _parseChapterHeading(String sourceLine) {
  final trimmed = _trimTxtLine(sourceLine);
  if (trimmed.isEmpty || trimmed.length > 160) return null;

  var title = trimmed;
  var explicitMarkdownHeading = false;
  final markdownMatch = _markdownHeadingPrefix.firstMatch(title);
  if (markdownMatch != null) {
    explicitMarkdownHeading = true;
    title = markdownMatch.group(1)!.trim();
    title = title.replaceFirst(_markdownHeadingSuffix, '').trimRight();
  }
  if (title.isEmpty || title.length > 120) return null;

  RegExpMatch? markerMatch;
  for (final pattern in _chapterPatterns) {
    markerMatch = pattern.firstMatch(title);
    if (markerMatch != null) break;
  }
  if (markerMatch == null) return null;

  // Explicit Markdown syntax is deliberate structure. Plain TXT lines need a
  // prose guard so "第一卷……。" remains body text instead of a false chapter.
  if (!explicitMarkdownHeading && _proseEndingPattern.hasMatch(title)) {
    return null;
  }

  final marker = markerMatch
      .group(0)!
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), '');
  return (title: title, marker: _canonicalizeChapterMarker(marker));
}

String _canonicalizeChapterMarker(String marker) {
  final numbered = RegExp(r'^第(.+)([章回节節卷集部篇])$').firstMatch(marker);
  if (numbered != null) {
    final number = _chapterNumberValue(numbered.group(1)!);
    final unit = numbered.group(2)! == '節' ? '节' : numbered.group(2)!;
    if (number != null) return '第$number$unit';
  }

  final volume = RegExp(r'^卷(.+)$').firstMatch(marker);
  if (volume != null) {
    final number = _chapterNumberValue(volume.group(1)!);
    if (number != null) return '卷$number';
  }
  return marker;
}

int? _chapterNumberValue(String source) {
  const fullWidthDigits = '０１２３４５６７８９';
  final ascii = StringBuffer();
  var allDecimalDigits = true;
  for (final codeUnit in source.codeUnits) {
    final character = String.fromCharCode(codeUnit);
    if (codeUnit >= 0x30 && codeUnit <= 0x39) {
      ascii.write(character);
    } else {
      final fullWidthIndex = fullWidthDigits.indexOf(character);
      if (fullWidthIndex >= 0) {
        ascii.write(fullWidthIndex);
      } else {
        allDecimalDigits = false;
        break;
      }
    }
  }
  if (allDecimalDigits && ascii.isNotEmpty) {
    return int.tryParse(ascii.toString());
  }

  const digits = {
    '零': 0,
    '〇': 0,
    '一': 1,
    '二': 2,
    '两': 2,
    '兩': 2,
    '三': 3,
    '四': 4,
    '五': 5,
    '六': 6,
    '七': 7,
    '八': 8,
    '九': 9,
  };
  const units = {'十': 10, '百': 100, '千': 1000};
  final hasUnit = source.contains(RegExp(r'[十百千万萬]'));
  if (!hasUnit) {
    final result = StringBuffer();
    for (final character in source.split('')) {
      final digit = digits[character];
      if (digit == null) return null;
      result.write(digit);
    }
    return int.tryParse(result.toString());
  }

  var total = 0;
  var section = 0;
  var number = 0;
  var sawNumber = false;
  for (final character in source.split('')) {
    final digit = digits[character];
    if (digit != null) {
      number = digit;
      sawNumber = true;
      continue;
    }
    if (character == '万' || character == '萬') {
      section = (section + number) * 10000;
      total += section;
      section = 0;
      number = 0;
      sawNumber = true;
      continue;
    }
    final unit = units[character];
    if (unit == null) return null;
    section += (number == 0 ? 1 : number) * unit;
    number = 0;
    sawNumber = true;
  }
  return sawNumber ? total + section + number : null;
}

String _trimTxtLine(String line) {
  var start = 0;
  var end = line.length;
  while (start < end && _isTxtEdgeWhitespace(line.codeUnitAt(start))) {
    start++;
  }
  while (end > start && _isTxtEdgeWhitespace(line.codeUnitAt(end - 1))) {
    end--;
  }
  return start == 0 && end == line.length ? line : line.substring(start, end);
}

bool _isTxtEdgeWhitespace(int codeUnit) {
  return codeUnit <= 0x20 ||
      codeUnit == 0x00A0 ||
      codeUnit == 0x3000 ||
      codeUnit == 0xFEFF;
}

bool _containsReadableText(Iterable<String> lines) {
  return lines.any((line) => line.trim().isNotEmpty);
}

/// Normalizes imported TXT body text into the app's default novel layout:
/// every non-empty source line becomes a paragraph, each paragraph starts with
/// two full-width spaces, and paragraphs are separated by one line break. The
/// reader setting decides whether to render an additional blank line.
String normalizeTxtContent(Iterable<String> lines) {
  return lines
      .map(_normalizeTxtParagraph)
      .where((paragraph) => paragraph.isNotEmpty)
      .join(txtParagraphSeparator);
}

String _normalizeTxtParagraph(String line) {
  final body = line.replaceFirst(RegExp(r'^[\s　]+'), '').trimRight();
  return body.isEmpty ? '' : '$txtParagraphIndent$body';
}
