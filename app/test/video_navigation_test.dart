import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/main.dart';
import 'package:lumen_app/player/player_engine.dart';
import 'package:lumen_app/shell/navigation_model.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';

import 'hub_stub_mixin.dart';

class _StubPlayerEngine implements LumenPlayerEngine {
  _StubPlayerEngine(this.openedUris, this.openedHeaders);

  final List<String> openedUris;
  final List<Map<String, String>> openedHeaders;

  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration>.broadcast();
  final _play = StreamController<bool>.broadcast();
  final _buf = StreamController<bool>.broadcast();
  final _err = StreamController<String>.broadcast();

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
  Duration get position => Duration.zero;
  @override
  Duration get duration => const Duration(seconds: 60);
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
  }) async {
    openedUris.add(uri);
    openedHeaders.add(Map<String, String>.from(headers));
  }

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
    await _play.close();
    await _buf.close();
    await _err.close();
  }
}

class _VideoFakeBackend with HubBackendStub implements LumenBackend {
  final firstVideo = const MediaRefDto(
    sourceId: 'rule34video',
    id: '4700001/contoh-animasi-3d',
    kind: 'video',
    title: 'Contoh Animasi 3D Pertama',
    url: 'https://rule34video.com/video/4700001/contoh-animasi-3d/',
  );

  final secondVideo = const MediaRefDto(
    sourceId: 'rule34video',
    id: '4700010/video-terkait-kedua',
    kind: 'video',
    title: 'Video Terkait Kedua',
    url: 'https://rule34video.com/video/4700010/video-terkait-kedua/',
  );

  @override
  String coreVersion() => 'Lumen Core v0.1.0';
  @override
  Future<void> initCore(String appDir) async {}
  @override
  Future<List<RepoDto>> listRepos() async => const [];
  @override
  Future<RepoDto> addRepo(String url) => throw UnimplementedError();
  @override
  Future<List<AvailableExtensionDto>> listAvailableExtensions() async => const [];

  @override
  Future<List<InstalledExtensionDto>> listInstalledExtensions() async => const [
        InstalledExtensionDto(
          id: 'rule34video',
          name: 'Rule34Video',
          version: '0.1.0',
          kinds: ['video'],
          abiVersion: 1,
          enabled: true,
          settings: {'base_url': 'https://rule34video.com'},
          health: 'healthy',
        ),
      ];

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
  Future<List<HomeSectionDto>> extHome(String extId, int page) async => [
        HomeSectionDto(title: 'Terbaru', items: [firstVideo]),
      ];
  @override
  Future<MediaPageDto> extPopular(String extId, int page) async =>
      MediaPageDto(items: [firstVideo], hasNext: true);
  @override
  Future<MediaPageDto> extLatest(String extId, int page) async =>
      MediaPageDto(items: [firstVideo], hasNext: false);
  @override
  Future<MediaPageDto> extSearch(String extId, String query, int page) async =>
      MediaPageDto(items: [firstVideo], hasNext: false);
  @override
  Future<List<GlobalSearchGroupDto>> searchGlobal(String kind, String query) async =>
      const [];

  @override
  Future<MediaDetailsDto> extDetails(String extId, String mediaId) async {
    final ref = mediaId == secondVideo.id ? secondVideo : firstVideo;
    return MediaDetailsDto(
      reference: ref,
      synopsis: 'Sinopsis untuk ${ref.title}',
      genres: const ['3D', 'Animasi'],
      duration: '1:24',
      uploader: 'StudioDemo',
    );
  }

  @override
  Future<List<EpisodeDto>> extEpisodes(String extId, String mediaId) async => [
        EpisodeDto(id: mediaId, number: 1, title: mediaId),
      ];

  @override
  Future<List<MediaRefDto>> extRelated(String extId, String mediaId) async =>
      mediaId == firstVideo.id ? [secondVideo] : const [];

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
  Future<Map<String, String>> getAllSettings() async => const {
        'theme': 'dark',
        'last_kind': 'video',
      };
  @override
  Future<void> setSetting(String key, String value) async {}
  @override
  Future<String?> cacheCoverImage(String url) async => null;

  @override
  Future<PlaybackResolutionDto> resolvePlayback(
    MediaRefDto media,
    EpisodeDto episode,
  ) async {
    final tag = episode.id.startsWith('4700010') ? '4700010' : '4700001';
    return PlaybackResolutionDto(
      origin: 'online',
      sources: [
        VideoSourceDto(
          url: 'https://rule34video.com/get_file/54/tok/4700000/$tag/${tag}_1080p.mp4/?v-acctoken=ok',
          kind: 'mp4',
          quality: '1080p',
          server: 'Rule34Video',
          headers: {'Referer': media.url},
          subtitles: const [],
        ),
      ],
      resumePositionMs: 0,
      durationMs: 60000,
    );
  }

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
  testWidgets('clicking related video on desktop reloads VideoPageScreen and player',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final backend = _VideoFakeBackend();
    final controller = AppController(backend: backend);
    await controller.bootstrap();

    final openedUris = <String>[];
    final openedHeaders = <Map<String, String>>[];

    await tester.pumpWidget(
      LumenApp(
        controller: controller,
        initialDestination: NavDestination.browse,
        playerEngineFactory: () => _StubPlayerEngine(openedUris, openedHeaders),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Rule34Video'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Contoh Animasi 3D Pertama'));
    await tester.pumpAndSettle();

    expect(find.text('Sinopsis untuk Contoh Animasi 3D Pertama'), findsOneWidget);
    expect(openedUris.last, contains('4700001_1080p.mp4'));
    expect(
      openedHeaders.last['Referer'],
      'https://rule34video.com/video/4700001/contoh-animasi-3d/',
    );

    // Click related video in the desktop right sidebar.
    await tester.tap(find.text('Video Terkait Kedua'));
    await tester.pumpAndSettle();

    expect(find.text('Sinopsis untuk Video Terkait Kedua'), findsOneWidget);
    expect(openedUris.last, contains('4700010_1080p.mp4'));
    expect(
      openedHeaders.last['Referer'],
      'https://rule34video.com/video/4700010/video-terkait-kedua/',
    );
  });
}
