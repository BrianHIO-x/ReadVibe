import 'dart:async';

import 'package:flutter/material.dart';

import '../models/search_match.dart';
import '../controllers/document_search_controller.dart';
import '../theme/app_motion.dart';
import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import 'app_micro_interactions.dart';
import 'app_sheet.dart';
import 'pressable_scale.dart';

class BookSearchSheet<T extends SearchMatch> extends StatefulWidget {
  final ReaderThemeColors colors;
  final Future<List<T>> Function(String query) onSearch;
  final ValueChanged<T> onSelect;
  final String? initialQuery;

  const BookSearchSheet({
    super.key,
    required this.colors,
    required this.onSearch,
    required this.onSelect,
    this.initialQuery,
  });

  @override
  State<BookSearchSheet<T>> createState() => _BookSearchSheetState<T>();
}

class _BookSearchSheetState<T extends SearchMatch>
    extends State<BookSearchSheet<T>> {
  final _controller = TextEditingController();
  late final DocumentSearchController<T> _searchState;
  late final bool _hasInitialQuery;
  List<T>? _lastResultList;
  int _resultRevision = 0;
  List<T> get _results => _searchState.results;
  bool get _searching => _searchState.searching;
  bool get _searched => _searchState.searched;
  String? get _errorMessage => _searchState.failed ? '搜索失败，请重新输入关键词后再试' : null;

  @override
  void initState() {
    super.initState();
    _searchState = DocumentSearchController<T>(
      search: (query) => widget.onSearch(query),
      onError: (error, stack) {
        debugPrint('Full-text search failed: $error');
        debugPrintStack(stackTrace: stack);
      },
    );
    final seed = widget.initialQuery?.trim();
    _hasInitialQuery = seed != null && seed.isNotEmpty;
    if (seed != null && seed.isNotEmpty) {
      _controller.value = TextEditingValue(
        text: seed,
        selection: TextSelection.collapsed(offset: seed.length),
      );
      _searchState.setQuery(seed);
    }
    _controller.addListener(_handleQueryChanged);
    if (_hasInitialQuery) {
      unawaited(_search());
    }
    _searchState.addListener(_onSearchStateChanged);
  }

  void _onSearchStateChanged() {
    if (!mounted) return;
    if (!identical(_lastResultList, _searchState.results)) {
      _lastResultList = _searchState.results;
      _resultRevision++;
    }
    setState(() {});
  }

  void _handleQueryChanged() => _searchState.setQuery(_controller.text);

  Future<void> _search() => _searchState.submit();

  @override
  void dispose() {
    _searchState.removeListener(_onSearchStateChanged);
    _searchState.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// Uses the exact source range returned by the search worker. This remains
  /// correct when a match only exists after newlines, full-width spaces or
  /// repeated whitespace have been normalized.
  Widget _buildHighlightedSnippet(T result) {
    final snippet = result.snippet;
    final baseStyle = TextStyle(color: widget.colors.secondary);
    final matchStart = result.snippetMatchStart.clamp(0, snippet.length);
    final matchEnd = result.snippetMatchEnd.clamp(matchStart, snippet.length);
    if (matchStart == matchEnd) {
      return Text(
        snippet,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: baseStyle,
      );
    }
    final highlightStyle = TextStyle(
      color: widget.colors.accent,
      fontWeight: FontWeight.w700,
    );
    final spans = <TextSpan>[
      if (matchStart > 0) TextSpan(text: snippet.substring(0, matchStart)),
      TextSpan(
        text: snippet.substring(matchStart, matchEnd),
        style: highlightStyle,
      ),
      if (matchEnd < snippet.length)
        TextSpan(text: snippet.substring(matchEnd)),
    ];
    return Text.rich(
      TextSpan(style: baseStyle, children: spans),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppSheetSurface(
      colors: widget.colors,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Column(
          children: [
            const AppSheetHeader(title: '全文搜索'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              child: TextField(
                controller: _controller,
                autofocus: !_hasInitialQuery,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                style: TextStyle(color: widget.colors.text),
                decoration: InputDecoration(
                  hintText: '输入正文关键词',
                  hintStyle: TextStyle(color: widget.colors.secondary),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    color: widget.colors.secondary,
                  ),
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_controller.text.isNotEmpty && !_searching)
                        IconButton(
                          tooltip: '清空关键词',
                          onPressed: () {
                            _controller.clear();
                            setState(() {});
                          },
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                      AnimatedSwitcher(
                        duration: AppMotion.fast,
                        switchInCurve: AppMotion.controlCurve,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, anim) => FadeTransition(
                          opacity: anim,
                          child: ScaleTransition(
                            scale: Tween<double>(begin: 0.72, end: 1.0)
                                .animate(anim),
                            child: child,
                          ),
                        ),
                        child: _searching
                            ? const Padding(
                                key: ValueKey<bool>(true),
                                padding: EdgeInsets.all(14),
                                child: SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              )
                            : IconButton(
                                key: const ValueKey<bool>(false),
                                tooltip: '开始搜索',
                                onPressed: _search,
                                icon: const Icon(Icons.arrow_forward_rounded),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            AppReveal(
              visible: _results.isNotEmpty,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _results.length == maxDocumentSearchResults
                      ? Text(
                          '已显示前 $maxDocumentSearchResults 条，请增加关键词缩小范围',
                          style: TextStyle(
                            color: widget.colors.secondary,
                            fontSize: 12,
                          ),
                        )
                      : AnimatedRollingNumber(
                          value: _results.length,
                          prefix: '找到 ',
                          suffix: ' 条结果',
                          style: TextStyle(
                            color: widget.colors.secondary,
                            fontSize: 12,
                          ),
                        ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Divider(height: 1, color: widget.colors.border),
            Expanded(
              child: AppScrollEdgeFade(
                color: widget.colors.headerBg,
                fadeTop: true,
                fadeBottom: true,
                topHeight: 14,
                bottomHeight: 14,
                child: AnimatedSwitcher(
                  duration: AppMotion.fast,
                  switchInCurve: AppMotion.controlCurve,
                  switchOutCurve: Curves.easeInCubic,
                  child: _results.isEmpty
                      ? Center(
                          key: ValueKey<String>(
                            _errorMessage ?? (_searched ? 'empty' : 'idle'),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.xl,
                            ),
                            child: Text(
                              _errorMessage ??
                                  (_searched
                                      ? '没有找到匹配内容'
                                      : '输入关键词即可搜索本书全部正文'),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: _errorMessage == null
                                    ? widget.colors.secondary
                                    : widget.colors.accent,
                              ),
                            ),
                          ),
                        )
                      : ListView.separated(
                          key: ValueKey<int>(_resultRevision),
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: EdgeInsets.fromLTRB(
                            0,
                            8,
                            0,
                            8 + MediaQuery.paddingOf(context).bottom,
                          ),
                          itemCount: _results.length,
                          separatorBuilder: (_, _) => Divider(
                            height: 1,
                            indent: 20,
                            endIndent: 20,
                            color: widget.colors.border,
                          ),
                          itemBuilder: (context, index) {
                            final result = _results[index];
                            return StaggeredEntrance(
                              index: index,
                              stepDelay: const Duration(milliseconds: 16),
                              slideY: 8.0,
                              child: PressableScale(
                                enabled: !_searching,
                                pressedScale: 0.985,
                                child: ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: 6,
                                  ),
                                  title: Text(
                                    result.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: widget.colors.text,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Padding(
                                    padding: const EdgeInsets.only(top: 5),
                                    child: _buildHighlightedSnippet(result),
                                  ),
                                  trailing: Icon(
                                    Icons.chevron_right_rounded,
                                    color: widget.colors.secondary,
                                  ),
                                  enabled: !_searching,
                                  onTap: _searching
                                      ? null
                                      : () => widget.onSelect(result),
                                ),
                              ),
                            );
                          },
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
