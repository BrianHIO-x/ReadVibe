import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../models/book.dart';

const unsupportedBookFormatMessage =
    '不支持的文件格式，请选择 TXT、EPUB、MOBI、AZW、AZW3、PDF、DOCX 或 DOC';

const androidPackageImportMessage = '这是 Android 安装包，不是书籍';

const _headerSampleBytes = 1024;
const _textSampleBytes = 8192;
const _maxCentralDirectoryBytes = 2 * 1024 * 1024;
const _maxZipEntries = 20000;
const _eocdMinSize = 22;
const _maxEocdComment = 65535;
const _zip64LocatorSize = 20;
const _zip64EocdMinSize = 56;
const _centralHeaderSize = 46;
const _eocdSignature = 0x06054b50;
const _zip64LocatorSignature = 0x07064b50;
const _zip64EocdSignature = 0x06064b50;
const _centralDirectorySignature = 0x02014b50;
final _dexEntryPattern = RegExp(r'^classes\d+\.dex$');
const _strippableExtensions = <String>{
  'txt',
  'epub',
  'mobi',
  'azw',
  'azw3',
  'pdf',
  'doc',
  'docx',
  'apk',
  'apks',
  'xapk',
  'apkm',
  'zip',
  'rar',
  '7z',
  'html',
  'htm',
  'xhtml',
  'xml',
  'rtf',
  'odt',
  'ods',
  'odp',
  'md',
  'json',
  'csv',
  'tmp',
  'bin',
  'dat',
};

/// Turns a failed system file picker into a short Chinese message.
String describeFilePickerFailure(Object error) {
  if (error is PlatformException) {
    final code = error.code;
    final message = error.message?.trim() ?? '';
    if (code == 'already_active') {
      return '文件选择器已打开，请完成当前选择';
    }
    if (code == 'invalid_format_type' ||
        message.contains("Can't handle the provided file type")) {
      return '无法打开系统文件选择器';
    }
    if (code == 'unknown_path') {
      return '无法读取所选文件';
    }
    if (message.isNotEmpty) return message;
  }
  return '无法选择文件';
}

/// Resolves a supported book format from file contents first, falling back to
/// names when disambiguating variants or when bytes are unavailable.
///
/// Throws [FormatException] for an Android package or an unrecognized file.
BookFormat detectBookImportFormat({
  required String path,
  required String fileName,
  List<int>? bytes,
}) {
  final named = _formatFromNames(path, fileName);
  if (named == _DetectedImport.apk) {
    throw const FormatException(androidPackageImportMessage);
  }

  final header = _sample(path, bytes, _headerSampleBytes);
  if (header.isEmpty) {
    if (named != null) return _bookFormat(named);
    throw const FormatException(unsupportedBookFormatMessage);
  }
  if (_isPdfHeader(header)) {
    final startsWithPdfMagic =
        header.length >= 5 &&
        header[0] == 0x25 &&
        header[1] == 0x50 &&
        header[2] == 0x44 &&
        header[3] == 0x46 &&
        header[4] == 0x2d;
    if (startsWithPdfMagic || named != _DetectedImport.txt) {
      return BookFormat.pdf;
    }
  }
  if (_isZipHeader(header)) {
    final zipFormat = _formatFromZip(path, bytes);
    if (zipFormat != null) return _bookFormat(zipFormat);
    throw const FormatException(unsupportedBookFormatMessage);
  }
  if (_isOleHeader(header)) {
    return named == _DetectedImport.docx ? BookFormat.docx : BookFormat.doc;
  }
  if (_isMobiHeader(header)) {
    return switch (named) {
      _DetectedImport.azw3 => BookFormat.azw3,
      _DetectedImport.azw => BookFormat.azw,
      _ => BookFormat.mobi,
    };
  }
  if (_looksLikePlainText(_sample(path, bytes, _textSampleBytes))) {
    if (named == _DetectedImport.doc) return BookFormat.doc;
    if (named == null || named == _DetectedImport.txt) return BookFormat.txt;
  }
  if (named == _DetectedImport.txt) return BookFormat.txt;
  throw const FormatException(unsupportedBookFormatMessage);
}

/// Picks a display name whose suffix matches [format].
String labeledImportFileName(String path, String fileName, BookFormat format) {
  final raw = fileName.trim().isEmpty ? _baseName(path) : fileName.trim();
  final extension = _extensionFor(format);
  final current = fileExtension(raw);
  if (current == extension) return raw;
  if (current.isEmpty || !_strippableExtensions.contains(current)) {
    return '$raw.$extension';
  }
  final dot = raw.lastIndexOf('.');
  final stem = dot <= 0 ? raw : raw.substring(0, dot);
  return '$stem.$extension';
}

String fileExtension(String name) {
  final base = _baseName(name);
  final dot = base.lastIndexOf('.');
  if (dot <= 0 || dot == base.length - 1) return '';
  return base.substring(dot + 1).toLowerCase();
}

enum _DetectedImport { txt, epub, mobi, azw, azw3, docx, doc, pdf, apk }

BookFormat _bookFormat(_DetectedImport detected) {
  return switch (detected) {
    _DetectedImport.txt => BookFormat.txt,
    _DetectedImport.epub => BookFormat.epub,
    _DetectedImport.mobi => BookFormat.mobi,
    _DetectedImport.azw => BookFormat.azw,
    _DetectedImport.azw3 => BookFormat.azw3,
    _DetectedImport.docx => BookFormat.docx,
    _DetectedImport.doc => BookFormat.doc,
    _DetectedImport.pdf => BookFormat.pdf,
    _DetectedImport.apk => throw const FormatException(
      androidPackageImportMessage,
    ),
  };
}

_DetectedImport? _formatFromNames(String path, String fileName) {
  final pathMatch = _namedFormat(fileExtension(path));
  if (pathMatch != null) return pathMatch;
  return _namedFormat(fileExtension(fileName));
}

_DetectedImport? _namedFormat(String extension) {
  switch (extension) {
    case 'txt':
      return _DetectedImport.txt;
    case 'epub':
      return _DetectedImport.epub;
    case 'pdf':
      return _DetectedImport.pdf;
    case 'docx':
      return _DetectedImport.docx;
    case 'doc':
      return _DetectedImport.doc;
    case 'azw3':
      return _DetectedImport.azw3;
    case 'azw':
      return _DetectedImport.azw;
    case 'mobi':
      return _DetectedImport.mobi;
    case 'apk':
    case 'apks':
    case 'xapk':
    case 'apkm':
      return _DetectedImport.apk;
    default:
      return null;
  }
}

String _extensionFor(BookFormat format) => switch (format) {
  BookFormat.txt => 'txt',
  BookFormat.epub => 'epub',
  BookFormat.mobi => 'mobi',
  BookFormat.azw => 'azw',
  BookFormat.azw3 => 'azw3',
  BookFormat.docx => 'docx',
  BookFormat.doc => 'doc',
  BookFormat.pdf => 'pdf',
};

String _baseName(String path) {
  final normalized = path.replaceAll('\\', '/');
  final index = normalized.lastIndexOf('/');
  return index < 0 ? normalized : normalized.substring(index + 1);
}

List<int> _sample(String path, List<int>? bytes, int maxLength) {
  if (bytes != null) {
    if (bytes.length <= maxLength) return bytes;
    return bytes.sublist(0, maxLength);
  }
  final file = File(path);
  if (!file.existsSync()) return const <int>[];
  final raf = file.openSync();
  try {
    final length = raf.lengthSync();
    if (length <= 0) return const <int>[];
    final count = length < maxLength ? length : maxLength;
    final buffer = Uint8List(count);
    final read = raf.readIntoSync(buffer);
    return read == count ? buffer : buffer.sublist(0, read);
  } finally {
    raf.closeSync();
  }
}

bool _isPdfHeader(List<int> bytes) {
  final limit = bytes.length < _headerSampleBytes
      ? bytes.length
      : _headerSampleBytes;
  for (var i = 0; i <= limit - 5; i++) {
    if (bytes[i] == 0x25 &&
        bytes[i + 1] == 0x50 &&
        bytes[i + 2] == 0x44 &&
        bytes[i + 3] == 0x46 &&
        bytes[i + 4] == 0x2d) {
      return true;
    }
  }
  return false;
}

bool _isZipHeader(List<int> bytes) =>
    bytes.length >= 4 &&
    bytes[0] == 0x50 &&
    bytes[1] == 0x4b &&
    bytes[2] == 3 &&
    bytes[3] == 4;

bool _isOleHeader(List<int> bytes) =>
    bytes.length >= 4 &&
    bytes[0] == 0xd0 &&
    bytes[1] == 0xcf &&
    bytes[2] == 0x11 &&
    bytes[3] == 0xe0;

bool _isMobiHeader(List<int> bytes) {
  if (bytes.length < 68) return false;
  final isBookMobi =
      bytes[60] == 0x42 &&
      bytes[61] == 0x4f &&
      bytes[62] == 0x4f &&
      bytes[63] == 0x4b &&
      bytes[64] == 0x4d &&
      bytes[65] == 0x4f &&
      bytes[66] == 0x42 &&
      bytes[67] == 0x49;
  final isPalmDoc =
      bytes[60] == 0x54 &&
      bytes[61] == 0x45 &&
      bytes[62] == 0x58 &&
      bytes[63] == 0x74 &&
      bytes[64] == 0x52 &&
      bytes[65] == 0x45 &&
      bytes[66] == 0x41 &&
      bytes[67] == 0x64;
  return isBookMobi || isPalmDoc;
}

_DetectedImport? _formatFromZip(String path, List<int>? bytes) {
  final names = bytes != null
      ? _zipNamesFromBytes(bytes)
      : _zipNamesFromFile(path);
  if (names == null || names.isEmpty) return null;

  final hasManifest = names.contains('androidmanifest.xml');
  final hasDex = names.any(_isDexEntry);
  final hasResources = names.contains('resources.arsc');
  if (hasManifest && (hasDex || hasResources)) return _DetectedImport.apk;

  if (names.contains('meta-inf/container.xml')) {
    return _DetectedImport.epub;
  }
  final hasContentTypes = names.contains('[content_types].xml');
  final hasWord = names.any(
    (name) => name == 'word' || name.startsWith('word/'),
  );
  if (hasContentTypes && hasWord) {
    return _DetectedImport.docx;
  }
  return null;
}

bool _isDexEntry(String name) =>
    name == 'classes.dex' || _dexEntryPattern.hasMatch(name);

Set<String>? _zipNamesFromBytes(List<int> bytes) {
  if (bytes.length < _eocdMinSize) return null;
  final view = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  return _zipNamesFromView(_BytesZipView(view));
}

Set<String>? _zipNamesFromFile(String path) {
  final file = File(path);
  if (!file.existsSync()) return null;
  final raf = file.openSync();
  try {
    return _zipNamesFromView(_FileZipView(raf, raf.lengthSync()));
  } on Object {
    return null;
  } finally {
    raf.closeSync();
  }
}

Set<String>? _zipNamesFromView(_ZipView view) {
  final directory = _readCentralDirectory(view);
  if (directory == null || directory.isEmpty) return null;
  return _namesFromCentralDirectory(directory);
}

Uint8List? _readCentralDirectory(_ZipView view) {
  if (view.length < _eocdMinSize) return null;
  final eocdOffset = _findEocd(view);
  if (eocdOffset == null) return null;
  final eocd = view.read(eocdOffset, _eocdMinSize);
  if (eocd.length < _eocdMinSize) return null;

  var entries = _readUint16(eocd, 10);
  var cdSize = _readUint32(eocd, 12);
  var cdOffset = _readUint32(eocd, 16);
  if (entries == 0xffff || cdSize == 0xffffffff || cdOffset == 0xffffffff) {
    final zip64 = _readZip64Directory(view, eocdOffset);
    if (zip64 != null) {
      entries = zip64.entries;
      cdSize = zip64.size;
      cdOffset = zip64.offset;
    }
  }
  if (entries <= 0 || cdSize <= 0 || cdOffset < 0 || cdOffset >= view.length) {
    return null;
  }
  final available = view.length - cdOffset;
  if (available <= 0) return null;
  final length = cdSize < available ? cdSize : available;
  final bounded = length < _maxCentralDirectoryBytes
      ? length
      : _maxCentralDirectoryBytes;
  final directory = view.read(cdOffset, bounded);
  return directory.isEmpty ? null : directory;
}

int? _findEocd(_ZipView view) {
  final length = view.length;
  if (length < _eocdMinSize) return null;
  final maxScan = _eocdMinSize + _maxEocdComment;
  final tailStart = length > maxScan ? length - maxScan : 0;
  final tail = view.read(tailStart, length - tailStart);
  if (tail.length < _eocdMinSize) return null;
  for (var abs = length - _eocdMinSize; abs >= tailStart; abs--) {
    final index = abs - tailStart;
    if (index + _eocdMinSize > tail.length) continue;
    if (_readUint32(tail, index) != _eocdSignature) continue;
    final commentLength = _readUint16(tail, index + 20);
    if (abs + _eocdMinSize + commentLength == length) return abs;
  }
  return null;
}

_Zip64Directory? _readZip64Directory(_ZipView view, int eocdOffset) {
  if (eocdOffset < _zip64LocatorSize) return null;
  final locator = view.read(eocdOffset - _zip64LocatorSize, _zip64LocatorSize);
  if (locator.length < _zip64LocatorSize) return null;
  if (_readUint32(locator, 0) != _zip64LocatorSignature) return null;
  final zip64Offset = _readUint64(locator, 8);
  if (zip64Offset < 0 || zip64Offset >= view.length) return null;
  final record = view.read(zip64Offset, _zip64EocdMinSize);
  if (record.length < _zip64EocdMinSize) return null;
  if (_readUint32(record, 0) != _zip64EocdSignature) return null;
  final entries = _readUint64(record, 32);
  final size = _readUint64(record, 40);
  final offset = _readUint64(record, 48);
  if (entries <= 0 || size <= 0 || offset < 0) return null;
  return _Zip64Directory(entries: entries, size: size, offset: offset);
}

Set<String> _namesFromCentralDirectory(Uint8List directory) {
  final names = <String>{};
  var offset = 0;
  while (offset + _centralHeaderSize <= directory.length &&
      names.length < _maxZipEntries) {
    if (_readUint32(directory, offset) != _centralDirectorySignature) break;
    final nameLength = _readUint16(directory, offset + 28);
    final extraLength = _readUint16(directory, offset + 30);
    final commentLength = _readUint16(directory, offset + 32);
    final nameStart = offset + _centralHeaderSize;
    final nameEnd = nameStart + nameLength;
    if (nameEnd > directory.length) break;
    if (nameLength > 0) {
      names.add(
        _zipName(
          utf8.decode(
            directory.sublist(nameStart, nameEnd),
            allowMalformed: true,
          ),
        ),
      );
    }
    offset = nameEnd + extraLength + commentLength;
  }
  return names;
}

String _zipName(String name) {
  var value = name.replaceAll('\\', '/').toLowerCase();
  while (value.startsWith('./')) {
    value = value.substring(2);
  }
  if (value.startsWith('/')) value = value.substring(1);
  return value;
}

int _readUint16(List<int> bytes, int offset) =>
    bytes[offset] | (bytes[offset + 1] << 8);

int _readUint32(List<int> bytes, int offset) =>
    bytes[offset] |
    (bytes[offset + 1] << 8) |
    (bytes[offset + 2] << 16) |
    (bytes[offset + 3] << 24);

int _readUint64(List<int> bytes, int offset) =>
    _readUint32(bytes, offset) | (_readUint32(bytes, offset + 4) << 32);

bool _looksLikePlainText(List<int> bytes) {
  if (bytes.isEmpty) return false;
  if (bytes.length >= 3 &&
      bytes[0] == 0xef &&
      bytes[1] == 0xbb &&
      bytes[2] == 0xbf) {
    return true;
  }
  if (bytes.length >= 2 &&
      ((bytes[0] == 0xff && bytes[1] == 0xfe) ||
          (bytes[0] == 0xfe && bytes[1] == 0xff))) {
    return true;
  }
  for (final value in bytes) {
    if (value == 0) return false;
    if (value < 32 &&
        value != 9 &&
        value != 10 &&
        value != 11 &&
        value != 12 &&
        value != 13) {
      return false;
    }
  }
  final sliceEnd = _trimmedUtf8SampleLength(bytes);
  try {
    final text = utf8.decode(
      sliceEnd == bytes.length ? bytes : bytes.sublist(0, sliceEnd),
      allowMalformed: false,
    );
    return text.trim().isNotEmpty;
  } on FormatException {
    return _looksLikeLegacyChinese(bytes);
  }
}

int _trimmedUtf8SampleLength(List<int> bytes) {
  if (bytes.length < _textSampleBytes) return bytes.length;
  var len = bytes.length;
  var cont = 0;
  while (len > 0 && cont < 3 && (bytes[len - 1] & 0xc0) == 0x80) {
    len--;
    cont++;
  }
  if (len > 0 && (bytes[len - 1] & 0x80) != 0 && (bytes[len - 1] & 0xc0) != 0x80) {
    final lead = bytes[len - 1];
    final expected = (lead & 0xe0) == 0xc0
        ? 2
        : (lead & 0xf0) == 0xe0
        ? 3
        : (lead & 0xf8) == 0xf0
        ? 4
        : 1;
    if (cont + 1 < expected) return len - 1;
  }
  return bytes.length;
}

bool _looksLikeLegacyChinese(List<int> bytes) {
  var lead = 0;
  var pairs = 0;
  for (final value in bytes) {
    if (lead != 0) {
      if (value >= 0x40) pairs++;
      lead = 0;
      continue;
    }
    if (value >= 0x81 && value <= 0xfe) {
      lead = value;
      continue;
    }
    final isAsciiText =
        value == 9 ||
        value == 10 ||
        value == 11 ||
        value == 12 ||
        value == 13 ||
        (value >= 32 && value < 127);
    if (isAsciiText) continue;
    if (value < 32) return false;
  }
  return bytes.length < 64 ? pairs >= 1 : pairs >= 4;
}

class _Zip64Directory {
  const _Zip64Directory({
    required this.entries,
    required this.size,
    required this.offset,
  });

  final int entries;
  final int size;
  final int offset;
}

abstract class _ZipView {
  int get length;
  Uint8List read(int offset, int count);
}

class _BytesZipView implements _ZipView {
  _BytesZipView(this._bytes);

  final Uint8List _bytes;

  @override
  int get length => _bytes.length;

  @override
  Uint8List read(int offset, int count) {
    if (offset < 0 || count <= 0 || offset >= _bytes.length) {
      return Uint8List(0);
    }
    final end = offset + count;
    return _bytes.sublist(offset, end > _bytes.length ? _bytes.length : end);
  }
}

class _FileZipView implements _ZipView {
  _FileZipView(this._raf, this.length);

  final RandomAccessFile _raf;

  @override
  final int length;

  @override
  Uint8List read(int offset, int count) {
    if (offset < 0 || count <= 0 || offset >= length) {
      return Uint8List(0);
    }
    final end = offset + count;
    final clamped = end > length ? length - offset : count;
    _raf.setPositionSync(offset);
    final buffer = Uint8List(clamped);
    final read = _raf.readIntoSync(buffer);
    return read == clamped ? buffer : buffer.sublist(0, read);
  }
}
