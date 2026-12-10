import 'dart:io';

import '../state/lumen_backend.dart';
import 'android_platform.dart';

/// Cross-platform encrypted key-value store for session cookies and hub device tokens.
/// - Android: hardware-backed AndroidKeyStore (AES-256-GCM) via Kotlin MethodChannel.
/// - Windows: OS-level DPAPI (`CryptProtectData`, current-user scope) in Rust core.
/// Never writes secrets into SQLite and never logs plaintext values.
class SecureStore {
  SecureStore._();

  static Future<void> write(
    LumenBackend backend,
    String key,
    String value,
  ) async {
    if (Platform.isAndroid) {
      await AndroidPlatform.secureWrite(key, value);
    } else if (Platform.isWindows) {
      await backend.desktopSecureWrite(key, value);
    }
  }

  static Future<String?> read(LumenBackend backend, String key) async {
    if (Platform.isAndroid) {
      return AndroidPlatform.secureRead(key);
    }
    if (Platform.isWindows) {
      return backend.desktopSecureRead(key);
    }
    return null;
  }

  static Future<void> delete(LumenBackend backend, String key) async {
    if (Platform.isAndroid) {
      await AndroidPlatform.secureDelete(key);
    } else if (Platform.isWindows) {
      await backend.desktopSecureDelete(key);
    }
  }
}
