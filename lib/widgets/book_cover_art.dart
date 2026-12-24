import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/reader_settings.dart';
import '../theme/app_overlay_theme.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';

/// Restful, low-saturation Morandi cloth & paper palette for generated book
/// covers. Every light and dark variant is tuned to maintain WCAG AA+ contrast
/// (`>= 6.0:1` title ink, `>= 4.5:1` author ink) across both [surface] and
/// [surfaceEnd].
class EditorialCoverPalette {
  const EditorialCoverPalette({
    required this.id,
    required this.name,
    required this.surface,
    required this.surfaceEnd,
    required this.titleInk,
    required this.authorInk,
    required this.accent,
    required this.hairline,
    required this.spineShade,
    required this.spineHighlight,
  });

  final String id;
  final String name;
  final Color surface;
  final Color surfaceEnd;
  final Color titleInk;
  final Color authorInk;
  final Color accent;
  final Color hairline;
  final Color spineShade;
  final Color spineHighlight;

  /// Curated 8 Morandi paper/cloth palettes for Light-family themes
  /// (`light`, `warm`, `sage`).
  static const List<EditorialCoverPalette> lightPalettes =
      <EditorialCoverPalette>[
        EditorialCoverPalette(
          id: 'terracotta',
          name: '陶土',
          surface: Color(0xFFF2E6DF),
          surfaceEnd: Color(0xFFE7D6CC),
          titleInk: Color(0xFF33201A),
          authorInk: Color(0xFF664B41),
          accent: Color(0xFFA8563E),
          hairline: Color(0x528A6558),
          spineShade: Color(0x1F3D241C),
          spineHighlight: Color(0x59FFFFFF),
        ),
        EditorialCoverPalette(
          id: 'pineInk',
          name: '松烟',
          surface: Color(0xFFE9ECEA),
          surfaceEnd: Color(0xFFDADFD9),
          titleInk: Color(0xFF1E2824),
          authorInk: Color(0xFF4B5B54),
          accent: Color(0xFF476459),
          hairline: Color(0x5252645D),
          spineShade: Color(0x1F1E2824),
          spineHighlight: Color(0x59FFFFFF),
        ),
        EditorialCoverPalette(
          id: 'celadon',
          name: '青瓷',
          surface: Color(0xFFE4EEEA),
          surfaceEnd: Color(0xFFD3E2DC),
          titleInk: Color(0xFF1B2B26),
          authorInk: Color(0xFF425D55),
          accent: Color(0xFF3A7061),
          hairline: Color(0x52466B60),
          spineShade: Color(0x1F1B2B26),
          spineHighlight: Color(0x59FFFFFF),
        ),
        EditorialCoverPalette(
          id: 'duskBlue',
          name: '暮蓝',
          surface: Color(0xFFE5EAF2),
          surfaceEnd: Color(0xFFD4DDEA),
          titleInk: Color(0xFF1E2736),
          authorInk: Color(0xFF46556D),
          accent: Color(0xFF45648C),
          hairline: Color(0x524E6380),
          spineShade: Color(0x1F1E2736),
          spineHighlight: Color(0x59FFFFFF),
        ),
        EditorialCoverPalette(
          id: 'ochre',
          name: '藤黄',
          surface: Color(0xFFF3ECDC),
          surfaceEnd: Color(0xFFE8DCC4),
          titleInk: Color(0xFF332918),
          authorInk: Color(0xFF635339),
          accent: Color(0xFF9C7636),
          hairline: Color(0x52826B44),
          spineShade: Color(0x1F332918),
          spineHighlight: Color(0x59FFFFFF),
        ),
        EditorialCoverPalette(
          id: 'dustyRose',
          name: '豆沙',
          surface: Color(0xFFF2E6E8),
          surfaceEnd: Color(0xFFE6D5D9),
          titleInk: Color(0xFF341F26),
          authorInk: Color(0xFF684A54),
          accent: Color(0xFF96566A),
          hairline: Color(0x52835B68),
          spineShade: Color(0x1F341F26),
          spineHighlight: Color(0x59FFFFFF),
        ),
        EditorialCoverPalette(
          id: 'russet',
          name: '绛褐',
          surface: Color(0xFFEEE5E0),
          surfaceEnd: Color(0xFFE1D4CD),
          titleInk: Color(0xFF32201E),
          authorInk: Color(0xFF644946),
          accent: Color(0xFF8C4C46),
          hairline: Color(0x527D5753),
          spineShade: Color(0x1F32201E),
          spineHighlight: Color(0x59FFFFFF),
        ),
        EditorialCoverPalette(
          id: 'moonAsh',
          name: '月灰',
          surface: Color(0xFFECECEB),
          surfaceEnd: Color(0xFFDFDFDD),
          titleInk: Color(0xFF232527),
          authorInk: Color(0xFF53575C),
          accent: Color(0xFF5D656E),
          hairline: Color(0x52636970),
          spineShade: Color(0x1F232527),
          spineHighlight: Color(0x59FFFFFF),
        ),
      ];

  /// Curated 8 Morandi bound-cloth palettes for Dark-family themes
  /// (`dark`, `midnight`, `black`).
  static const List<EditorialCoverPalette> darkPalettes =
      <EditorialCoverPalette>[
        EditorialCoverPalette(
          id: 'terracotta',
          name: '陶土',
          surface: Color(0xFF332622),
          surfaceEnd: Color(0xFF271D1A),
          titleInk: Color(0xFFF0E4DC),
          authorInk: Color(0xFFC8B2A6),
          accent: Color(0xFFD68D72),
          hairline: Color(0x47E6C7B8),
          spineShade: Color(0x52000000),
          spineHighlight: Color(0x1FFFFFFF),
        ),
        EditorialCoverPalette(
          id: 'pineInk',
          name: '松烟',
          surface: Color(0xFF252C29),
          surfaceEnd: Color(0xFF1C221F),
          titleInk: Color(0xFFE4EBE7),
          authorInk: Color(0xFFABBDB5),
          accent: Color(0xFF8CB0A0),
          hairline: Color(0x47BDD1C8),
          spineShade: Color(0x52000000),
          spineHighlight: Color(0x1FFFFFFF),
        ),
        EditorialCoverPalette(
          id: 'celadon',
          name: '青瓷',
          surface: Color(0xFF202D2A),
          surfaceEnd: Color(0xFF182320),
          titleInk: Color(0xFFE0EDE8),
          authorInk: Color(0xFFA2C1B8),
          accent: Color(0xFF7CB8A6),
          hairline: Color(0x47B4D6CC),
          spineShade: Color(0x52000000),
          spineHighlight: Color(0x1FFFFFFF),
        ),
        EditorialCoverPalette(
          id: 'duskBlue',
          name: '暮蓝',
          surface: Color(0xFF222A36),
          surfaceEnd: Color(0xFF1A202B),
          titleInk: Color(0xFFE2E9F2),
          authorInk: Color(0xFFA8B9CE),
          accent: Color(0xFF84ACDB),
          hairline: Color(0x47BACCE0),
          spineShade: Color(0x52000000),
          spineHighlight: Color(0x1FFFFFFF),
        ),
        EditorialCoverPalette(
          id: 'ochre',
          name: '藤黄',
          surface: Color(0xFF312A20),
          surfaceEnd: Color(0xFF252017),
          titleInk: Color(0xFFF1E9D8),
          authorInk: Color(0xFFCBBBA0),
          accent: Color(0xFFD5B16E),
          hairline: Color(0x47E0D0B4),
          spineShade: Color(0x52000000),
          spineHighlight: Color(0x1FFFFFFF),
        ),
        EditorialCoverPalette(
          id: 'dustyRose',
          name: '豆沙',
          surface: Color(0xFF32252A),
          surfaceEnd: Color(0xFF261C20),
          titleInk: Color(0xFFF0E3E7),
          authorInk: Color(0xFFC9B0B9),
          accent: Color(0xFFD492A8),
          hairline: Color(0x47E0C2CC),
          spineShade: Color(0x52000000),
          spineHighlight: Color(0x1FFFFFFF),
        ),
        EditorialCoverPalette(
          id: 'russet',
          name: '绛褐',
          surface: Color(0xFF312423),
          surfaceEnd: Color(0xFF251B1A),
          titleInk: Color(0xFFEFE4E2),
          authorInk: Color(0xFFC8B0AE),
          accent: Color(0xFFCF8A83),
          hairline: Color(0x47E0C3C0),
          spineShade: Color(0x52000000),
          spineHighlight: Color(0x1FFFFFFF),
        ),
        EditorialCoverPalette(
          id: 'moonAsh',
          name: '月灰',
          surface: Color(0xFF282A2E),
          surfaceEnd: Color(0xFF1F2024),
          titleInk: Color(0xFFE8EAEB),
          authorInk: Color(0xFFB3B8BE),
          accent: Color(0xFFA0ABB8),
          hairline: Color(0x47C4CBD1),
          spineShade: Color(0x52000000),
          spineHighlight: Color(0x1FFFFFFF),
        ),
      ];

  /// Stable, cross-session FNV-1a 32-bit hash with Murmur3 avalanche mixing
  /// derived from [title] and [author]. Mixing ensures even sequential series
  /// volumes distribute evenly across all 8 palettes.
  static int hashBookSeed(String title, [String author = '']) {
    final seed = '${title.trim()}|${author.trim()}';
    var hash = 0x811C9DC5;
    for (final unit in seed.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    hash ^= hash >>> 16;
    hash = (hash * 0x85EBCA6B) & 0xFFFFFFFF;
    hash ^= hash >>> 13;
    hash = (hash * 0xC2B2AE35) & 0xFFFFFFFF;
    hash ^= hash >>> 16;
    return hash;
  }

  /// Deterministically picks one of the 8 curated Morandi palettes for a book.
  static EditorialCoverPalette forBook({
    required String title,
    String author = '',
    required bool isDark,
  }) {
    final list = isDark ? darkPalettes : lightPalettes;
    final index = hashBookSeed(title, author) % list.length;
    return list[index];
  }

  /// Resolves the light or dark palette variant based on [colors].
  static EditorialCoverPalette resolve({
    required String title,
    String author = '',
    required ReaderThemeColors colors,
  }) => forBook(
    title: title,
    author: author,
    isDark: AppOverlayTheme.isDark(colors),
  );
}

/// Editorial typographic book cover rendered for coverless books.
///
/// Draws a restrained Morandi cloth/paper surface with a subtle hardcover
/// spine groove on the left edge, a delicate `0.6dp` inner hairline border,
/// a crisp serif title (`SourceHanSerifSC` with `Georgia` fallback), and a
/// muted author or format caption. Uses pure vector borders and gradients with
/// zero blur or offscreen compositing layers.
class EditorialBookCover extends StatelessWidget {
  const EditorialBookCover({
    super.key,
    required this.title,
    this.author = '',
    this.formatLabel,
    required this.colors,
    this.compact = false,
    this.borderRadius,
    this.topContentInset,
    this.paletteOverride,
  });

  final String title;
  final String author;
  final String? formatLabel;
  final ReaderThemeColors colors;
  final bool compact;
  final double? borderRadius;
  final double? topContentInset;
  final EditorialCoverPalette? paletteOverride;

  static const _serifFallback = <String>['Georgia', 'serif'];

  @override
  Widget build(BuildContext context) {
    final palette =
        paletteOverride ??
        EditorialCoverPalette.resolve(
          title: title,
          author: author,
          colors: colors,
        );
    final radius = borderRadius ?? (compact ? AppRadius.sm : AppRadius.md);
    final spineWidth = compact ? 5.0 : 8.0;
    final grooveOffset = compact ? 4.5 : 7.5;
    final innerRadius = math.max(2.0, radius - (compact ? 3.5 : 5.0));

    final coverBody = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [palette.surface, palette.surfaceEnd],
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Soft curved spine shadow along the left edge.
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: spineWidth,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [palette.spineShade, Colors.transparent],
                  ),
                ),
              ),
            ),
            // Hardcover binding hinge groove (shadow + light catch).
            Positioned(
              left: grooveOffset,
              top: 0,
              bottom: 0,
              width: 0.8,
              child: ColoredBox(color: palette.spineShade),
            ),
            Positioned(
              left: grooveOffset + 0.8,
              top: 0,
              bottom: 0,
              width: 0.8,
              child: ColoredBox(color: palette.spineHighlight),
            ),
            // Delicate 0.6dp editorial inner hairline frame.
            Positioned.fill(
              child: Padding(
                padding: compact
                    ? const EdgeInsets.fromLTRB(7.5, 4.5, 4.5, 4.5)
                    : const EdgeInsets.fromLTRB(12.0, 7.0, 7.0, 7.0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(innerRadius),
                    border: Border.all(color: palette.hairline, width: 0.6),
                  ),
                ),
              ),
            ),
            // Typographic title & author face.
            if (compact)
              _buildCompactTypography(palette)
            else
              _buildFullTypography(palette),
          ],
        ),
      ),
    );

    return coverBody;
  }

  Widget _buildFullTypography(EditorialCoverPalette palette) {
    final trimmedAuthor = author.trim();
    final topInset = topContentInset ?? 24.0;
    return Positioned.fill(
      top: topInset,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16.0, 4.0, 11.0, 12.0),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final safeWidth = math.max(1.0, constraints.maxWidth);
            return Align(
              alignment: Alignment.bottomLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.bottomLeft,
                child: SizedBox(
                  width: safeWidth,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 18,
                        height: 2,
                        decoration: BoxDecoration(
                          color: palette.accent,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        title,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: ReaderSettings.builtinSerifFamily,
                          fontFamilyFallback: _serifFallback,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: palette.titleInk,
                          height: 1.28,
                          letterSpacing: 0.15,
                        ),
                      ),
                      if (trimmedAuthor.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Text(
                          trimmedAuthor,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                            color: palette.authorInk,
                            height: 1.25,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildCompactTypography(EditorialCoverPalette palette) {
    final trimmedFormat = formatLabel?.trim() ?? '';
    final trimmedAuthor = author.trim();
    final caption = trimmedFormat.isNotEmpty ? trimmedFormat : trimmedAuthor;
    return Positioned.fill(
      child: MediaQuery.withNoTextScaling(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10.0, 7.0, 6.5, 6.5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 11,
                height: 1.8,
                decoration: BoxDecoration(
                  color: palette.accent,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const SizedBox(height: 4),
              Expanded(
                child: Text(
                  title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: ReaderSettings.builtinSerifFamily,
                    fontFamilyFallback: _serifFallback,
                    fontSize: 9.0,
                    fontWeight: FontWeight.w600,
                    color: palette.titleInk,
                    height: 1.2,
                  ),
                ),
              ),
              if (caption.isNotEmpty)
                Text(
                  caption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 7.0,
                    fontWeight: trimmedFormat.isNotEmpty
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: palette.authorInk,
                    letterSpacing: trimmedFormat.isNotEmpty ? 0.35 : 0.0,
                    height: 1.15,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
