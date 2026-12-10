import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/player/player_controller.dart';
import 'package:lumen_app/player/player_engine.dart';
import 'package:lumen_app/player/player_overlay.dart';
import 'package:lumen_app/player/player_screen.dart';
import 'package:lumen_app/screens/detail_screen.dart';
import 'package:lumen_app/screens/extensions_screen.dart';
import 'package:lumen_app/screens/library_screen.dart';
import 'package:lumen_app/screens/settings_screen.dart';
import 'package:lumen_app/screens/source_home_screen.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';
import 'package:lumen_app/theme/lumen_theme.dart';
import 'package:lumen_app/widgets/category_picker_sheet.dart';

import 'hub_stub_mixin.dart';

class _LoopableFakeEngine implements LumenPlayerEngine, LoopablePlayerEngine {
  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration>.broadcast();
  final _play = StreamController<bool>.broadcast();
  final _buf = StreamController<bool>.broadcast();
  final _err = StreamController<String>.broadcast();

  final List<Duration?> openedStartAt = [];
  final List<String> openedUris = [];
  final List<bool> loopCalls = [];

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
  Duration get duration => const Duration(minutes: 10);
  @override
  bool get isPlaying => true;
  @override
  double get volume => 100;

  void emitPosition(Duration d) => _pos.add(d);

  @override
  Future<void> open(
    String uri, {
    Map<String, String> headers = const {},
    Duration? startAt,
    String? httpProxy,
  }) async {
    openedUris.add(uri);
    openedStartAt.add(startAt);
    _dur.add(const Duration(minutes: 10));
    // Simulate libmpv emitting 00:00 before deferred seek settles.
    _pos.add(Duration.zero);
    _play.add(true);
  }

  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seek(Duration position) async {
    _pos.add(position);
  }

  @override
  Future<void> setRate(double rate) async {}
  @override
  Future<void> setVolume(double volume0To100) async {}
  @override
  Future<void> setSubtitle(SubtitleDto? subtitle) async {}
  @override
  Future<void> setLoop(bool loop) async {
    loopCalls.add(loop);
  }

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

class _V017FakeBackend with HubBackendStub implements LumenBackend {
  final Map<String, String> settings = {
    'theme': 'light',
    'library_view': 'grid',
    'last_kind': 'anime',
    'player_auto_next': 'true',
    'player_auto_skip': 'false',
    'player_auto_rotate': 'true',
    'player_default_quality': '720p',
    'player_speed': '1x',
  };

  List<String> libraryKeys = const ['otakudesu:a-saved'];
  Completer<List<AvailableExtensionDto>>? availableCompleter;
  bool failExtDetails = false;
  CachedMediaBundleDto cachedBundle = const CachedMediaBundleDto(
    details: null,
    episodes: [],
    inLibrary: false,
  );
  List<LibraryDuplicateMatchDto> duplicateMatches = const [];
  final List<String> addedMediaIds = [];
  final List<int> savedPositionsMs = [];

  @override
  String coreVersion() => 'Lumen Core v0.1.7';
  @override
  Future<void> initCore(String appDir) async {}
  @override
  Future<List<RepoDto>> listRepos() async => const [];
  @override
  Future<RepoDto> addRepo(String url) => throw UnimplementedError();

  @override
  Future<List<AvailableExtensionDto>> listAvailableExtensions() async {
    final c = availableCompleter;
    if (c != null) return c.future;
    return const [];
  }

  @override
  Future<List<InstalledExtensionDto>> listInstalledExtensions() async => const [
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
  Future<void> setExtensionSetting(String extId, String k, String v) async {}
  @override
  Future<List<HomeSectionDto>> extHome(String extId, int page) async =>
      const [];

  @override
  Future<MediaPageDto> extPopular(String extId, int page) async =>
      const MediaPageDto(
        items: [
          MediaRefDto(
            sourceId: 'otakudesu',
            id: 'a-saved',
            kind: 'anime',
            title: 'Anime Sudah Di Library',
            url: 'https://example.test/a-saved',
          ),
          MediaRefDto(
            sourceId: 'otakudesu',
            id: 'a-new',
            kind: 'anime',
            title: 'Anime Belum Disimpan',
            url: 'https://example.test/a-new',
          ),
        ],
        hasNext: false,
      );

  @override
  Future<MediaPageDto> extLatest(String extId, int page) =>
      extPopular(extId, page);
  @override
  Future<MediaPageDto> extSearch(String extId, String q, int page) =>
      extPopular(extId, page);
  @override
  Future<List<GlobalSearchGroupDto>> searchGlobal(String k, String q) async =>
      const [];

  @override
  Future<MediaDetailsDto> extDetails(String extId, String mediaId) async {
    if (failExtDetails) throw Exception('OFFLINE: tidak ada internet');
    return MediaDetailsDto(
      reference: MediaRefDto(
        sourceId: extId,
        id: mediaId,
        kind: 'anime',
        title: 'Online Detail',
        url: 'https://example.test/$mediaId',
      ),
      genres: const ['Action'],
    );
  }

  @override
  Future<List<EpisodeDto>> extEpisodes(String extId, String mediaId) async {
    if (failExtDetails) throw Exception('OFFLINE');
    return const [];
  }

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
        items: const [],
        categories: [
          for (var i = 1; i <= 10; i++)
            CategoryDto(
              id: i,
              kind: kind,
              name: 'Kategori Panjang $i',
              sortOrder: i,
            ),
        ],
        hasVirtualFavorites: false,
      );

  @override
  Future<List<CategoryDto>> listCategories(String kind) async => const [];
  @override
  Future<CategoryDto> createCategory(String kind, String name) async =>
      CategoryDto(id: 99, kind: kind, name: name, sortOrder: 0);
  @override
  Future<void> renameCategory(int categoryId, String newName) async {}
  @override
  Future<void> deleteCategory(int categoryId) async {}

  @override
  Future<int> addToLibrary(MediaRefDto media, List<int> categoryIds) async {
    addedMediaIds.add('${media.sourceId}:${media.id}');
    return 1;
  }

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
      libraryKeys.contains('$sourceId:$remoteId') ? const [] : null;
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
  Future<List<String>> listLibraryKeys() async => libraryKeys;
  @override
  Future<CachedMediaBundleDto> getCachedMediaBundle(
    String sourceId,
    String remoteId,
  ) async =>
      cachedBundle;
  @override
  Future<List<LibraryDuplicateMatchDto>> findLibraryDuplicates(
    MediaRefDto media, {
    List<String> extraTitles = const [],
    String? synopsis,
  }) async =>
      duplicateMatches;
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
        origin: 'online',
        sources: [
          VideoSourceDto(
            url: 'https://cdn.test/1080.mp4',
            kind: 'mp4',
            quality: '1080p',
            server: 'S1',
            headers: {},
            subtitles: [],
          ),
          VideoSourceDto(
            url: 'https://cdn.test/720.mp4',
            kind: 'mp4',
            quality: '720p',
            server: 'S1',
            headers: {},
            subtitles: [],
          ),
          VideoSourceDto(
            url: 'https://cdn.test/480.mp4',
            kind: 'mp4',
            quality: '480p',
            server: 'S1',
            headers: {},
            subtitles: [],
          ),
        ],
        resumePositionMs: 65000,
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

void main() {
  test('pickDefaultSourceIndex and androidOrientationModeForVideo behave accurately',
      () {
    const sources = [
      VideoSourceDto(
        url: 'u1',
        kind: 'mp4',
        quality: '480p',
        server: 's',
        headers: {},
        subtitles: [],
      ),
      VideoSourceDto(
        url: 'u2',
        kind: 'mp4',
        quality: '1080p',
        server: 's',
        headers: {},
        subtitles: [],
      ),
      VideoSourceDto(
        url: 'u3',
        kind: 'mp4',
        quality: '720p',
        server: 's',
        headers: {},
        subtitles: [],
      ),
    ];
    expect(pickDefaultSourceIndex(sources, 'highest'), 1);
    expect(pickDefaultSourceIndex(sources, '720p'), 2);
    expect(pickDefaultSourceIndex(sources, '360p'), 0); // lowest fallback

    expect(
      androidOrientationModeForVideo(
        autoRotateEnabled: true,
        videoSize: const Size(1920, 1080),
      ),
      'sensorLandscape',
    );
    expect(
      androidOrientationModeForVideo(
        autoRotateEnabled: true,
        videoSize: const Size(1080, 1920),
      ),
      'sensorPortrait',
    );
    expect(
      androidOrientationModeForVideo(
        autoRotateEnabled: false,
        videoSize: const Size(1920, 1080),
      ),
      'unspecified',
    );
  });

  testWidgets(
      'Player preserves position on resume & resolution switch, applies default quality, and toggles loop left of quality button',
      (tester) async {
    final backend = _V017FakeBackend();
    final appCtrl = AppController(backend: backend);
    await appCtrl.bootstrap();

    final engine = _LoopableFakeEngine();
    final playerCtrl = LumenPlayerController(
      appController: appCtrl,
      media: const MediaRefDto(
        sourceId: 'rule34video',
        id: 'v1',
        kind: 'video',
        title: 'Test Video',
        url: 'https://example.test/v1',
      ),
      episodes: const [EpisodeDto(id: 'v1', number: 1)],
      initialEpisodeIndex: 0,
      engineFactory: () => engine,
    );

    await playerCtrl.loadCurrentEpisode();
    await tester.pump();

    // Default quality 720p picked automatically (index 1) and resume position 01:05 retained
    // despite libmpv's initial 00:00 tick before deferred seek settles.
    expect(playerCtrl.selectedSourceIndex, 1);
    expect(engine.openedUris.last, 'https://cdn.test/720.mp4');
    expect(engine.openedStartAt.last, const Duration(seconds: 65));
    expect(playerCtrl.position, const Duration(seconds: 65));

    // Transient 00:01 tick does not overwrite progress to 00:01.
    engine.emitPosition(const Duration(seconds: 1));
    await tester.pump();
    await playerCtrl.saveProgressNow();
    expect(backend.savedPositionsMs, isEmpty);

    // Once seek lands at 01:05, switch resolution to 1080p -> passes 01:05 as startAt.
    engine.emitPosition(const Duration(seconds: 65));
    await tester.pump();
    await playerCtrl.switchSource(0);
    await tester.pump();
    expect(engine.openedUris.last, 'https://cdn.test/1080.mp4');
    expect(engine.openedStartAt.last, const Duration(seconds: 65));

    // Render overlay and verify Loop button sits directly to the left of Kualitas dan server.
    await tester.pumpWidget(
      MaterialApp(
        theme: LumenTheme.light(),
        home: Scaffold(
          body: SizedBox(
            width: 343,
            height: 193,
            child: LumenPlayerOverlay(
              controller: playerCtrl,
              compact: true,
              onToggleFullscreen: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final loopBtn = find.byTooltip('Ulangi pemutaran: Nonaktif');
    final qualityBtn = find.byTooltip('Kualitas dan server');
    expect(loopBtn, findsOneWidget);
    expect(qualityBtn, findsOneWidget);
    expect(tester.getCenter(loopBtn).dx, lessThan(tester.getCenter(qualityBtn).dx));

    await tester.tap(loopBtn);
    await tester.pump();
    expect(playerCtrl.isLooping, isTrue);
    expect(engine.loopCalls.last, isTrue);
    expect(find.byTooltip('Ulangi pemutaran: Aktif'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    playerCtrl.dispose();
  });

  testWidgets('Library category strip preserves horizontal scroll offset when tapping last chip',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final backend = _V017FakeBackend();
    final ctrl = AppController(backend: backend);
    await ctrl.bootstrap();

    await tester.pumpWidget(
      MaterialApp(
        theme: LumenTheme.light(),
        home: Scaffold(
          body: LibraryScreen(
            controller: ctrl,
            onOpenMedia: (_) {},
            onOpenBrowse: () {},
            onOpenSearch: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final stripFinder = find.byKey(const PageStorageKey('library_category_strip'));
    final scroller = tester.widget<SingleChildScrollView>(stripFinder).controller!;
    scroller.jumpTo(scroller.position.maxScrollExtent);
    await tester.pumpAndSettle();
    final beforeOffset = scroller.offset;
    expect(beforeOffset, greaterThan(100));

    await tester.tap(find.text('Kategori Panjang 10'));
    await tester.pumpAndSettle();
    expect(scroller.offset, closeTo(beforeOffset, 1.0));
  });

  testWidgets('ExtensionsScreen renders installed list immediately while remote catalog loads',
      (tester) async {
    final backend = _V017FakeBackend();
    final pending = Completer<List<AvailableExtensionDto>>();
    backend.availableCompleter = pending;
    final ctrl = AppController(backend: backend);
    await ctrl.bootstrap();

    await tester.pumpWidget(
      MaterialApp(
        theme: LumenTheme.light(),
        home: Scaffold(body: ExtensionsScreen(controller: ctrl)),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Otakudesu'), findsOneWidget);
    expect(find.text('Memeriksa pembaruan ekstensi...'), findsOneWidget);

    pending.complete(const []);
    await tester.pumpAndSettle();
    expect(find.text('Memeriksa pembaruan ekstensi...'), findsNothing);
  });

  testWidgets('DetailScreen opens saved Library metadata offline without loading error',
      (tester) async {
    final backend = _V017FakeBackend();
    backend.failExtDetails = true;
    backend.cachedBundle = const CachedMediaBundleDto(
      inLibrary: true,
      details: MediaDetailsDto(
        reference: MediaRefDto(
          sourceId: 'otakudesu',
          id: 'a-saved',
          kind: 'anime',
          title: 'Frieren Offline',
          url: 'https://example.test/frieren',
        ),
        synopsis: 'Sinopsis tersimpan otomatis untuk mode offline.',
        genres: ['Fantasy'],
        year: 2023,
      ),
      episodes: [EpisodeDto(id: 'ep-1', number: 1, title: 'Perjalanan Awal')],
    );
    final ctrl = AppController(backend: backend);
    await ctrl.bootstrap();

    await tester.pumpWidget(
      MaterialApp(
        theme: LumenTheme.light(),
        home: Scaffold(
          body: DetailScreen(
            controller: ctrl,
            media: backend.cachedBundle.details!.reference,
            onBack: () {},
            onPlay: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Frieren Offline'), findsOneWidget);
    expect(
      find.text('Sinopsis tersimpan otomatis untuk mode offline.'),
      findsOneWidget,
    );
    expect(find.text('Gagal memuat data'), findsNothing);
  });

  testWidgets('SourceHomeScreen marks items already in Library with Di Library badge',
      (tester) async {
    final backend = _V017FakeBackend();
    final ctrl = AppController(backend: backend);
    await ctrl.bootstrap();

    await tester.pumpWidget(
      MaterialApp(
        theme: LumenTheme.light(),
        home: Scaffold(
          body: SourceHomeScreen(
            controller: ctrl,
            source: (await backend.listInstalledExtensions()).first,
            onBack: () {},
            onOpenMedia: (_) {},
            onSearchInSource: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Di Library'), findsAtLeastNWidgets(1));
    expect(find.text('Anime Belum Disimpan'), findsOneWidget);
  });

  testWidgets('Smart duplicate verification supports compare dialog and proceed/cancel',
      (tester) async {
    final backend = _V017FakeBackend();
    backend.duplicateMatches = const [
      LibraryDuplicateMatchDto(
        media: MediaRefDto(
          sourceId: 'otakudesu',
          id: 'frieren-1',
          kind: 'anime',
          title: "Frieren: Beyond Journey's End",
          url: 'https://otakudesu.blog/frieren',
        ),
        details: MediaDetailsDto(
          reference: MediaRefDto(
            sourceId: 'otakudesu',
            id: 'frieren-1',
            kind: 'anime',
            title: "Frieren: Beyond Journey's End",
            url: 'https://otakudesu.blog/frieren',
          ),
          synopsis: 'Sinopsis sumber lama.',
          genres: ['Fantasy'],
          year: 2023,
        ),
        episodeCount: 28,
        matchReason: 'Mirip (beda tanda baca/format)',
        similarityPercent: 98,
      ),
    ];
    final ctrl = AppController(backend: backend);
    await ctrl.bootstrap();

    const incoming = MediaRefDto(
      sourceId: 'samehadaku',
      id: 'frieren-alt',
      kind: 'anime',
      title: 'Frieren, Beyond Journeys End',
      url: 'https://samehadaku.test/frieren',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: LumenTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: ElevatedButton(
                onPressed: () => showCategoryPickerSheet(
                  context: ctx,
                  controller: ctrl,
                  media: incoming,
                ),
                child: const Text('Buka Simpan'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Buka Simpan'));
    await tester.pumpAndSettle();

    expect(find.text('Judul serupa sudah ada di Library'), findsOneWidget);
    await tester.tap(find.text('Bandingkan'));
    await tester.pumpAndSettle();

    expect(find.text('Bandingkan judul'), findsOneWidget);
    expect(find.text('Sudah di Library'), findsOneWidget);
    expect(find.text('Akan ditambahkan'), findsOneWidget);

    await tester.tap(find.text('Tetap tambahkan'));
    await tester.pumpAndSettle();

    // Proceeds cleanly into category picker sheet and saves to Library.
    expect(find.text('Tambah ke Library'), findsOneWidget);
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(backend.addedMediaIds, contains('samehadaku:frieren-alt'));
  });

  testWidgets('SettingsScreen exposes Resolusi default dropdown', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final backend = _V017FakeBackend();
    final ctrl = AppController(backend: backend);
    await ctrl.bootstrap();

    await tester.pumpWidget(
      MaterialApp(
        theme: LumenTheme.light(),
        home: Scaffold(body: SettingsScreen(controller: ctrl)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Resolusi default'), findsOneWidget);
    expect(find.byKey(const ValueKey('player_default_quality_dropdown')), findsOneWidget);
  });
}
