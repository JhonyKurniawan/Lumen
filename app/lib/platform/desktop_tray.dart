import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'desktop_webview.dart';

/// Manages the Windows system tray icon and optional "close to tray" behavior
/// so the local PC Hub stays active in the background with minimal RAM usage.
class DesktopTrayController with TrayListener, WindowListener {
  DesktopTrayController._();

  static final DesktopTrayController instance = DesktopTrayController._();

  bool _initialized = false;
  bool _closeToTray = false;
  bool _quitting = false;
  String _appDir = '';

  static bool get isSupported =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  Future<void> initialize({
    required bool closeToTray,
    String appDir = '',
  }) async {
    _closeToTray = closeToTray;
    if (appDir.isNotEmpty) {
      _appDir = appDir;
    }
    if (!isSupported || _initialized) {
      await setCloseToTray(closeToTray);
      return;
    }
    try {
      await windowManager.ensureInitialized();
      windowManager.addListener(this);
      trayManager.addListener(this);
      await trayManager.setIcon(
        Platform.isWindows
            ? 'assets/icons/app_icon.ico'
            : 'assets/icons/app_icon.ico',
      );
      await trayManager.setToolTip('Lumen · PC Hub');
      await trayManager.setContextMenu(
        Menu(
          items: [
            MenuItem(key: 'open', label: 'Buka Lumen'),
            MenuItem.separator(),
            MenuItem(key: 'exit', label: 'Keluar'),
          ],
        ),
      );
      _initialized = true;
      await setCloseToTray(closeToTray);
    } catch (_) {
      _initialized = false;
    }
  }

  Future<void> setCloseToTray(bool enabled) async {
    _closeToTray = enabled;
    if (!isSupported || !_initialized) return;
    try {
      await windowManager.setPreventClose(enabled);
    } catch (_) {
      // Ignore on unsupported window environments.
    }
  }

  Future<void> showWindow() async {
    if (!isSupported) return;
    try {
      await windowManager.show();
      await windowManager.restore();
      await windowManager.focus();
    } catch (_) {
      // Ignore transient focus errors.
    }
  }

  Future<void> quitApp() async {
    _quitting = true;
    try {
      await trayManager.destroy();
    } catch (_) {}
    try {
      await windowManager.setPreventClose(false);
      await windowManager.destroy();
    } catch (_) {
      exit(0);
    }
  }

  Future<void> _enterLowRamTray() async {
    // Prefer handing off the PC Hub server to the lightweight native Rust/Win32
    // process (`lumen_hub_tray.exe`, ~10-15 MB RAM, zero Flutter/GPU engine).
    if (Platform.isWindows) {
      final handedOff = await DesktopWebView.handoffToHeadlessTray(
        appDir: _appDir,
      );
      if (handedOff) {
        _quitting = true;
        try {
          await trayManager.destroy();
        } catch (_) {}
        exit(0);
      }
    }
    // Fallback when running without lumen_hub_tray.exe (e.g. `flutter run`):
    // hide the window, evict decoded image caches, and trim working set RAM.
    try {
      await windowManager.hide();
    } catch (_) {}
    try {
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    } catch (_) {}
    await DesktopWebView.trimMemory();
  }

  @override
  void onWindowClose() {
    if (_quitting || !_closeToTray) {
      unawaited(quitApp());
      return;
    }
    unawaited(_enterLowRamTray());
  }

  @override
  void onTrayIconMouseDown() {
    unawaited(showWindow());
  }

  @override
  void onTrayIconRightMouseDown() {
    unawaited(trayManager.popUpContextMenu());
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    if (menuItem.key == 'open') {
      unawaited(showWindow());
    } else if (menuItem.key == 'exit') {
      unawaited(quitApp());
    }
  }
}
