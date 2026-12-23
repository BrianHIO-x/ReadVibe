import 'dart:async';

import 'package:flutter/material.dart';

import '../models/reader_settings.dart';
import '../repositories/reader_repositories.dart';
import '../services/system_text_action_service.dart';
import '../theme/app_motion.dart';
import '../theme/app_overlay_theme.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import 'app_micro_interactions.dart';
import 'app_sheet.dart';
import 'app_switch.dart';
import 'app_toast.dart';
import 'font_settings_section.dart';

class GlobalSettingsSheet extends StatelessWidget {
  final ReaderSettings settings;
  final ReaderThemeColors colors;
  final ValueChanged<ReaderSettings> onChange;
  final Future<void> Function() onImportFont;
  final Future<void> Function() onCheckUpdate;
  final Future<StorageUsageReport> Function() onMeasureStorage;
  final Future<int> Function() onClearCaches;
  final String applicationVersion;
  final bool privateShelfConfigured;
  final bool privateShelfOpen;

  /// Sets up, enters or locks the private shelf, depending on its state.
  final VoidCallback onPrivateShelf;
  final VoidCallback onPrivateShelfSettings;
  final VoidCallback? onOpenBackup;
  final VoidCallback? onOpenNotes;

  /// Optional local reading habit summary displayed in the quiet top card.
  final int? todayReadingMinutes;
  final int? readingStreakDays;
  final int? totalReadingMinutes;

  const GlobalSettingsSheet({
    super.key,
    required this.settings,
    required this.colors,
    required this.onChange,
    required this.onImportFont,
    required this.onCheckUpdate,
    required this.onMeasureStorage,
    required this.onClearCaches,
    required this.applicationVersion,
    required this.privateShelfConfigured,
    required this.privateShelfOpen,
    required this.onPrivateShelf,
    required this.onPrivateShelfSettings,
    this.onOpenBackup,
    this.onOpenNotes,
    this.todayReadingMinutes,
    this.readingStreakDays,
    this.totalReadingMinutes,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = AppOverlayTheme.isDark(colors);
    return Material(
      color: colors.headerBg,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.horizontal(
          right: Radius.circular(AppRadius.pill),
        ),
        side: BorderSide(
          color: isDark
              ? Colors.white.withValues(alpha: 0.10)
              : colors.border.withValues(alpha: 0.45),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      // The trailing gap lives on the scroll view instead of the panel, so the
      // list keeps running underneath the gesture bar.
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.xl,
          MediaQuery.viewPaddingOf(context).top + AppSpacing.xl,
          AppSpacing.xl,
          0,
        ),
        child: SafeArea(
          top: false,
          right: false,
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '设置',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: colors.text,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close, color: colors.secondary),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Divider(height: 1, color: colors.border),
              Expanded(
                child: AppScrollEdgeFade(
                  color: colors.headerBg,
                  fadeTop: true,
                  fadeBottom: true,
                  topHeight: 16,
                  bottomHeight: 16,
                  child: SingleChildScrollView(
                    padding: EdgeInsets.only(
                      top: AppSpacing.md,
                      bottom:
                          AppSpacing.xl + MediaQuery.paddingOf(context).bottom,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _ReadingTimeSummaryCard(
                          colors: colors,
                          todayMinutes: todayReadingMinutes ?? 0,
                          streakDays: readingStreakDays ?? 0,
                          totalMinutes: totalReadingMinutes ?? 0,
                        ),
                        const SizedBox(height: AppSpacing.xl),

                        // ── 阅读体验 ──
                        _sectionTitle('阅读体验'),
                        const SizedBox(height: AppSpacing.sm),
                        _groupedSurface(
                          isDark: isDark,
                          children: [
                            AppSwitchTile(
                              colors: colors,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              title: Text(
                                '书架顶部“继续阅读”卡片',
                                style: TextStyle(
                                  color: colors.text,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                '在书架顶部一键回到最近读过的书',
                                style: TextStyle(
                                  color: colors.secondary,
                                  fontSize: 12,
                                  height: 1.35,
                                ),
                              ),
                              value: settings.showContinueReadingCard,
                              onChanged: (enabled) => onChange(
                                settings.copyWith(
                                  showContinueReadingCard: enabled,
                                ),
                              ),
                            ),
                            Divider(
                              height: 1,
                              color: colors.border.withValues(alpha: 0.7),
                            ),
                            AppSwitchTile(
                              colors: colors,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              title: Text(
                                '启动时恢复上次阅读',
                                style: TextStyle(
                                  color: colors.text,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                '打开应用自动回到上次阅读页（隐私书需验证）',
                                style: TextStyle(
                                  color: colors.secondary,
                                  fontSize: 12,
                                  height: 1.35,
                                ),
                              ),
                              value: settings.autoResumeLastRead,
                              onChanged: (enabled) => onChange(
                                settings.copyWith(autoResumeLastRead: enabled),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xl),

                        // ── 全局字体 ──
                        FontSettingsSection(
                          settings: settings,
                          colors: colors,
                          onChange: onChange,
                          onImportFont: onImportFont,
                          prominentHeader: true,
                        ),
                        const SizedBox(height: AppSpacing.xs + 2),
                        _sectionHint('应用于所有书籍的默认阅读字体。'),
                        const SizedBox(height: AppSpacing.xl),

                        // ── 隐私书架 ──
                        _sectionTitle('隐私书架'),
                        const SizedBox(height: AppSpacing.xs),
                        _sectionHint(
                          !privateShelfConfigured
                              ? '设 6 位数字密码，独立保管私密书籍。'
                              : privateShelfOpen
                              ? '离开应用后隐私书架会自动上锁。'
                              : '进入前需验证密码或已启用的生物识别。',
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            OutlinedButton.icon(
                              onPressed: onPrivateShelf,
                              icon: Icon(
                                privateShelfOpen
                                    ? Icons.lock_rounded
                                    : Icons.lock_outline_rounded,
                                size: 18,
                              ),
                              label: Text(
                                !privateShelfConfigured
                                    ? '设置隐私书架'
                                    : privateShelfOpen
                                    ? '锁上隐私书架'
                                    : '进入隐私书架',
                              ),
                            ),
                            if (privateShelfConfigured)
                              TextButton(
                                onPressed: onPrivateShelfSettings,
                                child: const Text('验证方式与密码'),
                              ),
                          ],
                        ),

                        if (onOpenNotes != null) ...[
                          const SizedBox(height: AppSpacing.xl),
                          _sectionTitle('阅读笔记'),
                          const SizedBox(height: AppSpacing.xs),
                          _sectionHint(
                            privateShelfOpen
                                ? '集中查看隐私书架内的划线与批注。'
                                : '集中查看划线、想法与金句卡片。',
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          OutlinedButton.icon(
                            onPressed: onOpenNotes,
                            icon: const Icon(
                              Icons.sticky_note_2_outlined,
                              size: 18,
                            ),
                            label: Text(
                              privateShelfOpen ? '打开隐私笔记本' : '打开读书笔记',
                            ),
                          ),
                        ],

                        if (onOpenBackup != null) ...[
                          const SizedBox(height: AppSpacing.xl),
                          _sectionTitle('数据安全与备份'),
                          const SizedBox(height: AppSpacing.xs),
                          _sectionHint('绑定守护目录自动同步，或导出便携 .zip。'),
                          const SizedBox(height: AppSpacing.sm),
                          OutlinedButton.icon(
                            onPressed: onOpenBackup,
                            icon: const Icon(
                              Icons.verified_user_outlined,
                              size: 18,
                            ),
                            label: const Text('数据安全与备份'),
                          ),
                        ],

                        const SizedBox(height: AppSpacing.xl),
                        StorageUsageSection(
                          colors: colors,
                          onMeasure: onMeasureStorage,
                          onClearCaches: onClearCaches,
                        ),

                        const SizedBox(height: AppSpacing.xl),
                        _sectionTitle('外部应用'),
                        const SizedBox(height: AppSpacing.xs),
                        _sectionHint('重置翻译与搜索记住的默认应用。'),
                        const SizedBox(height: AppSpacing.sm),
                        OutlinedButton.icon(
                          onPressed: () async {
                            await SystemTextActionService.clearDefaults();
                            if (!context.mounted) return;
                            AppToast.success(
                              context,
                              '已清除翻译和搜索的默认应用',
                              colors: colors,
                            );
                          },
                          icon: const Icon(Icons.restart_alt_rounded, size: 18),
                          label: const Text('重新选择默认应用'),
                        ),

                        const SizedBox(height: AppSpacing.xl),
                        _sectionTitle('应用更新'),
                        const SizedBox(height: AppSpacing.sm),
                        AppSwitchTile(
                          colors: colors,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 4,
                          ),
                          title: Text(
                            '自动检查更新',
                            style: TextStyle(
                              color: colors.text,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            '默认关闭；发现新版本需手动确认下载',
                            style: TextStyle(
                              color: colors.secondary,
                              fontSize: 12,
                              height: 1.35,
                            ),
                          ),
                          value: settings.automaticUpdateChecks,
                          onChanged: (enabled) => onChange(
                            settings.copyWith(automaticUpdateChecks: enabled),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        OutlinedButton.icon(
                          onPressed: onCheckUpdate,
                          icon: const Icon(
                            Icons.system_update_alt_rounded,
                            size: 18,
                          ),
                          label: const Text('检查更新'),
                        ),

                        const SizedBox(height: AppSpacing.xl),
                        Row(
                          children: [
                            Expanded(child: _sectionTitle('关于')),
                            if (applicationVersion.trim().isNotEmpty)
                              Text(
                                'v$applicationVersion',
                                style: TextStyle(
                                  color: colors.secondary,
                                  fontSize: 12,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        OutlinedButton.icon(
                          onPressed: () => showLicensePage(
                            context: context,
                            applicationName: 'ReadVibe',
                            applicationVersion: applicationVersion,
                            applicationLegalese: '本地离线阅读器',
                          ),
                          icon: const Icon(Icons.balance_outlined, size: 18),
                          label: const Text('开源许可'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) => Text(
    text,
    style: TextStyle(
      color: colors.text,
      fontSize: 15,
      fontWeight: FontWeight.w700,
    ),
  );

  Widget _sectionHint(String text) => Text(
    text,
    style: TextStyle(
      color: colors.secondary,
      fontSize: 12,
      height: 1.4,
    ),
  );

  Widget _groupedSurface({
    required bool isDark,
    required List<Widget> children,
  }) => DecoratedBox(
    decoration: BoxDecoration(
      color: Color.alphaBlend(
        colors.text.withValues(alpha: isDark ? 0.04 : 0.025),
        colors.headerBg,
      ),
      borderRadius: BorderRadius.circular(AppRadius.md),
      border: Border.all(color: colors.border.withValues(alpha: 0.8)),
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Column(mainAxisSize: MainAxisSize.min, children: children),
    ),
  );
}

class _ReadingTimeSummaryCard extends StatelessWidget {
  const _ReadingTimeSummaryCard({
    required this.colors,
    required this.todayMinutes,
    required this.streakDays,
    required this.totalMinutes,
  });

  final ReaderThemeColors colors;
  final int todayMinutes;
  final int streakDays;
  final int totalMinutes;

  @override
  Widget build(BuildContext context) {
    final isDark = AppOverlayTheme.isDark(colors);
    final safeToday = todayMinutes < 0 ? 0 : todayMinutes;
    final safeStreak = streakDays < 0 ? 0 : streakDays;
    final safeTotal = totalMinutes < 0 ? 0 : totalMinutes;
    final hasAny = safeToday > 0 || safeStreak > 0 || safeTotal > 0;

    final cardFill = Color.alphaBlend(
      colors.accent.withValues(alpha: isDark ? 0.10 : 0.055),
      colors.headerBg,
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: cardFill,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(
          color: colors.accent.withValues(alpha: isDark ? 0.24 : 0.18),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.auto_stories_outlined,
                size: 16,
                color: colors.accent,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '阅读时光',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: colors.text,
                  ),
                ),
              ),
              if (safeStreak > 0)
                Text(
                  '已坚持 $safeStreak 天',
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: colors.accent,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (!hasAny)
            Text(
              '开始今天的第一页',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                color: colors.secondary,
              ),
            )
          else
            Wrap(
              spacing: AppSpacing.lg,
              runSpacing: AppSpacing.sm,
              children: [
                _metric('今日', _formatReadingDuration(safeToday)),
                _metric('连续', '$safeStreak 天'),
                _metric('累计', _formatReadingDuration(safeTotal)),
              ],
            ),
        ],
      ),
    );
  }

  Widget _metric(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: colors.secondary,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: colors.text,
            height: 1.2,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  static String _formatReadingDuration(int minutes) {
    if (minutes <= 0) return '0 分钟';
    if (minutes < 60) return '$minutes 分钟';
    final hours = minutes / 60.0;
    if (minutes % 60 == 0) return '${minutes ~/ 60} 小时';
    return '${hours.toStringAsFixed(1)} 小时';
  }
}

/// Shows a calm single-line storage summary with an optional expandable detail
/// breakdown and safe one-tap cache cleanup.
class StorageUsageSection extends StatefulWidget {
  const StorageUsageSection({
    super.key,
    required this.colors,
    required this.onMeasure,
    required this.onClearCaches,
  });

  final ReaderThemeColors colors;
  final Future<StorageUsageReport> Function() onMeasure;
  final Future<int> Function() onClearCaches;

  @override
  State<StorageUsageSection> createState() => _StorageUsageSectionState();
}

class _StorageUsageSectionState extends State<StorageUsageSection> {
  StorageUsageReport? _report;
  bool _measuring = true;
  bool _clearing = false;
  bool _failed = false;
  bool _showDetails = false;

  @override
  void initState() {
    super.initState();
    unawaited(_measure());
  }

  Future<void> _measure() async {
    if (mounted) setState(() => _measuring = true);
    try {
      final report = await widget.onMeasure();
      if (!mounted) return;
      setState(() {
        _report = report;
        _failed = false;
      });
    } on Object catch (error, stack) {
      debugPrint('Failed to measure storage usage: $error');
      debugPrintStack(stackTrace: stack);
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _measuring = false);
    }
  }

  Future<void> _clear() async {
    if (_clearing) return;
    setState(() => _clearing = true);
    var freed = 0;
    var failed = false;
    try {
      freed = await widget.onClearCaches();
    } on Object catch (error, stack) {
      failed = true;
      debugPrint('Failed to clear caches: $error');
      debugPrintStack(stackTrace: stack);
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
    if (!mounted) return;
    if (failed) {
      AppToast.error(context, '清理缓存失败，请稍后重试', colors: widget.colors);
    } else if (freed > 0) {
      AppToast.success(
        context,
        '已释放 ${formatStorageBytes(freed)} 缓存',
        colors: widget.colors,
      );
    } else {
      AppToast.info(context, '没有可清理的缓存', colors: widget.colors);
    }
    await _measure();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final report = _report;
    final isDark = AppOverlayTheme.isDark(colors);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '存储空间',
          style: TextStyle(
            color: colors.text,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Color.alphaBlend(
              colors.text.withValues(alpha: isDark ? 0.04 : 0.025),
              colors.headerBg,
            ),
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: colors.border.withValues(alpha: 0.8)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (report == null)
                Text(
                  _failed ? '无法统计占用，请稍后重试' : '正在统计占用…',
                  style: TextStyle(
                    color: _failed ? colors.accent : colors.secondary,
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                )
              else ...[
                Text(
                  '共占用 ${formatStorageBytes(report.totalBytes)}'
                  ' · 可清理缓存 ${formatStorageBytes(report.cacheBytes)}',
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${report.bookCount} 本书，清理缓存不影响阅读进度。',
                  style: TextStyle(
                    color: colors.secondary,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: _clearing || _measuring ? null : _clear,
                    icon: _clearing
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.cleaning_services_outlined, size: 17),
                    label: Text(_clearing ? '清理中…' : '清理缓存'),
                  ),
                  if (report != null)
                    TextButton.icon(
                      onPressed: () =>
                          setState(() => _showDetails = !_showDetails),
                      icon: Icon(
                        _showDetails
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 18,
                      ),
                      label: Text(_showDetails ? '收起明细' : '查看明细'),
                    )
                  else if (_failed)
                    TextButton(
                      onPressed: _measuring || _clearing ? null : _measure,
                      child: const Text('重新统计'),
                    ),
                ],
              ),
              if (report != null)
                AppReveal(
                  visible: _showDetails,
                  duration: AppMotion.control,
                  child: Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Divider(
                          height: 1,
                          color: colors.border.withValues(alpha: 0.7),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        _row('书籍正文', report.bookPayloadBytes),
                        _row('EPUB 图片与字体', report.epubResourceBytes),
                        _row('Word 图片', report.wordResourceBytes),
                        _row('PDF 副本', report.pdfCopyBytes),
                        _row('导入字体', report.fontBytes),
                        _row('可清理缓存', report.cacheBytes, emphasized: true),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed:
                                _measuring || _clearing ? null : _measure,
                            child: Text(_measuring ? '统计中…' : '重新统计'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _row(String label, int bytes, {bool emphasized = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: emphasized ? widget.colors.text : widget.colors.secondary,
              fontSize: 12.5,
              fontWeight: emphasized ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Text(
          formatStorageBytes(bytes),
          style: TextStyle(
            color: emphasized ? widget.colors.accent : widget.colors.secondary,
            fontSize: 12.5,
            fontWeight: emphasized ? FontWeight.w600 : FontWeight.w400,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}

/// Formats a byte count the way a storage panel reads best: whole numbers for
/// small sizes, one decimal once the unit is large enough for it to matter.
String formatStorageBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = <String>['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final digits = unit == 0 || value >= 100 ? 0 : 1;
  return '${value.toStringAsFixed(digits)} ${units[unit]}';
}
