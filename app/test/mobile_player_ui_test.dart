import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/player/player_controller.dart';
import 'package:lumen_app/player/player_engine.dart';
import 'package:lumen_app/player/player_overlay.dart';
import 'package:lumen_app/player/player_screen.dart';
import 'package:lumen_app/screens/settings_screen.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';
import 'package:lumen_app/theme/lumen_theme.dart';
import 'package:lumen_app/widgets/expandable_description.dart';

import 'hub_stub_mixin.dart';

class _MobileUiBackend with HubBackendStub implements LumenBackend {
  final Map<String, String> _settings = {
    'theme': 'light',
    'library_view': 'grid',
    'last_kind': 'video',
    'player_auto_next': 'true',
    'player_auto_skip': 'false',
    'player_auto_rotate': 'true',
    'player_speed': '1x',
  };

  @override
  String coreVersion() => 'Lumen Core v0.1.0';
  @override
  Future<void> initCore(String appDir) async {}
  @override
  Future<List<RepoDto>> listRepos() async => const [];
  @override
  Future<RepoDto> addRepo(String url) => throw UnimplementedError();
  @override
  Future<List<AvailableExtensionDto>> listAvailableExtensions() async =>
      const [];
  @override
  Future<List<InstalledExtensionDto>> listInstalledExtensions() async =>
      const [];
  @override
  Future<InstalledExtensionDto> installExtension(String extId) =>
      throw UnimplementedError();
  @override
  Future<void> uninstallExtension(String extId) async {}
  @override
  Future<void> setExtensionEnabled(String extId, bool enabled) async {}
  @override
  Future<void> setExtensionSetting(
    String extId,
    String key,
    String value,
  ) async {}
  @override
  Future<List<HomeSectionDto>> extHome(String extId, int page) async =>
      const [];
  @override
  Future<MediaPageDto> extPopular(String extId, int page) async =>
      const MediaPageDto(items: [], hasNext: false);
  @override
  Future<MediaPageDto> extLatest(String extId, int page) async =>
      const MediaPageDto(items: [], hasNext: false);
  @override
  Future<MediaPageDto> extSearch(String extId, String query, int page) async =>
      const MediaPageDto(items: [], hasNext: false);
  @override
  Future<List<GlobalSearchGroupDto>> searchGlobal(
    String kind,
    String query,
  ) async =>
      const [];
  @override
  Future<MediaDetailsDto> extDetails(String extId, String mediaId) =>
      throw UnimplementedError();
  @override
  Future<List<EpisodeDto>> extEpisodes(String extId, String mediaId) async =>
      const [];
  @override
  Future<List<MediaRefDto>> extRelated(String extId, String mediaId) async =>
      const [];
  @override
  Future<List<ScheduleDayDto>> extSchedule(String extId) async => const [];
  @override
  Future<LibraryViewDto> getLibrary({
    required String kind,
    required String categoryMode,
    int? categoryId,
    required String sort,
    required String downloadFilter,
    String? sourceFilter,
  }) async =>
      const LibraryViewDto(
        items: [],
        categories: [],
        hasVirtualFavorites: false,
      );
  @override
  Future<List<CategoryDto>> listCategories(String kind) async => const [];
  @override
  Future<CategoryDto> createCategory(String kind, String name) =>
      throw UnimplementedError();
  @override
  Future<void> renameCategory(int categoryId, String newName) async {}
  @override
  Future<void> deleteCategory(int categoryId) async {}
  @override
  Future<int> addToLibrary(MediaRefDto media, List<int> categoryIds) async => 1;
  @override
  Future<void> setMediaCategories(
    String sourceId,
    String remoteId,
    List<int> categoryIds,
  ) async {}
  @override
  Future<List<int>?> getMediaLibraryCategories(
    String sourceId,
    String remoteId,
  ) async =>
      null;
  @override
  Future<void> removeFromLibrary(
    String sourceId,
    String remoteId, {
    required bool deleteFiles,
  }) async {}
  @override
  Future<List<ContinueWatchingDto>> getContinueWatching(String kind) async =>
      const [];
  @override
  Future<List<HistoryEntryDto>> getLocalHistory(String kind, int page) async =>
      const [];
  @override
  Future<Map<String, String>> getAllSettings() async => Map.of(_settings);
  @override
  Future<void> setSetting(String key, String value) async {
    _settings[key] = value;
  }

  @override
  Future<String?> cacheCoverImage(String url) async => null;
  @override
  Future<PlaybackResolutionDto> resolvePlayback(
    MediaRefDto media,
    EpisodeDto episode,
  ) async =>
      const PlaybackResolutionDto(
        origin: 'online',
        sources: [
          VideoSourceDto(
            url: 'https://cdn.example/video.mp4',
            kind: 'mp4',
            quality: '1080p',
            server: 'CDN',
            headers: {},
            subtitles: [],
          ),
        ],
        resumePositionMs: 0,
        durationMs: 600000,
      );
  @override
  Future<void> saveProgress(
    MediaRefDto media,
    EpisodeDto episode,
    int positionMs,
    int durationMs,
  ) async {}
  @override
  Future<void> saveSkipMark(
    String sourceId,
    String remoteId, {
    int? introStartMs,
    int? introEndMs,
    int? outroStartMs,
  }) async {}
  @override
  Future<DownloadItemDto> enqueueDownload(
    MediaRefDto media,
    EpisodeDto episode, {
    String? quality,
    String? server,
    String? targetOverride,
  }) =>
      throw UnimplementedError();
  @override
  Future<List<DownloadItemDto>> listDownloads({String? kind}) async => const [];
  @override
  Future<void> pauseDownload(int downloadId) async {}
  @override
  Future<void> resumeDownload(int downloadId) async {}
  @override
  Future<void> cancelDownload(int downloadId) async {}
  @override
  Future<List<String>> getDownloadedEpisodes(
    String sourceId,
    String remoteId,
  ) async =>
      const [];
  @override
  Future<bool> hasDownloadedFiles(String sourceId, String remoteId) async =>
      false;
  @override
  Future<int> runAutoDeleteNow() async => 0;
}

class _SizedFakeEngine
    implements LumenPlayerEngine, VideoDimensionsProvider {
  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final _buffering = StreamController<bool>.broadcast();
  final _err = StreamController<String>.broadcast();
  final _size = StreamController<Size>.broadcast();
  Size? _currentSize;

  void emitSize(Size sz) {
    _currentSize = sz;
    _size.add(sz);
  }

  @override
  Stream<Duration> get positionStream => _pos.stream;
  @override
  Stream<Duration> get durationStream => _dur.stream;
  @override
  Stream<bool> get playingStream => _playing.stream;
  @override
  Stream<bool> get bufferingStream => _buffering.stream;
  @override
  Stream<String> get errorStream => _err.stream;
  @override
  Stream<Size> get videoSizeStream => _size.stream;
  @override
  Size? get videoSize => _currentSize;
  @override
  Duration get position => const Duration(seconds: 12);
  @override
  Duration get duration => const Duration(minutes: 10);
  @override
  bool get isPlaying => false;
  @override
  double get volume => 100;

  @override
  Future<void> open(
    String uri, {
    Map<String, String> headers = const {},
    Duration? startAt,
    String? httpProxy,
  }) async {}
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> setRate(double rate) async {}
  @override
  Future<void> setVolume(double volume0To100) async {}
  @override
  Future<void> setSubtitle(SubtitleDto? subtitle) async {}
  @override
  Widget buildVideoView({
    required double subtitleFontSize,
    required SubtitleStylePreset subtitleStyle,
  }) =>
      const ColoredBox(color: Colors.black);
  @override
  Future<void> dispose() async {
    await _pos.close();
    await _dur.close();
    await _playing.close();
    await _buffering.close();
    await _err.close();
    await _size.close();
  }
}

void main() {
  test('preferredOrientationsForVideo maps portrait, landscape, and disabled auto-rotate',
      () {
    expect(
      preferredOrientationsForVideo(
        autoRotateEnabled: true,
        videoSize: const Size(1080, 1920),
      ),
      [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown],
    );
    expect(
      preferredOrientationsForVideo(
        autoRotateEnabled: true,
        videoSize: const Size(1920, 1080),
      ),
      [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight],
    );
    expect(
      preferredOrientationsForVideo(
        autoRotateEnabled: false,
        videoSize: const Size(1920, 1080),
      ),
      isEmpty,
    );
    expect(
      preferredOrientationsForVideo(
        autoRotateEnabled: true,
        videoSize: null,
      ),
      isEmpty,
    );
  });

  testWidgets(
      'Mobile inline 16:9 player fits cleanly without clipping bottom controls and tracks video dimensions',
      (tester) async {
    final backend = _MobileUiBackend();
    final appCtrl = AppController(backend: backend);
    await appCtrl.bootstrap();

    final engine = _SizedFakeEngine();
    final playerCtrl = LumenPlayerController(
      appController: appCtrl,
      media: const MediaRefDto(
        sourceId: 'rule34video',
        id: 'vid-1',
        kind: 'video',
        title: 'Judul Video Panjang Sekali Untuk Uji Mobile',
        url: 'https://example.test/vid-1',
      ),
      episodes: const [EpisodeDto(id: 'vid-1', number: 1)],
      initialEpisodeIndex: 0,
      engineFactory: () => engine,
    );
    await playerCtrl.loadCurrentEpisode();
    engine.emitSize(const Size(720, 1280));
    await tester.pump();
    expect(playerCtrl.isPortraitVideo, isTrue);

    await tester.pumpWidget(
      MaterialApp(
        theme: LumenTheme.light(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 343,
              height: 193,
              child: LumenPlayerOverlay(
                controller: playerCtrl,
                compact: true,
                onEnterPip: () {},
                onToggleFullscreen: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // No RenderFlex overflow and all controls fit inside 343x193 inline box.
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('Layar penuh'), findsOneWidget);
    expect(find.byTooltip('Kecepatan'), findsOneWidget);
    expect(find.byTooltip('Kualitas dan server'), findsOneWidget);
    expect(find.text('1080p'), findsOneWidget);
    // Redundant title is hidden in tiny inline player mode.
    expect(find.text('Judul Video Panjang Sekali Untuk Uji Mobile'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    playerCtrl.dispose();
  });

  testWidgets(
      'ExpandableDescriptionBox collapses long description and extra tags on mobile with dropdown toggle',
      (tester) async {
    String? tappedTag;
    await tester.pumpWidget(
      MaterialApp(
        theme: LumenTheme.light(),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: ExpandableDescriptionBox(
              compactMode: true,
              synopsis:
                  'Deskripsi panjang baris pertama tentang petualangan anime yang sangat seru dan menarik.\nBaris kedua dengan tautan dan catatan kreator yang panjang sekali untuk diuji di layar ponsel.',
              tags: const ['tag1', 'tag2', 'tag3', 'tag4', 'tag5', 'tag6'],
              onTapTag: (t) => tappedTag = t,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Selengkapnya'), findsOneWidget);
    expect(find.text('+2 tag'), findsOneWidget);
    expect(find.text('tag6'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('description_expand_toggle')));
    await tester.pumpAndSettle();

    expect(find.text('Lebih sedikit'), findsOneWidget);
    expect(find.text('tag6'), findsOneWidget);
    await tester.tap(find.text('tag6'));
    expect(tappedTag, 'tag6');
  });

  testWidgets('SettingsScreen exposes Putar layar otomatis toggle and persists value',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final backend = _MobileUiBackend();
    final ctrl = AppController(backend: backend);
    await ctrl.bootstrap();

    await tester.pumpWidget(
      MaterialApp(
        theme: LumenTheme.light(),
        home: Scaffold(body: SettingsScreen(controller: ctrl)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Putar layar otomatis'), findsOneWidget);
    expect(ctrl.settings['player_auto_rotate'], 'true');
  });

  testWidgets(
      'Mobile fullscreen player hides overlay immediately on tapping any empty area while keeping buttons working',
      (tester) async {
    final backend = _MobileUiBackend();
    final appCtrl = AppController(backend: backend);
    await appCtrl.bootstrap();

    final engine = _SizedFakeEngine();
    final playerCtrl = LumenPlayerController(
      appController: appCtrl,
      media: const MediaRefDto(
        sourceId: 'rule34video',
        id: 'vid-fs',
        kind: 'video',
        title: 'Video Fullscreen Mobile',
        url: 'https://example.test/vid-fs',
      ),
      episodes: const [EpisodeDto(id: 'vid-fs', number: 1)],
      initialEpisodeIndex: 0,
      engineFactory: () => engine,
    );
    await playerCtrl.loadCurrentEpisode();

    await tester.pumpWidget(
      MaterialApp(
        theme: LumenTheme.light(),
        home: Scaffold(
          body: SizedBox(
            width: 800,
            height: 390,
            child: LumenPlayerOverlay(
              controller: playerCtrl,
              compact: false,
              isFullscreen: true,
              onBack: () {},
              onEnterPip: () {},
              onToggleFullscreen: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    double overlayOpacity() => tester
        .widget<AnimatedOpacity>(
          find.byKey(const ValueKey('player_overlay_opacity')),
        )
        .opacity;

    expect(overlayOpacity(), 1.0);

    // Tap empty canvas beside center controls -> hides immediately (no 300ms double-tap wait).
    await tester.tapAt(const Offset(80, 195));
    await tester.pump();
    expect(overlayOpacity(), 0.0);

    // Tap while hidden -> wait past double-tap disambiguation -> shows controls again.
    await tester.tapAt(const Offset(80, 195));
    await tester.pump(const Duration(milliseconds: 350));
    expect(overlayOpacity(), 1.0);

    // Tap non-interactive title area in top bar -> also hides immediately.
    await tester.tap(find.text('Video Fullscreen Mobile'));
    await tester.pump();
    expect(overlayOpacity(), 0.0);

    // Reveal again and tap bottom bar spacer (between mute & speed buttons) -> hides immediately.
    await tester.tapAt(const Offset(400, 120));
    await tester.pump(const Duration(milliseconds: 350));
    expect(overlayOpacity(), 1.0);
    await tester.tapAt(const Offset(320, 350));
    await tester.pump();
    expect(overlayOpacity(), 0.0);

    // Reveal again and tap Mute button -> button wins gesture arena; overlay stays visible.
    await tester.tapAt(const Offset(400, 120));
    await tester.pump(const Duration(milliseconds: 350));
    expect(overlayOpacity(), 1.0);
    await tester.tap(find.byTooltip('Bisukan'));
    await tester.pump();
    expect(playerCtrl.isMuted, isTrue);
    expect(overlayOpacity(), 1.0);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    playerCtrl.dispose();
  });
}
