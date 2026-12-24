import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/text_polish_service.dart';
import '../theme/app_motion.dart';
import '../theme/app_overlay_theme.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import 'app_choice_pill.dart';
import 'app_dialog.dart';
import 'app_sheet.dart';
import 'app_switch.dart';

/// Opens the non-destructive local reading polish & typography cleanup sheet.
Future<TextPolishConfig?> showTextPolishSheet({
  required BuildContext context,
  required TextPolishConfig initialConfig,
  required ReaderThemeColors colors,
  ValueChanged<TextPolishConfig>? onChanged,
  String? bookTitle,
  String? sampleParagraph,
}) {
  var latest = initialConfig;
  return showAppSheet<TextPolishConfig>(
    context: context,
    colors: colors,
    builder: (sheetContext) => TextPolishSheet(
      initialConfig: initialConfig,
      colors: colors,
      bookTitle: bookTitle,
      sampleParagraph: sampleParagraph,
      onChanged: (next) {
        latest = next;
        onChanged?.call(next);
      },
    ),
  ).then((result) => result ?? latest);
}

/// Calm bottom sheet for configuring ReadVibe's local, non-destructive reading
/// cleanup rules (ad/URL filter, blank-line normalization, CJK punctuation
/// polish, and custom replace / block rules) with a real-time before/after
/// preview card.
class TextPolishSheet extends StatefulWidget {
  const TextPolishSheet({
    super.key,
    required this.initialConfig,
    required this.colors,
    this.onChanged,
    this.bookTitle,
    this.sampleParagraph,
  });

  /// Realistic CJK/ad/whitespace/punctuation demo sample used when the caller
  /// does not supply a live paragraph from the current book.
  static const String defaultSampleParagraph =
      '天才一秒记住本站网址 www.example.com\n\n\n'
      '  夜雨渐歇,山寺传来钟声!他轻声问:这便是归途吗?(雾色渐浓)  ';

  final TextPolishConfig initialConfig;
  final ReaderThemeColors colors;
  final ValueChanged<TextPolishConfig>? onChanged;
  final String? bookTitle;

  /// Optional excerpt from the current book used by the live preview card.
  final String? sampleParagraph;

  @override
  State<TextPolishSheet> createState() => _TextPolishSheetState();
}

class _TextPolishSheetState extends State<TextPolishSheet> {
  late TextPolishConfig _config;
  int _ruleIdSeed = 0;

  @override
  void initState() {
    super.initState();
    _config = widget.initialConfig;
  }

  @override
  void didUpdateWidget(covariant TextPolishSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialConfig != widget.initialConfig) {
      _config = widget.initialConfig;
    }
  }

  void _updateConfig(TextPolishConfig next) {
    setState(() => _config = next);
    widget.onChanged?.call(next);
  }

  Future<void> _openAddRuleDialog() async {
    final patternController = TextEditingController();
    final replacementController = TextEditingController();
    var isRegex = false;

    final created = await showAppDialog<TextReplaceRule>(
      context: context,
      colors: widget.colors,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (innerContext, setDialogState) {
            final pattern = patternController.text;
            final validationError = pattern.isEmpty
                ? null
                : TextPolishService.validateRulePattern(
                    pattern,
                    isRegex: isRegex,
                  );
            final canSubmit = pattern.isNotEmpty && validationError == null;

            return AppDialog(
              title: const Text('添加规则'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: patternController,
                    autofocus: true,
                    textInputAction: TextInputAction.next,
                    onChanged: (_) => setDialogState(() {}),
                    decoration: InputDecoration(
                      labelText: '原词',
                      hintText: '例如：章节感言、常见错别字',
                      errorText: validationError,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: replacementController,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) {
                      if (!canSubmit) return;
                      Navigator.of(dialogContext).pop(
                        TextReplaceRule(
                          id: 'rule_${DateTime.now().microsecondsSinceEpoch}_${++_ruleIdSeed}',
                          pattern: patternController.text,
                          replacement: replacementController.text,
                          enabled: true,
                          isRegex: isRegex,
                        ),
                      );
                    },
                    decoration: const InputDecoration(
                      labelText: '替换为，留空即屏蔽',
                      hintText: '留空将直接隐藏匹配内容',
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  AppSwitchTile(
                    value: isRegex,
                    colors: widget.colors,
                    contentPadding: const EdgeInsets.symmetric(vertical: 4),
                    title: const Text(
                      '使用正则表达式',
                      style: TextStyle(fontSize: 14),
                    ),
                    subtitle: const Text('默认按普通文本安全匹配'),
                    onChanged: (next) => setDialogState(() => isRegex = next),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: canSubmit
                      ? () => Navigator.of(dialogContext).pop(
                          TextReplaceRule(
                            id: 'rule_${DateTime.now().microsecondsSinceEpoch}_${++_ruleIdSeed}',
                            pattern: patternController.text,
                            replacement: replacementController.text,
                            enabled: true,
                            isRegex: isRegex,
                          ),
                        )
                      : null,
                  child: const Text('添加'),
                ),
              ],
            );
          },
        );
      },
    );

    patternController.dispose();
    replacementController.dispose();

    if (!mounted || created == null) return;
    HapticFeedback.selectionClick();
    _updateConfig(
      _config.copyWith(
        rules: List<TextReplaceRule>.unmodifiable(<TextReplaceRule>[
          ..._config.rules,
          created,
        ]),
      ),
    );
  }

  void _toggleRuleAt(int index, bool enabled) {
    if (index < 0 || index >= _config.rules.length) return;
    final nextRules = List<TextReplaceRule>.of(_config.rules);
    nextRules[index] = nextRules[index].copyWith(enabled: enabled);
    _updateConfig(
      _config.copyWith(rules: List<TextReplaceRule>.unmodifiable(nextRules)),
    );
  }

  void _deleteRuleAt(int index) {
    if (index < 0 || index >= _config.rules.length) return;
    HapticFeedback.selectionClick();
    final nextRules = List<TextReplaceRule>.of(_config.rules)..removeAt(index);
    _updateConfig(
      _config.copyWith(rules: List<TextReplaceRule>.unmodifiable(nextRules)),
    );
  }

  void _resetAll() {
    HapticFeedback.selectionClick();
    _updateConfig(const TextPolishConfig());
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final isDark = AppOverlayTheme.isDark(colors);
    final isOledBlack = colors.background.computeLuminance() < 0.01;
    final isChromaticLight =
        !isDark && colors.background.computeLuminance() < 0.90;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.86;
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    final cardSurface = isChromaticLight
        ? Color.alphaBlend(
            Colors.white.withValues(alpha: 0.34),
            colors.background,
          )
        : Color.alphaBlend(
            colors.text.withValues(
              alpha: isOledBlack ? 0.055 : (isDark ? 0.05 : 0.025),
            ),
            colors.headerBg,
          );
    final subtleBorder = isOledBlack
        ? Color.lerp(colors.border, colors.text, 0.16)!
        : (isChromaticLight
              ? Color.alphaBlend(
                  colors.text.withValues(alpha: 0.06),
                  colors.border,
                )
              : colors.border.withValues(alpha: isDark ? 0.78 : 0.88));
    final dangerColor = AppOverlayTheme.danger(colors);
    final customSample = widget.sampleParagraph?.trim();
    final rawSample = (customSample != null && customSample.isNotEmpty)
        ? widget.sampleParagraph!
        : TextPolishSheet.defaultSampleParagraph;
    final polishedSample = TextPolishService.applyToText(rawSample, _config);

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: AppSheetSurface(
        colors: colors,
        child: SafeArea(
          top: false,
          bottom: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppSheetHeader(
                title: '阅读净化与排版清洗',
                subtitle: '仅在阅读渲染时生效，不修改原始书籍文件',
              ),
              Divider(height: 1, color: subtleBorder),
              Flexible(
                child: AppScrollEdgeFade(
                  color: colors.headerBg,
                  fadeTop: true,
                  fadeBottom: true,
                  topHeight: 16,
                  bottomHeight: 16,
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.md,
                      AppSpacing.lg,
                      AppSpacing.xl + bottomSafe,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // ── Built-in safe polish toggles ─────────────────
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: cardSurface,
                            borderRadius: BorderRadius.circular(AppRadius.lg),
                            border: Border.all(color: subtleBorder, width: 0.9),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(AppRadius.lg),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AppSwitchTile(
                                  value: _config.removeAdLines,
                                  colors: colors,
                                  title: const Text('过滤常见广告与网址行'),
                                  subtitle: const Text(
                                    '跳过求票催更、网址与站点提示，保留正常对话',
                                  ),
                                  onChanged: (enabled) => _updateConfig(
                                    _config.copyWith(removeAdLines: enabled),
                                  ),
                                ),
                                Divider(
                                  height: 1,
                                  indent: 16,
                                  endIndent: 16,
                                  color: subtleBorder,
                                ),
                                AppSwitchTile(
                                  value: _config.collapseExcessBlankLines,
                                  colors: colors,
                                  title: const Text('规整多余空行'),
                                  subtitle: const Text(
                                    '收拢连续空白行并清理行首行尾杂散空格',
                                  ),
                                  onChanged: (enabled) => _updateConfig(
                                    _config.copyWith(
                                      collapseExcessBlankLines: enabled,
                                    ),
                                  ),
                                ),
                                Divider(
                                  height: 1,
                                  indent: 16,
                                  endIndent: 16,
                                  color: subtleBorder,
                                ),
                                AppSwitchTile(
                                  value: _config.normalizeCjkPunctuation,
                                  colors: colors,
                                  title: const Text('修正中文混杂半角标点'),
                                  subtitle: const Text(
                                    '将中文间误用的 ,?!:;() 转为全角，不影响数字与英文',
                                  ),
                                  onChanged: (enabled) => _updateConfig(
                                    _config.copyWith(
                                      normalizeCjkPunctuation: enabled,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.lg),

                        // ── Real-time before/after live preview card ─────
                        _PolishLivePreviewCard(
                          colors: colors,
                          cardSurface: cardSurface,
                          borderColor: subtleBorder,
                          rawSample: rawSample,
                          polishedSample: polishedSample,
                          isCustomSample:
                              customSample != null && customSample.isNotEmpty,
                          isConfigActive: _config.isActive,
                        ),
                        const SizedBox(height: AppSpacing.xl),

                        // ── Custom replace / block rules header ──────────
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '替换 / 屏蔽词',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: colors.text,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      height: 1.3,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _config.rules.isEmpty
                                        ? '修正错别字或隐藏高频干扰词'
                                        : '已启用 ${_config.enabledRuleCount} / ${_config.rules.length} 条，左滑或点击删除',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: colors.secondary,
                                      fontSize: 12,
                                      height: 1.35,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            AppChoicePill(
                              key: const ValueKey<String>('text-polish-add-rule'),
                              label: '+ 添加规则',
                              colors: colors,
                              compact: true,
                              selected: true,
                              maxLabelWidth: 140,
                              onTap: _openAddRuleDialog,
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.md),

                        // ── Custom rules inline list ─────────────────────
                        if (_config.rules.isEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.lg,
                              vertical: AppSpacing.lg,
                            ),
                            decoration: BoxDecoration(
                              color: cardSurface,
                              borderRadius: BorderRadius.circular(AppRadius.md),
                              border: Border.all(
                                color: subtleBorder,
                                width: 0.9,
                              ),
                            ),
                            child: Text(
                              '暂无自定义规则。点击右上角「+ 添加规则」，填入原词即可批量替换或留空屏蔽。',
                              style: TextStyle(
                                color: colors.secondary,
                                fontSize: 13,
                                height: 1.45,
                              ),
                            ),
                          )
                        else
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (var i = 0; i < _config.rules.length; i++) ...[
                                if (i > 0) const SizedBox(height: AppSpacing.sm),
                                _RuleRowCard(
                                  key: ValueKey<String>(
                                    'polish-rule-${_config.rules[i].id.isNotEmpty ? _config.rules[i].id : i}-${_config.rules[i].pattern}',
                                  ),
                                  rule: _config.rules[i],
                                  colors: colors,
                                  cardSurface: cardSurface,
                                  borderColor: subtleBorder,
                                  dangerColor: dangerColor,
                                  onToggle: (enabled) =>
                                      _toggleRuleAt(i, enabled),
                                  onDelete: () => _deleteRuleAt(i),
                                ),
                              ],
                            ],
                          ),

                        if (_config.isActive) ...[
                          const SizedBox(height: AppSpacing.md),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: _resetAll,
                              child: const Text('恢复全部默认'),
                            ),
                          ),
                        ],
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
}

class _PolishLivePreviewCard extends StatelessWidget {
  const _PolishLivePreviewCard({
    required this.colors,
    required this.cardSurface,
    required this.borderColor,
    required this.rawSample,
    required this.polishedSample,
    required this.isCustomSample,
    required this.isConfigActive,
  });

  final ReaderThemeColors colors;
  final Color cardSurface;
  final Color borderColor;
  final String rawSample;
  final String polishedSample;
  final bool isCustomSample;
  final bool isConfigActive;

  @override
  Widget build(BuildContext context) {
    final isDark = AppOverlayTheme.isDark(colors);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final hasChanges = polishedSample != rawSample;
    final statusLabel = hasChanges ? '已实时净化' : '未产生变动';
    final statusBg = hasChanges
        ? colors.accent.withValues(alpha: isDark ? 0.22 : 0.12)
        : colors.text.withValues(alpha: isDark ? 0.09 : 0.05);
    final statusFg = hasChanges ? colors.accent : colors.secondary;
    final paperWellColor = Color.alphaBlend(
      colors.background.withValues(alpha: isDark ? 0.65 : 0.78),
      cardSurface,
    );

    return Container(
      key: const ValueKey<String>('text-polish-live-preview'),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: cardSurface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(
          color: hasChanges
              ? colors.accent.withValues(alpha: isDark ? 0.36 : 0.28)
              : borderColor,
          width: 0.95,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                Icons.auto_fix_high_rounded,
                size: 15,
                color: colors.accent,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isCustomSample ? '清洗效果预览 · 当前书摘' : '清洗效果预览',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 2.5,
                ),
                decoration: BoxDecoration(
                  color: statusBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  statusLabel,
                  maxLines: 1,
                  style: TextStyle(
                    color: statusFg,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            decoration: BoxDecoration(
              color: paperWellColor,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(
                color: borderColor.withValues(alpha: 0.72),
                width: 0.75,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '清洗前',
                  style: TextStyle(
                    color: colors.secondary,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  rawSample.replaceAll('\n', ' ↵ '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.secondary,
                    fontSize: 12,
                    height: 1.45,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Divider(
                    height: 1,
                    color: borderColor.withValues(alpha: 0.65),
                  ),
                ),
                Text(
                  '清洗后',
                  style: TextStyle(
                    color: hasChanges ? colors.accent : colors.secondary,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 3),
                AnimatedSwitcher(
                  duration: reduced ? Duration.zero : AppMotion.fast,
                  switchInCurve: AppMotion.controlCurve,
                  switchOutCurve: Curves.easeInCubic,
                  child: SizedBox(
                    key: ValueKey<String>(polishedSample),
                    width: double.infinity,
                    child: Text(
                      polishedSample.trim().isEmpty
                          ? '（该示例段落已被全部过滤）'
                          : polishedSample,
                      key: const ValueKey<String>(
                        'text-polish-live-preview-output',
                      ),
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: polishedSample.trim().isEmpty
                            ? colors.secondary
                            : colors.text,
                        fontSize: 13,
                        height: 1.55,
                        fontStyle: polishedSample.trim().isEmpty
                            ? FontStyle.italic
                            : FontStyle.normal,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (!isConfigActive) ...[
            const SizedBox(height: 6),
            Text(
              '开启上方开关或添加规则，即可实时对比净化前后效果',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.secondary,
                fontSize: 11.5,
                height: 1.35,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RuleRowCard extends StatelessWidget {
  const _RuleRowCard({
    super.key,
    required this.rule,
    required this.colors,
    required this.cardSurface,
    required this.borderColor,
    required this.dangerColor,
    required this.onToggle,
    required this.onDelete,
  });

  final TextReplaceRule rule;
  final ReaderThemeColors colors;
  final Color cardSurface;
  final Color borderColor;
  final Color dangerColor;
  final ValueChanged<bool> onToggle;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final isDark = AppOverlayTheme.isDark(colors);
    final badgeBg = colors.accent.withValues(alpha: isDark ? 0.22 : 0.12);
    final regexBg = colors.text.withValues(alpha: isDark ? 0.12 : 0.07);

    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Dismissible(
        key: ValueKey<String>(
          'dismiss-${rule.id.isNotEmpty ? rule.id : identityHashCode(rule)}-${rule.pattern}',
        ),
        direction: DismissDirection.endToStart,
        onDismissed: (_) => onDelete(),
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          color: dangerColor.withValues(alpha: isDark ? 0.28 : 0.14),
          child: Icon(
            Icons.delete_outline_rounded,
            color: dangerColor,
            size: 20,
          ),
        ),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
          decoration: BoxDecoration(
            color: cardSurface,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: borderColor, width: 0.9),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      rule.pattern,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: rule.enabled ? colors.text : colors.secondary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        height: 1.35,
                        decoration: rule.enabled
                            ? TextDecoration.none
                            : TextDecoration.lineThrough,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (rule.isBlockRule)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: badgeBg,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '屏蔽',
                              style: TextStyle(
                                color: colors.accent,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                height: 1.2,
                              ),
                            ),
                          )
                        else
                          Text(
                            '→ ${rule.replacement}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.secondary,
                              fontSize: 12,
                              height: 1.3,
                            ),
                          ),
                        if (rule.isRegex)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: regexBg,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '正则',
                              style: TextStyle(
                                color: colors.secondary,
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                height: 1.2,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              AppSwitch(
                value: rule.enabled,
                colors: colors,
                onChanged: onToggle,
              ),
              IconButton(
                tooltip: '删除规则',
                onPressed: onDelete,
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(
                  minWidth: 34,
                  minHeight: 34,
                ),
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 18,
                  color: colors.secondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
