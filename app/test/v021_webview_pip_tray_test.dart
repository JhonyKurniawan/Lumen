import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/main.dart';
import 'package:lumen_app/platform/android_platform.dart';
import 'package:lumen_app/platform/desktop_window.dart';
import 'package:lumen_app/player/mini_player_pip.dart';
import 'package:lumen_app/player/player_engine.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';
import 'package:lumen_app/widgets/lumen_icons.dart';

import 'hub_stub_mixin.dart';

class _FakeEngine implements LumenPlayerEngine {
  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration>.broadcast();
  final _play = StreamController<bool>.broadcast();
  final _buf = StreamController<bool>.broadcast();
  final _err = StreamController<String>.broadcast();
  bool _playing = true;

  @override
  Stream<Duration> get positionStream => _pos.stream;
  @override
  Stream<Duration> get durationStream => _dur.stream;
  @override
  Stream<bool> get playingStream => _play.stream;
  @override
  Stream<bool> get bufferingStream => _buf.stream;
  @override
  Stream<String> get errorStream => _err.stream;
  @override
  Duration get position => const Duration(seconds: 10);
  @override
  Duration get duration => const Duration(seconds: 120);
  @override
  bool get isPlaying => _playing;
  @override
  double get volume => 100;

  @override
  Future<void> open(
    String uri, {
    Map<String, String> headers = const {},
    Duration? startAt,
    String? httpProxy,
  }) async {
    _playing = true;
    _play.add(true);
    _dur.add(const Duration(seconds: 120));
  }

  @override
  Future<void> play() async {
    _playing = true;
    _play.add(true);
  }

  @override
  Future<void> pause() async {
    _playing = false;
    _play.add(false);
  }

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
    await _play.close();
    await _buf.close();
    await _err.close();
  }
}

class _PipTestBackend with HubBackendStub implements LumenBackend {
  final Map<String, String> _settings = {
    'theme': 'light',
    'library_view': 'grid',
    'last_kind': 'anime',
  };

  @override
  String coreVersion() => 'Lumen Core v0.2.0';
  @override
  Future<void> initCore(String appDir) async {}
  @override
  Future<List<RepoDto>> listRepos() async => const [];
  @override
  Future<RepoDto> addRepo(String url) async =>
      RepoDto(url: url, name: 'Repo', publicKey: '00');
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
  Future<void> setExtensionSetting(String extId, String key, String value) async {}
  @override
  Future<List<HomeSectionDto>> extHome(String extId, int page) async => const [];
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
  Future<List<GlobalSearchGroupDto>> searchGlobal(String kind, String query) async =>
      const [];
  @override
  Future<MediaDetailsDto> extDetails(String extId, String mediaId) =>
      throw UnimplementedError();
  @override
  Future<List<EpisodeDto>> extEpisodes(String extId, String mediaId) async =>
      const [EpisodeDto(id: 'ep-1', number: 1, title: 'Episode 1')];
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
  Future<CategoryDto> createCategory(String kind, String name) async =>
      CategoryDto(id: 1, kind: kind, name: name, sortOrder: 0);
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
      const [];
  @override
  Future<void> removeFromLibrary(
    String sourceId,
    String remoteId, {
    required bool deleteFiles,
  }) async {}
  @override
  Future<List<ContinueWatchingDto>> getContinueWatching(String kind) async =>
      const [
        ContinueWatchingDto(
          media: MediaRefDto(
            sourceId: 'samehadaku',
            id: 'anime-1',
            kind: 'anime',
            title: 'Frieren',
            url: 'https://v2.samehadaku.how/anime/frieren/',
          ),
          episodeId: 'ep-1',
          episodeNumber: 1,
          positionMs: 10000,
          durationMs: 120000,
          progressPercent: 8,
          updatedAt: 1,
        ),
      ];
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
            url: 'https://cdn.example/frieren-1.mp4',
            kind: 'mp4',
            quality: '720p',
            server: 'Server A',
            headers: {},
            subtitles: [],
          ),
        ],
        resumePositionMs: 10000,
        durationMs: 120000,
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
  Future<List<String>> getDownloadedEpisodes(String sourceId, String remoteId) async =>
      const [];
  @override
  Future<bool> hasDownloadedFiles(String sourceId, String remoteId) async => false;
  @override
  Future<int> runAutoDeleteNow() async => 0;
}

void main() {
  testWidgets(
      'External floating mini-player renders full-bleed on desktop float and Android native PiP',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() async {
      await DesktopWindowController.setMiniAlwaysOnTop(false);
      AndroidPlatform.isInNativePip.value = false;
      tester.view.reset();
    });

    final ctrl = AppController(backend: _PipTestBackend());
    await ctrl.bootstrap();

    await tester.pumpWidget(
      LumenApp(
        controller: ctrl,
        playerEngineFactory: () => _FakeEngine(),
      ),
    );
    await tester.pumpAndSettle();

    // Start playback from Continue Watching card.
    await tester.tap(find.text('Frieren'));
    await tester.pumpAndSettle();

    // Move player to Mini-Player PiP.
    final pipBtn = find.byWidgetPredicate(
      (w) => w is LumenIcon && w.name == LumenIconName.pip,
    );
    expect(pipBtn, findsOneWidget);
    await tester.tap(pipBtn);
    await tester.pumpAndSettle();

    expect(find.byType(MiniPlayerPip), findsOneWidget);
    expect(DesktopWindowController.shouldFloatOnMinimize?.call(), isTrue);

    // Pop out into external floating mini-player window on desktop.
    await tester.tap(find.byKey(const ValueKey('mini_player_external_pip_btn')));
    await tester.pumpAndSettle();

    expect(DesktopWindowController.isFloatingMiniPlayer.value, isTrue);
    expect(find.byType(FloatingMiniPlayerWindow), findsOneWidget);
    expect(find.byType(MiniPlayerPip), findsNothing);

    // Restore back to normal app shell with MiniPlayerPip.
    await DesktopWindowController.setMiniAlwaysOnTop(false);
    await tester.pumpAndSettle();
    expect(find.byType(MiniPlayerPip), findsOneWidget);

    // Simulate Android OS native PiP activating while MiniPlayerPip is open:
    // app shell & MiniPlayerPip chrome disappear, leaving full-bleed video.
    AndroidPlatform.isInNativePip.value = true;
    await tester.pumpAndSettle();
    expect(find.byType(MiniPlayerPip), findsNothing);
    expect(find.text('Library'), findsNothing);

    AndroidPlatform.isInNativePip.value = false;
    await tester.pumpAndSettle();
    expect(find.byType(MiniPlayerPip), findsOneWidget);
  });
}
