import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/main.dart';
import 'package:lumen_app/player/player_engine.dart';
import 'package:lumen_app/screens/video_page_screen.dart';
import 'package:lumen_app/shell/navigation_model.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';
import 'package:lumen_app/widgets/lumen_icons.dart';

import 'hub_stub_mixin.dart';

class _CountedPlayerEngine implements LumenPlayerEngine {
  _CountedPlayerEngine(this.counts);

  final _PlayerCounts counts;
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
    counts.disposed++;
    await _pos.close();
    await _dur.close();
    await _play.close();
    await _buf.close();
    await _err.close();
  }
}

class _PlayerCounts {
  int created = 0;
  int disposed = 0;
}

class _KeepAliveBackend with HubBackendStub implements LumenBackend {
  final List<String> popularCalls = [];

  List<MediaRefDto> _items(String sourceId, String kind, int page) {
    final start = (page - 1) * 16;
    return List.generate(16, (i) {
      final n = start + i + 1;
      return MediaRefDto(
        sourceId: sourceId,
        id: '$sourceId-$n',
        kind: kind,
        title: '$sourceId Judul $n',
        url: 'https://example.test/$sourceId/$n',
      );
    });
  }

  final relatedVideo = const MediaRefDto(
    sourceId: 'rule34video',
    id: 'rule34video-rel-99',
    kind: 'video',
    title: 'Video Terkait Ekstra',
    url: 'https://example.test/rule34video/rel-99',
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
          settings: {},
          health: 'healthy',
        ),
        InstalledExtensionDto(
          id: 'otakudesu',
          name: 'Otakudesu',
          version: '0.1.0',
          kinds: ['anime'],
          abiVersion: 1,
          enabled: true,
          settings: {},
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
  Future<List<HomeSectionDto>> extHome(String extId, int page) async => const [];

  @override
  Future<MediaPageDto> extPopular(String extId, int page) async {
    popularCalls.add('$extId:$page');
    final kind = extId == 'rule34video' ? 'video' : 'anime';
    return MediaPageDto(
      items: _items(extId, kind, page),
      hasNext: page < 2,
    );
  }

  @override
  Future<MediaPageDto> extLatest(String extId, int page) async =>
      extPopular(extId, page);
  @override
  Future<MediaPageDto> extSearch(String extId, String query, int page) async =>
      const MediaPageDto(items: [], hasNext: false);
  @override
  Future<List<GlobalSearchGroupDto>> searchGlobal(String kind, String query) async =>
      const [];

  @override
  Future<MediaDetailsDto> extDetails(String extId, String mediaId) async {
    final kind = extId == 'rule34video' ? 'video' : 'anime';
    return MediaDetailsDto(
      reference: MediaRefDto(
        sourceId: extId,
        id: mediaId,
        kind: kind,
        title: 'Detail $mediaId',
        url: 'https://example.test/$extId/$mediaId',
      ),
      synopsis: 'Sinopsis $mediaId',
      genres: const ['Demo'],
    );
  }

  @override
  Future<List<EpisodeDto>> extEpisodes(String extId, String mediaId) async => [
        EpisodeDto(id: '$mediaId-ep1', number: 1, title: 'Episode 1'),
      ];
  @override
  Future<List<MediaRefDto>> extRelated(String extId, String mediaId) async =>
      mediaId == relatedVideo.id ? const [] : [relatedVideo];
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
      const LibraryViewDto(items: [], categories: [], hasVirtualFavorites: false);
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
        'theme': 'light',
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
  ) async =>
      const PlaybackResolutionDto(
        origin: 'online',
        sources: [
          VideoSourceDto(
            url: 'https://example.test/video.mp4',
            kind: 'mp4',
            quality: '720p',
            server: 'Demo',
            headers: {},
            subtitles: [],
          ),
        ],
        resumePositionMs: 0,
        durationMs: 60000,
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
      'back from Video and Anime keeps SourceHomeScreen scroll & loaded pages without refresh, and disposes inactive video player',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final backend = _KeepAliveBackend();
    final controller = AppController(backend: backend);
    await controller.bootstrap();
    final counts = _PlayerCounts();

    await tester.pumpWidget(
      LumenApp(
        controller: controller,
        initialDestination: NavDestination.browse,
        playerEngineFactory: () {
          counts.created++;
          return _CountedPlayerEngine(counts);
        },
      ),
    );
    await tester.pumpAndSettle();

    // Verify LumenLogo uses the extracted exe icon PNG asset.
    final logoImage = tester.widget<Image>(
      find.descendant(of: find.byType(LumenLogo), matching: find.byType(Image)),
    );
    expect(
      (logoImage.image as AssetImage).assetName,
      'assets/icons/app_icon.png',
    );

    // 1. Open Rule34Video, scroll to trigger page 2, scroll further down.
    await tester.tap(find.text('Rule34Video'));
    await tester.pumpAndSettle();
    expect(backend.popularCalls, ['rule34video:1']);

    final sc = tester.widget<CustomScrollView>(find.byType(CustomScrollView)).controller!;
    sc.jumpTo(sc.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(backend.popularCalls, ['rule34video:1', 'rule34video:2']);

    final savedOffset = sc.position.maxScrollExtent - 80;
    sc.jumpTo(savedOffset);
    await tester.pumpAndSettle();

    // 2. Open a page-2 video, then open a related video -> Video 1 player must dispose (no bg audio).
    await tester.tap(find.text('rule34video Judul 30'));
    await tester.pumpAndSettle();
    expect(counts.created, 1);
    expect(counts.disposed, 0);

    await tester.tap(find.text('Video Terkait Ekstra'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(find.byType(VideoPageScreen, skipOffstage: false), findsOneWidget);
    expect(counts.created, 2);
    expect(counts.disposed, 1);

    // 3. Back twice -> returns to SourceHomeScreen at the EXACT saved scroll offset without re-fetching!
    await tester.tap(find.byTooltip('Kembali'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Kembali'));
    await tester.pumpAndSettle();

    expect(backend.popularCalls, ['rule34video:1', 'rule34video:2']);
    expect(sc.offset, closeTo(savedOffset, 1.0));
    expect(find.text('rule34video Judul 30'), findsOneWidget);

    // 4. Switch to Anime (Otakudesu), scroll down, open DetailScreen, back -> preserved!
    await tester.tap(find.byTooltip('Kembali'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Anime').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Otakudesu'));
    await tester.pumpAndSettle();

    final animeSc =
        tester.widget<CustomScrollView>(find.byType(CustomScrollView)).controller!;
    animeSc.jumpTo(animeSc.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(
      backend.popularCalls,
      ['rule34video:1', 'rule34video:2', 'otakudesu:1', 'otakudesu:2'],
    );
    final animeSavedOffset = animeSc.position.maxScrollExtent - 60;
    animeSc.jumpTo(animeSavedOffset);
    await tester.pumpAndSettle();

    await tester.tap(find.text('otakudesu Judul 30'));
    await tester.pumpAndSettle();
    expect(find.text('Sinopsis otakudesu-30'), findsOneWidget);

    await tester.tap(find.byTooltip('Kembali'));
    await tester.pumpAndSettle();
    expect(
      backend.popularCalls,
      ['rule34video:1', 'rule34video:2', 'otakudesu:1', 'otakudesu:2'],
    );
    expect(animeSc.offset, closeTo(animeSavedOffset, 1.0));
  });
}
