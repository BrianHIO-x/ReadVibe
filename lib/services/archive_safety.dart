import 'dart:typed_data';

import 'package:archive/archive_io.dart';

const kMaxManifestBytes = 32 * 1024 * 1024;
const kMaxSingleArchiveEntryBytes = 1024 * 1024 * 1024;
const kMaxArchiveEntries = 20000;
const kMinDeviceFreeBytesMargin = 256 * 1024 * 1024;
const kMaxArchiveTotalBytes = 4 * 1024 * 1024 * 1024;

/// Validates an archive entry path before touching disk or inflating bytes.
void assertSafeArchiveEntry(ArchiveFile entry) {
  if (entry.isSymbolicLink) {
    throw const FormatException('压缩包内包含不受支持的符号链接条目');
  }
  final name = entry.name;
  if (name.isEmpty ||
      name.startsWith('/') ||
      name.startsWith('\\') ||
      name.contains('\\') ||
      name.codeUnits.any((c) => c < 0x20 || c == 0x7f) ||
      RegExp(r'^[A-Za-z]:').hasMatch(name)) {
    throw const FormatException('压缩包内包含不安全的文件路径');
  }
  final cleaned = entry.isDirectory && name.endsWith('/')
      ? name.substring(0, name.length - 1)
      : name;
  if (cleaned.isEmpty) return;
  final segments = cleaned.split('/');
  if (segments.any((s) => s.isEmpty || s == '.' || s == '..')) {
    throw const FormatException('压缩包内包含非法路径片段');
  }
}

/// Tracks entry counts and decompressed byte budgets to block zip-bomb payloads.
class ArchiveExtractionBudget {
  ArchiveExtractionBudget({this.maxTotalBytes = kMaxArchiveTotalBytes});

  final int maxTotalBytes;
  int _entries = 0;
  int _totalBytes = 0;
  int _extractedBytes = 0;

  void recordHeader(ArchiveFile entry) {
    _entries++;
    if (_entries > kMaxArchiveEntries) {
      throw const FormatException('压缩包条目数量异常（超出安全上限）');
    }
    if (entry.isDirectory) return;
    final declaredSize = entry.size;
    if (declaredSize < 0 || declaredSize > kMaxSingleArchiveEntryBytes) {
      throw const FormatException('压缩包单文件体积超出安全上限');
    }
    _totalBytes += declaredSize;
    if (_totalBytes > maxTotalBytes) {
      throw const FormatException('压缩包解压总大小超出安全上限');
    }
  }

  /// Enforces byte limits against actual inflated bytes, even when archive
  /// directory headers under-declare uncompressed entry sizes.
  void recordExtractedBytes(int byteCount) {
    if (byteCount < 0 || byteCount > kMaxSingleArchiveEntryBytes) {
      throw const FormatException('压缩包单文件解压体积超出安全上限');
    }
    _extractedBytes += byteCount;
    if (_extractedBytes > maxTotalBytes) {
      throw const FormatException('压缩包解压总大小超出安全上限');
    }
  }
}

/// Streams a single ZIP entry to disk while enforcing both per-entry and
/// cumulative decompressed byte limits in real time during inflation.
class BoundedArchiveFileOutput extends OutputStream {
  BoundedArchiveFileOutput(
    String path, {
    required this.budget,
    this.maxEntryBytes = kMaxSingleArchiveEntryBytes,
  }) : _output = OutputFileStream(path),
       super(byteOrder: ByteOrder.littleEndian);

  final OutputFileStream _output;
  final ArchiveExtractionBudget budget;
  final int maxEntryBytes;
  int _entryWritten = 0;

  void _reserve(int count) {
    if (count < 0) return;
    _entryWritten += count;
    if (_entryWritten > maxEntryBytes) {
      throw const FormatException('压缩包单文件解压体积超出安全上限');
    }
    budget.recordExtractedBytes(count);
  }

  @override
  int get length => _output.length;

  @override
  bool get isOpen => _output.isOpen;

  @override
  void open() => _output.open();

  @override
  Future<void> close() => _output.close();

  @override
  void closeSync() => _output.closeSync();

  @override
  void clear() => _output.clear();

  @override
  void flush() => _output.flush();

  @override
  void writeByte(int value) {
    _reserve(1);
    _output.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    _reserve(length ?? bytes.length);
    _output.writeBytes(bytes, length: length);
  }

  @override
  void writeStream(InputStream stream) {
    _reserve(stream.length);
    _output.writeStream(stream);
  }

  @override
  Uint8List subset(int start, [int? end]) => _output.subset(start, end);
}

/// Inflates a small archive entry into memory while enforcing a hard byte cap
/// during inflation so spoofed ZIP headers cannot trigger OOM.
Uint8List readBoundedArchiveBytes(
  ArchiveFile entry, {
  required int maxBytes,
  ArchiveExtractionBudget? budget,
}) {
  final out = _BoundedMemoryOutput(maxBytes: maxBytes, budget: budget);
  entry.writeContent(out, freeMemory: true);
  return out.getBytes();
}

class _BoundedMemoryOutput extends OutputStream {
  _BoundedMemoryOutput({required this.maxBytes, this.budget})
    : _output = OutputMemoryStream(),
      super(byteOrder: ByteOrder.littleEndian);

  final OutputMemoryStream _output;
  final int maxBytes;
  final ArchiveExtractionBudget? budget;
  int _written = 0;

  void _reserve(int count) {
    if (count < 0) return;
    _written += count;
    if (_written > maxBytes) {
      throw const FormatException('压缩包条目解压体积超出安全上限');
    }
    budget?.recordExtractedBytes(count);
  }

  @override
  Uint8List getBytes() => _output.getBytes();

  @override
  int get length => _output.length;

  @override
  bool get isOpen => _output.isOpen;

  @override
  void open() => _output.open();

  @override
  Future<void> close() => _output.close();

  @override
  void closeSync() => _output.closeSync();

  @override
  void clear() => _output.clear();

  @override
  void flush() => _output.flush();

  @override
  void writeByte(int value) {
    _reserve(1);
    _output.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    _reserve(length ?? bytes.length);
    _output.writeBytes(bytes, length: length);
  }

  @override
  void writeStream(InputStream stream) {
    _reserve(stream.length);
    _output.writeStream(stream);
  }

  @override
  Uint8List subset(int start, [int? end]) => _output.subset(start, end);
}
