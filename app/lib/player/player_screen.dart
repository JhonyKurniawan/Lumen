import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../platform/android_platform.dart';
import '../platform/desktop_window.dart';
import '../src/rust/api/dto.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import '../widgets/lumen_controls.dart';
import 'player_controller.dart';
import 'player_engine.dart';
import 'player_overlay.dart';

typedef InlineFullscreenCallback = void Function(
  LumenPlayerController controller,
  VoidCallback onRestore,
  VoidCallback onMovedToPip,
);

class PlayerLaunchRequest {
  const PlayerLaunchRequest({
    required this.media,
    required this.episodes,
    this.initialEpisodeIndex = 0,
    this.existingController,
    this.startInFullscreen = false,
    this.keepControllerOnClose = false,
    this.onReturnToInline,
    this.onMovedToPip,
  });

  final MediaRefDto media;
  final List<EpisodeDto> episodes;
  final int initialEpisodeIndex;
  final LumenPlayerController? existingController;
  final bool startInFullscreen;
  final bool keepControllerOnClose;
  final VoidCallback? onReturnToInline;
  final VoidCallback? onMovedToPip;
}

class FullPlayerScreen extends StatefulWidget {
  const FullPlayerScreen({
    super.key,
    required this.appController,
    required this.request,
    required this.engineFactory,
    required this.onClose,
    required this.onMoveToPip,
  });

  final AppController appController;
  final PlayerLaunchRequest request;
  final PlayerEngineFactory engineFactory;
  final VoidCallback onClose;
  final ValueChanged<LumenPlayerController> onMoveToPip;

  @override
  State<FullPlayerScreen> createState() => _FullPlayerScreenState();
}

/// Computes the target Android fullscreen orientations when auto-rotate is enabled.
/// Portrait videos (`height > width`) rotate to portrait; landscape videos rotate
/// to landscape. Returns an empty list (unlocked/default) when disabled or while
/// video dimensions have not yet been reported.
List<DeviceOrientation> preferredOrientationsForVideo({
  required bool autoRotateEnabled,
  required Size? videoSize,
}) {
  if (!autoRotateEnabled ||
      videoSize == null ||
      videoSize.width <= 0 ||
      videoSize.height <= 0) {
    return const [];
  }
  if (videoSize.height > videoSize.width) {
    return const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ];
  }
  return const [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ];
}

/// Maps auto-rotate preference, media kind, and video dimensions to native
/// Android `ActivityInfo.SCREEN_ORIENTATION_*` mode names (`landscape`,
/// `sensorLandscape`, `sensorPortrait`, or `unspecified`).
///
/// Anime and Film always open immediately in landscape (`sensorLandscape` when
/// auto-rotate is enabled so 180-degree flips rotate, or fixed `landscape` when
/// disabled) without waiting for video dimensions to load. Video uses actual
/// video dimensions so portrait videos stay portrait.
String androidOrientationModeForVideo({
  required bool autoRotateEnabled,
  required Size? videoSize,
  String? mediaKind,
}) {
  if (mediaKind == 'anime' || mediaKind == 'film') {
    return autoRotateEnabled ? 'sensorLandscape' : 'landscape';
  }
  if (!autoRotateEnabled ||
      videoSize == null ||
      videoSize.width <= 0 ||
      videoSize.height <= 0) {
    return 'unspecified';
  }
  return videoSize.height > videoSize.width
      ? 'sensorPortrait'
      : 'sensorLandscape';
}

class _FullPlayerScreenState extends State<FullPlayerScreen> {
  late final LumenPlayerController _controller;
  bool _handedToPip = false;
  bool _returnedToInline = false;
  bool _isOsFullScreen = false;
  bool _closing = false;
  String? _appliedOrientationMode;

  @override
  void initState() {
    super.initState();
    final existing = widget.request.existingController;
    if (existing != null) {
      _controller = existing;
      unawaited(_controller.snapshotSystemControls());
    } else {
      _controller = LumenPlayerController(
        appController: widget.appController,
        media: widget.request.media,
        episodes: widget.request.episodes,
        initialEpisodeIndex: widget.request.initialEpisodeIndex,
        engineFactory: widget.engineFactory,
        onMessage: (msg) {
          if (mounted) showLumenToast(context, msg);
        },
      );
      unawaited(_controller.loadCurrentEpisode());
    }
    _controller.addListener(_onControllerChanged);
    _syncAndroidPip();
    if (Platform.isAndroid) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
      _syncAndroidOrientation();
    }
    if (widget.request.startInFullscreen) {
      _isOsFullScreen = true;
      unawaited(DesktopWindowController.setFullScreen(true));
    } else {
      _isOsFullScreen = DesktopWindowController.isFullScreen;
    }
  }

  void _onControllerChanged() {
    _syncAndroidPip();
    _syncAndroidOrientation();
  }

  void _syncAndroidOrientation() {
    if (!Platform.isAndroid || _closing) return;
    final mode = androidOrientationModeForVideo(
      autoRotateEnabled: _controller.autoRotateEnabled,
      videoSize: _controller.videoSize,
      mediaKind: _controller.media.kind,
    );
    if (mode == 'unspecified') {
      if (_appliedOrientationMode != null) {
        _appliedOrientationMode = null;
        unawaited(AndroidPlatform.setOrientationMode('unspecified'));
        unawaited(SystemChrome.setPreferredOrientations(const []));
      }
      return;
    }
    if (mode == _appliedOrientationMode) return;
    _appliedOrientationMode = mode;
    unawaited(AndroidPlatform.setOrientationMode(mode));
  }

  void _restoreAndroidSystemUi() {
    if (!Platform.isAndroid) return;
    _appliedOrientationMode = null;
    unawaited(AndroidPlatform.setOrientationMode('unspecified'));
    unawaited(SystemChrome.setPreferredOrientations(const []));
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  }

  void _syncAndroidPip() {
    if (!Platform.isAndroid) return;
    final active = _controller.isPlaying || !_controller.loading;
    final enabled = active && _controller.error == null;
    if (enabled) {
      AndroidPlatform.onPipTogglePlay = () {
        unawaited(_controller.togglePlayPause());
      };
    }
    unawaited(
      AndroidPlatform.setPipAutoEnter(
        enabled,
        isPlaying: _controller.isPlaying,
        videoSize: _controller.videoSize,
      ),
    );
  }

  Future<void> _toggleFullscreen() async {
    if (widget.request.keepControllerOnClose) {
      await _handleBack();
      return;
    }
    final next = await DesktopWindowController.setFullScreen(!_isOsFullScreen);
    if (mounted) setState(() => _isOsFullScreen = next);
  }

  Future<void> _handleBack() async {
    if (_closing) return;
    _closing = true;
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    unawaited(AndroidPlatform.setPipAutoEnter(false));
    _restoreAndroidSystemUi();
    await _controller.restoreSystemControls();
    if (_isOsFullScreen) {
      _isOsFullScreen = false;
      await DesktopWindowController.setFullScreen(false);
    }
    if (!widget.request.keepControllerOnClose) {
      unawaited(_controller.engine.pause());
    }
    await _controller.saveProgressNow();
    if (widget.request.keepControllerOnClose && !_returnedToInline) {
      _returnedToInline = true;
      widget.request.onReturnToInline?.call();
    }
    if (mounted) {
      widget.onClose();
    }
  }

  Future<void> _handlePip() async {
    if (_isOsFullScreen) {
      _isOsFullScreen = false;
      await DesktopWindowController.setFullScreen(false);
    }
    if (Platform.isAndroid) {
      final entered = await AndroidPlatform.enterPip(
        videoSize: _controller.videoSize,
      );
      if (entered) return;
    }
    _handedToPip = true;
    widget.request.onMovedToPip?.call();
    widget.onMoveToPip(_controller);
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    if (!_handedToPip) {
      unawaited(AndroidPlatform.setPipAutoEnter(false));
    }
    _restoreAndroidSystemUi();
    unawaited(_controller.restoreSystemControls(notify: false));
    if (_isOsFullScreen) {
      unawaited(DesktopWindowController.setFullScreen(false));
    }
    if (!_handedToPip && !widget.request.keepControllerOnClose) {
      unawaited(_controller.close().then((_) => _controller.dispose()));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showExitIcon =
        _isOsFullScreen || widget.request.keepControllerOnClose;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_handleBack());
      },
      child: Scaffold(
        backgroundColor: LumenTokens.playerBg,
        body: LumenPlayerOverlay(
          controller: _controller,
          compact: false,
          isFullscreen: showExitIcon,
          onBack: () => unawaited(_handleBack()),
          onEnterPip: () => unawaited(_handlePip()),
          onToggleFullscreen: () => unawaited(_toggleFullscreen()),
          onExitFullscreenOrBack: () => unawaited(_handleBack()),
        ),
      ),
    );
  }
}

class InlinePlayerView extends StatefulWidget {
  const InlinePlayerView({
    super.key,
    required this.appController,
    required this.media,
    required this.episode,
    required this.engineFactory,
    required this.onMoveToPip,
    this.onEnterFullscreen,
    this.onReclaimFromPip,
  });

  final AppController appController;
  final MediaRefDto media;
  final EpisodeDto episode;
  final PlayerEngineFactory engineFactory;
  final ValueChanged<LumenPlayerController> onMoveToPip;
  final InlineFullscreenCallback? onEnterFullscreen;
  final bool Function(LumenPlayerController controller)? onReclaimFromPip;

  @override
  State<InlinePlayerView> createState() => _InlinePlayerViewState();
}

class _InlinePlayerViewState extends State<InlinePlayerView> {
  late final LumenPlayerController _controller;
  bool _inExternalView = false;
  bool _inPip = false;

  @override
  void initState() {
    super.initState();
    _controller = LumenPlayerController(
      appController: widget.appController,
      media: widget.media,
      episodes: [widget.episode],
      initialEpisodeIndex: 0,
      engineFactory: widget.engineFactory,
      onMessage: (msg) {
        if (mounted) showLumenToast(context, msg);
      },
    );
    unawaited(_controller.loadCurrentEpisode());
    _controller.addListener(_syncInlineAndroidPip);
    AndroidPlatform.isInNativePip.addListener(_onAndroidNativePipChanged);
    _syncInlineAndroidPip();
  }

  void _onAndroidNativePipChanged() {
    if (!mounted || !Platform.isAndroid) return;
    if (AndroidPlatform.isInNativePip.value &&
        !_inExternalView &&
        _controller.error == null) {
      setState(() {
        _inExternalView = true;
        _inPip = true;
      });
      widget.onMoveToPip(_controller);
    }
  }

  void _syncInlineAndroidPip() {
    if (!Platform.isAndroid || _inExternalView) return;
    final enabled = (_controller.isPlaying || !_controller.loading) &&
        _controller.error == null;
    if (enabled) {
      AndroidPlatform.onPipTogglePlay = () {
        unawaited(_controller.togglePlayPause());
      };
    }
    unawaited(
      AndroidPlatform.setPipAutoEnter(
        enabled,
        isPlaying: _controller.isPlaying,
        videoSize: _controller.videoSize,
      ),
    );
  }

  void _enterFullscreen() {
    final handler = widget.onEnterFullscreen;
    if (handler == null) return;
    setState(() {
      _inExternalView = true;
      _inPip = false;
    });
    handler(
      _controller,
      () {
        if (mounted) {
          setState(() {
            _inExternalView = false;
            _inPip = false;
          });
        }
      },
      () {
        if (mounted) {
          setState(() {
            _inExternalView = true;
            _inPip = true;
          });
        }
      },
    );
  }

  void _enterPip() {
    setState(() {
      _inExternalView = true;
      _inPip = true;
    });
    widget.onMoveToPip(_controller);
    if (Platform.isAndroid) {
      unawaited(AndroidPlatform.enterPip(videoSize: _controller.videoSize));
    }
  }

  void _reclaimFromPip() {
    final reclaimed = widget.onReclaimFromPip?.call(_controller) ?? false;
    if (reclaimed && mounted) {
      setState(() {
        _inExternalView = false;
        _inPip = false;
      });
    }
  }

  @override
  void dispose() {
    AndroidPlatform.isInNativePip.removeListener(_onAndroidNativePipChanged);
    _controller.removeListener(_syncInlineAndroidPip);
    if (!_inExternalView) {
      unawaited(AndroidPlatform.setPipAutoEnter(false));
      unawaited(_controller.close().then((_) => _controller.dispose()));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(LumenTokens.radiusLg),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Container(
          color: LumenTokens.playerBg,
          child: _inExternalView
              ? _inPip
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Sedang diputar di mini-player',
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(color: Colors.white70),
                          ),
                          if (widget.onReclaimFromPip != null) ...[
                            const SizedBox(height: 10),
                            LumenButton(
                              label: 'Kembalikan ke sini',
                              ghost: true,
                              onPressed: _reclaimFromPip,
                            ),
                          ],
                        ],
                      ),
                    )
                  : const SizedBox.expand()
              : LumenPlayerOverlay(
                  controller: _controller,
                  compact: true,
                  isFullscreen: false,
                  onEnterPip: _enterPip,
                  onToggleFullscreen: widget.onEnterFullscreen != null
                      ? _enterFullscreen
                      : null,
                ),
        ),
      ),
    );
  }
}
