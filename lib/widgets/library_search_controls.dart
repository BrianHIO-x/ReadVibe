import 'package:flutter/material.dart';
import '../models/library_filter.dart';
import '../theme/app_motion.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import 'app_micro_interactions.dart';
import 'app_popup_menu.dart';

sealed class _FilterMenuAction {
  const _FilterMenuAction();
}

final class _SelectViewModeAction extends _FilterMenuAction {
  const _SelectViewModeAction(this.viewMode);

  final ShelfViewMode viewMode;
}

final class _SelectSortOrderAction extends _FilterMenuAction {
  const _SelectSortOrderAction(this.sortOrder);

  final ShelfSortOrder sortOrder;
}

final class _SelectShelfFilter extends _FilterMenuAction {
  const _SelectShelfFilter(this.filter);

  final ShelfFilter filter;
}

final class _ToggleGroupBarAction extends _FilterMenuAction {
  const _ToggleGroupBarAction();
}

final class _SelectGroupAction extends _FilterMenuAction {
  const _SelectGroupAction(this.group);

  final String group;
}

class LibraryFilterButton extends StatelessWidget {
  const LibraryFilterButton({
    super.key,
    required this.filter,
    required this.colors,
    required this.onSelected,
    this.groups = const <String>[],
    this.selectedGroup,
    this.groupBarVisible = false,
    this.onToggleGroupBar,
    this.onGroupSelected,
    this.viewMode = ShelfViewMode.grid,
    this.onViewModeChanged,
    this.sortOrder = ShelfSortOrder.custom,
    this.onSortOrderChanged,
  });

  final ShelfFilter filter;
  final ReaderThemeColors colors;
  final ValueChanged<ShelfFilter> onSelected;
  final List<String> groups;
  final String? selectedGroup;
  final bool groupBarVisible;
  final VoidCallback? onToggleGroupBar;
  final ValueChanged<String>? onGroupSelected;
  final ShelfViewMode viewMode;
  final ValueChanged<ShelfViewMode>? onViewModeChanged;
  final ShelfSortOrder sortOrder;
  final ValueChanged<ShelfSortOrder>? onSortOrderChanged;

  @override
  Widget build(BuildContext context) {
    final hasViewSection = onViewModeChanged != null;
    final hasSortSection = onSortOrderChanged != null;
    final hasAtelierControls = hasViewSection || hasSortSection;
    final groupBarActive = groupBarVisible || selectedGroup != null;
    final sortActive = hasSortSection && sortOrder != ShelfSortOrder.custom;
    final hasActive = filter != ShelfFilter.all || groupBarActive || sortActive;

    final entries = <AppMenuEntry<_FilterMenuAction>>[
      if (hasViewSection)
        for (final mode in ShelfViewMode.values)
          AppMenuEntry(
            value: _SelectViewModeAction(mode),
            label: mode.label,
            icon: mode.icon,
            selected: mode == viewMode,
          ),
      if (hasSortSection)
        for (var i = 0; i < ShelfSortOrder.values.length; i++)
          AppMenuEntry(
            value: _SelectSortOrderAction(ShelfSortOrder.values[i]),
            label: '排序 · ${ShelfSortOrder.values[i].label}',
            icon: ShelfSortOrder.values[i].icon,
            selected: ShelfSortOrder.values[i] == sortOrder,
            dividerBefore: i == 0 && hasViewSection,
          ),
      for (var i = 0; i < ShelfFilter.values.length; i++)
        AppMenuEntry(
          value: _SelectShelfFilter(ShelfFilter.values[i]),
          label: ShelfFilter.values[i].label,
          selected: ShelfFilter.values[i] == filter,
          dividerBefore: i == 0 && hasAtelierControls,
        ),
      if (onToggleGroupBar != null)
        AppMenuEntry(
          value: const _ToggleGroupBarAction(),
          label: groupBarActive ? '隐藏分组栏' : '显示分组栏',
          icon: Icons.label_outline_rounded,
          selected: groupBarActive,
          dividerBefore: true,
        ),
      if (onGroupSelected != null)
        for (final group in groups)
          AppMenuEntry(
            value: _SelectGroupAction(group),
            label: group,
            icon: Icons.folder_outlined,
            selected: selectedGroup == group,
          ),
    ];

    return AppPopupMenuButton<_FilterMenuAction>(
      colors: colors,
      tooltip: hasAtelierControls ? '视图与筛选' : '筛选书架',
      onSelected: (action) {
        switch (action) {
          case _SelectViewModeAction(:final viewMode):
            onViewModeChanged?.call(viewMode);
          case _SelectSortOrderAction(:final sortOrder):
            onSortOrderChanged?.call(sortOrder);
          case _SelectShelfFilter(:final filter):
            onSelected(filter);
          case _ToggleGroupBarAction():
            onToggleGroupBar?.call();
          case _SelectGroupAction(:final group):
            onGroupSelected?.call(group);
        }
      },
      // Lands the menu's right edge on the shelf grid's right edge instead of
      // trailing the icon, so it lines up with the last column of covers.
      menuRightInset:
          MediaQuery.viewPaddingOf(context).right + AppSpacing.md,
      icon: Icon(
        hasAtelierControls
            ? Icons.tune_rounded
            : (hasActive ? Icons.filter_list_alt : Icons.filter_list_rounded),
        color: hasActive ? colors.accent : colors.secondary,
      ),
      entries: entries,
    );
  }
}

class LibrarySearchControls extends StatelessWidget {
  const LibrarySearchControls({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.filter,
    required this.colors,
    required this.onChanged,
    required this.onClearFilter,
  });
  final TextEditingController controller;
  final FocusNode focusNode;
  final ShelfFilter filter;
  final ReaderThemeColors colors;
  final VoidCallback onChanged;
  final VoidCallback onClearFilter;

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(24),
      borderSide: BorderSide(color: color),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          key: const ValueKey('shelf-search-input'),
          controller: controller,
          focusNode: focusNode,
          onChanged: (_) => onChanged(),
          style: TextStyle(color: colors.text, fontSize: 14),
          cursorColor: colors.accent,
          decoration: InputDecoration(
            hintText: '搜索书名、作者或格式',
            hintStyle: TextStyle(color: colors.secondary, fontSize: 14),
            prefixIcon: Icon(
              Icons.search_rounded,
              color: colors.secondary,
              size: 21,
            ),
            suffixIcon: AnimatedSwitcher(
              duration: AppMotion.fast,
              switchInCurve: AppMotion.controlCurve,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.72, end: 1.0).animate(anim),
                  child: child,
                ),
              ),
              child: controller.text.isEmpty
                  ? const SizedBox.shrink(key: ValueKey<bool>(false))
                  : IconButton(
                      key: const ValueKey<bool>(true),
                      tooltip: '清除搜索',
                      onPressed: () {
                        controller.clear();
                        onChanged();
                      },
                      icon: Icon(
                        Icons.close_rounded,
                        color: colors.secondary,
                        size: 20,
                      ),
                    ),
            ),
            filled: true,
            fillColor: colors.headerBg,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 14,
            ),
            border: border(colors.border),
            enabledBorder: border(colors.border),
            focusedBorder: border(colors.accent),
          ),
        ),
        AppReveal(
          visible: filter != ShelfFilter.all,
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(
                  '筛选',
                  style: TextStyle(color: colors.secondary, fontSize: 12),
                ),
                InputChip(
                  key: const ValueKey('shelf-active-filter'),
                  label: Text(filter.label),
                  labelStyle: TextStyle(
                    color: colors.accent,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                  backgroundColor: colors.accent.withValues(alpha: 0.08),
                  side: BorderSide(
                    color: colors.accent.withValues(alpha: 0.25),
                  ),
                  shape: const StadiumBorder(),
                  deleteIcon: Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: colors.accent,
                  ),
                  deleteButtonTooltipMessage: '清除筛选',
                  onDeleted: onClearFilter,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
