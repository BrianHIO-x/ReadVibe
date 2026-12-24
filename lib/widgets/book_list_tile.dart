import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/book.dart';
import '../models/reader_settings.dart';
import '../services/resource_presence.dart';
import '../services/shelf_view_prefs.dart';
import '../services/word_count_service.dart';
import '../theme/app_motion.dart';
import '../theme/app_overlay_theme.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import 'app_micro_interactions.dart';
import 'book_cover_art.dart';
import 'pressable_scale.dart';

/// Formats [lastReadDate] as a calm, compact relative label for the bookshelf
/// list row (`刚刚`, `X 分钟前`, `X 小时前`, `昨天`, or `MM-dd`).
String formatRelativeReadTime(DateTime lastReadDate, {DateTime? now}) {
  final reference = now ?? DateTime.now();
  final diff = reference.difference(lastReadDate);
  if (diff.isNegative || diff.inMinutes < 1) {
    return '刚刚';
  }
  if (diff.inMinutes < 60) {
    return '${diff.inMinutes} 分钟前';
  }
  if (diff.inHours < 24) {
    return '${diff.inHours} 小时前';
  }
  final refDay = DateTime(reference.year, reference.month, reference.day);
  final readDay = DateTime(
    lastReadDate.year,
    lastReadDate.month,
    lastReadDate.day,
  );
  if (refDay.difference(readDay).inDays == 1) {
    return '昨天';
  }
  final month = lastReadDate.month.toString().padLeft(2, '0');
  final day = lastReadDate.day.toString().padLeft(2, '0');
  return '$month-$day';
}

/// Spacious editorial bookshelf list row crafted for comfortable browsing of
/// coverless TXT/DOCX/PDF collections and long book titles.
class BookListTile extends StatefulWidget {
  const BookListTile({
    super.key,
    required this.book,
    this.progress,
    this.availability = BookAvailability.available,
    this.colors,
    this.coverKey,
    required this.onTap,
    this.onLongPress,
    this.selectionMode = false,
    this.selected = false,
    this.now,
  });

  final Book book;
  final ReadingProgress? progress;
  final BookAvailability availability;
  final ReaderThemeColors? colors;
  final Key? coverKey;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool selectionMode;
  final bool selected;

  /// Optional reference clock for deterministic relative-time rendering in
  /// tests; defaults to [DateTime.now].
  final DateTime? now;

  static const double coverWidth = 54.0;
  static const double coverHeight = 76.0;

  @override
  State<BookListTile> createState() => _BookListTileState();
}

class _BookListTileState extends State<BookListTile> {
  bool _coverFailed = false;
  bool _coverFailureScheduled = false;

  @override
  void didUpdateWidget(covariant BookListTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.book.id != widget.book.id ||
        oldWidget.book.coverImagePath != widget.book.coverImagePath) {
      _coverFailed = false;
      _coverFailureScheduled = false;
    }
  }

  void _handleCoverError() {
    if (_coverFailed || _coverFailureScheduled) return;
    final failedBookId = widget.book.id;
    final failedCoverPath = widget.book.coverImagePath;
    _coverFailureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.book.id != failedBookId ||
          widget.book.coverImagePath != failedCoverPath) {
        return;
      }
      _coverFailureScheduled = false;
      if (_coverFailed) return;
      setState(() => _coverFailed = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final book = widget.book;
    final progress = widget.progress;
    final availability = widget.availability;
    final palette =
        widget.colors ??
        AppTheme.getReaderTheme(
          ReaderThemeMode.system,
          systemBrightness: MediaQuery.platformBrightnessOf(context),
        );
    final isDark = AppOverlayTheme.isDark(palette);
    final isOledBlack = palette.background.computeLuminance() < 0.01;
    final onAccent = AppOverlayTheme.onAccent(palette);

    final progressPercent = computeShelfBookProgress(book, progress);
    final progressPercentLabel = (progressPercent * 100).round().clamp(0, 100);
    final coverPath = book.coverImagePath;
    final showCoverImage = importedResourceExists(coverPath) && !_coverFailed;

    final availabilityLabel = availability.label;
    final availabilityBadgeColor = availability.blocksOpening
        ? const Color(0xFFB04545)
        : const Color(0xFF9A5B13);

    final unitLabel = book.isPdf
        ? '${book.pageCount ?? 0} 页'
        : '${book.chapterCount} 章';
    final wordLabel = book.isPdf
        ? 'PDF 原版'
        : (book.wordCount != null
              ? formatBookWordCount(book.wordCount)
              : null);
    final readTimeLabel = progress != null
        ? formatRelativeReadTime(progress.lastReadDate, now: widget.now)
        : null;
    final statsLine = <String>[
      unitLabel,
      ?wordLabel,
      ?readTimeLabel,
    ].join(' · ');

    final baseSurface = isOledBlack
        ? const Color(0xFF0E0D0C)
        : (isDark
              ? palette.headerBg
              : Color.alphaBlend(
                  Colors.white.withValues(alpha: 0.45),
                  palette.headerBg,
                ));
    final cardSurface = widget.selectionMode && widget.selected
        ? Color.alphaBlend(
            palette.accent.withValues(alpha: isDark ? 0.12 : 0.03),
            baseSurface,
          )
        : baseSurface;
    final borderColor = widget.selectionMode && widget.selected
        ? palette.accent
        : palette.border.withValues(alpha: isDark ? 0.85 : 0.95);
    final formatPillBg = Color.alphaBlend(
      palette.text.withValues(alpha: isDark ? 0.09 : 0.055),
      cardSurface,
    );

    final semanticsLabel = <String>[
      book.title,
      if (book.author.isNotEmpty) '作者 ${book.author}',
      book.format.name.toUpperCase(),
      statsLine,
      if (progress != null) '已读 $progressPercentLabel%' else '未读',
      if (availabilityLabel.isNotEmpty) availabilityLabel,
    ].join('，');

    return Semantics(
      button: true,
      selected: widget.selectionMode ? widget.selected : null,
      label: semanticsLabel,
      hint: widget.onLongPress == null ? null : '长按可管理这本书',
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: ExcludeSemantics(
        child: PressableScale(
          pressedScale: 0.985,
          child: AnimatedScale(
            scale: widget.selectionMode && widget.selected ? 0.985 : 1.0,
            duration: AppMotion.fast,
            curve: AppMotion.controlCurve,
            child: AnimatedContainer(
              duration: AppMotion.fast,
              curve: AppMotion.controlCurve,
              decoration: BoxDecoration(
                color: cardSurface,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(
                  color: borderColor,
                  width: widget.selectionMode && widget.selected ? 1.5 : 0.85,
                ),
              ),
              child: Material(
                type: MaterialType.transparency,
                borderRadius: BorderRadius.circular(AppRadius.md),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () {
                    if (widget.selectionMode) {
                      HapticFeedback.selectionClick();
                    }
                    widget.onTap();
                  },
                  onLongPress: widget.onLongPress,
                  overlayColor: const WidgetStatePropertyAll(
                    Colors.transparent,
                  ),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        _buildCoverThumbnail(
                          context: context,
                          book: book,
                          palette: palette,
                          isDark: isDark,
                          showCoverImage: showCoverImage,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                book.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: palette.text,
                                  height: 1.28,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: formatPillBg,
                                      borderRadius: BorderRadius.circular(5),
                                      border: Border.all(
                                        color: palette.border.withValues(
                                          alpha: 0.75,
                                        ),
                                        width: 0.6,
                                      ),
                                    ),
                                    child: Text(
                                      book.format.name.toUpperCase(),
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                        color: palette.text,
                                        letterSpacing: 0.3,
                                        height: 1.2,
                                      ),
                                    ),
                                  ),
                                  if (availabilityLabel.isNotEmpty)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: availabilityBadgeColor,
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            Icons.warning_amber_rounded,
                                            size: 10,
                                            color: Colors.white,
                                          ),
                                          const SizedBox(width: 2.5),
                                          Flexible(
                                            child: Text(
                                              availabilityLabel,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w700,
                                                color: Colors.white,
                                                height: 1.2,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  if (book.author.trim().isNotEmpty)
                                    Text(
                                      book.author.trim(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: palette.secondary,
                                        height: 1.25,
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 5),
                              Text(
                                statsLine,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: palette.secondary,
                                  height: 1.3,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 7),
                              Row(
                                children: [
                                  Expanded(
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(999),
                                      child: TweenAnimationBuilder<double>(
                                        tween: Tween<double>(
                                          end: progressPercent,
                                        ),
                                        duration: AppMotion.slow,
                                        curve: AppMotion.controlCurve,
                                        builder: (context, value, _) =>
                                            LinearProgressIndicator(
                                              value: value,
                                              minHeight: 3.5,
                                              backgroundColor: palette.border
                                                  .withValues(alpha: 0.85),
                                              valueColor:
                                                  AlwaysStoppedAnimation<Color>(
                                                    palette.accent,
                                                  ),
                                            ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    progress != null
                                        ? '$progressPercentLabel%'
                                        : '未读',
                                    maxLines: 1,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: progress != null
                                          ? palette.accent
                                          : palette.secondary,
                                      height: 1.15,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        if (widget.selectionMode) ...[
                          const SizedBox(width: 10),
                          AnimatedCheckBadge(
                            checked: widget.selected,
                            activeColor: palette.accent,
                            checkColor: onAccent,
                            uncheckedFill: isDark
                                ? Colors.white.withValues(alpha: 0.08)
                                : Colors.black.withValues(alpha: 0.06),
                            uncheckedBorderColor: palette.border,
                            size: 22,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCoverThumbnail({
    required BuildContext context,
    required Book book,
    required ReaderThemeColors palette,
    required bool isDark,
    required bool showCoverImage,
  }) {
    final fallbackBg = isDark ? const Color(0xFF282421) : AppTheme.surfaceWarm;
    Widget buildEditorialFace() => EditorialBookCover(
      title: book.title,
      author: book.author,
      formatLabel: book.format.name.toUpperCase(),
      colors: palette,
      compact: true,
      borderRadius: AppRadius.sm,
    );

    return RepaintBoundary(
      key: widget.coverKey,
      child: Container(
        width: BookListTile.coverWidth,
        height: BookListTile.coverHeight,
        decoration: BoxDecoration(
          color: fallbackBg,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: Border.all(color: palette.border, width: 0.85),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.07),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: showCoverImage
            ? Image.file(
                File(book.coverImagePath!),
                fit: BoxFit.cover,
                cacheWidth: (108 * MediaQuery.devicePixelRatioOf(context))
                    .round()
                    .clamp(108, 360),
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) {
                  _handleCoverError();
                  return buildEditorialFace();
                },
              )
            : buildEditorialFace(),
      ),
    );
  }
}
