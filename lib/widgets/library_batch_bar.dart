import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_motion.dart';
import '../theme/app_overlay_theme.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import 'app_micro_interactions.dart';
import 'pressable_scale.dart';

/// Floating elevated capsule dock shown during multi-select shelf management,
/// pairing a live rolling selection count pill with spring-tactile actions.
class LibraryBatchBar extends StatelessWidget {
  const LibraryBatchBar({
    super.key,
    required this.colors,
    required this.selectedCount,
    required this.privateMode,
    required this.onAssignGroups,
    required this.onTogglePrivate,
    required this.onDelete,
  });

  final ReaderThemeColors colors;
  final int selectedCount;
  final bool privateMode;
  final VoidCallback onAssignGroups;
  final VoidCallback onTogglePrivate;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final enabled = selectedCount > 0;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final isDark = AppOverlayTheme.isDark(colors);
    final dangerColor = AppOverlayTheme.danger(colors);
    final surface = isDark
        ? Color.alphaBlend(
            Colors.white.withValues(alpha: 0.06),
            colors.headerBg,
          )
        : Color.alphaBlend(
            Colors.white.withValues(alpha: 0.85),
            colors.headerBg,
          );
    final rimColor = isDark
        ? Colors.white.withValues(alpha: 0.13)
        : colors.border.withValues(alpha: 0.9);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.sm + bottomInset,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: rimColor, width: 0.9),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.44 : 0.13),
                  blurRadius: 22,
                  spreadRadius: -4,
                  offset: const Offset(0, 8),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.05),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(
                children: [
                  AnimatedContainer(
                    duration: AppMotion.fast,
                    curve: AppMotion.controlCurve,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: enabled
                          ? colors.accent.withValues(
                              alpha: isDark ? 0.22 : 0.12,
                            )
                          : colors.text.withValues(alpha: isDark ? 0.08 : 0.05),
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                    child: AnimatedRollingNumber(
                      value: selectedCount,
                      suffix: ' 本',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: enabled ? colors.accent : colors.secondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: _BatchActionButton(
                      icon: Icons.label_outline_rounded,
                      label: '分组',
                      color: colors.text,
                      enabled: enabled,
                      onTap: onAssignGroups,
                    ),
                  ),
                  Expanded(
                    child: _BatchActionButton(
                      icon: privateMode
                          ? Icons.lock_open_rounded
                          : Icons.lock_outline_rounded,
                      label: privateMode ? '移出隐私' : '移入隐私',
                      color: colors.text,
                      enabled: enabled,
                      onTap: onTogglePrivate,
                    ),
                  ),
                  Expanded(
                    child: _BatchActionButton(
                      icon: Icons.delete_outline_rounded,
                      label: '删除',
                      color: dangerColor,
                      enabled: enabled,
                      onTap: onDelete,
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

class _BatchActionButton extends StatelessWidget {
  const _BatchActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final effectiveColor = enabled ? color : color.withValues(alpha: 0.35);
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: PressableScale(
        enabled: enabled,
        pressedScale: 0.92,
        pressedOpacity: 0.80,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: enabled
                ? () {
                    HapticFeedback.selectionClick();
                    onTap();
                  }
                : null,
            borderRadius: BorderRadius.circular(AppRadius.md),
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 20, color: effectiveColor),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: effectiveColor,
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
