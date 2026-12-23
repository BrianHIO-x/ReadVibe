import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/book.dart';
import '../models/reader_settings.dart';
import '../services/resource_presence.dart';
import '../theme/app_motion.dart';
import '../theme/app_overlay_theme.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import 'pressable_scale.dart';

/// Editorial, single-glance "继续阅读" hero resume card for the top of the
/// bookshelf.
class ShelfContinueCard extends StatefulWidget {
  const ShelfContinueCard({
    super.key,
    required this.book,
    this.progress,
    required this.colors,
    required this.onResume,
    this.onDismiss,
    this.chapterTitle,
    this.todayReadingMinutes,
    this.margin = const EdgeInsets.fromLTRB(
      AppSpacing.lg,
      AppSpacing.xs,
      AppSpacing.lg,
      AppSpacing.sm,
    ),
  });

  final Book book;
  final ReadingProgress? progress;
  final ReaderThemeColors colors;
  final VoidCallback onResume;

  /// Optional callback to hide/dismiss the resume card from the shelf.
  final VoidCallback? onDismiss;

  /// Optional current chapter title for text books (falls back to `第 N 章`).
  final String? chapterTitle;

  /// Optional today's reading duration in minutes shown as a quiet badge.
  final int? todayReadingMinutes;

  final EdgeInsetsGeometry margin;

  @override
  State<ShelfContinueCard> createState() => _ShelfContinueCardState();
}

class _ShelfContinueCardState extends State<ShelfContinueCard> {
  bool _coverFailed = false;
  bool _coverFailureScheduled = false;

  @override
  void didUpdateWidget(covariant ShelfContinueCard oldWidget) {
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
    final colors = widget.colors;
    final isDark = AppOverlayTheme.isDark(colors);
    final isOledBlack = colors.background.computeLuminance() < 0.01;

    final totalUnits = book.isPdf ? (book.pageCount ?? 0) : book.chapterCount;
    final currentUnit = totalUnits > 0
        ? (progress?.chapterIndex ?? 0).clamp(0, totalUnits - 1)
        : 0;
    final localProgress =
        progress?.chapterProgress[currentUnit] ??
        progress?.scrollProgress ??
        0.0;
    final progressPercent = book.isPdf
        ? (progress?.scrollProgress ??
                  (totalUnits > 1 ? currentUnit / (totalUnits - 1) : 0.0))
              .clamp(0.0, 1.0)
              .toDouble()
        : totalUnits > 0
        ? ((currentUnit + localProgress.clamp(0.0, 1.0)) / totalUnits)
              .clamp(0.0, 1.0)
              .toDouble()
        : 0.0;
    final percentLabel = (progressPercent * 100).round().clamp(0, 100);
    final metaLine = _buildMetaLine(
      book: book,
      totalUnits: totalUnits,
      currentUnit: currentUnit,
      percentLabel: percentLabel,
    );

    final todayMins = (widget.todayReadingMinutes ?? 0);
    final cardSurface = isOledBlack
        ? const Color(0xFF121110)
        : Color.alphaBlend(
            colors.accent.withValues(alpha: isDark ? 0.08 : 0.04),
            colors.headerBg,
          );
    final cardBorder = isOledBlack
        ? colors.border
        : colors.border.withValues(alpha: isDark ? 0.85 : 0.95);
    final shadowColor = isDark
        ? Colors.black.withValues(alpha: 0.28)
        : colors.text.withValues(alpha: 0.06);

    final coverPath = book.coverImagePath;
    final showCoverImage = importedResourceExists(coverPath) && !_coverFailed;

    return Padding(
      padding: widget.margin,
      child: Semantics(
        container: true,
        label: '继续阅读 ${book.title}，$metaLine',
        child: PressableScale(
          pressedScale: 0.985,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: cardSurface,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: cardBorder),
              boxShadow: [
                BoxShadow(
                  color: shadowColor,
                  blurRadius: 12,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Material(
              type: MaterialType.transparency,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  widget.onResume();
                },
                borderRadius: BorderRadius.circular(AppRadius.lg),
                overlayColor: const WidgetStatePropertyAll(Colors.transparent),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 11, 12, 13),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // ── Eyebrow Row ──
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        color: colors.accent,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '继续阅读',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: colors.accent,
                                        letterSpacing: 0.3,
                                        height: 1.2,
                                      ),
                                    ),
                                  ],
                                ),
                                if (todayMins > 0)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Color.alphaBlend(
                                        colors.accent.withValues(
                                          alpha: isDark ? 0.18 : 0.10,
                                        ),
                                        cardSurface,
                                      ),
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.pill,
                                      ),
                                    ),
                                    child: Text(
                                      '今日 ${_formatTodayMinutes(todayMins)}',
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: colors.accent,
                                        height: 1.2,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (widget.onDismiss != null)
                            Tooltip(
                              message: '隐藏继续阅读卡片',
                              child: Semantics(
                                button: true,
                                label: '隐藏继续阅读卡片',
                                child: InkWell(
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    widget.onDismiss!();
                                  },
                                  customBorder: const CircleBorder(),
                                  overlayColor: const WidgetStatePropertyAll(
                                    Colors.transparent,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(4),
                                    child: Icon(
                                      Icons.close_rounded,
                                      size: 16,
                                      color: colors.secondary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 9),

                      // ── Cover + Book Meta + Action Row ──
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          _buildMiniCover(
                            context: context,
                            book: book,
                            colors: colors,
                            isDark: isDark,
                            showCoverImage: showCoverImage,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  book.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: colors.text,
                                    height: 1.28,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  metaLine,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.secondary,
                                    height: 1.3,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 9),
                                Row(
                                  children: [
                                    Expanded(
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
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
                                                backgroundColor: colors.border
                                                    .withValues(alpha: 0.8),
                                                valueColor:
                                                    AlwaysStoppedAnimation<
                                                      Color
                                                    >(colors.accent),
                                              ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    _ResumePillButton(
                                      colors: colors,
                                      onTap: widget.onResume,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMiniCover({
    required BuildContext context,
    required Book book,
    required ReaderThemeColors colors,
    required bool isDark,
    required bool showCoverImage,
  }) {
    final coverBg = isDark ? const Color(0xFF282421) : AppTheme.surfaceWarm;
    final spineTint = isDark
        ? Colors.black.withValues(alpha: 0.20)
        : Colors.black.withValues(alpha: 0.06);

    return Container(
      width: 50,
      height: 70,
      decoration: BoxDecoration(
        color: coverBg,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: colors.border, width: 0.85),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.07),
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
              cacheWidth: (100 * MediaQuery.devicePixelRatioOf(context))
                  .round()
                  .clamp(100, 320),
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, _, _) {
                _handleCoverError();
                return _buildTypographyCoverFace(book, colors, spineTint);
              },
            )
          : _buildTypographyCoverFace(book, colors, spineTint),
    );
  }

  Widget _buildTypographyCoverFace(
    Book book,
    ReaderThemeColors colors,
    Color spineTint,
  ) {
    return MediaQuery.withNoTextScaling(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 5,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [spineTint, Colors.transparent],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(7, 6, 5, 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 14,
                  height: 2,
                  decoration: BoxDecoration(
                    color: colors.accent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(height: 5),
                Expanded(
                  child: Text(
                    book.title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Georgia',
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                      color: colors.text,
                      height: 1.2,
                    ),
                  ),
                ),
                Text(
                  book.format.name.toUpperCase(),
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 7.5,
                    fontWeight: FontWeight.w700,
                    color: colors.secondary,
                    letterSpacing: 0.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _buildMetaLine({
    required Book book,
    required int totalUnits,
    required int currentUnit,
    required int percentLabel,
  }) {
    if (book.isPdf) {
      if (totalUnits > 0) {
        return '第 ${currentUnit + 1} / $totalUnits 页 · 已读 $percentLabel%';
      }
      return '第 ${currentUnit + 1} 页';
    }
    final customChapter = widget.chapterTitle?.trim();
    if (customChapter != null && customChapter.isNotEmpty) {
      return '$customChapter · 已读 $percentLabel%';
    }
    if (totalUnits > 0) {
      return '第 ${currentUnit + 1} 章 · 已读 $percentLabel%';
    }
    return '已读 $percentLabel%';
  }

  static String _formatTodayMinutes(int minutes) {
    if (minutes < 60) return '$minutes 分钟';
    if (minutes % 60 == 0) return '${minutes ~/ 60} 小时';
    return '${(minutes / 60.0).toStringAsFixed(1)} 小时';
  }
}

class _ResumePillButton extends StatelessWidget {
  const _ResumePillButton({required this.colors, required this.onTap});

  final ReaderThemeColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = AppOverlayTheme.onAccent(colors);
    return Semantics(
      button: true,
      label: '继续阅读',
      child: PressableScale(
        pressedScale: 0.92,
        child: Material(
          color: colors.accent,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5.5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.play_arrow_rounded, size: 15, color: fg),
                  const SizedBox(width: 2),
                  Text(
                    '继续',
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: fg,
                      height: 1.15,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
