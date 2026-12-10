import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/player/player_engine.dart';
import 'package:lumen_app/screens/library_screen.dart';
import 'package:lumen_app/screens/settings_screen.dart';
import 'package:lumen_app/screens/video_page_screen.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';
import 'package:lumen_app/theme/lumen_theme.dart';
import 'package:lumen_app/widgets/download_gate.dart';
import 'package:lumen_app/widgets/media_cards.dart';

import 'hub_stub_mixin.dart';

class _TestPlayerEngine implements LumenPlayerEngine {
  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration>.broadcast();
  final _play = StreamController<bool>.broadcast();
  final _buf = StreamController<bool>.broadcast();
  final _err = StreamController<String>.broadcast();
  final List<String> openedUris = [];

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
  Duration get duration => const Duration(minutes: 5);
  @override
  bool get isPlaying => true;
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
    _dur.add(const Duration(minutes: 5));
    _play.add(true);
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
      Container(color: LumenTokens.playerBg);

  @override
  Future<void> dispose() async {
    await _pos.close();
    await _dur.close();
    await _play.close();
    await _buf.close();
    await _err.close();
  }
}

class _UxFakeBackend with HubBackendStub implements LumenBackend {
  final Map<String, String> settings = {
    'theme': 'light',
    'library_view': 'grid',
    'last_kind': 'video',
    'player_auto_next': 'true',
    'player_auto_skip': 'false',
    'player_speed': '1x',
  };

  bool downloaded = false;
  bool blockRemoteDetails = false;
  Completer<MediaDetailsDto>? detailsCompleter;
  List<VideoSourceDto> videoSources = const [];
  String? lastEnqueuedQuality;
  String? lastEnqueuedServer;
  int enqueueCalls = 0;
  List<ContinueWatchingDto> continueItems = const [];
  String effectiveDlDir = r'C:\Users\Test\Videos\Lumen';
  int movedOnRelocate = 3;

  @override
  String coreVersion() => 'Lumen Core v0.1.0';
  @override
  Future<void> initCore(String appDir) async {}
  @override
  Future<List<RepoDto>> listRepos() async => const [];
  @override
  Future<RepoDto> addRepo(String url) async =>
      RepoDto(url: url, name: 'Repo', publicKey: 'k');
  @override
  Future<List<AvailableExtensionDto>> listAvailableExtensions() async =>
      const [];
  @override
  Future<List<InstalledExtensionDto>> listInstalledExtensions() async => const [
        InstalledExtensionDto(
          id: 'rule34video',
          name: 'Rule34Video',
          version: '0.2.1',
          kinds: ['video'],
          abiVersion: 1,
          enabled: true,
          repoUrl: 'local',
          settings: {},
          health: 'healthy',
        ),
      ];
  @override
  Future<InstalledExtensionDto> installExtension(String extId) async =>
      (await listInstalledExtensions()).first;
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
  Future<MediaDetailsDto> extDetails(String extId, String mediaId) async {
    if (blockRemoteDetails && detailsCompleter != null) {
      return detailsCompleter!.future;
    }
    throw Exception('Offline');
  }

  @override
  Future<List<EpisodeDto>> extEpisodes(String extId, String mediaId) async =>
      const [];
  @override
  Future<List<MediaRefDto>> extRelated(String extId, String mediaId) async =>
      const [];
  @override
  Future<List<ScheduleDayDto>> extSchedule(String extId) async => const [];

  @override
  Future<List<VideoSourceDto>> extVideos(
    String extId,
    String episodeId,
  ) async =>
      videoSources;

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
      continueItems;
  @override
  Future<List<HistoryEntryDto>> getLocalHistory(String kind, int page) async =>
      const [];
  @override
  Future<Map<String, String>> getAllSettings() async => Map.of(settings);
  @override
  Future<void> setSetting(String key, String value) async {
    settings[key] = value;
  }

  @override
  Future<String?> cacheCoverImage(String url) async => null;

  @override
  Future<PlaybackResolutionDto> resolvePlayback(
    MediaRefDto media,
    EpisodeDto episode,
  ) async =>
      const PlaybackResolutionDto(
        origin: 'local',
        sources: [
          VideoSourceDto(
            url: r'C:\Users\Test\Videos\Lumen\video\rule34video\Demo\video.mp4',
            kind: 'mp4',
            quality: '720p',
            server: 'Offline lokal',
            headers: {},
            subtitles: [],
          ),
        ],
        resumePositionMs: 0,
        durationMs: 300000,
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
  }) async {
    enqueueCalls++;
    lastEnqueuedQuality = quality;
    lastEnqueuedServer = server;
    return DownloadItemDto(
      id: enqueueCalls,
      media: media,
      episodeId: episode.id,
      episodeNumber: episode.number,
      episodeTitle: episode.title,
      location: 'pc',
      state: 'queued',
      quality: quality,
      server: server,
      bytesDone: 0,
      createdAt: 1000,
    );
  }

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
      downloaded;
  @override
  Future<int> runAutoDeleteNow() async => 0;

  @override
  Future<String> getEffectiveDownloadDir() async => effectiveDlDir;

  @override
  Future<RelocateDownloadsDto> changeDownloadDir(String newDir) async {
    settings['dl_dir'] = newDir;
    effectiveDlDir = newDir.isEmpty ? r'C:\Users\Test\Videos\Lumen' : newDir;
    return RelocateDownloadsDto(
      movedCount: movedOnRelocate,
      failedCount: 0,
      skippedActive: 0,
      newDir: effectiveDlDir,
    );
  }
}

void main() {
  testWidgets(
    'downloaded VideoPageScreen mounts player immediately without blocking on network metadata',
    (tester) async {
      final backend = _UxFakeBackend()
        ..downloaded = true
        ..blockRemoteDetails = true
        ..detailsCompleter = Completer<MediaDetailsDto>();
      final controller = AppController(backend: backend);
      await controller.bootstrap();
      final engine = _TestPlayerEngine();

      const media = MediaRefDto(
        sourceId: 'rule34video',
        id: '12345',
        kind: 'video',
        title: 'Demo Video Offline',
        url: 'https://rule34video.com/video/12345/demo/',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: LumenTheme.light(),
          home: Scaffold(
            body: VideoPageScreen(
              controller: controller,
              media: media,
              engineFactory: () => engine,
              onBack: () {},
              onOpenVideo: (_) {},
              onMoveToPip: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Even though `extDetails` never completed, the local MP4 is already open!
      expect(
        engine.openedUris,
        contains(
          r'C:\Users\Test\Videos\Lumen\video\rule34video\Demo\video.mp4',
        ),
      );
      expect(find.text('Tersedia offline'), findsOneWidget);
      expect(find.text('Demo Video Offline'), findsAtLeastNWidgets(1));
    },
  );

  testWidgets(
    'startGatedDownload shows resolution picker and queues selected quality',
    (tester) async {
      final backend = _UxFakeBackend()
        ..videoSources = const [
          VideoSourceDto(
            url: 'https://cdn.test/v_480.mp4',
            kind: 'mp4',
            quality: '480p',
            server: 'Rule34Video',
            headers: {},
            subtitles: [],
          ),
          VideoSourceDto(
            url: 'https://cdn.test/v_1080.mp4',
            kind: 'mp4',
            quality: '1080p',
            server: 'Rule34Video',
            headers: {},
            subtitles: [],
          ),
          VideoSourceDto(
            url: 'https://cdn.test/v_720.mp4',
            kind: 'mp4',
            quality: '720p',
            server: 'Rule34Video',
            headers: {},
            subtitles: [],
          ),
        ];
      final controller = AppController(backend: backend);
      await controller.bootstrap();

      const media = MediaRefDto(
        sourceId: 'rule34video',
        id: '999',
        kind: 'video',
        title: 'Clip Multi Resolusi',
        url: 'https://rule34video.com/video/999/',
      );
      const ep = EpisodeDto(id: '999', number: 1, title: 'Clip Multi Resolusi');

      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: LumenTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () async {
                    result = await startGatedDownload(
                      context: ctx,
                      controller: controller,
                      media: media,
                      episode: ep,
                    );
                  },
                  child: const Text('Unduh'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Unduh'));
      await tester.pumpAndSettle();

      expect(find.text('Pilih resolusi download'), findsOneWidget);
      expect(find.text('1080p'), findsOneWidget);
      expect(find.text('720p'), findsOneWidget);
      expect(find.text('480p'), findsOneWidget);

      await tester.tap(find.text('720p'));
      await tester.pumpAndSettle();

      expect(result, isTrue);
      expect(backend.enqueueCalls, 1);
      expect(backend.lastEnqueuedQuality, '720p');
      expect(backend.lastEnqueuedServer, 'Rule34Video');
      expect(find.text('Masuk ke antrean download (720p)'), findsOneWidget);
    },
  );

  testWidgets(
    'Continue Watching strip scrolls horizontally on normal vertical mouse wheel',
    (tester) async {
      final backend = _UxFakeBackend()
        ..continueItems = List.generate(
          8,
          (i) => ContinueWatchingDto(
            media: MediaRefDto(
              sourceId: 'rule34video',
              id: 'vid-$i',
              kind: 'video',
              title: 'Lanjutkan Video $i',
              url: 'https://rule34video.com/video/$i/',
            ),
            episodeId: 'vid-$i',
            episodeNumber: 1,
            positionMs: 30000,
            durationMs: 120000,
            progressPercent: 25,
            updatedAt: 1000 + i,
          ),
        );
      final controller = AppController(backend: backend);
      await controller.bootstrap();

      tester.view.physicalSize = const Size(900, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          theme: LumenTheme.light(),
          home: Scaffold(
            body: LibraryScreen(
              controller: controller,
              onOpenMedia: (_) {},
              onOpenBrowse: () {},
              onOpenSearch: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final listFinder = find.byKey(const ValueKey('continue_watching_list'));
      expect(listFinder, findsOneWidget);
      final listView = tester.widget<ListView>(listFinder);
      final scrollCtrl = listView.controller!;
      expect(scrollCtrl.offset, 0.0);

      final center = tester.getCenter(listFinder);
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(center));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 180)));
      await tester.pump();

      expect(scrollCtrl.offset, greaterThan(0.0));
      final afterRight = scrollCtrl.offset;

      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -100)));
      await tester.pump();
      expect(scrollCtrl.offset, lessThan(afterRight));
    },
  );

  testWidgets(
    'changing download folder calls changeDownloadDir and reports moved count',
    (tester) async {
      final backend = _UxFakeBackend()..movedOnRelocate = 3;
      final controller = AppController(backend: backend);
      await controller.bootstrap();

      await tester.pumpWidget(
        MaterialApp(
          theme: LumenTheme.light(),
          home: Scaffold(
            body: SettingsScreen(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final dlFolderBtn =
          find.byKey(const ValueKey('setting_download_folder_btn'));
      await tester.scrollUntilVisible(
        dlFolderBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(dlFolderBtn);
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), r'E:\Media\Lumen');
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();

      expect(backend.settings['dl_dir'], r'E:\Media\Lumen');
      expect(
        find.text('Folder download diperbarui · 3 unduhan dipindahkan'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'video duration badge appears on video cards and list tiles only, not anime/film',
    (tester) async {
      const videoRef = MediaRefDto(
        sourceId: 'pornhub',
        id: 'ph-1',
        kind: 'video',
        title: 'Demo Clip',
        url: 'https://www.pornhub.com/view_video.php?viewkey=ph-1',
        duration: '12:34',
      );
      const animeRef = MediaRefDto(
        sourceId: 'otakudesu',
        id: 'an-1',
        kind: 'anime',
        title: 'Demo Anime',
        url: 'https://otakudesu.blog/anime/an-1/',
        duration: '24:00',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: LumenTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  SizedBox(
                    width: 240,
                    child: MediaPosterCard(media: videoRef, onTap: () {}),
                  ),
                  SizedBox(
                    width: 180,
                    child: MediaPosterCard(media: animeRef, onTap: () {}),
                  ),
                  MediaListTile(media: videoRef, onTap: () {}),
                  MediaListTile(media: animeRef, onTap: () {}),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Rendered on both MediaPosterCard and MediaListTile for kind == 'video',
      // and never rendered for kind == 'anime'.
      expect(find.byType(VideoDurationBadge), findsNWidgets(2));
      expect(find.text('12:34'), findsNWidgets(2));
      expect(find.text('24:00'), findsNothing);
    },
  );
}
