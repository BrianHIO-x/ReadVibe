import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Hardware volume key direction forwarded from Android while capture is active.
enum VolumeKeyDirection { up, down }

/// Local device battery reading returned by [ReaderErgonomicsService].
typedef BatteryStatus = ({int level, bool charging});

/// Mockable platform transport for [ReaderErgonomicsService].
abstract interface class ReaderErgonomicsGateway {
  Future<void> setBrightness(double? value);

  Future<double> getBrightness();

  Future<BatteryStatus> getBatteryStatus();

  Future<void> setVolumeKeyCapture(bool enabled);

  Stream<VolumeKeyDirection> get volumeKeyStream;

  void dispose();
}

/// Offline hardware ergonomics service wrapping `com.readvibe.app/reader_ergonomics`.
///
/// Controls per-window reader brightness, queries local battery level/charging
/// state for the immersive micro-HUD, and streams intercepted hardware volume
/// key presses while reading.
class ReaderErgonomicsService {
  ReaderErgonomicsService._();

  static const String channelName = 'com.readvibe.app/reader_ergonomics';
  static const double minBrightness = 0.01;
  static const double maxBrightness = 1.0;

  static ReaderErgonomicsGateway? _gateway;

  static ReaderErgonomicsGateway get _activeGateway =>
      _gateway ??= _MethodChannelErgonomicsGateway();

  /// Replaces the underlying platform gateway for unit/widget tests.
  @visibleForTesting
  static void setGatewayForTesting(ReaderErgonomicsGateway? gateway) {
    _gateway?.dispose();
    _gateway = gateway;
  }

  /// Resets the gateway, closes active volume-key streams, and detaches channel
  /// handlers between tests.
  @visibleForTesting
  static void resetForTesting() {
    _gateway?.dispose();
    _gateway = null;
  }

  /// Sets per-window brightness (`0.01..1.0`), or passes `null` to restore
  /// Android's system automatic brightness.
  static Future<void> setBrightness(double? value) {
    final normalized = value == null || !value.isFinite
        ? null
        : value.clamp(minBrightness, maxBrightness).toDouble();
    return _activeGateway.setBrightness(normalized);
  }

  /// Returns current window brightness override or system brightness
  /// (`0.0..1.0`), or `-1.0` when unavailable / using system default.
  static Future<double> getBrightness() => _activeGateway.getBrightness();

  /// Reads current local battery percentage (`0..100`) and charging state.
  static Future<BatteryStatus> getBatteryStatus() =>
      _activeGateway.getBatteryStatus();

  /// Enables or disables hardware volume-key interception on the reader window.
  static Future<void> setVolumeKeyCapture(bool enabled) =>
      _activeGateway.setVolumeKeyCapture(enabled);

  /// Broadcast stream of hardware volume key presses while capture is enabled.
  static Stream<VolumeKeyDirection> get volumeKeyStream =>
      _activeGateway.volumeKeyStream;
}

class _MethodChannelErgonomicsGateway implements ReaderErgonomicsGateway {
  _MethodChannelErgonomicsGateway() {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  static const _channel = MethodChannel(ReaderErgonomicsService.channelName);

  final StreamController<VolumeKeyDirection> _volumeController =
      StreamController<VolumeKeyDirection>.broadcast();
  Future<void> _commandQueue = Future<void>.value();
  bool _disposed = false;

  Future<void> _handleNativeCall(MethodCall call) async {
    if (_disposed) return;
    if (call.method != 'onVolumeKey') return;
    final raw = switch (call.arguments) {
      String text => text,
      Map<Object?, Object?> map => map['direction']?.toString(),
      _ => null,
    };
    final direction = switch (raw?.toLowerCase()) {
      'up' => VolumeKeyDirection.up,
      'down' => VolumeKeyDirection.down,
      _ => null,
    };
    if (direction != null && !_volumeController.isClosed) {
      _volumeController.add(direction);
    }
  }

  Future<void> _enqueueVoid(String method, Map<String, Object?> arguments) {
    if (_disposed) return Future<void>.value();
    return _commandQueue = _commandQueue.then((_) async {
      if (_disposed) return;
      try {
        await _channel.invokeMethod<void>(method, arguments);
      } on MissingPluginException {
        // Non-Android hosts and widget tests without a native handler are no-ops.
      } on Object catch (error) {
        debugPrint('Reader ergonomics $method failed: $error');
      }
    });
  }

  @override
  Future<void> setBrightness(double? value) =>
      _enqueueVoid('setBrightness', <String, Object?>{'value': value});

  @override
  Future<double> getBrightness() async {
    if (_disposed) return -1.0;
    try {
      final raw = await _channel.invokeMethod<Object?>('getBrightness');
      if (raw is num) {
        final parsed = raw.toDouble();
        if (!parsed.isFinite) return -1.0;
        if (parsed < 0) return -1.0;
        return parsed.clamp(0.0, 1.0).toDouble();
      }
      return -1.0;
    } on MissingPluginException {
      return -1.0;
    } on Object catch (error) {
      debugPrint('Reader ergonomics getBrightness failed: $error');
      return -1.0;
    }
  }

  @override
  Future<BatteryStatus> getBatteryStatus() async {
    if (_disposed) return (level: 100, charging: false);
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'getBatteryStatus',
      );
      if (raw == null) return (level: 100, charging: false);
      final rawLevel = raw['level'];
      final level = rawLevel is num ? rawLevel.toInt().clamp(0, 100) : 100;
      final charging = raw['charging'] == true;
      return (level: level, charging: charging);
    } on MissingPluginException {
      return (level: 100, charging: false);
    } on Object catch (error) {
      debugPrint('Reader ergonomics getBatteryStatus failed: $error');
      return (level: 100, charging: false);
    }
  }

  @override
  Future<void> setVolumeKeyCapture(bool enabled) =>
      _enqueueVoid('setVolumeKeyCapture', <String, Object?>{'enabled': enabled});

  @override
  Stream<VolumeKeyDirection> get volumeKeyStream => _volumeController.stream;

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _channel.setMethodCallHandler(null);
    unawaited(_volumeController.close());
  }
}
