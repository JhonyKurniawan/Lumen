import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../platform/android_platform.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import '../widgets/lumen_controls.dart';
import '../widgets/lumen_icons.dart';
import '../widgets/lumen_motion.dart';
import 'player_controller.dart';
import 'player_sheets.dart';

class LumenPlayerOverlay extends StatefulWidget {
  const LumenPlayerOverlay({
    super.key,
    required this.controller,
    required this.compact,
    this.isFullscreen = false,
    this.onBack,
    this.onEnterPip,
    this.onToggleFullscreen,
    this.onExitFullscreenOrBack,
  });

  final LumenPlayerController controller;
  final bool compact;
  final bool isFullscreen;
  final VoidCallback? onBack;
  final VoidCallback? onEnterPip;
  final VoidCallback? onToggleFullscreen;
  final VoidCallback? onExitFullscreenOrBack;

  @override
  State<LumenPlayerOverlay> createState() => _LumenPlayerOverlayState();
}

class _LumenPlayerOverlayState extends State<LumenPlayerOverlay> {
  bool _controlsVisible = true;
  bool _hoveringBar = false;
  bool _pointerInside = false;
  Timer? _hideTimer;
  String? _gestureHud;
  Timer? _hudTimer;
  double? _dragSeekMs;

  bool get _hideImmediatelyOutsidePlayer =>
      !widget.isFullscreen && widget.controller.error == null;

  bool _isMouseEvent(PointerEvent event) =>
      event.kind == PointerDeviceKind.mouse ||
      event.kind == PointerDeviceKind.trackpad;

  bool _isMouseConnected() =>
      RendererBinding.instance.mouseTracker.mouseIsConnected;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
    _scheduleHide();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_hideImmediatelyOutsidePlayer &&
          _isMouseConnected() &&
          !_pointerInside) {
        _hideControlsImmediately();
      }
    });
  }

  @override
  void didUpdateWidget(covariant LumenPlayerOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isFullscreen &&
        !widget.isFullscreen &&
        _hideImmediatelyOutsidePlayer &&
        _isMouseConnected() &&
        !_pointerInside) {
      _hideControlsImmediately();
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    _hideTimer?.cancel();
    _hudTimer?.cancel();
    super.dispose();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (_hoveringBar) return;
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && !_hoveringBar && widget.controller.isPlaying) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _hideControlsImmediately() {
    _hideTimer?.cancel();
    if (_controlsVisible) {
      setState(() => _controlsVisible = false);
    }
  }

  void _showControls() {
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    _scheduleHide();
  }

  void _onPointerHover() {
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    _scheduleHide();
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (!mounted) return false;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    if (AndroidPlatform.isInNativePip.value) return false;

    final kb = HardwareKeyboard.instance;
    if (kb.isControlPressed || kb.isAltPressed || kb.isMetaPressed) {
      return false;
    }
    final focusedWidget = FocusManager.instance.primaryFocus?.context?.widget;
    if (focusedWidget is EditableText) return false;

    final key = event.logicalKey;
    final isRepeat = event is KeyRepeatEvent;
    final ctrl = widget.controller;

    if (!isRepeat &&
        (key == LogicalKeyboardKey.space || key == LogicalKeyboardKey.keyK)) {
      _showControls();
      unawaited(ctrl.togglePlayPause());
      return true;
    }
    if (!isRepeat && key == LogicalKeyboardKey.keyF) {
      final toggle = widget.onToggleFullscreen;
      if (toggle != null) {
        _showControls();
        toggle();
        return true;
      }
      return false;
    }
    if (!isRepeat && key == LogicalKeyboardKey.escape) {
      if (widget.isFullscreen && widget.onToggleFullscreen != null) {
        widget.onToggleFullscreen!();
        return true;
      }
      if (widget.onExitFullscreenOrBack != null) {
        widget.onExitFullscreenOrBack!();
        return true;
      }
      return false;
    }
    if (!isRepeat && key == LogicalKeyboardKey.keyM) {
      _showControls();
      unawaited(ctrl.toggleMute());
      _flashHud(ctrl.isMuted ? 'Dibisukan' : 'Volume ${ctrl.volume.round()}%');
      return true;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      _showControls();
      unawaited(ctrl.seekRelative(const Duration(seconds: -10)));
      _flashHud('-10 detik');
      return true;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _showControls();
      unawaited(ctrl.seekRelative(const Duration(seconds: 10)));
      _flashHud('+10 detik');
      return true;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _showControls();
      unawaited(ctrl.adjustVolume(5));
      _flashHud('Volume ${ctrl.volume.round()}%');
      return true;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _showControls();
      unawaited(ctrl.adjustVolume(-5));
      _flashHud(ctrl.isMuted ? 'Dibisukan' : 'Volume ${ctrl.volume.round()}%');
      return true;
    }
    return false;
  }

  void _toggleControls() {
    if (_controlsVisible) {
      _hideControlsImmediately();
    } else {
      _showControls();
    }
  }

  void _flashHud(String text) {
    _hudTimer?.cancel();
    setState(() => _gestureHud = text);
    _hudTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _gestureHud = null);
    });
  }

  void _onDoubleTapDown(TapDownDetails details, double width) {
    final isLeft = details.localPosition.dx < width / 2;
    if (isLeft) {
      unawaited(widget.controller.seekRelative(const Duration(seconds: -10)));
      _flashHud('-10 detik');
    } else {
      unawaited(widget.controller.seekRelative(const Duration(seconds: 10)));
      _flashHud('+10 detik');
    }
  }

  void _onVerticalDragUpdate(DragUpdateDetails details, double width) {
    final isLeft = details.localPosition.dx < width / 2;
    final delta = -details.delta.dy / 180.0;
    if (isLeft) {
      widget.controller.adjustBrightness(delta);
      final pct = (widget.controller.brightness * 100).round();
      _flashHud('Kecerahan $pct%');
    } else {
      unawaited(widget.controller.adjustVolume(delta * 100));
      final pct = widget.controller.volume.round();
      _flashHud('Volume $pct%');
    }
  }

  void _onHorizontalDragStart(DragStartDetails details) {
    _dragSeekMs = widget.controller.position.inMilliseconds.toDouble();
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    final durMs = widget.controller.duration.inMilliseconds;
    if (durMs <= 0) return;
    final cur = _dragSeekMs ?? widget.controller.position.inMilliseconds.toDouble();
    final next = (cur + details.delta.dx * 350).clamp(0.0, durMs.toDouble());
    _dragSeekMs = next;
    _flashHud(_formatDuration(Duration(milliseconds: next.round())));
  }

  void _onHorizontalDragEnd(DragEndDetails details) {
    if (_dragSeekMs != null) {
      unawaited(
        widget.controller.seekTo(Duration(milliseconds: _dragSeekMs!.round())),
      );
      _dragSeekMs = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final animDur = reduced ? Duration.zero : LumenTokens.motionFast;
    final ctrl = widget.controller;

    return ValueListenableBuilder<bool>(
      valueListenable: AndroidPlatform.isInNativePip,
      builder: (context, inNativePip, _) => AnimatedBuilder(
      animation: ctrl,
      builder: (context, _) {
        if (inNativePip) {
          return ctrl.engine.buildVideoView(
            subtitleFontSize: 13,
            subtitleStyle: ctrl.subtitleStyle,
          );
        }
        final durMs = math.max(1, ctrl.duration.inMilliseconds);
        final posMs = ctrl.position.inMilliseconds.clamp(0, durMs);
        final subtitleMeta = _buildMetaSubtitle(ctrl);

        return LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final height = constraints.maxHeight;
            final isTightInline =
                widget.compact && (height < 270 || width < 520);
            final hideCursor =
                !widget.compact && ctrl.isPlaying && !_controlsVisible;
            return MouseRegion(
              cursor: hideCursor ? SystemMouseCursors.none : MouseCursor.defer,
              onEnter: (e) {
                if (!_isMouseEvent(e)) return;
                _pointerInside = true;
                _showControls();
              },
              onHover: (e) {
                if (!_isMouseEvent(e)) return;
                _pointerInside = true;
                _onPointerHover();
              },
              onExit: (e) {
                if (!_isMouseEvent(e)) return;
                _pointerInside = false;
                _hoveringBar = false;
                if (_hideImmediatelyOutsidePlayer) {
                  _hideControlsImmediately();
                } else {
                  _scheduleHide();
                }
              },
              // Wrapping the whole Stack lets interactive buttons/sliders win the
              // gesture arena while tapping ANY empty space (including non-interactive
              // bar areas) toggles/hides controls immediately.
              child: GestureDetector(
                key: const ValueKey('player_overlay_gesture'),
                behavior: HitTestBehavior.opaque,
                onTap: _toggleControls,
                onDoubleTapDown:
                    _controlsVisible ? null : (d) => _onDoubleTapDown(d, width),
                onVerticalDragUpdate: (d) => _onVerticalDragUpdate(d, width),
                onHorizontalDragStart: _onHorizontalDragStart,
                onHorizontalDragUpdate: _onHorizontalDragUpdate,
                onHorizontalDragEnd: _onHorizontalDragEnd,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                ctrl.engine.buildVideoView(
                  subtitleFontSize: ctrl.subtitleFontSize,
                  subtitleStyle: ctrl.subtitleStyle,
                ),
                if (!ctrl.usesNativeBrightness && ctrl.brightness < 0.99)
                  IgnorePointer(
                    child: Container(
                      color: Colors.black
                          .withValues(alpha: (1.0 - ctrl.brightness) * 0.72),
                    ),
                  ),
                if ((ctrl.loading || ctrl.isBuffering) && !_controlsVisible)
                  const IgnorePointer(
                    child: Center(
                      child: CircularProgressIndicator(color: Colors.white),
                    ),
                  ),
                if (ctrl.error != null)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: LumenErrorView(
                        title: 'Gagal memutar video',
                        message: ctrl.error!,
                        onRetry: ctrl.loadCurrentEpisode,
                      ),
                    ),
                  ),
                IgnorePointer(
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: animDur,
                      switchInCurve: LumenTokens.motionCurve,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: ScaleTransition(
                          scale: Tween<double>(begin: 0.92, end: 1.0)
                              .animate(anim),
                          child: child,
                        ),
                      ),
                      child: _gestureHud == null
                          ? const SizedBox.shrink(key: ValueKey('hud_empty'))
                          : Container(
                              key: ValueKey('hud:$_gestureHud'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color:
                                    LumenTokens.playerBg.withValues(alpha: 0.84),
                                borderRadius: BorderRadius.circular(
                                  LumenTokens.radiusPill,
                                ),
                              ),
                              child: Text(
                                _gestureHud!,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(color: Colors.white),
                              ),
                            ),
                    ),
                  ),
                ),
                IgnorePointer(
                  ignoring: !_controlsVisible,
                  child: AnimatedOpacity(
                    key: const ValueKey('player_overlay_opacity'),
                    opacity: _controlsVisible ? 1.0 : 0.0,
                    duration: animDur,
                    curve: LumenTokens.motionCurve,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            LumenTokens.playerBg.withValues(alpha: 0.78),
                            Colors.transparent,
                            Colors.transparent,
                            LumenTokens.playerBg.withValues(alpha: 0.86),
                          ],
                          stops: const [0.0, 0.25, 0.65, 1.0],
                        ),
                      ),
                      child: SafeArea(
                        top: !isTightInline,
                        bottom: !isTightInline,
                        left: !isTightInline,
                        right: !isTightInline,
                        child: Padding(
                          padding: isTightInline
                              ? const EdgeInsets.fromLTRB(8, 6, 8, 4)
                              : EdgeInsets.all(widget.compact ? 10 : 18),
                          child: Column(
                            children: [
                              AnimatedSlide(
                                offset: _controlsVisible
                                    ? Offset.zero
                                    : const Offset(0, -0.25),
                                duration: animDur,
                                curve: LumenTokens.motionCurve,
                                child: MouseRegion(
                                  hitTestBehavior: HitTestBehavior.translucent,
                                  onEnter: (e) {
                                    if (!_isMouseEvent(e)) return;
                                    _hoveringBar = true;
                                    _hideTimer?.cancel();
                                  },
                                  onExit: (e) {
                                    if (!_isMouseEvent(e)) return;
                                    _hoveringBar = false;
                                    if (_pointerInside) _scheduleHide();
                                  },
                                  child: isTightInline
                                      ? _CompactTopBar(
                                          badge: _buildCompactBadge(ctrl),
                                          onEnterPip: widget.onEnterPip,
                                        )
                                      : _TopBar(
                                          title: ctrl.media.title,
                                          subtitle: subtitleMeta,
                                          onBack: widget.onBack,
                                          onEnterPip: widget.onEnterPip,
                                        ),
                                ),
                              ),
                              const Spacer(),
                              AnimatedScale(
                                scale: _controlsVisible ? 1.0 : 0.9,
                                duration: animDur,
                                curve: LumenTokens.motionCurve,
                                child: _CenterControls(
                                  isPlaying: ctrl.isPlaying,
                                  isBusy: ctrl.loading || ctrl.isBuffering,
                                  compact: widget.compact,
                                  tight: isTightInline,
                                  onRewind: () {
                                    _showControls();
                                    unawaited(
                                      ctrl.seekRelative(
                                        const Duration(seconds: -10),
                                      ),
                                    );
                                  },
                                  onTogglePlay: () {
                                    _showControls();
                                    unawaited(ctrl.togglePlayPause());
                                  },
                                  onForward: () {
                                    _showControls();
                                    unawaited(
                                      ctrl.seekRelative(
                                        const Duration(seconds: 10),
                                      ),
                                    );
                                  },
                                ),
                              ),
                              const Spacer(),
                              if (ctrl.showSkipIntroPill && !isTightInline)
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: LumenEntrance(
                                      beginOffset: const Offset(0.08, 0),
                                      duration: animDur,
                                      child: _SkipIntroPill(
                                        label: ctrl.skipIntroLabel,
                                        onTap: () {
                                          _showControls();
                                          unawaited(ctrl.skipIntro());
                                        },
                                      ),
                                    ),
                                  ),
                                ),
                              AnimatedSlide(
                                offset: _controlsVisible
                                    ? Offset.zero
                                    : const Offset(0, 0.25),
                                duration: animDur,
                                curve: LumenTokens.motionCurve,
                                child: MouseRegion(
                                  hitTestBehavior: HitTestBehavior.translucent,
                                  onEnter: (e) {
                                    if (!_isMouseEvent(e)) return;
                                    _hoveringBar = true;
                                    _hideTimer?.cancel();
                                  },
                                  onExit: (e) {
                                    if (!_isMouseEvent(e)) return;
                                    _hoveringBar = false;
                                    if (_pointerInside) _scheduleHide();
                                  },
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _SeekRow(
                                        position: ctrl.position,
                                        duration: ctrl.duration,
                                        progress: posMs / durMs,
                                        accent: colors.accent,
                                        dense: isTightInline,
                                        onChanged: (ratio) {
                                          _showControls();
                                          final ms = (ratio * durMs).round();
                                          unawaited(
                                            ctrl.seekTo(
                                              Duration(milliseconds: ms),
                                            ),
                                          );
                                        },
                                      ),
                                      SizedBox(height: isTightInline ? 2 : 4),
                                      _BottomTools(
                                        controller: ctrl,
                                        accent: colors.accent,
                                        showVolumeSlider: width >= 560,
                                        isFullscreen: widget.isFullscreen,
                                        dense: isTightInline,
                                        onShowControls: _showControls,
                                        onToggleFullscreen:
                                            widget.onToggleFullscreen == null
                                                ? null
                                                : () {
                                                    _showControls();
                                                    widget.onToggleFullscreen!();
                                                  },
                                        onToggleMute: () {
                                          _showControls();
                                          unawaited(ctrl.toggleMute());
                                          _flashHud(
                                            ctrl.isMuted
                                                ? 'Dibisukan'
                                                : 'Volume ${ctrl.volume.round()}%',
                                          );
                                        },
                                        onVolumeChanged: (val) {
                                          _showControls();
                                          unawaited(ctrl.setVolume(val));
                                        },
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
                  ),
                ),
                if (ctrl.autoNextCountdown != null && ctrl.nextEpisode != null)
                  Positioned(
                    right: 18,
                    bottom: widget.compact ? 72 : 96,
                    child: LumenEntrance(
                      key: const ValueKey('auto_next_entrance'),
                      beginOffset: const Offset(0, 0.14),
                      beginScale: 0.96,
                      duration: animDur,
                      child: _AutoNextCard(
                        nextEpisodeNumber: _fmtEp(ctrl.nextEpisode!.number),
                        secondsLeft: ctrl.autoNextCountdown!,
                        onPlayNow: () => unawaited(ctrl.playNextEpisode()),
                        onCancel: ctrl.cancelAutoNext,
                      ),
                    ),
                  ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ),
    );
  }

  String _buildMetaSubtitle(LumenPlayerController ctrl) {
    final originLabel = switch (ctrl.origin) {
      'local' => AppController.localOriginLabel,
      'hub' => 'streaming dari PC',
      _ => 'streaming',
    };
    final left = ctrl.media.kind == 'anime'
        ? 'Episode ${_fmtEp(ctrl.currentEpisode.number)}'
        : ctrl.media.sourceId;
    final src = ctrl.activeSource;
    final quality = src?.quality;
    if (quality != null && quality.isNotEmpty) {
      return '$left · $originLabel · $quality';
    }
    return '$left · $originLabel';
  }

  String _buildCompactBadge(LumenPlayerController ctrl) {
    final quality = ctrl.activeSource?.quality?.trim() ?? '';
    final originLabel = switch (ctrl.origin) {
      'local' => AppController.localBadgeLabel,
      'hub' => 'PC Hub',
      _ => '',
    };
    if (quality.isNotEmpty && originLabel.isNotEmpty) {
      return '$quality · $originLabel';
    }
    if (quality.isNotEmpty) return quality;
    return originLabel;
  }
}

class _CompactOverlayButton extends StatelessWidget {
  const _CompactOverlayButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 32,
    this.iconSize = 18,
    this.color = Colors.white,
    this.active = false,
  });

  final LumenIconName icon;
  final String tooltip;
  final VoidCallback onPressed;
  final double size;
  final double iconSize;
  final Color color;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: active ? color.withValues(alpha: 0.22) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: size,
              height: size,
              child: Center(
                child: LumenIcon(icon, size: iconSize, color: color),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactTopBar extends StatelessWidget {
  const _CompactTopBar({
    required this.badge,
    this.onEnterPip,
  });

  final String badge;
  final VoidCallback? onEnterPip;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 32,
      child: Row(
        children: [
          if (badge.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
              ),
              child: Text(
                badge,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontSize: 11,
                      color: Colors.white.withValues(alpha: 0.92),
                    ),
              ),
            ),
          const Spacer(),
          if (onEnterPip != null)
            _CompactOverlayButton(
              icon: LumenIconName.pip,
              tooltip: 'Picture in picture',
              onPressed: onEnterPip!,
            ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.subtitle,
    this.onBack,
    this.onEnterPip,
  });

  final String title;
  final String subtitle;
  final VoidCallback? onBack;
  final VoidCallback? onEnterPip;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        if (onBack != null) ...[
          LumenIconButton(
            icon: LumenIconName.back,
            tooltip: 'Kembali',
            color: Colors.white,
            onPressed: onBack!,
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(color: Colors.white),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.white.withValues(alpha: 0.78),
                    ),
              ),
            ],
          ),
        ),
        if (onEnterPip != null)
          LumenIconButton(
            icon: LumenIconName.pip,
            tooltip: 'Picture in picture',
            color: Colors.white,
            onPressed: onEnterPip!,
          ),
      ],
    );
  }
}

class _CenterControls extends StatelessWidget {
  const _CenterControls({
    required this.isPlaying,
    required this.isBusy,
    required this.compact,
    this.tight = false,
    required this.onRewind,
    required this.onTogglePlay,
    required this.onForward,
  });

  final bool isPlaying;
  final bool isBusy;
  final bool compact;
  final bool tight;
  final VoidCallback onRewind;
  final VoidCallback onTogglePlay;
  final VoidCallback onForward;

  @override
  Widget build(BuildContext context) {
    final playSize = tight ? 46.0 : (compact ? 58.0 : 72.0);
    final gap = tight ? 18.0 : 24.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (tight)
          _CompactOverlayButton(
            icon: LumenIconName.forward,
            tooltip: 'Mundur 10 detik',
            size: 36,
            iconSize: 20,
            onPressed: onRewind,
          )
        else
          LumenIconButton(
            icon: LumenIconName.forward,
            tooltip: 'Mundur 10 detik',
            color: Colors.white,
            onPressed: onRewind,
          ),
        SizedBox(width: gap),
        Material(
          color: Colors.white.withValues(alpha: 0.18),
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onTogglePlay,
            customBorder: const CircleBorder(),
            child: SizedBox(
              width: playSize,
              height: playSize,
              child: Center(
                child: isBusy
                    ? SizedBox(
                        width: tight ? 20 : (compact ? 24 : 30),
                        height: tight ? 20 : (compact ? 24 : 30),
                        child: const CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.white,
                        ),
                      )
                    : LumenIcon(
                        isPlaying ? LumenIconName.pause : LumenIconName.play,
                        size: tight ? 22 : (compact ? 28 : 34),
                        color: Colors.white,
                      ),
              ),
            ),
          ),
        ),
        SizedBox(width: gap),
        Transform(
          alignment: Alignment.center,
          transform: Matrix4.diagonal3Values(-1.0, 1.0, 1.0),
          child: tight
              ? _CompactOverlayButton(
                  icon: LumenIconName.forward,
                  tooltip: 'Maju 10 detik',
                  size: 36,
                  iconSize: 20,
                  onPressed: onForward,
                )
              : LumenIconButton(
                  icon: LumenIconName.forward,
                  tooltip: 'Maju 10 detik',
                  color: Colors.white,
                  onPressed: onForward,
                ),
        ),
      ],
    );
  }
}

class _SkipIntroPill extends StatelessWidget {
  const _SkipIntroPill({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: LumenTokens.playerBg.withValues(alpha: 0.82),
      borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
            border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const LumenIcon(LumenIconName.skip, size: 18, color: Colors.white),
              const SizedBox(width: 8),
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SeekRow extends StatelessWidget {
  const _SeekRow({
    required this.position,
    required this.duration,
    required this.progress,
    required this.accent,
    this.dense = false,
    required this.onChanged,
  });

  final Duration position;
  final Duration duration;
  final double progress;
  final Color accent;
  final bool dense;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final textStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
          fontSize: dense ? 11.5 : null,
          color: Colors.white.withValues(alpha: 0.9),
        );
    final slider = SliderTheme(
      data: SliderThemeData(
        activeTrackColor: accent,
        inactiveTrackColor: Colors.white.withValues(alpha: 0.25),
        thumbColor: accent,
        overlayColor: accent.withValues(alpha: 0.24),
        trackHeight: dense ? 3 : 4,
        thumbShape: RoundSliderThumbShape(enabledThumbRadius: dense ? 5.5 : 7),
        overlayShape: RoundSliderOverlayShape(overlayRadius: dense ? 10 : 18),
      ),
      child: Slider(
        value: progress.clamp(0.0, 1.0),
        onChanged: onChanged,
      ),
    );
    return Row(
      children: [
        Text(_formatDuration(position), style: textStyle),
        Expanded(
          child: dense ? SizedBox(height: 24, child: slider) : slider,
        ),
        Text(_formatDuration(duration), style: textStyle),
      ],
    );
  }
}

class _BottomTools extends StatelessWidget {
  const _BottomTools({
    required this.controller,
    required this.accent,
    required this.showVolumeSlider,
    required this.isFullscreen,
    this.dense = false,
    required this.onShowControls,
    required this.onToggleMute,
    required this.onVolumeChanged,
    this.onToggleFullscreen,
  });

  final LumenPlayerController controller;
  final Color accent;
  final bool showVolumeSlider;
  final bool isFullscreen;
  final bool dense;
  final VoidCallback onShowControls;
  final VoidCallback onToggleMute;
  final ValueChanged<double> onVolumeChanged;
  final VoidCallback? onToggleFullscreen;

  Widget _toolButton({
    required LumenIconName icon,
    required String tooltip,
    required VoidCallback onPressed,
    bool active = false,
  }) {
    final iconColor = active ? accent : Colors.white;
    if (dense) {
      return _CompactOverlayButton(
        icon: icon,
        tooltip: tooltip,
        size: 32,
        iconSize: 18,
        color: iconColor,
        active: active,
        onPressed: onPressed,
      );
    }
    return Container(
      decoration: active
          ? BoxDecoration(
              color: accent.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(12),
            )
          : null,
      child: LumenIconButton(
        icon: icon,
        tooltip: tooltip,
        color: iconColor,
        onPressed: onPressed,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final volumeIcon = controller.isMuted
        ? LumenIconName.volumeMute
        : controller.volume < 50
            ? LumenIconName.volumeLow
            : LumenIconName.volume;

    return Row(
      children: [
        _toolButton(
          icon: volumeIcon,
          tooltip: controller.isMuted ? 'Bunyikan' : 'Bisukan',
          onPressed: onToggleMute,
        ),
        if (showVolumeSlider)
          SizedBox(
            width: 96,
            child: SliderTheme(
              data: SliderThemeData(
                activeTrackColor: Colors.white,
                inactiveTrackColor: Colors.white.withValues(alpha: 0.28),
                thumbColor: accent,
                overlayColor: accent.withValues(alpha: 0.22),
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
              ),
              child: Slider(
                key: const ValueKey('player_volume_slider'),
                value: controller.volume.clamp(0.0, 100.0),
                min: 0,
                max: 100,
                onChanged: onVolumeChanged,
              ),
            ),
          ),
        const Spacer(),
        _toolButton(
          icon: LumenIconName.speed,
          tooltip: 'Kecepatan',
          onPressed: () {
            onShowControls();
            showPlayerSpeedSheet(context, controller);
          },
        ),
        _toolButton(
          icon: LumenIconName.sub,
          tooltip: 'Subtitle',
          onPressed: () {
            onShowControls();
            showPlayerSubtitleSheet(context, controller);
          },
        ),
        _toolButton(
          icon: LumenIconName.repeat,
          tooltip: controller.isLooping
              ? 'Ulangi pemutaran: Aktif'
              : 'Ulangi pemutaran: Nonaktif',
          active: controller.isLooping,
          onPressed: () {
            onShowControls();
            unawaited(controller.toggleLoop());
          },
        ),
        _toolButton(
          icon: LumenIconName.quality,
          tooltip: 'Kualitas dan server',
          onPressed: () {
            onShowControls();
            showPlayerQualitySheet(context, controller);
          },
        ),
        if (controller.hasNextEpisode)
          _toolButton(
            icon: LumenIconName.next,
            tooltip: 'Episode berikutnya',
            onPressed: () {
              onShowControls();
              unawaited(controller.playNextEpisode());
            },
          ),
        if (onToggleFullscreen != null)
          _toolButton(
            icon: isFullscreen
                ? LumenIconName.fullscreenExit
                : LumenIconName.fullscreen,
            tooltip: isFullscreen ? 'Keluar layar penuh' : 'Layar penuh',
            onPressed: onToggleFullscreen!,
          ),
      ],
    );
  }
}

class _AutoNextCard extends StatelessWidget {
  const _AutoNextCard({
    required this.nextEpisodeNumber,
    required this.secondsLeft,
    required this.onPlayNow,
    required this.onCancel,
  });

  final String nextEpisodeNumber;
  final int secondsLeft;
  final VoidCallback onPlayNow;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 340),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: LumenTokens.playerBg.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(LumenTokens.radiusLg),
        border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Episode $nextEpisodeNumber diputar dalam $secondsLeft detik',
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(color: Colors.white),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              LumenButton(label: 'Putar sekarang', onPressed: onPlayNow),
              LumenButton(label: 'Batal', ghost: true, onPressed: onCancel),
            ],
          ),
        ],
      ),
    );
  }
}

String _formatDuration(Duration d) {
  final totalSec = math.max(0, d.inSeconds);
  final hours = totalSec ~/ 3600;
  final mins = (totalSec % 3600) ~/ 60;
  final secs = totalSec % 60;
  final mm = mins.toString().padLeft(2, '0');
  final ss = secs.toString().padLeft(2, '0');
  if (hours > 0) return '$hours:$mm:$ss';
  return '$mm:$ss';
}

String _fmtEp(double n) =>
    n == n.truncateToDouble() ? n.toInt().toString() : n.toStringAsFixed(1);
