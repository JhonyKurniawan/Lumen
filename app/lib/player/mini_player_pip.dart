import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../platform/android_platform.dart';
import '../platform/desktop_window.dart';
import '../theme/lumen_theme.dart';
import '../widgets/lumen_controls.dart';
import '../widgets/lumen_icons.dart';
import 'player_controller.dart';

class MiniPlayerPip extends StatefulWidget {
  const MiniPlayerPip({
    super.key,
    required this.controller,
    required this.onExpand,
    required this.onClose,
  });

  final LumenPlayerController controller;
  final VoidCallback onExpand;
  final VoidCallback onClose;

  @override
  State<MiniPlayerPip> createState() => _MiniPlayerPipState();
}

class _MiniPlayerPipState extends State<MiniPlayerPip> {
  Future<void> _popOutExternal() async {
    if (Platform.isAndroid) {
      await AndroidPlatform.enterPip(videoSize: widget.controller.videoSize);
      return;
    }
    if (DesktopWindowController.isDesktopSupported) {
      await DesktopWindowController.setMiniAlwaysOnTop(
        !DesktopWindowController.isMiniAlwaysOnTop,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final ctrl = widget.controller;
    final supportsExternal =
        DesktopWindowController.isDesktopSupported || Platform.isAndroid;

    return AnimatedBuilder(
      animation: Listenable.merge([
        ctrl,
        DesktopWindowController.isFloatingMiniPlayer,
      ]),
      builder: (context, _) {
        final alwaysOnTop = DesktopWindowController.isMiniAlwaysOnTop;
        return Container(
          width: 300,
          decoration: BoxDecoration(
            color: LumenTokens.playerBg,
            borderRadius: BorderRadius.circular(18),
            boxShadow: colors.cardShadow,
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onTap: widget.onExpand,
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ctrl.engine.buildVideoView(
                        subtitleFontSize: 14,
                        subtitleStyle: ctrl.subtitleStyle,
                      ),
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: LumenTokens.playerBg.withValues(alpha: 0.78),
                            borderRadius:
                                BorderRadius.circular(LumenTokens.radiusPill),
                          ),
                          child: Text(
                            'Buka player',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        ctrl.media.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: Colors.white),
                      ),
                    ),
                    LumenIconButton(
                      icon: ctrl.isPlaying
                          ? LumenIconName.pause
                          : LumenIconName.play,
                      tooltip: ctrl.isPlaying ? 'Jeda' : 'Putar',
                      color: Colors.white,
                      onPressed: () => unawaited(ctrl.togglePlayPause()),
                    ),
                    if (supportsExternal)
                      LumenIconButton(
                        key: const ValueKey('mini_player_external_pip_btn'),
                        icon: LumenIconName.pip,
                        tooltip: Platform.isAndroid
                            ? 'Mengambang di luar aplikasi (PiP)'
                            : (alwaysOnTop
                                ? 'Kembalikan ke jendela utama'
                                : 'Mengambang di luar aplikasi'),
                        color: alwaysOnTop ? colors.accent : Colors.white,
                        onPressed: () => unawaited(_popOutExternal()),
                      ),
                    LumenIconButton(
                      icon: LumenIconName.close,
                      tooltip: 'Tutup mini player',
                      color: Colors.white,
                      onPressed: widget.onClose,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Full-bleed, frameless, draggable always-on-top mini-player rendered when the
/// desktop window is popped out into external floating mode.
class FloatingMiniPlayerWindow extends StatefulWidget {
  const FloatingMiniPlayerWindow({
    super.key,
    required this.controller,
    required this.onRestoreApp,
    required this.onExpandPlayer,
    required this.onClose,
  });

  final LumenPlayerController controller;
  final VoidCallback onRestoreApp;
  final VoidCallback onExpandPlayer;
  final VoidCallback onClose;

  @override
  State<FloatingMiniPlayerWindow> createState() =>
      _FloatingMiniPlayerWindowState();
}

class _FloatingMiniPlayerWindowState extends State<FloatingMiniPlayerWindow> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    return Material(
      color: LumenTokens.playerBg,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovering = true),
        onExit: (_) => setState(() => _hovering = false),
        child: Stack(
          fit: StackFit.expand,
          children: [
            DragToMoveArea(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onDoubleTap: widget.onExpandPlayer,
                child: AnimatedBuilder(
                  animation: ctrl,
                  builder: (_, _) => ctrl.engine.buildVideoView(
                    subtitleFontSize: 16,
                    subtitleStyle: ctrl.subtitleStyle,
                  ),
                ),
              ),
            ),
            IgnorePointer(
              ignoring: !_hovering,
              child: AnimatedOpacity(
                opacity: _hovering ? 1.0 : 0.0,
                duration: LumenTokens.motionFast,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.72),
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.78),
                      ],
                      stops: const [0.0, 0.45, 1.0],
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      DragToMoveArea(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 6, 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  ctrl.media.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                              ),
                              LumenIconButton(
                                icon: LumenIconName.fullscreen,
                                tooltip: 'Kembali ke aplikasi',
                                color: Colors.white,
                                onPressed: widget.onRestoreApp,
                              ),
                              LumenIconButton(
                                icon: LumenIconName.close,
                                tooltip: 'Tutup mini player',
                                color: Colors.white,
                                onPressed: widget.onClose,
                              ),
                            ],
                          ),
                        ),
                      ),
                      AnimatedBuilder(
                        animation: ctrl,
                        builder: (_, _) => Padding(
                          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              LumenIconButton(
                                icon: LumenIconName.back,
                                tooltip: 'Mundur 10 detik',
                                color: Colors.white,
                                onPressed: () => unawaited(
                                  ctrl.seekRelative(
                                    const Duration(seconds: -10),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              LumenIconButton(
                                icon: ctrl.isPlaying
                                    ? LumenIconName.pause
                                    : LumenIconName.play,
                                tooltip: ctrl.isPlaying ? 'Jeda' : 'Putar',
                                color: Colors.white,
                                onPressed: () =>
                                    unawaited(ctrl.togglePlayPause()),
                              ),
                              const SizedBox(width: 8),
                              LumenIconButton(
                                icon: LumenIconName.forward,
                                tooltip: 'Maju 10 detik',
                                color: Colors.white,
                                onPressed: () => unawaited(
                                  ctrl.seekRelative(
                                    const Duration(seconds: 10),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
