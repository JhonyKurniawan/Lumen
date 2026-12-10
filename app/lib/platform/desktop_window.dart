import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

class DesktopWindowController {
  DesktopWindowController._();

  static bool _initialized = false;
  static bool _miniAlwaysOnTop = false;
  static bool _fullScreen = false;
  static Rect? _savedBounds;

  static bool get isDesktopSupported =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  static bool get isMiniAlwaysOnTop => _miniAlwaysOnTop;
  static bool get isFullScreen => _fullScreen;

  static Future<void> ensureInitialized() async {
    if (!isDesktopSupported || _initialized) return;
    try {
      await windowManager.ensureInitialized();
      _initialized = true;
    } catch (_) {
      _initialized = false;
    }
  }

  static Future<bool> setFullScreen(bool enable) async {
    if (enable && _miniAlwaysOnTop) {
      await setMiniAlwaysOnTop(false);
    }
    if (!isDesktopSupported || !_initialized) {
      _fullScreen = enable;
      return _fullScreen;
    }
    try {
      if (_fullScreen != enable) {
        await windowManager.setFullScreen(enable);
        _fullScreen = enable;
      }
    } catch (_) {
      _fullScreen = false;
    }
    return _fullScreen;
  }

  static Future<bool> setMiniAlwaysOnTop(bool enable) async {
    if (enable && _fullScreen) {
      await setFullScreen(false);
    }
    if (!isDesktopSupported || !_initialized) {
      _miniAlwaysOnTop = enable;
      return _miniAlwaysOnTop;
    }
    try {
      if (enable && !_miniAlwaysOnTop) {
        _savedBounds = await windowManager.getBounds();
        await windowManager.setAlwaysOnTop(true);
        await windowManager.setSize(const Size(440, 270));
        _miniAlwaysOnTop = true;
      } else if (!enable && _miniAlwaysOnTop) {
        await windowManager.setAlwaysOnTop(false);
        if (_savedBounds != null) {
          await windowManager.setBounds(_savedBounds);
        }
        _miniAlwaysOnTop = false;
      }
    } catch (_) {
      _miniAlwaysOnTop = false;
    }
    return _miniAlwaysOnTop;
  }
}
