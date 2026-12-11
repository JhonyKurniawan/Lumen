import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'config/app_config.dart';
import 'platform/android_platform.dart';
import 'platform/desktop_tray.dart';
import 'platform/desktop_webview.dart';
import 'platform/desktop_window.dart';
import 'platform/download_service_monitor.dart';
import 'platform/secure_store.dart';
import 'player/mini_player_pip.dart';
import 'player/player_controller.dart';
import 'player/player_engine.dart';
import 'player/player_screen.dart';
import 'screens/browse_screen.dart';
import 'screens/detail_screen.dart';
import 'screens/downloads_screen.dart';
import 'screens/extensions_screen.dart';
import 'screens/history_screen.dart';
import 'screens/hub_settings_section.dart';
import 'screens/library_screen.dart';
import 'screens/schedule_screen.dart';
import 'screens/search_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/source_home_screen.dart';
import 'screens/video_page_screen.dart';
import 'shell/lumen_shell.dart';
import 'shell/navigation_model.dart';
import 'src/rust/api/dto.dart';
import 'src/rust/frb_generated.dart';
import 'state/app_controller.dart';
import 'state/lumen_backend.dart';
import 'theme/lumen_theme.dart';
import 'widgets/app_update_dialog.dart';
import 'widgets/lumen_motion.dart';
import 'widgets/public_update_dialog.dart';
import 'widgets/tag_filter_matcher.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  AndroidPlatform.initialize();
  await DesktopWindowController.ensureInitialized();
  await RustLib.init(
    externalLibrary: _openNativeLibrary(),
  );
  final backend = RustLumenBackend();
  final storage = await _resolveStoragePaths();
  await backend.initCore(storage.appDir);
  if (Platform.isWindows) {
    await DesktopWebView.initBridge(
      userDataDir: '${storage.appDir}${Platform.pathSeparator}webview2_profile',
    );
  } else if (Platform.isAndroid) {
    final wv = await AndroidPlatform.initWebViewFetcher();
    if (wv != null) {
      await backend.registerAndroidWebViewFetcher(wv.port, wv.token);
    }
    try {
      final proxyUrl = await backend.getActiveDohProxyUrl();
      await AndroidPlatform.setWebViewProxy(proxyUrl);
    } catch (_) {
      // Non-fatal if proxy override is unavailable.
    }
  }
  if (storage.downloadDir != null) {
    final existingSettings = await backend.getAllSettings();
    final curDir = existingSettings['dl_dir']?.trim() ?? '';
    if (curDir.isEmpty) {
      await backend.setSetting('dl_dir', storage.downloadDir!);
    }
  }
  final downloadMonitor = DownloadServiceMonitor(backend);
  final controller = AppController(
    backend: backend,
    onDownloadsChanged: downloadMonitor.trigger,
  );
  await controller.bootstrap();
  await DesktopTrayController.instance.initialize(
    closeToTray: (controller.settings['hub_enabled'] ?? 'true') != 'false' &&
        (controller.settings['hub_close_to_tray'] ?? 'false') == 'true',
    appDir: storage.appDir,
  );
  final hubRestoreFuture = _restorePairedHub(controller);
  unawaited(_restoreExtensionSessions(controller));
  final schedEnabled =
      (controller.settings['notif_new_episode'] ?? 'true') == 'true' ||
          (controller.settings['notif_late'] ?? 'false') == 'true';
  unawaited(AndroidPlatform.setScheduleJob(enabled: schedEnabled));
  AndroidPlatform.onScheduleJobTick = () {
    unawaited(_runBackgroundSchedulePoll(controller));
  };
  downloadMonitor.trigger();
  runApp(
    LumenApp(
      controller: controller,
      initialHubRestore: hubRestoreFuture,
      enableStartupUpdateCheck: true,
    ),
  );
}

Future<void> _restoreExtensionSessions(AppController controller) async {
  try {
    final ids = <String>{
      for (final ext in controller.installedExtensions) ext.id,
    };
    try {
      final acct = await controller.backend.listAccountExtensions();
      for (final ext in acct) {
        ids.add(ext.id);
      }
    } catch (_) {
      // Non-fatal; installed extension IDs are still restored.
    }
    for (final extId in ids) {
      final raw = await SecureStore.read(
        controller.backend,
        'session:$extId',
      );
      if (raw == null || raw.trim().isEmpty) continue;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final domainUrl = decoded['domainUrl']?.toString() ?? '';
        final cookies = decoded['cookies']?.toString() ?? '';
        if (domainUrl.isNotEmpty && cookies.isNotEmpty) {
          await controller.backend.setSession(extId, domainUrl, cookies);
        }
      }
    }
  } catch (_) {
    // Non-fatal; user can re-verify or re-login from Settings.
  }
}

Future<void> _runBackgroundSchedulePoll(AppController controller) async {
  try {
    final alerts = await controller.backend.pollScheduleNow(
      DateTime.now().timeZoneOffset.inMinutes,
    );
    await deliverScheduleNotifications(alerts);
  } catch (_) {
    // Non-fatal background check failure; retried on next window.
  }
}

Future<bool> _restorePairedHub(AppController controller) =>
    HubSettingsSection.reconnectSavedHub(controller);

ExternalLibrary? _openNativeLibrary() {
  if (Platform.isWindows) return ExternalLibrary.open('lumen_core.dll');
  if (Platform.isAndroid) return ExternalLibrary.open('liblumen_core.so');
  return null;
}

Future<({String appDir, String? downloadDir})> _resolveStoragePaths() async {
  final overrideDir = Platform.environment['LUMEN_APP_DIR'];
  if (overrideDir != null && overrideDir.isNotEmpty) {
    return (appDir: overrideDir, downloadDir: null);
  }
  if (Platform.isAndroid) {
    final paths = await AndroidPlatform.getStoragePaths();
    if (paths != null) {
      return (appDir: paths.appDir, downloadDir: paths.downloadDir);
    }
  }
  final base = Platform.environment['LOCALAPPDATA'] ??
      Platform.environment['HOME'] ??
      Directory.systemTemp.path;
  return (appDir: '$base${Platform.pathSeparator}Lumen', downloadDir: null);
}

sealed class _SubRoute {
  const _SubRoute();
}

class _SourceRoute extends _SubRoute {
  const _SourceRoute(this.source, {this.initialFilters = const {}});
  final InstalledExtensionDto source;
  final Map<String, String> initialFilters;
}

class _SearchRoute extends _SubRoute {
  const _SearchRoute(this.query, {this.source, this.filters = const {}});
  final String query;
  final InstalledExtensionDto? source;
  final Map<String, String> filters;
}

class _DetailRoute extends _SubRoute {
  const _DetailRoute(this.media);
  final MediaRefDto media;
}

class _DownloadsRoute extends _SubRoute {
  const _DownloadsRoute();
}

class _ScheduleRoute extends _SubRoute {
  const _ScheduleRoute();
}

class _SubRouteEntry {
  const _SubRouteEntry(this.id, this.route);
  final int id;
  final _SubRoute route;
}

class _RouteLayer extends StatefulWidget {
  const _RouteLayer({
    super.key,
    required this.active,
    required this.child,
    this.isSubRoute = false,
  });

  final bool active;
  final Widget child;
  final bool isSubRoute;

  @override
  State<_RouteLayer> createState() => _RouteLayerState();
}

class _RouteLayerState extends State<_RouteLayer>
    with SingleTickerProviderStateMixin {
  final _scrollController = ScrollController();
  late final AnimationController _animCtrl;
  late Animation<double> _curved;
  bool _initialized = false;
  bool _isReveal = false;

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(vsync: this, duration: LumenMotion.page);
    _curved = CurvedAnimation(parent: _animCtrl, curve: LumenTokens.motionCurve);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    if (!widget.active || MediaQuery.disableAnimationsOf(context)) {
      _animCtrl.value = 1.0;
    } else {
      _animCtrl.forward(from: 0.0);
    }
  }

  @override
  void didUpdateWidget(covariant _RouteLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.active && widget.active) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _animCtrl.value = 1.0;
      } else {
        _isReveal = true;
        _animCtrl.duration = LumenTokens.motionNormal;
        _animCtrl.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final beginOffset = _isReveal
        ? Offset.zero
        : (widget.isSubRoute
            ? const Offset(0.035, 0)
            : const Offset(0, 0.015));
    final beginOpacity = _isReveal ? 0.55 : 0.0;
    final beginScale = _isReveal ? 0.988 : 1.0;

    // Keep the wrapper widget chain invariant across active/reveal transitions
    // so Flutter never unmounts or resets keep-alive child route state.
    final content = FadeTransition(
      opacity: Tween<double>(begin: beginOpacity, end: 1.0).animate(_curved),
      child: SlideTransition(
        position: Tween<Offset>(
          begin: beginOffset,
          end: Offset.zero,
        ).animate(_curved),
        child: ScaleTransition(
          scale: Tween<double>(begin: beginScale, end: 1.0).animate(_curved),
          child: PrimaryScrollController(
            controller: _scrollController,
            child: widget.child,
          ),
        ),
      ),
    );

    return Offstage(
      offstage: !widget.active,
      child: TickerMode(
        enabled: widget.active,
        child: ExcludeFocus(
          excluding: !widget.active,
          child: content,
        ),
      ),
    );
  }
}

class LumenApp extends StatelessWidget {
  const LumenApp({
    super.key,
    required this.controller,
    this.initialDestination = NavDestination.library,
    this.playerEngineFactory,
    this.initialHubRestore,
    this.enableStartupUpdateCheck = false,
  });

  final AppController controller;
  final NavDestination initialDestination;
  final PlayerEngineFactory? playerEngineFactory;
  final Future<bool>? initialHubRestore;
  final bool enableStartupUpdateCheck;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return MaterialApp(
          title: 'Lumen',
          debugShowCheckedModeBanner: false,
          theme: LumenTheme.light(),
          darkTheme: LumenTheme.dark(),
          themeMode: controller.themeMode,
          home: _LumenHome(
            controller: controller,
            initialDestination: initialDestination,
            playerEngineFactory: playerEngineFactory,
            initialHubRestore: initialHubRestore,
            enableStartupUpdateCheck: enableStartupUpdateCheck,
          ),
        );
      },
    );
  }
}

class _LumenHome extends StatefulWidget {
  const _LumenHome({
    required this.controller,
    required this.initialDestination,
    this.playerEngineFactory,
    this.initialHubRestore,
    this.enableStartupUpdateCheck = false,
  });

  final AppController controller;
  final NavDestination initialDestination;
  final PlayerEngineFactory? playerEngineFactory;
  final Future<bool>? initialHubRestore;
  final bool enableStartupUpdateCheck;

  @override
  State<_LumenHome> createState() => _LumenHomeState();
}

class _LumenHomeState extends State<_LumenHome> with WidgetsBindingObserver {
  late NavDestination _destination = widget.initialDestination;
  int _nextRouteId = 1;
  final List<_SubRouteEntry> _subStack = [];
  PlayerLaunchRequest? _activePlayer;
  LumenPlayerController? _pipController;
  Timer? _hubSyncTimer;

  PlayerEngineFactory get _engineFactory =>
      widget.playerEngineFactory ?? () => MediaKitPlayerEngine();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    DesktopWindowController.isFloatingMiniPlayer
        .addListener(_onExternalPipStateChanged);
    AndroidPlatform.isInNativePip.addListener(_onExternalPipStateChanged);
    DesktopWindowController.shouldFloatOnMinimize = () => _pipController != null;
    _hubSyncTimer = Timer.periodic(
      const Duration(minutes: 5),
      (_) => unawaited(_autoFlushAndSyncOnResume()),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_checkStartupHubUpdates());
    });
  }

  void _onExternalPipStateChanged() {
    if (mounted) setState(() {});
  }

  void _syncPipControllerAndroidAutoEnter() {
    final pip = _pipController;
    if (!Platform.isAndroid) return;
    if (pip == null) {
      if (_activePlayer == null) {
        unawaited(AndroidPlatform.setPipAutoEnter(false));
      }
      return;
    }
    AndroidPlatform.onPipTogglePlay = () {
      unawaited(pip.togglePlayPause());
    };
    unawaited(
      AndroidPlatform.setPipAutoEnter(
        pip.error == null,
        isPlaying: pip.isPlaying,
        videoSize: pip.videoSize,
      ),
    );
  }

  Future<void> _checkStartupHubUpdates() async {
    final connected = await (widget.initialHubRestore ?? Future.value(false));
    if (!mounted) return;
    if (connected) {
      await widget.controller.refreshExtensions();
    }
    if (mounted && kEnableDevHubUpdate && Platform.isAndroid && connected) {
      await AppUpdateCoordinator.checkAndPrompt(
        context: context,
        controller: widget.controller,
      );
      return;
    }
    if (mounted &&
        widget.enableStartupUpdateCheck &&
        (Platform.isWindows || Platform.isAndroid)) {
      await PublicUpdateCoordinator.checkAndPrompt(context: context);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_autoFlushAndSyncOnResume());
    }
  }

  Future<void> _autoFlushAndSyncOnResume() async {
    final host = widget.controller.settings['hub_paired_host']?.trim() ?? '';
    if (widget.controller.isHubEnabled && host.isNotEmpty) {
      var connected = false;
      try {
        final summary = await widget.controller.backend.hubSyncNow();
        connected = true;
        if ((summary.pulledApplied > 0 || summary.flushedDownloads > 0) &&
            mounted) {
          widget.controller.bumpLibraryRevision();
        }
      } catch (_) {
        // Reconnect cleanly when returning to home Wi-Fi after launching offline.
        connected = await _restorePairedHub(widget.controller);
        if (connected) {
          try {
            final summary = await widget.controller.backend.hubSyncNow();
            if ((summary.pulledApplied > 0 || summary.flushedDownloads > 0) &&
                mounted) {
              widget.controller.bumpLibraryRevision();
            }
          } catch (_) {
            // Non-fatal sync retry failure.
          }
        }
      }
      if (kEnableDevHubUpdate && connected && mounted && Platform.isAndroid) {
        unawaited(
          AppUpdateCoordinator.checkAndPrompt(
            context: context,
            controller: widget.controller,
          ),
        );
      }
    }
    try {
      final alerts =
          await widget.controller.backend.drainScheduleNotifications();
      if (alerts.isNotEmpty && mounted) {
        await deliverScheduleNotifications(alerts, context: context);
      }
    } catch (_) {
      // Ignore pending notification drain failures.
    }
  }

  @override
  void dispose() {
    _hubSyncTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    DesktopWindowController.isFloatingMiniPlayer
        .removeListener(_onExternalPipStateChanged);
    AndroidPlatform.isInNativePip.removeListener(_onExternalPipStateChanged);
    DesktopWindowController.shouldFloatOnMinimize = null;
    final pip = _pipController;
    _pipController = null;
    if (pip != null) {
      pip.removeListener(_syncPipControllerAndroidAutoEnter);
      unawaited(pip.close().then((_) => pip.dispose()));
    }
    super.dispose();
  }

  void _selectDestination(NavDestination dest) {
    setState(() {
      _destination = dest;
      _subStack.clear();
    });
  }

  void _pushRoute(_SubRoute route) {
    setState(() => _subStack.add(_SubRouteEntry(_nextRouteId++, route)));
  }

  void _popRoute() {
    if (_subStack.isEmpty) return;
    setState(() => _subStack.removeLast());
  }

  void _openMedia(MediaRefDto media) {
    _pushRoute(_DetailRoute(media));
  }

  Future<void> _openTagSearch(String sourceId, String rawTag) async {
    InstalledExtensionDto? source;
    for (final ext in widget.controller.installedExtensions) {
      if (ext.id == sourceId) {
        source = ext;
        break;
      }
    }
    if (source == null) {
      if (mounted) {
        showLumenToast(context, 'Ekstensi $sourceId belum terpasang');
      }
      return;
    }
    List<FilterDefDto> defs;
    try {
      defs = await widget.controller.backend.extFilters(source.id);
    } catch (_) {
      defs = const [];
    }
    if (!mounted) return;
    final matched = matchTagToExtensionFilter(defs, rawTag);
    if (matched.filters.isNotEmpty && matched.query.isEmpty) {
      _pushRoute(_SourceRoute(source, initialFilters: matched.filters));
    } else if (matched.query.isNotEmpty || matched.filters.isNotEmpty) {
      _pushRoute(
        _SearchRoute(
          matched.query,
          source: source,
          filters: matched.filters,
        ),
      );
    }
  }

  void _launchPlayer(PlayerLaunchRequest request) {
    final oldPip = _pipController;
    if (oldPip != null && oldPip != request.existingController) {
      oldPip.removeListener(_syncPipControllerAndroidAutoEnter);
      unawaited(oldPip.close().then((_) => oldPip.dispose()));
    } else if (oldPip != null) {
      oldPip.removeListener(_syncPipControllerAndroidAutoEnter);
    }
    unawaited(DesktopWindowController.setMiniAlwaysOnTop(false));
    setState(() {
      _pipController = null;
      _activePlayer = request;
    });
  }

  Future<void> _resumeWatching(ContinueWatchingDto item) async {
    if (item.media.kind == 'video') {
      _openMedia(item.media);
      return;
    }
    List<EpisodeDto> episodes;
    try {
      episodes = await widget.controller.backend
          .extEpisodes(item.media.sourceId, item.media.id);
    } catch (_) {
      episodes = const [];
    }
    if (!mounted) return;
    if (episodes.isEmpty) {
      episodes = [
        EpisodeDto(
          id: item.episodeId,
          number: item.episodeNumber,
        ),
      ];
    }
    final idx = episodes.indexWhere((e) => e.id == item.episodeId);
    _launchPlayer(
      PlayerLaunchRequest(
        media: item.media,
        episodes: episodes,
        initialEpisodeIndex: idx >= 0 ? idx : 0,
      ),
    );
  }

  void _enterInlineFullscreen(
    MediaRefDto media,
    LumenPlayerController controller,
    VoidCallback onRestore,
    VoidCallback onMovedToPip,
  ) {
    _launchPlayer(
      PlayerLaunchRequest(
        media: media,
        episodes: [EpisodeDto(id: media.id, number: 1, title: media.title)],
        existingController: controller,
        startInFullscreen: true,
        keepControllerOnClose: true,
        onReturnToInline: onRestore,
        onMovedToPip: onMovedToPip,
      ),
    );
  }

  bool _reclaimPipController(LumenPlayerController controller) {
    if (_pipController != controller) return false;
    controller.removeListener(_syncPipControllerAndroidAutoEnter);
    unawaited(DesktopWindowController.setMiniAlwaysOnTop(false));
    setState(() => _pipController = null);
    _syncPipControllerAndroidAutoEnter();
    return true;
  }

  void _moveToPip(LumenPlayerController controller) {
    final oldPip = _pipController;
    if (oldPip != null && oldPip != controller) {
      oldPip.removeListener(_syncPipControllerAndroidAutoEnter);
      unawaited(oldPip.close().then((_) => oldPip.dispose()));
    }
    controller.addListener(_syncPipControllerAndroidAutoEnter);
    setState(() {
      _activePlayer = null;
      _pipController = controller;
    });
    _syncPipControllerAndroidAutoEnter();
  }

  void _expandPip() {
    final pip = _pipController;
    if (pip == null) return;
    pip.removeListener(_syncPipControllerAndroidAutoEnter);
    unawaited(DesktopWindowController.setMiniAlwaysOnTop(false));
    setState(() {
      _pipController = null;
      _activePlayer = PlayerLaunchRequest(
        media: pip.media,
        episodes: pip.episodes,
        existingController: pip,
      );
    });
  }

  Future<void> _closePip() async {
    final pip = _pipController;
    if (pip == null) return;
    pip.removeListener(_syncPipControllerAndroidAutoEnter);
    setState(() => _pipController = null);
    _syncPipControllerAndroidAutoEnter();
    await DesktopWindowController.setMiniAlwaysOnTop(false);
    await pip.close();
    pip.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activePlayer = _activePlayer;
    final pip = _pipController;

    // External floating mini-player mode on Windows/Desktop (frameless always-on-top)
    // or Android OS Picture-in-Picture when _pipController is active:
    // render ONLY the video view full-bleed so no app chrome crowds the mini window.
    if (pip != null &&
        activePlayer == null &&
        DesktopWindowController.isFloatingMiniPlayer.value) {
      return FloatingMiniPlayerWindow(
        controller: pip,
        onRestoreApp: () =>
            unawaited(DesktopWindowController.setMiniAlwaysOnTop(false)),
        onExpandPlayer: _expandPip,
        onClose: () => unawaited(_closePip()),
      );
    }
    if (pip != null &&
        activePlayer == null &&
        AndroidPlatform.isInNativePip.value) {
      return ColoredBox(
        color: LumenTokens.playerBg,
        child: AnimatedBuilder(
          animation: pip,
          builder: (_, _) => pip.engine.buildVideoView(
            subtitleFontSize: 14,
            subtitleStyle: pip.subtitleStyle,
          ),
        ),
      );
    }

    final canPopApp = activePlayer == null &&
        _subStack.isEmpty &&
        _destination == NavDestination.library;
    return PopScope(
      canPop: canPopApp,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        // When FullPlayerScreen is active, its own PopScope performs clean
        // progress save and libmpv teardown before invoking onClose.
        if (_activePlayer != null) return;
        if (_subStack.isNotEmpty) {
          _popRoute();
          return;
        }
        if (_destination != NavDestination.library) {
          _selectDestination(NavDestination.library);
        }
      },
      child: Stack(
        children: [
          Offstage(
            offstage: activePlayer != null,
            child: LumenShell(
              destination: _destination,
              libraryKind: widget.controller.activeKind,
              onSelectDestination: _selectDestination,
              onSelectLibraryKind: (kind) {
                _selectDestination(NavDestination.library);
                widget.controller.setActiveKind(kind);
              },
              body: _buildBody(),
            ),
          ),
          if (pip != null && activePlayer == null)
            Positioned(
              right: 18,
              bottom: MediaQuery.sizeOf(context).width <
                      LumenTokens.breakpointTablet
                  ? 88
                  : 18,
              child: LumenEntrance(
                key: ValueKey('pip_enter:$pip'),
                beginScale: 0.92,
                beginOffset: const Offset(0, 0.08),
                duration: LumenTokens.motionNormal,
                child: Material(
                  color: Colors.transparent,
                  child: MiniPlayerPip(
                    controller: pip,
                    onExpand: _expandPip,
                    onClose: () => unawaited(_closePip()),
                  ),
                ),
              ),
            ),
          if (activePlayer != null)
            Positioned.fill(
              child: LumenEntrance(
                key: ValueKey('player_enter:$activePlayer'),
                beginScale: 0.96,
                beginOffset: Offset.zero,
                duration: LumenMotion.page,
                child: FullPlayerScreen(
                  key: ValueKey(activePlayer),
                  appController: widget.controller,
                  request: activePlayer,
                  engineFactory: _engineFactory,
                  onClose: () => setState(() => _activePlayer = null),
                  onMoveToPip: _moveToPip,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    final hasSub = _subStack.isNotEmpty;
    final children = <Widget>[
      _RouteLayer(
        key: ValueKey('root:${_destination.name}'),
        active: !hasSub,
        child: _buildRootScreen(),
      ),
    ];

    for (var i = 0; i < _subStack.length; i++) {
      final entry = _subStack[i];
      final isTop = i == _subStack.length - 1;
      // Do not keep inactive VideoPageScreen mounted offstage, otherwise its
      // InlinePlayerView would continue playing audio in the background.
      if (!isTop &&
          entry.route is _DetailRoute &&
          (entry.route as _DetailRoute).media.kind == 'video') {
        continue;
      }
      children.add(
        _RouteLayer(
          key: ValueKey('sub:${entry.id}'),
          active: isTop,
          isSubRoute: true,
          child: _buildSubScreen(entry.route),
        ),
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: children,
    );
  }

  Widget _buildSubScreen(_SubRoute route) {
    return switch (route) {
      _SourceRoute(:final source, :final initialFilters) => SourceHomeScreen(
          controller: widget.controller,
          source: source,
          initialFilters: initialFilters,
          onBack: _popRoute,
          onOpenMedia: _openMedia,
          onSearchInSource: (q) => _pushRoute(_SearchRoute(q, source: source)),
          onSearchWithFilters: (q, filters) => _pushRoute(
            _SearchRoute(q, source: source, filters: filters),
          ),
        ),
      _SearchRoute(:final query, :final source, :final filters) => SearchScreen(
          controller: widget.controller,
          initialQuery: query,
          sourceFilter: source,
          initialFilters: filters,
          onBack: _popRoute,
          onOpenMedia: _openMedia,
          onOpenSourceSearch: (src, q) =>
              _pushRoute(_SearchRoute(q, source: src)),
        ),
      _DetailRoute(:final media) => media.kind == 'video'
          ? VideoPageScreen(
              key: ValueKey('video:${media.sourceId}:${media.id}'),
              controller: widget.controller,
              media: media,
              engineFactory: _engineFactory,
              onBack: _popRoute,
              onOpenVideo: _openMedia,
              onMoveToPip: _moveToPip,
              onEnterFullscreen: (ctrl, onRestore, onMovedToPip) =>
                  _enterInlineFullscreen(media, ctrl, onRestore, onMovedToPip),
              onReclaimFromPip: _reclaimPipController,
              onTapTag: (srcId, tag) => unawaited(_openTagSearch(srcId, tag)),
            )
          : DetailScreen(
              key: ValueKey('detail:${media.sourceId}:${media.id}'),
              controller: widget.controller,
              media: media,
              onBack: _popRoute,
              onPlay: _launchPlayer,
              onTapTag: (srcId, tag) => unawaited(_openTagSearch(srcId, tag)),
            ),
      _DownloadsRoute() => DownloadsScreen(
          controller: widget.controller,
          onBack: _popRoute,
        ),
      _ScheduleRoute() => ScheduleScreen(
          controller: widget.controller,
          onBack: _popRoute,
          onOpenMedia: _openMedia,
        ),
    };
  }

  Widget _buildRootScreen() {
    return switch (_destination) {
      NavDestination.library => LibraryScreen(
          controller: widget.controller,
          onOpenMedia: _openMedia,
          onResumeWatching: (item) => unawaited(_resumeWatching(item)),
          onOpenBrowse: () => _selectDestination(NavDestination.browse),
          onOpenSearch: () => _pushRoute(const _SearchRoute('')),
          onOpenDownloads: () => _pushRoute(const _DownloadsRoute()),
          onOpenSchedule: () => _pushRoute(const _ScheduleRoute()),
        ),
      NavDestination.browse => BrowseScreen(
          controller: widget.controller,
          onOpenSource: (src) => _pushRoute(_SourceRoute(src)),
          onGlobalSearch: (q) => _pushRoute(_SearchRoute(q)),
          onOpenExtensions: () => _selectDestination(NavDestination.extensions),
        ),
      NavDestination.history => HistoryScreen(
          controller: widget.controller,
          onOpenMedia: _openMedia,
          onOpenSettings: () => _selectDestination(NavDestination.settings),
        ),
      NavDestination.extensions => ExtensionsScreen(
          controller: widget.controller,
        ),
      NavDestination.settings => SettingsScreen(
          controller: widget.controller,
        ),
    };
  }
}
