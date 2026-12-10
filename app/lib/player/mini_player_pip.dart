import 'dart:async';

import 'package:material_ui/material_ui.dart';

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
  bool _alwaysOnTop = DesktopWindowController.isMiniAlwaysOnTop;

  Future<void> _toggleAlwaysOnTop() async {
    final next = await DesktopWindowController.setMiniAlwaysOnTop(!_alwaysOnTop);
    if (!mounted) return;
    setState(() => _alwaysOnTop = next);
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final ctrl = widget.controller;

    return AnimatedBuilder(
      animation: ctrl,
      builder: (context, _) {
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
                    if (DesktopWindowController.isDesktopSupported)
                      LumenIconButton(
                        icon: LumenIconName.pip,
                        tooltip: _alwaysOnTop
                            ? 'Matikan selalu di atas'
                            : 'Selalu di atas',
                        color: _alwaysOnTop ? colors.accent : Colors.white,
                        onPressed: () => unawaited(_toggleAlwaysOnTop()),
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
