import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

class DesktopWindowController with WindowListener {
  DesktopWindowController._();

  static final DesktopWindowController _instance = DesktopWindowController._();
  static bool _initialized = false;
  static bool _fullScreen = false;
  static bool _wasMaximized = false;
  static bool _transitioningFloat = false;
  static Rect? _savedBounds;

  /// Emits `true` when the desktop window is shrunk into a frameless,
  /// always-on-top external floating mini-player outside the main app shell.
  static final ValueNotifier<bool> isFloatingMiniPlayer =
      ValueNotifier<bool>(false);

  /// Optional callback checked when the user minimizes the main desktop window.
  /// When it returns `true`, the app transitions into the floating mini-player
  /// instead of hiding the video in the taskbar.
  static bool Function()? shouldFloatOnMinimize;

  /// Optional callback invoked before auto-floating on minimize so the caller
  /// can hand an active full/inline player into the mini-player controller.
  static VoidCallback? onAutoFloatMinimize;

  static bool get isDesktopSupported =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  static bool get isMiniAlwaysOnTop => isFloatingMiniPlayer.value;
  static bool get isFullScreen => _fullScreen;

  static Future<void> ensureInitialized() async {
    if (!isDesktopSupported || _initialized) return;
    try {
      await windowManager.ensureInitialized();
      windowManager.addListener(_instance);
      _initialized = true;
    } catch (_) {
      _initialized = false;
    }
  }

  static Future<bool> setFullScreen(bool enable) async {
    if (enable && isFloatingMiniPlayer.value) {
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

  /// Toggles the frameless always-on-top external floating mini-player window
  /// on desktop so video playback stays visible above other applications.
  static Future<bool> setMiniAlwaysOnTop(bool enable) async {
    if (enable && _fullScreen) {
      await setFullScreen(false);
    }
    if (!isDesktopSupported || !_initialized) {
      isFloatingMiniPlayer.value = enable;
      return isFloatingMiniPlayer.value;
    }
    if (_transitioningFloat) return isFloatingMiniPlayer.value;
    _transitioningFloat = true;
    try {
      if (enable && !isFloatingMiniPlayer.value) {
        _wasMaximized = await windowManager.isMaximized();
        if (_wasMaximized) {
          await windowManager.unmaximize();
        }
        _savedBounds = await windowManager.getBounds();
        await windowManager.setMinimumSize(const Size(300, 169));
        await windowManager.setTitleBarStyle(
          TitleBarStyle.hidden,
          windowButtonVisibility: false,
        );
        await windowManager.setAlwaysOnTop(true);
        await windowManager.setSize(const Size(440, 248));
        isFloatingMiniPlayer.value = true;
      } else if (!enable && isFloatingMiniPlayer.value) {
        await windowManager.setAlwaysOnTop(false);
        await windowManager.setTitleBarStyle(
          TitleBarStyle.normal,
          windowButtonVisibility: true,
        );
        await windowManager.setMinimumSize(const Size(360, 480));
        if (_savedBounds != null) {
          await windowManager.setBounds(_savedBounds);
        }
        if (_wasMaximized) {
          await windowManager.maximize();
        }
        isFloatingMiniPlayer.value = false;
      }
    } catch (_) {
      isFloatingMiniPlayer.value = false;
    } finally {
      _transitioningFloat = false;
    }
    return isFloatingMiniPlayer.value;
  }

  @override
  void onWindowMinimize() {
    if (_transitioningFloat || isFloatingMiniPlayer.value) return;
    if (shouldFloatOnMinimize?.call() == true) {
      unawaited(_floatFromMinimize());
    }
  }

  Future<void> _floatFromMinimize() async {
    try {
      onAutoFloatMinimize?.call();
      await windowManager.restore();
      await windowManager.show();
      await setMiniAlwaysOnTop(true);
    } catch (_) {
      // Non-fatal if OS rejects window state change during transition.
    }
  }
}
