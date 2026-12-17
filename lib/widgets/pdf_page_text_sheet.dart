import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:flutter/services.dart';

import '../theme/app_spacing.dart';
import '../theme/app_theme.dart';
import 'app_micro_interactions.dart';
import 'app_sheet.dart';
import 'app_toast.dart';

/// Where a page's text came from. A born-digital PDF carries its own layer;
/// a scan only yields text after recognition.
enum PdfPageTextSource { textLayer, ocr }

extension PdfPageTextSourceInfo on PdfPageTextSource {
  String get label => switch (this) {
    PdfPageTextSource.textLayer => '来自 PDF 自带文字层',
    PdfPageTextSource.ocr => '来自本机文字识别，可能存在误差',
  };
}

typedef PdfPageTextLoader =
    Future<({String text, PdfPageTextSource source})> Function({
      required bool forceOcr,
    });

/// Selectable view of one PDF page's text.
///
/// Opens immediately with a loading indicator while text extraction or on-device
/// OCR runs, supports inline re-OCR, and returns any selected quote via
/// `Navigator.pop<String>` so a note composer sheet opens cleanly afterward.
class PdfPageTextSheet extends StatefulWidget {
  const PdfPageTextSheet({
    super.key,
    required this.pageNumber,
    required this.colors,
    required this.scrollController,
    this.text = '',
    this.source = PdfPageTextSource.textLayer,
    this.loadText,
    this.initialForceOcr = false,
    this.allowAddNote = false,
  });

  final int pageNumber;
  final String text;
  final PdfPageTextSource source;
  final ReaderThemeColors colors;
  final ScrollController scrollController;
  final PdfPageTextLoader? loadText;
  final bool initialForceOcr;
  final bool allowAddNote;

  @override
  State<PdfPageTextSheet> createState() => _PdfPageTextSheetState();
}

class _PdfPageTextSheetState extends State<PdfPageTextSheet> {
  final _selectionKey = GlobalKey<SelectionAreaState>();
  SelectedContent? _selected;
  late String _text;
  late PdfPageTextSource _source;
  bool _loading = false;
  int _loadSerial = 0;

  @override
  void initState() {
    super.initState();
    _text = widget.text;
    _source = widget.source;
    if (widget.loadText != null) {
      unawaited(_runLoad(forceOcr: widget.initialForceOcr));
    }
  }

  Future<void> _runLoad({required bool forceOcr}) async {
    final loader = widget.loadText;
    if (loader == null) return;
    final serial = ++_loadSerial;
    setState(() {
      _loading = true;
      if (forceOcr) _source = PdfPageTextSource.ocr;
    });
    try {
      final result = await loader(forceOcr: forceOcr);
      if (!mounted || serial != _loadSerial) return;
      setState(() {
        _text = result.text;
        _source = result.source;
        _loading = false;
      });
    } on Object {
      if (!mounted || serial != _loadSerial) return;
      setState(() => _loading = false);
      AppToast.error(context, '文字提取失败，请重试', colors: widget.colors);
    }
  }

  void _addSelectedAsNote() {
    final quote = _selected?.plainText.trim() ?? '';
    ContextMenuController.removeAny();
    _selectionKey.currentState?.selectableRegion.clearSelection();
    if (!widget.allowAddNote || quote.isEmpty) return;
    Navigator.of(context).pop<String>(quote);
  }

  @override
  Widget build(BuildContext context) {
    final body = _text.trim();
    final colors = widget.colors;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final subtitle = _loading
        ? (_source == PdfPageTextSource.ocr
              ? '正在本机离线识别本页文字…'
              : '正在提取本页文字…')
        : (body.isEmpty ? '这一页没有可提取的文字' : _source.label);

    return AppSheetSurface(
      colors: colors,
      animateSize: false,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Column(
          children: [
            AppSheetHeader(
              title: '第 ${widget.pageNumber} 页文字',
              subtitle: subtitle,
              trailing: widget.loadText != null
                  ? IconButton(
                      tooltip: '使用本机 OCR 重新识别',
                      onPressed: _loading
                          ? null
                          : () => unawaited(_runLoad(forceOcr: true)),
                      icon: Icon(
                        Icons.document_scanner_outlined,
                        size: 20,
                        color: colors.secondary,
                      ),
                    )
                  : null,
            ),
            Divider(height: 1, color: colors.border),
            Expanded(
              child: _loading
                  ? Center(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          AppSpacing.xl,
                          AppSpacing.xl,
                          AppSpacing.xl,
                          AppSpacing.xl + bottomInset,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(color: colors.accent),
                            const SizedBox(height: AppSpacing.md),
                            Text(
                              subtitle,
                              style: TextStyle(
                                color: colors.secondary,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : body.isEmpty
                  ? LayoutBuilder(
                      builder: (context, constraints) => SingleChildScrollView(
                        controller: widget.scrollController,
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(
                          AppSpacing.xl,
                          AppSpacing.xl,
                          AppSpacing.xl,
                          AppSpacing.xl + bottomInset,
                        ),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight:
                                (constraints.maxHeight -
                                        AppSpacing.xl * 2 -
                                        bottomInset)
                                    .clamp(0.0, double.infinity),
                          ),
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '这一页是纯图像，或者文字层为空。',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: colors.secondary,
                                    height: 1.6,
                                  ),
                                ),
                                if (widget.loadText != null) ...[
                                  const SizedBox(height: AppSpacing.md),
                                  FilledButton.icon(
                                    onPressed: () =>
                                        unawaited(_runLoad(forceOcr: true)),
                                    icon: const Icon(
                                      Icons.document_scanner_outlined,
                                      size: 18,
                                    ),
                                    label: const Text('使用本机 OCR 识别本页'),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    )
                  : SelectionArea(
                      key: _selectionKey,
                      onSelectionChanged: (content) {
                        _selected = content;
                      },
                      contextMenuBuilder: (context, selectableRegionState) {
                        final defaults =
                            selectableRegionState.contextMenuButtonItems;
                        final quote = _selected?.plainText.trim() ?? '';
                        final items = <ContextMenuButtonItem>[
                          for (final item in defaults)
                            switch (item.type) {
                              ContextMenuButtonType.copy => item.copyWith(
                                label: '复制',
                              ),
                              ContextMenuButtonType.share => item.copyWith(
                                label: '分享',
                              ),
                              ContextMenuButtonType.selectAll => item.copyWith(
                                label: '全选',
                              ),
                              _ => item,
                            },
                          if (widget.allowAddNote && quote.isNotEmpty)
                            ContextMenuButtonItem(
                              label: '写笔记',
                              onPressed: _addSelectedAsNote,
                            ),
                        ];
                        return AdaptiveTextSelectionToolbar.buttonItems(
                          anchors: selectableRegionState.contextMenuAnchors,
                          buttonItems: items,
                        );
                      },
                      child: AppScrollEdgeFade(
                        color: colors.headerBg,
                        fadeTop: true,
                        fadeBottom: true,
                        child: ListView(
                          controller: widget.scrollController,
                          padding: const EdgeInsets.fromLTRB(
                            20,
                            AppSpacing.md,
                            20,
                            AppSpacing.xl,
                          ),
                          children: [
                            Text(
                              body,
                              style: TextStyle(
                                color: colors.text,
                                fontSize: 15,
                                height: 1.75,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
            if (!_loading && body.isNotEmpty) ...[
              Divider(height: 1, color: colors.border),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  AppSpacing.sm,
                  20,
                  AppSpacing.sm + bottomInset,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.allowAddNote
                            ? '长按选句可直接写笔记'
                            : '长按可以选择部分文字',
                        style: TextStyle(
                          color: colors.secondary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    AppCopyMorphButton(
                      label: '全部复制',
                      copiedLabel: '已复制',
                      colors: colors,
                      onCopy: () async {
                        await Clipboard.setData(ClipboardData(text: body));
                        if (!context.mounted) return;
                        AppToast.success(
                          context,
                          '本页文字已复制',
                          bottomOffset: 64,
                          colors: colors,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
