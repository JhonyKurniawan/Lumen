import 'dart:io';

import 'package:flutter/services.dart';

class DesktopWebViewResult {
  const DesktopWebViewResult({
    required this.cookies,
    required this.userAgent,
    required this.domainUrl,
    required this.hasClearance,
  });

  final String cookies;
  final String userAgent;
  final String domainUrl;
  final bool hasClearance;
}

class DesktopWebView {
  static const MethodChannel _channel = MethodChannel('lumen/desktop_webview');
  static String? _profileDir;
  static bool _bridgeAvailable = false;
  static bool _initAttempted = false;

  static bool get isAvailable => Platform.isWindows && _bridgeAvailable;

  static Future<bool> ensureAvailable() async {
    if (!Platform.isWindows) return false;
    if (_bridgeAvailable) return true;
    if (!_initAttempted) return false;
    return initBridge(userDataDir: _profileDir ?? '');
  }

  static Future<bool> initBridge({required String userDataDir}) async {
    _initAttempted = true;
    if (userDataDir.isNotEmpty) {
      _profileDir = userDataDir;
    }
    if (!Platform.isWindows) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('initBridge', {
        'userDataDir': _profileDir ?? '',
      });
      _bridgeAvailable = ok == true;
      return _bridgeAvailable;
    } catch (_) {
      _bridgeAvailable = false;
      return false;
    }
  }

  /// Opens an interactive Microsoft Edge WebView2 window so the user can solve
  /// a Cloudflare challenge or complete website login directly inside Lumen.
  /// Returns `null` if cancelled by the user; throws `PlatformException` if
  /// WebView2 Runtime is unavailable on the system.
  static Future<DesktopWebViewResult?> openVerification({
    required String url,
    required String title,
    String cookieName = 'cf_clearance',
    String? successUrlContains,
    String? userDataDir,
  }) async {
    if (!Platform.isWindows) return null;
    final raw = await _channel.invokeMapMethod<String, dynamic>(
      'openVerification',
      {
        'url': url,
        'title': title,
        'cookieName': cookieName,
        'successUrlContains': successUrlContains ?? '',
        'userDataDir': userDataDir ?? _profileDir ?? '',
      },
    );
    if (raw == null) return null;
    final cookies = (raw['cookies'] as String? ?? '').trim();
    if (cookies.isEmpty) return null;
    return DesktopWebViewResult(
      cookies: cookies,
      userAgent: (raw['userAgent'] as String? ?? '').trim(),
      domainUrl: (raw['domainUrl'] as String? ?? url).trim(),
      hasClearance: raw['hasClearance'] == true,
    );
  }
}
