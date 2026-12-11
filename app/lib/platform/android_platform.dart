import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class AndroidStoragePaths {
  const AndroidStoragePaths({
    required this.appDir,
    required this.downloadDir,
  });

  final String appDir;
  final String downloadDir;
}

class AndroidAppBuildInfo {
  const AndroidAppBuildInfo({
    required this.versionName,
    required this.versionCode,
    required this.abi,
    required this.apkSha256,
  });

  final String versionName;
  final int versionCode;
  final String abi;
  final String apkSha256;
}

class AndroidQrScanResult {
  const AndroidQrScanResult({
    required this.status,
    this.qrJson = '',
    this.deviceName = '',
  });

  final String status;
  final String qrJson;
  final String deviceName;

  bool get isScanned => status == 'scanned' && qrJson.isNotEmpty;
  bool get isManualRequested => status == 'manual';
}

class AndroidPlatform {
  AndroidPlatform._();

  static const MethodChannel _channel =
      MethodChannel('com.lumen.lumen_app/platform');

  static final ValueNotifier<bool> isInNativePip = ValueNotifier<bool>(false);
  static VoidCallback? onPipTogglePlay;
  static VoidCallback? onScheduleJobTick;
  static bool _initialized = false;

  static void initialize() {
    if (!Platform.isAndroid || _initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onPipChanged') {
        isInNativePip.value = call.arguments == true;
      } else if (call.method == 'onPipTogglePlay') {
        onPipTogglePlay?.call();
      } else if (call.method == 'onScheduleJobTick') {
        onScheduleJobTick?.call();
      }
    });
  }

  static Future<AndroidStoragePaths?> getStoragePaths() async {
    if (!Platform.isAndroid) return null;
    try {
      final map = await _channel.invokeMapMethod<String, String>(
        'getStoragePaths',
      );
      if (map == null) return null;
      final appDir = map['appDir'];
      final downloadDir = map['downloadDir'];
      if (appDir == null || downloadDir == null) return null;
      return AndroidStoragePaths(appDir: appDir, downloadDir: downloadDir);
    } catch (_) {
      return null;
    }
  }

  static Future<void> setPipAutoEnter(
    bool enabled, {
    bool? isPlaying,
    Size? videoSize,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('setPipAutoEnter', {
        'enabled': enabled,
        'isPlaying': ?isPlaying,
        if (videoSize != null && videoSize.width > 0 && videoSize.height > 0) ...{
          'aspectWidth': videoSize.width.round(),
          'aspectHeight': videoSize.height.round(),
        },
      });
    } catch (_) {
      // Ignored in tests or devices without PiP support.
    }
  }

  static Future<bool> enterPip({Size? videoSize}) async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('enterPip', {
            if (videoSize != null &&
                videoSize.width > 0 &&
                videoSize.height > 0) ...{
              'aspectWidth': videoSize.width.round(),
              'aspectHeight': videoSize.height.round(),
            },
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestNotificationPermission() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _channel.invokeMethod<bool>(
            'requestNotificationPermission',
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> updateDownloadService({
    required int activeCount,
    String title = '',
    int progressPercent = -1,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('updateDownloadService', {
        'activeCount': activeCount,
        'title': title,
        'progress': progressPercent,
      });
    } catch (_) {
      // Service calls fail silently on unsupported environments/tests.
    }
  }

  static Future<void> secureWrite(String key, String value) async {
    if (!Platform.isAndroid) return;
    await _channel.invokeMethod<bool>('secureWrite', {
      'key': key,
      'value': value,
    });
  }

  static Future<String?> secureRead(String key) async {
    if (!Platform.isAndroid) return null;
    return _channel.invokeMethod<String?>('secureRead', {'key': key});
  }

  static Future<void> secureDelete(String key) async {
    if (!Platform.isAndroid) return;
    await _channel.invokeMethod<bool>('secureDelete', {'key': key});
  }

  static Future<void> showEpisodeNotification({
    required int id,
    required String title,
    required String body,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('showEpisodeNotification', {
        'id': id,
        'title': title,
        'body': body,
      });
    } catch (_) {
      // Ignore in tests or when notifications are denied.
    }
  }

  static Future<void> setScheduleJob({
    required bool enabled,
    int intervalMinutes = 30,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('setScheduleJob', {
        'enabled': enabled,
        'intervalMinutes': intervalMinutes,
      });
    } catch (_) {
      // Ignore on unsupported environments/tests.
    }
  }

  /// Opens the website's own login / anti-bot challenge page in a native Android WebView.
  /// Returns only the session cookies, User-Agent, and active domain URL — never passwords.
  static Future<({String cookies, String domainUrl, String userAgent})?>
      openLoginWebView({
    required String url,
    required String title,
    String? successUrlContains,
    String? sessionCookieName,
  }) async {
    if (!Platform.isAndroid) return null;
    final map = await _channel.invokeMapMethod<String, String>(
      'openLoginWebView',
      {
        'url': url,
        'title': title,
        'successUrlContains': successUrlContains,
        'sessionCookieName': sessionCookieName,
      },
    );
    if (map == null) return null;
    final cookies = map['cookies']?.trim() ?? '';
    final domainUrl = map['domainUrl']?.trim() ?? url;
    final userAgent = map['userAgent']?.trim() ?? '';
    final verified = map['verified'] == 'true';
    if (cookies.isEmpty && !verified) return null;
    return (cookies: cookies, domainUrl: domainUrl, userAgent: userAgent);
  }

  static Future<AndroidAppBuildInfo?> getAppBuildInfo() async {
    if (!Platform.isAndroid) return null;
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'getAppBuildInfo',
      );
      if (raw == null) return null;
      final versionName = raw['versionName']?.toString() ?? '0.1.0';
      final versionCode = (raw['versionCode'] as num?)?.toInt() ?? 0;
      final abi = raw['abi']?.toString() ?? 'arm64-v8a';
      final apkSha256 = raw['apkSha256']?.toString() ?? '';
      return AndroidAppBuildInfo(
        versionName: versionName,
        versionCode: versionCode,
        abi: abi,
        apkSha256: apkSha256,
      );
    } catch (_) {
      return null;
    }
  }

  /// Launches the Android system package installer for [filePath].
  /// Returns `'started'` when the installer opens, `'permission_required'` when
  /// Android Settings was opened to grant `REQUEST_INSTALL_PACKAGES`, or `null`
  /// on non-Android platforms.
  static Future<String?> installApk(String filePath) async {
    if (!Platform.isAndroid) return null;
    return _channel.invokeMethod<String>('installApk', {
      'filePath': filePath,
    });
  }

  static Future<String> getDeviceName() async {
    if (!Platform.isAndroid) return 'Lumen Klien';
    try {
      final name = await _channel.invokeMethod<String>('getDeviceName');
      final trimmed = name?.trim() ?? '';
      return trimmed.isNotEmpty ? trimmed : 'HP Android';
    } catch (_) {
      return 'HP Android';
    }
  }

  static Future<AndroidQrScanResult?> scanPairingQr() async {
    if (!Platform.isAndroid) return null;
    try {
      final raw = await _channel.invokeMapMethod<String, String>(
        'scanPairingQr',
      );
      if (raw == null) return const AndroidQrScanResult(status: 'cancelled');
      return AndroidQrScanResult(
        status: raw['status'] ?? 'cancelled',
        qrJson: raw['qrJson'] ?? '',
        deviceName: raw['deviceName'] ?? '',
      );
    } catch (_) {
      return const AndroidQrScanResult(status: 'manual');
    }
  }

  static Future<({int port, String token})?> initWebViewFetcher() async {
    if (!Platform.isAndroid) return null;
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'initWebViewFetcher',
      );
      if (raw == null) return null;
      final port = (raw['port'] as num?)?.toInt() ?? 0;
      final token = raw['token']?.toString() ?? '';
      if (port <= 0 || token.isEmpty) return null;
      return (port: port, token: token);
    } catch (_) {
      return null;
    }
  }

  static Future<void> setWebViewProxy(String? proxyUrl) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('setWebViewProxy', {
        'proxyUrl': proxyUrl ?? '',
      });
    } catch (_) {
      // Ignored on older WebView builds without PROXY_OVERRIDE support.
    }
  }

  /// Sets native Android Activity orientation using sensor-aware constants
  /// (`sensorLandscape`, `sensorPortrait`, `sensor`, or `unspecified`) so
  /// 180-degree phone flips work even when system rotation lock is enabled.
  static Future<void> setOrientationMode(String mode) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('setOrientationMode', {'mode': mode});
    } catch (_) {
      // Ignored in tests or unsupported environments.
    }
  }
}
