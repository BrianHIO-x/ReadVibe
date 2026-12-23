import 'package:flutter/services.dart';
import '../models/search_match.dart';

export '../models/search_match.dart' show PdfTextSearchResult;

class PdfPasswordRequiredException extends FormatException {
  const PdfPasswordRequiredException() : super('PDF 受密码保护，请输入打开密码');
}

class PdfOutlineEntry {
  final String title;
  final int pageIndex;
  final int depth;

  const PdfOutlineEntry({
    required this.title,
    required this.pageIndex,
    required this.depth,
  });
}

class PdfTextAnnotation {
  final int pageIndex;
  final String annotationId;
  final String contents;

  const PdfTextAnnotation({
    required this.pageIndex,
    required this.annotationId,
    required this.contents,
  });
}

/// Normalized `[0.0..1.0]` ink bounding box of a PDF page with breathing
/// padding applied, used by Auto-Crop White Margins.
class PdfContentBounds {
  const PdfContentBounds({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  static const full = PdfContentBounds(
    left: 0.0,
    top: 0.0,
    right: 1.0,
    bottom: 1.0,
  );

  final double left;
  final double top;
  final double right;
  final double bottom;

  double get width => (right - left).clamp(0.0, 1.0);
  double get height => (bottom - top).clamp(0.0, 1.0);

  /// True when the bounds trim at least 3% from any side while keeping a safe
  /// minimum content span (`>= 0.35`).
  bool get hasMeaningfulCrop =>
      width >= 0.35 &&
      height >= 0.35 &&
      (left >= 0.03 ||
          (1.0 - right) >= 0.03 ||
          top >= 0.03 ||
          (1.0 - bottom) >= 0.03);

  Rect toRect() => Rect.fromLTRB(left, top, right, bottom);

  factory PdfContentBounds.fromMap(Map<Object?, Object?>? raw) {
    if (raw == null) return full;
    double readCoord(String key, double fallback) {
      final value = raw[key];
      if (value is num) {
        final parsed = value.toDouble();
        if (parsed.isFinite) return parsed.clamp(0.0, 1.0).toDouble();
      }
      return fallback;
    }

    final left = readCoord('left', 0.0);
    final top = readCoord('top', 0.0);
    final right = readCoord('right', 1.0);
    final bottom = readCoord('bottom', 1.0);
    if (right - left < 0.35 || bottom - top < 0.35) {
      return full;
    }
    return PdfContentBounds(
      left: left,
      top: top,
      right: right,
      bottom: bottom,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PdfContentBounds &&
          (other.left - left).abs() < 0.0005 &&
          (other.top - top).abs() < 0.0005 &&
          (other.right - right).abs() < 0.0005 &&
          (other.bottom - bottom).abs() < 0.0005;

  @override
  int get hashCode => Object.hash(
    (left * 1000).round(),
    (top * 1000).round(),
    (right * 1000).round(),
    (bottom * 1000).round(),
  );
}

/// Optional capability interface for gateways supporting native Auto-Crop
/// margin detection without breaking existing [PdfRendererGateway] fakes.
abstract interface class PdfContentBoundsGateway {
  Future<PdfContentBounds> detectPageContentBounds({
    required String filePath,
    required int pageIndex,
    bool prefetch = false,
  });
}

abstract interface class PdfRendererGateway {
  Future<int> getPageCount(String filePath);

  Future<bool> isPasswordProtected(String filePath);

  Future<int> unlockPdf({required String filePath, required String password});

  Future<void> syncTextNote({
    required String filePath,
    required int pageIndex,
    required String noteId,
    required String contents,
  });

  Future<String> recognizePageText({
    required String filePath,
    required int pageIndex,
  });

  /// The page's embedded text layer. Empty for a scan, which needs OCR.
  Future<String> extractPageText({
    required String filePath,
    required int pageIndex,
  });

  Future<String> renderPage({
    required String filePath,
    required int pageIndex,
    required int widthPx,
    int? maxHeightPx,
    bool prefetch = false,
  });

  Future<String?> renderPageRegion({
    required String filePath,
    required int pageIndex,
    required int widthPx,
    required int heightPx,
    required double cropLeft,
    required double cropTop,
    required double cropWidth,
    required double cropHeight,
  });

  Future<void> clearFileCache(String filePath);

  Future<void> closeDocument(String filePath);

  Future<void> cancelSearch();

  Future<void> cancelPendingRenders();

  Future<List<PdfTextSearchResult>> searchText({
    required String filePath,
    required String query,
  });

  Future<List<PdfOutlineEntry>> getOutline(String filePath);

  Future<List<PdfTextAnnotation>> getTextAnnotations(String filePath);
}

/// Injectable adapter around the Android MethodChannel implementation.
class PlatformPdfRendererGateway
    implements PdfRendererGateway, PdfContentBoundsGateway {
  const PlatformPdfRendererGateway();

  @override
  Future<int> getPageCount(String filePath) =>
      PdfRendererService.getPageCount(filePath);

  @override
  Future<bool> isPasswordProtected(String filePath) =>
      PdfRendererService.isPasswordProtected(filePath);

  @override
  Future<int> unlockPdf({required String filePath, required String password}) =>
      PdfRendererService.unlockPdf(filePath: filePath, password: password);

  @override
  Future<void> syncTextNote({
    required String filePath,
    required int pageIndex,
    required String noteId,
    required String contents,
  }) => PdfRendererService.syncTextNote(
    filePath: filePath,
    pageIndex: pageIndex,
    noteId: noteId,
    contents: contents,
  );

  @override
  Future<String> recognizePageText({
    required String filePath,
    required int pageIndex,
  }) => PdfRendererService.recognizePageText(
    filePath: filePath,
    pageIndex: pageIndex,
  );

  @override
  Future<String> extractPageText({
    required String filePath,
    required int pageIndex,
  }) => PdfRendererService.extractPageText(
    filePath: filePath,
    pageIndex: pageIndex,
  );

  @override
  Future<String> renderPage({
    required String filePath,
    required int pageIndex,
    required int widthPx,
    int? maxHeightPx,
    bool prefetch = false,
  }) => PdfRendererService.renderPage(
    filePath: filePath,
    pageIndex: pageIndex,
    widthPx: widthPx,
    maxHeightPx: maxHeightPx,
    prefetch: prefetch,
  );

  @override
  Future<String?> renderPageRegion({
    required String filePath,
    required int pageIndex,
    required int widthPx,
    required int heightPx,
    required double cropLeft,
    required double cropTop,
    required double cropWidth,
    required double cropHeight,
  }) => PdfRendererService.renderPageRegion(
    filePath: filePath,
    pageIndex: pageIndex,
    widthPx: widthPx,
    heightPx: heightPx,
    cropLeft: cropLeft,
    cropTop: cropTop,
    cropWidth: cropWidth,
    cropHeight: cropHeight,
  );

  @override
  Future<void> clearFileCache(String filePath) =>
      PdfRendererService.clearFileCache(filePath);

  @override
  Future<void> closeDocument(String filePath) =>
      PdfRendererService.closeDocument(filePath);

  @override
  Future<void> cancelSearch() => PdfRendererService.cancelSearch();

  @override
  Future<void> cancelPendingRenders() =>
      PdfRendererService.cancelPendingRenders();

  @override
  Future<List<PdfTextSearchResult>> searchText({
    required String filePath,
    required String query,
  }) => PdfRendererService.searchText(filePath: filePath, query: query);

  @override
  Future<List<PdfOutlineEntry>> getOutline(String filePath) =>
      PdfRendererService.getOutline(filePath);

  @override
  Future<List<PdfTextAnnotation>> getTextAnnotations(String filePath) =>
      PdfRendererService.getTextAnnotations(filePath);

  @override
  Future<PdfContentBounds> detectPageContentBounds({
    required String filePath,
    required int pageIndex,
    bool prefetch = false,
  }) => PdfRendererService.detectPageContentBounds(
    filePath: filePath,
    pageIndex: pageIndex,
    prefetch: prefetch,
  );
}

class PdfRendererService {
  static const _channel = MethodChannel('com.readvibe.app/pdf_renderer');

  static Future<int> getPageCount(String filePath) async {
    late final int? count;
    try {
      count = await _channel.invokeMethod<int>('getPageCount', {
        'filePath': filePath,
      });
    } on PlatformException catch (error) {
      if (error.code == 'PDF_PASSWORD_REQUIRED' ||
          await isPasswordProtected(filePath)) {
        throw const PdfPasswordRequiredException();
      }
      rethrow;
    }
    if (count == null || count <= 0) {
      throw const FormatException('PDF 不包含可显示页面');
    }
    return count;
  }

  static Future<bool> isPasswordProtected(String filePath) async {
    try {
      return await _channel.invokeMethod<bool>('isPasswordProtected', {
            'filePath': filePath,
          }) ??
          false;
    } on PlatformException catch (error) {
      return error.code == 'PDF_PASSWORD_REQUIRED';
    }
  }

  static Future<int> unlockPdf({
    required String filePath,
    required String password,
  }) async {
    try {
      final count = await _channel.invokeMethod<int>('unlockPdf', {
        'filePath': filePath,
        'password': password,
      });
      if (count == null || count <= 0) {
        throw const FormatException('PDF 解锁后没有可显示页面');
      }
      return count;
    } on PlatformException catch (error) {
      if (error.code == 'PDF_PASSWORD_REQUIRED') {
        throw const PdfPasswordRequiredException();
      }
      rethrow;
    }
  }

  static Future<void> syncTextNote({
    required String filePath,
    required int pageIndex,
    required String noteId,
    required String contents,
  }) async {
    await _channel.invokeMethod<void>('syncTextNote', {
      'filePath': filePath,
      'pageIndex': pageIndex,
      'noteId': noteId,
      'contents': contents,
    });
  }

  static Future<String> recognizePageText({
    required String filePath,
    required int pageIndex,
  }) async {
    return await _channel.invokeMethod<String>('recognizePageText', {
          'filePath': filePath,
          'pageIndex': pageIndex,
        }) ??
        '';
  }

  static Future<String> extractPageText({
    required String filePath,
    required int pageIndex,
  }) async {
    return await _channel.invokeMethod<String>('extractPageText', {
          'filePath': filePath,
          'pageIndex': pageIndex,
        }) ??
        '';
  }

  static Future<String> renderPage({
    required String filePath,
    required int pageIndex,
    required int widthPx,
    int? maxHeightPx,
    bool prefetch = false,
  }) async {
    final path = await _channel.invokeMethod<String>('renderPage', {
      'filePath': filePath,
      'pageIndex': pageIndex,
      'widthPx': widthPx,
      'maxHeightPx': ?maxHeightPx,
      if (prefetch) 'prefetch': true,
    });
    if (path == null || path.isEmpty) {
      throw const FormatException('PDF 页面渲染失败');
    }
    return path;
  }

  static Future<String?> renderPageRegion({
    required String filePath,
    required int pageIndex,
    required int widthPx,
    required int heightPx,
    required double cropLeft,
    required double cropTop,
    required double cropWidth,
    required double cropHeight,
    bool prefetch = false,
  }) async {
    final path = await _channel.invokeMethod<String>('renderPageRegion', {
      'filePath': filePath,
      'pageIndex': pageIndex,
      'widthPx': widthPx,
      'maxHeightPx': heightPx,
      'cropLeft': cropLeft,
      'cropTop': cropTop,
      'cropWidth': cropWidth,
      'cropHeight': cropHeight,
      if (prefetch) 'prefetch': true,
    });
    return path == null || path.isEmpty ? null : path;
  }

  static Future<PdfContentBounds> detectPageContentBounds({
    required String filePath,
    required int pageIndex,
    bool prefetch = false,
  }) async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'detectPageContentBounds',
        {
          'filePath': filePath,
          'pageIndex': pageIndex,
          if (prefetch) 'prefetch': true,
        },
      );
      return PdfContentBounds.fromMap(raw);
    } on MissingPluginException {
      return PdfContentBounds.full;
    } on PlatformException catch (error) {
      if (error.code == 'PDF_CANCELLED') rethrow;
      return PdfContentBounds.full;
    }
  }

  static Future<void> clearFileCache(String filePath) async {
    await _channel.invokeMethod<void>('clearFileCache', {'filePath': filePath});
  }

  static Future<void> closeDocument(String filePath) async {
    try {
      await _channel.invokeMethod<void>('closeDocument', {
        'filePath': filePath,
      });
    } on Object {
      // Best-effort native resource release on screen exit.
    }
  }

  static Future<void> cancelSearch() async {
    try {
      await _channel.invokeMethod<void>('cancelSearch');
    } on Object {
      // Best-effort cancellation.
    }
  }

  static Future<void> cancelPendingRenders() async {
    try {
      await _channel.invokeMethod<void>('cancelPendingRenders');
    } on Object {
      // Best-effort cancellation.
    }
  }

  static Future<List<PdfTextSearchResult>> searchText({
    required String filePath,
    required String query,
  }) async {
    final raw = await _channel.invokeListMethod<Object?>('searchText', {
      'filePath': filePath,
      'query': query,
    });
    if (raw == null) return const <PdfTextSearchResult>[];
    return raw
        .whereType<Map>()
        .map((value) {
          final map = Map<Object?, Object?>.from(value);
          return PdfTextSearchResult(
            pageIndex: (map['pageIndex'] as num?)?.toInt() ?? 0,
            snippet: map['snippet'] as String? ?? '',
            matchedText: map['matchedText'] as String? ?? '',
            snippetMatchStart: (map['snippetMatchStart'] as num?)?.toInt() ?? 0,
            snippetMatchEnd: (map['snippetMatchEnd'] as num?)?.toInt() ?? 0,
          );
        })
        .toList(growable: false);
  }

  static Future<List<PdfOutlineEntry>> getOutline(String filePath) async {
    final raw = await _channel.invokeListMethod<Object?>('getOutline', {
      'filePath': filePath,
    });
    if (raw == null) return const <PdfOutlineEntry>[];
    return raw
        .whereType<Map>()
        .map((value) {
          final map = Map<Object?, Object?>.from(value);
          return PdfOutlineEntry(
            title: map['title'] as String? ?? '',
            pageIndex: (map['pageIndex'] as num?)?.toInt() ?? 0,
            depth: (map['depth'] as num?)?.toInt() ?? 0,
          );
        })
        .where((entry) => entry.title.isNotEmpty)
        .toList(growable: false);
  }

  static Future<List<PdfTextAnnotation>> getTextAnnotations(
    String filePath,
  ) async {
    final raw = await _channel.invokeListMethod<Object?>('getTextAnnotations', {
      'filePath': filePath,
    });
    if (raw == null) return const <PdfTextAnnotation>[];
    return raw
        .whereType<Map>()
        .map((value) {
          final map = Map<Object?, Object?>.from(value);
          return PdfTextAnnotation(
            pageIndex: (map['pageIndex'] as num?)?.toInt() ?? -1,
            annotationId: map['annotationId'] as String? ?? '',
            contents: map['contents'] as String? ?? '',
          );
        })
        .where(
          (annotation) =>
              annotation.pageIndex >= 0 && annotation.contents.isNotEmpty,
        )
        .toList(growable: false);
  }
}
