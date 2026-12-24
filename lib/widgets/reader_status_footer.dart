import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/reader_ergonomics_service.dart';
import '../theme/app_motion.dart';
import '../theme/app_overlay_theme.dart';
import '../theme/app_theme.dart';

/// Whisper-quiet bottom micro-HUD rendered during immersive reading.
///
/// Displays subtle chapter/page progress on the left, a minute-aligned `HH:mm`
/// clock plus custom-painted mini battery indicator on the right, and an
/// optional ultra-delicate `1.5dp` translucent accent reading-progress hairline
/// along the very bottom edge, respecting horizontal safe areas, tabular
/// numerals, all 6 concrete reader themes, and 1.0x/1.5x text scale without
/// overflow.
class ReaderStatusFooter extends StatefulWidget {
  const ReaderStatusFooter({
    super.key,
    required this.colors,
    this.progressText,
    this.chapterTitle,
    this.progressFraction,
    this.bookProgressFraction,
    this.currentPage,
    this.totalPages,
    this.batteryLevel,
    this.isCharging = false,
    this.batteryPollInterval = const Duration(minutes: 2),
    this.fetchBatteryStatus,
    this.clock,
    this.horizontalPadding = 16.0,
  });

  final ReaderThemeColors colors;

  /// Explicit formatted left indicator (e.g. `'第 12/38 页 · 31%'` or `'31%'`).
  /// When omitted, formatted automatically from [currentPage], [totalPages],
  /// [progressFraction], and [chapterTitle].
  final String? progressText;
  final String? chapterTitle;
  final double? progressFraction;

  /// Optional overall book progress (`0.0..1.0`). When provided, paints an
  /// ultra-delicate `1.5dp` translucent accent hairline along the bottom edge.
  final double? bookProgressFraction;
  final int? currentPage;
  final int? totalPages;

  /// Optional externally supplied battery percentage (`0..100`). When `null`,
  /// the widget queries [fetchBatteryStatus] or [ReaderErgonomicsService].
  final int? batteryLevel;
  final bool isCharging;
  final Duration batteryPollInterval;
  final Future<BatteryStatus> Function()? fetchBatteryStatus;
  final DateTime Function()? clock;
  final double horizontalPadding;

  /// Formats [time] as zero-padded `HH:mm`.
  static String formatClock(DateTime time) {
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  /// Resolves the concise left-side progress string from supplied fields.
  static String formatProgressLabel({
    String? progressText,
    String? chapterTitle,
    double? progressFraction,
    int? currentPage,
    int? totalPages,
  }) {
    final explicit = progressText?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;

    final pct = progressFraction != null && progressFraction.isFinite
        ? '${(progressFraction.clamp(0.0, 1.0) * 100).round()}%'
        : null;

    if (currentPage != null && totalPages != null && totalPages > 0) {
      final safePage = currentPage.clamp(1, totalPages);
      final pageLabel = '第 $safePage/$totalPages 页';
      return pct != null ? '$pageLabel · $pct' : pageLabel;
    }

    final cleanTitle = chapterTitle?.trim();
    if (cleanTitle != null && cleanTitle.isNotEmpty && pct != null) {
      return '$cleanTitle · $pct';
    }
    if (pct != null) return pct;
    return cleanTitle ?? '';
  }

  @override
  State<ReaderStatusFooter> createState() => _ReaderStatusFooterState();
}

class _ReaderStatusFooterState extends State<ReaderStatusFooter> {
  Timer? _minuteTimer;
  Timer? _batteryTimer;
  late DateTime _currentTime;
  int? _polledBatteryLevel;
  bool _polledCharging = false;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _currentTime = _now();
    _scheduleNextMinuteTick();
    if (widget.batteryLevel == null) {
      _startBatteryPolling();
    }
  }

  @override
  void didUpdateWidget(covariant ReaderStatusFooter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clock != widget.clock) {
      _currentTime = _now();
      _scheduleNextMinuteTick();
    }
    if (oldWidget.batteryLevel != widget.batteryLevel ||
        oldWidget.batteryPollInterval != widget.batteryPollInterval ||
        oldWidget.fetchBatteryStatus != widget.fetchBatteryStatus) {
      if (widget.batteryLevel != null) {
        _batteryTimer?.cancel();
        _batteryTimer = null;
      } else {
        _startBatteryPolling();
      }
    }
  }

  void _scheduleNextMinuteTick() {
    _minuteTimer?.cancel();
    final now = _now();
    final remainingMs =
        (60 - now.second) * 1000 - now.millisecond + 50;
    _minuteTimer = Timer(
      Duration(milliseconds: remainingMs.clamp(250, 60500)),
      () {
        if (!mounted) return;
        setState(() => _currentTime = _now());
        _scheduleNextMinuteTick();
      },
    );
  }

  void _startBatteryPolling() {
    _batteryTimer?.cancel();
    unawaited(_refreshBattery());
    if (widget.batteryPollInterval > Duration.zero) {
      _batteryTimer = Timer.periodic(
        widget.batteryPollInterval,
        (_) => unawaited(_refreshBattery()),
      );
    }
  }

  Future<void> _refreshBattery() async {
    final fetcher =
        widget.fetchBatteryStatus ?? ReaderErgonomicsService.getBatteryStatus;
    try {
      final status = await fetcher();
      if (!mounted || widget.batteryLevel != null) return;
      final clampedLevel = status.level.clamp(0, 100);
      if (_polledBatteryLevel != clampedLevel ||
          _polledCharging != status.charging) {
        setState(() {
          _polledBatteryLevel = clampedLevel;
          _polledCharging = status.charging;
        });
      }
    } on Object {
      // Keep previous reading silently if local battery info is unavailable.
    }
  }

  @override
  void dispose() {
    _minuteTimer?.cancel();
    _minuteTimer = null;
    _batteryTimer?.cancel();
    _batteryTimer = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final isDark = AppOverlayTheme.isDark(colors);
    final isBlack = colors.background.computeLuminance() < 0.01;
    final reduced = MediaQuery.disableAnimationsOf(context);
    // Calibrated subtle ink that stays quiet at 10.5sp while retaining >= 4.5:1
    // WCAG AA readability across all 6 themes and preventing OLED bloom.
    final inkAlpha = isBlack ? 0.82 : (isDark ? 0.86 : 0.92);
    final inkColor = colors.secondary.withValues(alpha: inkAlpha);

    final safePadding = MediaQuery.paddingOf(context);
    final leftPad = math.max(widget.horizontalPadding, safePadding.left);
    final rightPad = math.max(widget.horizontalPadding, safePadding.right);

    final leftLabel = ReaderStatusFooter.formatProgressLabel(
      progressText: widget.progressText,
      chapterTitle: widget.chapterTitle,
      progressFraction: widget.progressFraction,
      currentPage: widget.currentPage,
      totalPages: widget.totalPages,
    );
    final timeLabel = ReaderStatusFooter.formatClock(_currentTime);
    final effectiveBattery = (widget.batteryLevel ?? _polledBatteryLevel)
        ?.clamp(0, 100);
    final effectiveCharging = widget.batteryLevel != null
        ? widget.isCharging
        : _polledCharging;
    final lowBattery =
        effectiveBattery != null &&
        effectiveBattery <= 15 &&
        !effectiveCharging;
    final batteryColor = lowBattery
        ? AppOverlayTheme.danger(colors).withValues(alpha: 0.92)
        : inkColor;
    final rawBookFraction = widget.bookProgressFraction;
    final double? hairlineFraction =
        rawBookFraction != null && rawBookFraction.isFinite
        ? rawBookFraction.clamp(0.0, 1.0).toDouble()
        : null;

    final labelStyle = TextStyle(
      fontSize: 10.5,
      height: 1.18,
      fontWeight: FontWeight.w500,
      letterSpacing: 0.12,
      color: inkColor,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return IgnorePointer(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                leftPad,
                2.5,
                rightPad,
                hairlineFraction != null ? 2.5 : 3.0,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      leftLabel,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: labelStyle,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    flex: 0,
                    child: Semantics(
                      label: effectiveBattery != null
                          ? '时间 $timeLabel，电量 $effectiveBattery%${effectiveCharging ? '，充电中' : ''}'
                          : '时间 $timeLabel',
                      excludeSemantics: true,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Text(
                            timeLabel,
                            maxLines: 1,
                            softWrap: false,
                            style: labelStyle,
                          ),
                          if (effectiveBattery != null) ...[
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 19,
                              height: 10,
                              child: CustomPaint(
                                painter: _MiniBatteryPainter(
                                  level: effectiveBattery,
                                  charging: effectiveCharging,
                                  strokeColor: batteryColor,
                                  fillColor: batteryColor,
                                  boltColor: inkColor,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4.5),
                            Text(
                              '$effectiveBattery%',
                              maxLines: 1,
                              softWrap: false,
                              style: labelStyle.copyWith(color: batteryColor),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (hairlineFraction != null)
              Padding(
                padding: EdgeInsets.fromLTRB(leftPad, 0, rightPad, 1.0),
                child: SizedBox(
                  key: const ValueKey<String>(
                    'reader-status-footer-progress-hairline',
                  ),
                  height: 1.5,
                  width: double.infinity,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.border.withValues(
                        alpha: isBlack ? 0.28 : (isDark ? 0.30 : 0.42),
                      ),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: AnimatedFractionallySizedBox(
                        duration: reduced ? Duration.zero : AppMotion.control,
                        curve: AppMotion.controlCurve,
                        widthFactor: hairlineFraction,
                        heightFactor: 1.0,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.accent.withValues(
                              alpha: isBlack ? 0.56 : (isDark ? 0.50 : 0.46),
                            ),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MiniBatteryPainter extends CustomPainter {
  const _MiniBatteryPainter({
    required this.level,
    required this.charging,
    required this.strokeColor,
    required this.fillColor,
    required this.boltColor,
  });

  final int level;
  final bool charging;
  final Color strokeColor;
  final Color fillColor;
  final Color boltColor;

  @override
  void paint(Canvas canvas, Size size) {
    final capWidth = 1.6;
    final capGap = 0.9;
    final bodyWidth = math.max(4.0, size.width - capWidth - capGap);
    final bodyRect = Rect.fromLTWH(0.5, 0.5, bodyWidth - 1.0, size.height - 1.0);
    final bodyRRect = RRect.fromRectAndRadius(
      bodyRect,
      const Radius.circular(2.0),
    );

    final outlinePaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawRRect(bodyRRect, outlinePaint);

    // Positive battery terminal cap on the right.
    final capHeight = size.height * 0.44;
    final capTop = (size.height - capHeight) / 2;
    final capRect = RRect.fromRectAndCorners(
      Rect.fromLTWH(bodyWidth + capGap, capTop, capWidth, capHeight),
      topRight: const Radius.circular(1.0),
      bottomRight: const Radius.circular(1.0),
    );
    canvas.drawRRect(
      capRect,
      Paint()
        ..color = strokeColor
        ..style = PaintingStyle.fill,
    );

    // Proportional battery charge fill.
    final fraction = (level / 100.0).clamp(0.0, 1.0);
    final innerLeft = bodyRect.left + 1.5;
    final innerTop = bodyRect.top + 1.5;
    final innerMaxWidth = math.max(0.0, bodyRect.width - 3.0);
    final innerHeight = math.max(0.0, bodyRect.height - 3.0);
    if (fraction > 0 && innerMaxWidth > 0 && innerHeight > 0) {
      final fillWidth = math.max(1.2, innerMaxWidth * fraction);
      final fillPaint = Paint()
        ..color = charging
            ? fillColor.withValues(alpha: fillColor.a * 0.36)
            : fillColor
        ..style = PaintingStyle.fill;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(innerLeft, innerTop, fillWidth, innerHeight),
          const Radius.circular(1.0),
        ),
        fillPaint,
      );
    }

    // Crisp vector charging bolt centered inside the battery outline.
    if (charging) {
      final cx = bodyRect.center.dx;
      final cy = bodyRect.center.dy;
      final bolt = Path()
        ..moveTo(cx + 0.8, cy - 3.1)
        ..lineTo(cx - 2.0, cy + 0.3)
        ..lineTo(cx - 0.1, cy + 0.3)
        ..lineTo(cx - 0.8, cy + 3.1)
        ..lineTo(cx + 2.0, cy - 0.3)
        ..lineTo(cx + 0.1, cy - 0.3)
        ..close();
      canvas.drawPath(
        bolt,
        Paint()
          ..color = boltColor
          ..style = PaintingStyle.fill,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MiniBatteryPainter oldDelegate) =>
      oldDelegate.level != level ||
      oldDelegate.charging != charging ||
      oldDelegate.strokeColor != strokeColor ||
      oldDelegate.fillColor != fillColor ||
      oldDelegate.boltColor != boltColor;
}
