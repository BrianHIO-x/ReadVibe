import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../models/reader_note.dart';

class ReaderNoteHighlightSpan {
  const ReaderNoteHighlightSpan({
    required this.note,
    required this.startOffset,
    required this.endOffset,
  });

  final ReaderNote note;
  final int startOffset;
  final int endOffset;
}

/// Ephemeral highlight painted on a search-result target after jumping into a
/// chapter, pulsing smoothly out via [opacity].
class ReaderSearchFlashSpan {
  const ReaderSearchFlashSpan({
    required this.startOffset,
    required this.endOffset,
    required this.query,
    required this.color,
    required this.opacity,
  });

  final int startOffset;
  final int endOffset;
  final String query;
  final Color color;
  final ValueListenable<double> opacity;
}

/// Tracks currently mounted annotated paragraph render boxes so taps on
/// highlighted or underlined passages open the quick note popover directly.
class ReaderNoteHighlightRegistry {
  final Set<RenderNoteHighlights> _targets = <RenderNoteHighlights>{};

  void register(RenderNoteHighlights target) => _targets.add(target);
  void unregister(RenderNoteHighlights target) => _targets.remove(target);

  ReaderNote? hitTest(Offset globalPosition, Size viewportSize) {
    final screenRect = Offset.zero & viewportSize;
    ReaderNote? bestMatch;
    for (final target in _targets) {
      if (!target.attached || !target.hasSize) continue;
      if (_isHiddenInOffstage(target)) continue;
      final bounds = MatrixUtils.transformRect(
        target.getTransformTo(null),
        Offset.zero & target.size,
      );
      if (!bounds.overlaps(screenRect)) continue;
      final hit = target.hitTestNote(globalPosition);
      if (hit != null) {
        bestMatch = hit;
        if (hit.hasContent) return hit;
      }
    }
    return bestMatch;
  }

  static bool _isHiddenInOffstage(RenderObject node) {
    var parent = node.parent;
    while (parent != null) {
      if (parent is RenderOffstage && parent.offstage) return true;
      parent = parent.parent;
    }
    return false;
  }
}

/// Decorates any descendant [RenderParagraph] with inline highlights,
/// underlines, wavy strokes, dashed strokes, written-note indicators, and
/// ephemeral search-hit flashes without altering text layout or pagination.
class ReaderAnnotatedParagraph extends SingleChildRenderObjectWidget {
  const ReaderAnnotatedParagraph({
    super.key,
    required this.spans,
    required this.isDarkTheme,
    this.registry,
    this.searchFlash,
    super.child,
  });

  final List<ReaderNoteHighlightSpan> spans;
  final bool isDarkTheme;
  final ReaderNoteHighlightRegistry? registry;
  final ReaderSearchFlashSpan? searchFlash;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return RenderNoteHighlights(
      initialSpans: spans,
      initialIsDarkTheme: isDarkTheme,
      initialRegistry: registry,
      initialSearchFlash: searchFlash,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderNoteHighlights renderObject,
  ) {
    renderObject
      ..spans = spans
      ..isDarkTheme = isDarkTheme
      ..registry = registry
      ..searchFlash = searchFlash;
  }
}

class _HitRegion {
  const _HitRegion(this.note, this.rect);
  final ReaderNote note;
  final Rect rect;
}

class _ResolvedPaintItem {
  const _ResolvedPaintItem(this.note, this.rects);
  final ReaderNote note;
  final List<Rect> rects;
}

class RenderNoteHighlights extends RenderProxyBox {
  RenderNoteHighlights({
    required List<ReaderNoteHighlightSpan> initialSpans,
    required bool initialIsDarkTheme,
    ReaderNoteHighlightRegistry? initialRegistry,
    ReaderSearchFlashSpan? initialSearchFlash,
  }) : _spans = initialSpans,
       _isDarkTheme = initialIsDarkTheme,
       _registry = initialRegistry,
       _searchFlash = initialSearchFlash;

  List<ReaderNoteHighlightSpan> _spans;
  set spans(List<ReaderNoteHighlightSpan> value) {
    if (identical(_spans, value)) return;
    _spans = value;
    markNeedsPaint();
  }

  bool _isDarkTheme;
  set isDarkTheme(bool value) {
    if (_isDarkTheme == value) return;
    _isDarkTheme = value;
    markNeedsPaint();
  }

  ReaderNoteHighlightRegistry? _registry;
  set registry(ReaderNoteHighlightRegistry? value) {
    if (identical(_registry, value)) return;
    if (attached) _registry?.unregister(this);
    _registry = value;
    if (attached) _registry?.register(this);
  }

  ReaderSearchFlashSpan? _searchFlash;
  set searchFlash(ReaderSearchFlashSpan? value) {
    if (identical(_searchFlash, value)) return;
    if (attached) _searchFlash?.opacity.removeListener(markNeedsPaint);
    _searchFlash = value;
    if (attached) _searchFlash?.opacity.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  final List<_HitRegion> _hitRegions = <_HitRegion>[];

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _registry?.register(this);
    _searchFlash?.opacity.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _registry?.unregister(this);
    _searchFlash?.opacity.removeListener(markNeedsPaint);
    _hitRegions.clear();
    super.detach();
  }

  ReaderNote? hitTestNote(Offset globalPosition) {
    if (!attached || !hasSize || _hitRegions.isEmpty) return null;
    final local = globalToLocal(globalPosition);
    if (!(Offset.zero & size).inflate(8).contains(local)) return null;
    ReaderNote? fallback;
    for (var i = _hitRegions.length - 1; i >= 0; i--) {
      final region = _hitRegions[i];
      if (region.rect.inflate(6).contains(local)) {
        if (region.note.hasContent) return region.note;
        fallback ??= region.note;
      }
    }
    return fallback;
  }

  void _collectDescendantParagraphs(
    RenderObject node,
    List<RenderParagraph> out,
  ) {
    if (node is RenderOffstage && node.offstage) return;
    if (node is RenderParagraph) {
      out.add(node);
      return;
    }
    node.visitChildren((child) {
      _collectDescendantParagraphs(child, out);
    });
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    _hitRegions.clear();
    final paragraphs = <RenderParagraph>[];
    if (child != null) _collectDescendantParagraphs(child!, paragraphs);
    final flash = _searchFlash;
    final flashAlpha = flash?.opacity.value ?? 0.0;
    final hasActiveFlash = flash != null && flashAlpha > 0.01;
    if (paragraphs.isEmpty || (_spans.isEmpty && !hasActiveFlash)) {
      super.paint(context, offset);
      return;
    }

    final singleParagraph = paragraphs.length == 1;
    final items = <_ResolvedPaintItem>[];
    final flashRects = <Rect>[];
    for (final paragraph in paragraphs) {
      if (!paragraph.hasSize) continue;
      final plainText = paragraph.text.toPlainText(
        includeSemanticsLabels: false,
      );
      if (plainText.isEmpty) continue;
      final transform = paragraph.getTransformTo(this);
      for (final span in _spans) {
        final range = _resolveOffsetRange(
          plainText,
          span,
          allowOffsetFallback: singleParagraph,
        );
        if (range == null) continue;
        final boxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: range.$1, extentOffset: range.$2),
          boxHeightStyle: ui.BoxHeightStyle.tight,
        );
        if (boxes.isEmpty) continue;
        final lineRects = _mergeLineBands([
          for (final box in boxes)
            MatrixUtils.transformRect(transform, box.toRect()),
        ]);
        if (lineRects.isEmpty) continue;
        items.add(_ResolvedPaintItem(span.note, lineRects));
        for (final rect in lineRects) {
          _hitRegions.add(_HitRegion(span.note, rect));
        }
      }
      if (hasActiveFlash) {
        final range = _resolveSearchFlashRange(
          plainText,
          flash,
          allowOffsetFallback: singleParagraph,
        );
        if (range != null) {
          final boxes = paragraph.getBoxesForSelection(
            TextSelection(baseOffset: range.$1, extentOffset: range.$2),
            boxHeightStyle: ui.BoxHeightStyle.tight,
          );
          if (boxes.isNotEmpty) {
            flashRects.addAll(
              _mergeLineBands([
                for (final box in boxes)
                  MatrixUtils.transformRect(transform, box.toRect()),
              ]),
            );
          }
        }
      }
    }

    // 1. Background highlights sit underneath text ink.
    for (final item in items) {
      if (item.note.style != NoteStyle.highlight) continue;
      final paint = Paint()..color = item.note.color.highlightFill(_isDarkTheme);
      for (final rect in item.rects) {
        final r = rect.shift(offset);
        context.canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(r.left - 2.0, r.top - 0.5, r.right + 2.0, r.bottom + 0.5),
            const Radius.circular(4),
          ),
          paint,
        );
      }
    }

    // 1b. Ephemeral search-hit pulse pill behind text ink.
    if (hasActiveFlash && flashRects.isNotEmpty) {
      final fillAlpha = (_isDarkTheme ? 0.34 : 0.24) * flashAlpha;
      final borderAlpha = (_isDarkTheme ? 0.75 : 0.62) * flashAlpha;
      final fillPaint = Paint()..color = flash.color.withValues(alpha: fillAlpha);
      final strokePaint = Paint()
        ..color = flash.color.withValues(alpha: borderAlpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25;
      for (final rect in flashRects) {
        final r = rect.shift(offset);
        final rrect = RRect.fromRectAndRadius(
          Rect.fromLTRB(r.left - 3.0, r.top - 1.5, r.right + 3.0, r.bottom + 1.5),
          const Radius.circular(5),
        );
        context.canvas.drawRRect(rrect, fillPaint);
        context.canvas.drawRRect(rrect, strokePaint);
      }
    }

    // 2. Render crisp typography above highlight fills.
    super.paint(context, offset);

    // 3. Render foreground underlines, waves, dashes, and written-note pips.
    final maxSafeY = offset.dy + size.height - 1.2;
    final drawnStrokes = <Rect>[];
    for (final item in items) {
      final swatch = item.note.color.swatchColor(_isDarkTheme);
      double resolveStrokeY(Rect rect, double baseShift) {
        var layer = 0;
        for (final prev in drawnStrokes) {
          if ((prev.bottom - rect.bottom).abs() < 4.0 &&
              prev.left < rect.right &&
              prev.right > rect.left) {
            layer++;
          }
        }
        drawnStrokes.add(rect);
        return math.min(
          maxSafeY,
          rect.bottom + offset.dy + baseShift + math.min(layer, 2) * 2.2,
        );
      }

      switch (item.note.style) {
        case NoteStyle.highlight:
          break;
        case NoteStyle.underline:
          final paint = Paint()
            ..color = swatch.withValues(alpha: 0.9)
            ..strokeWidth = 2.0
            ..strokeCap = StrokeCap.round
            ..style = PaintingStyle.stroke;
          for (final rect in item.rects) {
            final y = resolveStrokeY(rect, 0.8);
            context.canvas.drawLine(
              Offset(rect.left + offset.dx, y),
              Offset(rect.right + offset.dx, y),
              paint,
            );
          }
        case NoteStyle.dashed:
          final paint = Paint()
            ..color = swatch.withValues(alpha: 0.9)
            ..strokeWidth = 2.0
            ..strokeCap = StrokeCap.round
            ..style = PaintingStyle.stroke;
          for (final rect in item.rects) {
            final y = resolveStrokeY(rect, 0.8);
            final startX = rect.left + offset.dx;
            final endX = rect.right + offset.dx;
            for (var x = startX; x < endX - 2; x += 8.5) {
              context.canvas.drawLine(
                Offset(x, y),
                Offset(math.min(x + 5.0, endX), y),
                paint,
              );
            }
          }
        case NoteStyle.wavy:
          final paint = Paint()
            ..color = swatch.withValues(alpha: 0.92)
            ..strokeWidth = 1.75
            ..strokeCap = StrokeCap.round
            ..style = PaintingStyle.stroke;
          for (final rect in item.rects) {
            final y = math.min(maxSafeY - 1.5, resolveStrokeY(rect, 1.0));
            final startX = rect.left + offset.dx;
            final endX = rect.right + offset.dx;
            if (endX - startX < 3) continue;
            final path = Path()..moveTo(startX, y);
            const step = 4.2;
            var up = true;
            var x = startX;
            while (x + step <= endX) {
              path.quadraticBezierTo(
                x + step / 2,
                y + (up ? -1.8 : 1.8),
                x + step,
                y,
              );
              up = !up;
              x += step;
            }
            if (x < endX) {
              path.lineTo(endX, y);
            }
            context.canvas.drawPath(path, paint);
          }
      }

      if (item.note.hasContent && item.rects.isNotEmpty) {
        final last = item.rects.last.shift(offset);
        final cx = (last.right - 3.0).clamp(
          offset.dx + 3.0,
          offset.dx + math.max(3.0, size.width - 3.0),
        );
        final cy = math.min(offset.dy + size.height - 2.6, last.bottom + 2.4);
        context.canvas.drawCircle(
          Offset(cx, cy),
          2.4,
          Paint()..color = swatch,
        );
      }
    }
  }

  static int _nearestOccurrence(String haystack, String needle, int target) {
    var index = haystack.indexOf(needle);
    if (index < 0) return -1;
    var best = index;
    var bestDist = (index - target).abs();
    while (true) {
      index = haystack.indexOf(needle, index + 1);
      if (index < 0) break;
      final dist = (index - target).abs();
      if (dist < bestDist) {
        bestDist = dist;
        best = index;
      }
    }
    return best;
  }

  static (int, int)? _resolveOffsetRange(
    String plainText,
    ReaderNoteHighlightSpan span, {
    required bool allowOffsetFallback,
  }) {
    final length = plainText.length;
    var start = span.startOffset.clamp(0, length);
    var end = span.endOffset.clamp(0, length);
    final quote = span.note.quote.trim();

    if (end > start && quote.isNotEmpty) {
      final rawSlice = plainText.substring(start, end);
      if (rawSlice == quote) {
        return (start, end);
      }
      final prefixLen = math.min(12, quote.length);
      if (rawSlice.startsWith(quote.substring(0, prefixLen)) &&
          (rawSlice.length - quote.length).abs() <= 2) {
        return (start, end);
      }
    }

    if (quote.isNotEmpty) {
      final exact = _nearestOccurrence(plainText, quote, span.startOffset);
      if (exact >= 0) {
        return (exact, math.min(length, exact + quote.length));
      }
      final condensedQuote = quote.replaceAll(RegExp(r'\s+'), '');
      if (condensedQuote.length >= 4) {
        final probeLen = math.min(14, condensedQuote.length);
        final anchor = condensedQuote.substring(0, probeLen);
        final hit = _nearestOccurrence(plainText, anchor, span.startOffset);
        if (hit >= 0) {
          return (hit, math.min(length, hit + quote.length));
        }
      }
      if (!allowOffsetFallback) return null;
    }

    if (end > start) return (start, end);
    return null;
  }

  static (int, int)? _resolveSearchFlashRange(
    String plainText,
    ReaderSearchFlashSpan flash, {
    required bool allowOffsetFallback,
  }) {
    final length = plainText.length;
    final start = flash.startOffset.clamp(0, length);
    final end = flash.endOffset.clamp(0, length);
    final query = flash.query.trim();
    if (query.isNotEmpty) {
      if (end > start) {
        final slice = plainText.substring(start, end);
        if (slice.toLowerCase() == query.toLowerCase()) {
          return (start, end);
        }
      }
      final foldedHaystack = plainText.toLowerCase();
      final foldedNeedle = query.toLowerCase();
      if (foldedHaystack.length == plainText.length) {
        final hit = _nearestOccurrence(
          foldedHaystack,
          foldedNeedle,
          flash.startOffset,
        );
        if (hit >= 0) {
          return (hit, math.min(length, hit + foldedNeedle.length));
        }
      } else {
        final hit = _nearestOccurrence(plainText, query, flash.startOffset);
        if (hit >= 0) {
          return (hit, math.min(length, hit + query.length));
        }
      }
      if (!allowOffsetFallback) return null;
    }
    return end > start ? (start, end) : null;
  }

  static List<Rect> _mergeLineBands(List<Rect> rects) {
    final sorted = [...rects]
      ..sort((a, b) => a.center.dy.compareTo(b.center.dy));
    final bands = <Rect>[];
    Rect? widest;
    var left = 0.0;
    var right = 0.0;
    void flush() {
      final line = widest;
      if (line != null && right > left) {
        bands.add(Rect.fromLTRB(left, line.top, right, line.bottom));
      }
    }

    for (final rect in sorted) {
      final line = widest;
      if (line != null &&
          (rect.center.dy - line.center.dy).abs() <
              math.max(line.height, rect.height) * 0.55) {
        if (rect.left < left) left = rect.left;
        if (rect.right > right) right = rect.right;
        if (rect.width > line.width) widest = rect;
        continue;
      }
      flush();
      widest = rect;
      left = rect.left;
      right = rect.right;
    }
    flush();
    return bands;
  }
}
