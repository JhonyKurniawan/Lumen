import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

abstract class SystemMediaAdapter {
  Future<double?> getSystemVolume();
  Future<bool> setSystemVolume(double level0To1);
  Future<double?> getSystemBrightness();
  Future<bool> setWindowBrightness(double level0To1);
  Future<void> restoreWindowBrightness();
}

class _PlatformSystemMediaAdapter implements SystemMediaAdapter {
  static const _androidChannel = MethodChannel('com.lumen.lumen_app/platform');

  @override
  Future<double?> getSystemVolume() async {
    // Only Android syncs player volume with device system volume; Windows
    // desktop intentionally keeps player volume isolated to the app.
    if (!Platform.isAndroid) return null;
    try {
      final v = await _androidChannel.invokeMethod<double>('getSystemVolume');
      return v?.clamp(0.0, 1.0);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> setSystemVolume(double level0To1) async {
    if (!Platform.isAndroid) return false;
    final clamped = level0To1.clamp(0.0, 1.0);
    try {
      return await _androidChannel.invokeMethod<bool>(
            'setSystemVolume',
            {'level': clamped},
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<double?> getSystemBrightness() async {
    if (!Platform.isAndroid) return null;
    try {
      final v =
          await _androidChannel.invokeMethod<double>('getSystemBrightness');
      return v?.clamp(0.01, 1.0);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> setWindowBrightness(double level0To1) async {
    if (!Platform.isAndroid) return false;
    try {
      return await _androidChannel.invokeMethod<bool>(
            'setWindowBrightness',
            {'level': level0To1.clamp(0.01, 1.0)},
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> restoreWindowBrightness() async {
    if (!Platform.isAndroid) return;
    try {
      await _androidChannel.invokeMethod<bool>('restoreWindowBrightness');
    } catch (_) {}
  }
}

class SystemMediaControls {
  SystemMediaControls._();

  static SystemMediaAdapter _adapter = _PlatformSystemMediaAdapter();

  @visibleForTesting
  static void setAdapterForTest(SystemMediaAdapter? adapter) {
    _adapter = adapter ?? _PlatformSystemMediaAdapter();
  }

  static Future<double?> getSystemVolume() => _adapter.getSystemVolume();
  static Future<bool> setSystemVolume(double level0To1) =>
      _adapter.setSystemVolume(level0To1);
  static Future<double?> getSystemBrightness() =>
      _adapter.getSystemBrightness();
  static Future<bool> setWindowBrightness(double level0To1) =>
      _adapter.setWindowBrightness(level0To1);
  static Future<void> restoreWindowBrightness() =>
      _adapter.restoreWindowBrightness();
}
