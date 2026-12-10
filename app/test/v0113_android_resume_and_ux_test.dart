import 'dart:async';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/player/player_controller.dart';
import 'package:lumen_app/player/player_engine.dart';
import 'package:lumen_app/player/player_screen.dart';
import 'package:lumen_app/screens/library_screen.dart';
import 'package:lumen_app/screens/search_screen.dart';
import 'package:lumen_app/screens/source_home_screen.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';
import 'package:lumen_app/theme/lumen_theme.dart';
import 'package:lumen_app/widgets/bulk_library_actions.dart';

import 'hub_stub_mixin.dart';

class _SnapBackFakeEngine implements LumenPlayerEngine {
  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration>.broadcast();
  final _play = StreamController<bool>.broadcast();
  final _buf = StreamController<bool>.broadcast();
  final _err = StreamController<String>.broadcast();

  final List<Duration> seekCalls = [];
  Duration _curPos = Duration.zero;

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
  Duration get position => _curPos;
  @override
  Duration get duration => const Duration(minutes: 10);
  @override
  bool get isPlaying => true;
  @override
  double get volume => 100;

  void emitPosition(Duration d) {
    _curPos = d;
    _pos.add(d);
  }

  @override
  Future<void> open(
    String uri, {
    Map<String, String> headers = const {},
    Duration? startAt,
    String? httpProxy,
  }) async {
    _dur.add(const Duration(minutes: 10));
    _play.add(true);
    if (startAt != null) {
      emitPosition(startAt);
    } else {
      emitPosition(Duration.zero);
    }
  }

  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seek(Duration position) async {
    seekCalls.add(position);
  }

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
      const SizedBox.shrink();

  @override
  Future<void> dispose() async {
    await _pos.close();
    await _dur.close();
    await _play.close();
    await _buf.close();
    await _err.close();
  }
}

class _V0113TestBackend with HubBackendStub implements LumenBackend {
  final List<int> savedPositionsMs = [];
  int resumeMs = 120000;
  final List<LibraryItemDto> libraryItems = [];
  final List<MediaRefDto> sourceItems = [];

  @override
  String coreVersion() => 'lumen-core 0.1.13';
  @override
  Future<void> initCore(String appDir) async {}
  @override
  Future<List<RepoDto>> listRepos() async => const [];
  @override
  Future<RepoDto> addRepo(String url) async =>
      throw UnimplementedError('unused');
  @override
  Future<List<AvailableExtensionDto>> listAvailableExtensions() async =>
      const [];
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
  Future<InstalledExtensionDto> installExtension(String extId) async =>
      throw UnimplementedError('unused');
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
      MediaPageDto(items: sourceItems, hasNext: false);
  @override
  Future<MediaPageDto> extLatest(String extId, int page) async =>
      MediaPageDto(items: sourceItems, hasNext: false);
  @override
  Future<MediaPageDto> extSearch(String extId, String query, int page) async =>
      MediaPageDto(items: sourceItems, hasNext: false);
  @override
  Future<List<GlobalSearchGroupDto>> searchGlobal(
    String kind,
    String query,
  ) async =>
      [
        GlobalSearchGroupDto(
          sourceId: 'rule34video',
          sourceName: 'Rule34Video',
          items: sourceItems,
          hasNext: false,
        ),
      ];
  @override
  Future<MediaDetailsDto> extDetails(String extId, String mediaId) async =>
      throw UnimplementedError('unused');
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
      LibraryViewDto(
        items: libraryItems,
        categories: const [],
        hasVirtualFavorites: false,
      );
  @override
  Future<List<CategoryDto>> listCategories(String kind) async => const [];
  @override
  Future<CategoryDto> createCategory(String kind, String name) async =>
      throw UnimplementedError('unused');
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
        'library_view': 'grid',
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
      PlaybackResolutionDto(
        origin: 'online',
        sources: const [
          VideoSourceDto(
            url: 'https://cdn.example/video.mp4',
            kind: 'mp4',
            quality: '1080p',
            server: 'CDN',
            headers: {},
            subtitles: [],
          ),
        ],
        resumePositionMs: resumeMs,
        durationMs: 600000,
      );
  @override
  Future<void> saveProgress(
    MediaRefDto media,
    EpisodeDto episode,
    int positionMs,
    int durationMs,
  ) async {
    savedPositionsMs.add(positionMs);
  }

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
  }) async =>
      throw UnimplementedError('unused');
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

void main() {
  test(
    'Android snap-back guard recovers unexpected 00:00 reset without overwriting DB progress, while respecting manual seekTo(0)',
    () async {
      final backend = _V0113TestBackend();
      final appController = AppController(backend: backend);
      final fakeEngine = _SnapBackFakeEngine();
      const media = MediaRefDto(
        sourceId: 'rule34video',
        id: 'vid-42',
        kind: 'video',
        title: 'Sample Video',
        url: 'https://rule34video.test/vid-42',
      );
      const ep = EpisodeDto(id: 'vid-42', number: 1, title: 'Sample Video');

      final controller = LumenPlayerController(
        appController: appController,
        media: media,
        episodes: const [ep],
        initialEpisodeIndex: 0,
        engineFactory: () => fakeEngine,
        enableSnapBackGuard: true,
      );
      addTearDown(() async {
        await controller.close();
        controller.dispose();
      });

      await controller.loadCurrentEpisode();
      // Landed at 02:00 and played to 02:02.
      fakeEngine.emitPosition(const Duration(seconds: 120));
      fakeEngine.emitPosition(const Duration(seconds: 122));
      await Future<void>.delayed(Duration.zero);
      expect(controller.position, const Duration(seconds: 122));

      // Unexpected Android surface re-attach resets engine position to 00:00.
      fakeEngine.emitPosition(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      // Guard holds UI at 02:02 and triggers recovery seek back to 02:02.
      expect(controller.position, const Duration(seconds: 122));
      expect(fakeEngine.seekCalls, contains(const Duration(seconds: 122)));

      // Saving progress while recovery seek is in-flight must NOT write 0!
      await controller.saveProgressNow();
      expect(backend.savedPositionsMs, isEmpty);

      // Recovery seek lands at 02:02 -> progress saves cleanly at 122_000 ms.
      fakeEngine.emitPosition(const Duration(seconds: 122));
      await Future<void>.delayed(Duration.zero);
      await controller.saveProgressNow();
      expect(backend.savedPositionsMs, [122000]);

      // Explicit manual seek to 00:00 by the user MUST be respected!
      final seeksBeforeManual = fakeEngine.seekCalls.length;
      await controller.seekTo(Duration.zero);
      fakeEngine.emitPosition(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(controller.position, Duration.zero);
      expect(fakeEngine.seekCalls.length, seeksBeforeManual + 1);
    },
  );

  test(
    'Anime & Film always resolve to landscape immediately without waiting for videoSize; Video uses videoSize',
    () {
      expect(
        androidOrientationModeForVideo(
          autoRotateEnabled: true,
          videoSize: null,
          mediaKind: 'anime',
        ),
        'sensorLandscape',
      );
      expect(
        androidOrientationModeForVideo(
          autoRotateEnabled: false,
          videoSize: null,
          mediaKind: 'anime',
        ),
        'landscape',
      );
      expect(
        androidOrientationModeForVideo(
          autoRotateEnabled: true,
          videoSize: null,
          mediaKind: 'film',
        ),
        'sensorLandscape',
      );
      expect(
        androidOrientationModeForVideo(
          autoRotateEnabled: false,
          videoSize: null,
          mediaKind: 'film',
        ),
        'landscape',
      );
      // Video still waits for dimensions and supports portrait videos.
      expect(
        androidOrientationModeForVideo(
          autoRotateEnabled: true,
          videoSize: null,
          mediaKind: 'video',
        ),
        'unspecified',
      );
      expect(
        androidOrientationModeForVideo(
          autoRotateEnabled: true,
          videoSize: const Size(720, 1280),
          mediaKind: 'video',
        ),
        'sensorPortrait',
      );
      expect(
        androidOrientationModeForVideo(
          autoRotateEnabled: true,
          videoSize: const Size(1920, 1080),
          mediaKind: 'video',
        ),
        'sensorLandscape',
      );
    },
  );

  testWidgets(
    'Mobile (375px) auto-exits multi-select when last item is unselected on Library, SourceHome, and Search; Desktop (1280px) stays in selection mode',
    (tester) async {
      final backend = _V0113TestBackend();
      const itemA = MediaRefDto(
        sourceId: 'rule34video',
        id: 'v-1',
        kind: 'video',
        title: 'Clip Alpha',
        url: 'https://rule34video.test/v-1',
      );
      const itemB = MediaRefDto(
        sourceId: 'rule34video',
        id: 'v-2',
        kind: 'video',
        title: 'Clip Beta',
        url: 'https://rule34video.test/v-2',
      );
      backend.sourceItems.addAll(const [itemA, itemB]);
      backend.libraryItems.addAll([
        LibraryItemDto(
          mediaId: 1,
          media: itemA,
          addedAt: 1000,
          categoryIds: Int64List(0),
          downloadedCount: 0,
        ),
        LibraryItemDto(
          mediaId: 2,
          media: itemB,
          addedAt: 2000,
          categoryIds: Int64List(0),
          downloadedCount: 0,
        ),
      ]);

      final controller = AppController(backend: backend);
      await controller.bootstrap();
      const source = InstalledExtensionDto(
        id: 'rule34video',
        name: 'Rule34Video',
        version: '0.1.0',
        kinds: ['video'],
        abiVersion: 1,
        enabled: true,
        settings: {},
        health: 'healthy',
      );

      // 1. Mobile 375px — LibraryScreen
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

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

      await tester.longPress(find.text('Clip Alpha'));
      await tester.pumpAndSettle();
      expect(find.byType(SelectionActionBar), findsOneWidget);

      // Unselect the only selected item -> mobile automatically exits multi-select!
      await tester.tap(find.text('Clip Alpha'));
      await tester.pumpAndSettle();
      expect(find.byType(SelectionActionBar), findsNothing);

      // Select all then unselect all -> mobile also exits multi-select!
      await tester.longPress(find.text('Clip Alpha'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pilih semua'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Batal semua'));
      await tester.pumpAndSettle();
      expect(find.byType(SelectionActionBar), findsNothing);

      // 2. Mobile 375px — SourceHomeScreen
      await tester.pumpWidget(
        MaterialApp(
          theme: LumenTheme.light(),
          home: Scaffold(
            body: SourceHomeScreen(
              controller: controller,
              source: source,
              onBack: () {},
              onOpenMedia: (_) {},
              onSearchInSource: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.longPress(find.text('Clip Alpha').first);
      await tester.pumpAndSettle();
      expect(find.byType(SelectionActionBar), findsOneWidget);

      await tester.tap(find.text('Clip Alpha').first);
      await tester.pumpAndSettle();
      expect(find.byType(SelectionActionBar), findsNothing);

      // 3. Mobile 375px — SearchScreen
      await tester.pumpWidget(
        MaterialApp(
          theme: LumenTheme.light(),
          home: Scaffold(
            body: SearchScreen(
              controller: controller,
              initialQuery: 'clip',
              sourceFilter: source,
              onBack: () {},
              onOpenMedia: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.longPress(find.text('Clip Alpha').first);
      await tester.pumpAndSettle();
      expect(find.byType(SelectionActionBar), findsOneWidget);

      await tester.tap(find.text('Clip Alpha').first);
      await tester.pumpAndSettle();
      expect(find.byType(SelectionActionBar), findsNothing);

      // 4. Desktop 1280px — LibraryScreen stays in selection mode when empty!
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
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

      await tester.tap(find.byKey(const ValueKey('library_select_mode_btn')));
      await tester.pumpAndSettle();
      expect(find.byType(SelectionActionBar), findsOneWidget);

      await tester.tap(find.text('Clip Alpha'));
      await tester.pumpAndSettle();
      expect(find.text('1 dipilih'), findsOneWidget);

      await tester.tap(find.text('Clip Alpha'));
      await tester.pumpAndSettle();
      // Desktop does NOT auto-exit multi-select when 0 selected!
      expect(find.byType(SelectionActionBar), findsOneWidget);
      expect(find.text('0 dipilih'), findsOneWidget);
    },
  );
}
