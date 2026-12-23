import 'dart:async';

import 'package:flutter/foundation.dart';

/// Which direction the floating jump-back pill should currently offer.
enum ReaderJumpBannerMode { back, forward }

/// Snapshot of a reading anchor captured right before a non-linear jump
/// (TOC, search, bookmark, footnote, or scrubber).
@immutable
class ReaderJumpEntry {
  ReaderJumpEntry({
    required this.chapterIndex,
    this.paragraphIndex = 0,
    this.characterOffset = 0,
    this.chapterTitle = '',
    this.reasonLabel = '',
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  final int chapterIndex;
  final int paragraphIndex;
  final int characterOffset;
  final String chapterTitle;
  final String reasonLabel;
  final DateTime timestamp;

  /// Human-friendly chapter label with an automatic fallback when the chapter
  /// title is blank.
  String get displayTitle {
    final trimmed = chapterTitle.trim();
    if (trimmed.isNotEmpty) return trimmed;
    return '第 ${chapterIndex + 1} 章';
  }

  /// True when both entries reference the exact same chapter/paragraph/offset
  /// coordinate, ignoring metadata like [reasonLabel] or [timestamp].
  bool isSameLocation(ReaderJumpEntry other) =>
      chapterIndex == other.chapterIndex &&
      paragraphIndex == other.paragraphIndex &&
      characterOffset == other.characterOffset;

  ReaderJumpEntry copyWith({
    int? chapterIndex,
    int? paragraphIndex,
    int? characterOffset,
    String? chapterTitle,
    String? reasonLabel,
    DateTime? timestamp,
  }) {
    return ReaderJumpEntry(
      chapterIndex: chapterIndex ?? this.chapterIndex,
      paragraphIndex: paragraphIndex ?? this.paragraphIndex,
      characterOffset: characterOffset ?? this.characterOffset,
      chapterTitle: chapterTitle ?? this.chapterTitle,
      reasonLabel: reasonLabel ?? this.reasonLabel,
      timestamp: timestamp ?? this.timestamp,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ReaderJumpEntry &&
        other.chapterIndex == chapterIndex &&
        other.paragraphIndex == paragraphIndex &&
        other.characterOffset == characterOffset &&
        other.chapterTitle == chapterTitle &&
        other.reasonLabel == reasonLabel &&
        other.timestamp == timestamp;
  }

  @override
  int get hashCode => Object.hash(
    chapterIndex,
    paragraphIndex,
    characterOffset,
    chapterTitle,
    reasonLabel,
    timestamp,
  );

  @override
  String toString() =>
      'ReaderJumpEntry(chapter=$chapterIndex, paragraph=$paragraphIndex, '
      'offset=$characterOffset, title="$chapterTitle", reason="$reasonLabel")';
}

/// Manages a bounded LIFO jump-back stack (max 12 entries) plus a 1-step
/// forward redo slot so accidental "return" taps are effortlessly reversible.
///
/// The floating pill banner auto-hides cleanly after [bannerTimeout] (9 seconds
/// by default) via a cancellable [Timer] that is always cancelled on [dispose].
class ReaderJumpHistoryController extends ChangeNotifier {
  ReaderJumpHistoryController({
    this.maxEntries = defaultMaxEntries,
    this.bannerTimeout = defaultBannerTimeout,
  }) : assert(maxEntries > 0, 'maxEntries must be positive');

  static const int defaultMaxEntries = 12;
  static const Duration defaultBannerTimeout = Duration(seconds: 9);

  final int maxEntries;
  final Duration bannerTimeout;

  final List<ReaderJumpEntry> _backStack = <ReaderJumpEntry>[];
  ReaderJumpEntry? _forwardTarget;
  ReaderJumpEntry? _lastPoppedBack;
  ReaderJumpEntry? _pendingDestination;
  ReaderJumpBannerMode _bannerMode = ReaderJumpBannerMode.back;
  bool _bannerVisible = false;
  Timer? _hideTimer;
  bool _disposed = false;

  /// Read-only snapshot of the back stack from oldest to newest.
  List<ReaderJumpEntry> get history =>
      List<ReaderJumpEntry>.unmodifiable(_backStack);

  int get length => _backStack.length;

  bool get canGoBack => _backStack.isNotEmpty;

  bool get canGoForward => _forwardTarget != null;

  bool get bannerVisible =>
      _bannerVisible &&
      ((_bannerMode == ReaderJumpBannerMode.forward && canGoForward) ||
          (_bannerMode == ReaderJumpBannerMode.back && canGoBack));

  ReaderJumpBannerMode get bannerMode => _bannerMode;

  bool get isShowingForward =>
      _bannerMode == ReaderJumpBannerMode.forward && canGoForward;

  ReaderJumpEntry? get backTarget =>
      _backStack.isEmpty ? null : _backStack.last;

  ReaderJumpEntry? get forwardTarget => _forwardTarget;

  /// Records the reader's anchor immediately before a non-linear jump.
  ///
  /// Optionally accepts [destination] so a subsequent [popBack] call without an
  /// explicit `currentPosition` can still offer 1-step forward redo.
  void recordJumpFrom({
    required int chapterIndex,
    int paragraphIndex = 0,
    int characterOffset = 0,
    String chapterTitle = '',
    String reasonLabel = '跳转',
    DateTime? timestamp,
    ReaderJumpEntry? destination,
  }) {
    recordEntry(
      ReaderJumpEntry(
        chapterIndex: chapterIndex,
        paragraphIndex: paragraphIndex,
        characterOffset: characterOffset,
        chapterTitle: chapterTitle,
        reasonLabel: reasonLabel,
        timestamp: timestamp,
      ),
      destination: destination,
    );
  }

  /// Pushes a pre-built [ReaderJumpEntry] onto the back stack.
  void recordEntry(ReaderJumpEntry entry, {ReaderJumpEntry? destination}) {
    if (_disposed) return;

    if (_backStack.isNotEmpty && _backStack.last.isSameLocation(entry)) {
      _backStack[_backStack.length - 1] = entry;
    } else {
      _backStack.add(entry);
      if (_backStack.length > maxEntries) {
        _backStack.removeRange(0, _backStack.length - maxEntries);
      }
    }

    // Starting a new jump supersedes any previous 1-step forward redo slot.
    _forwardTarget = null;
    _lastPoppedBack = null;
    _pendingDestination = destination;
    _bannerMode = ReaderJumpBannerMode.back;
    _showBannerWithTimer();
    notifyListeners();
  }

  /// Pops the most recent pre-jump anchor so the reader can return immediately.
  ///
  /// Pass [currentPosition] (the location the reader is leaving) to populate
  /// the 1-step forward redo slot; when omitted, any destination supplied at
  /// [recordJumpFrom] time is used as a fallback.
  ReaderJumpEntry? popBack({ReaderJumpEntry? currentPosition}) {
    if (_disposed || _backStack.isEmpty) return null;

    final target = _backStack.removeLast();
    _lastPoppedBack = target;
    final redoAnchor = currentPosition ?? _pendingDestination;
    _pendingDestination = null;
    _forwardTarget = redoAnchor;

    if (_forwardTarget != null) {
      _bannerMode = ReaderJumpBannerMode.forward;
      _showBannerWithTimer();
    } else if (_backStack.isNotEmpty) {
      _bannerMode = ReaderJumpBannerMode.back;
      _showBannerWithTimer();
    } else {
      _hideBannerInternal();
    }

    notifyListeners();
    return target;
  }

  /// Consumes the 1-step forward redo slot after an accidental [popBack],
  /// returning the reader to where they jumped from and restoring the anchor
  /// back onto the return stack.
  ReaderJumpEntry? popForward({ReaderJumpEntry? currentPosition}) {
    if (_disposed || _forwardTarget == null) return null;

    final target = _forwardTarget!;
    _forwardTarget = null;

    final restoreEntry =
        (currentPosition != null && !currentPosition.isSameLocation(target))
        ? currentPosition
        : _lastPoppedBack;
    _lastPoppedBack = null;
    if (restoreEntry != null) {
      if (_backStack.isNotEmpty &&
          _backStack.last.isSameLocation(restoreEntry)) {
        _backStack[_backStack.length - 1] = restoreEntry;
      } else {
        _backStack.add(restoreEntry);
        if (_backStack.length > maxEntries) {
          _backStack.removeRange(0, _backStack.length - maxEntries);
        }
      }
    }

    if (_backStack.isNotEmpty) {
      _bannerMode = ReaderJumpBannerMode.back;
      _showBannerWithTimer();
    } else {
      _hideBannerInternal();
    }

    notifyListeners();
    return target;
  }

  /// Quietly hides the floating pill while preserving the underlying history.
  void dismissBanner() {
    if (_disposed) return;
    final wasVisible = _bannerVisible;
    _hideBannerInternal();
    if (wasVisible) {
      notifyListeners();
    }
  }

  /// Clears all jump history, cancels any active timer, and hides the banner.
  void clear() {
    if (_disposed) return;
    final hadState =
        _backStack.isNotEmpty ||
        _forwardTarget != null ||
        _bannerVisible ||
        _hideTimer != null;
    _backStack.clear();
    _forwardTarget = null;
    _lastPoppedBack = null;
    _pendingDestination = null;
    _bannerMode = ReaderJumpBannerMode.back;
    _hideBannerInternal();
    if (hadState) {
      notifyListeners();
    }
  }

  void _showBannerWithTimer() {
    _hideTimer?.cancel();
    _bannerVisible = true;
    _hideTimer = Timer(bannerTimeout, () {
      if (_disposed) return;
      _hideTimer = null;
      if (_bannerVisible) {
        _bannerVisible = false;
        notifyListeners();
      }
    });
  }

  void _hideBannerInternal() {
    _hideTimer?.cancel();
    _hideTimer = null;
    _bannerVisible = false;
  }

  @override
  void dispose() {
    _disposed = true;
    _hideTimer?.cancel();
    _hideTimer = null;
    super.dispose();
  }
}
