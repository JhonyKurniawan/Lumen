import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/player/player_controller.dart';
import 'package:lumen_app/player/player_engine.dart';
import 'package:lumen_app/screens/search_screen.dart';
import 'package:lumen_app/screens/source_home_screen.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';
import 'package:lumen_app/theme/lumen_theme.dart';

import 'hub_stub_mixin.dart';

class _TestPlayerEngine implements LumenPlayerEngine {
  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration>.broadcast();
  final _play = StreamController<bool>.broadcast();
  final _buf = StreamController<bool>.broadcast();
  final _err = StreamController<String>.broadcast();

  final List<String> openedUris = [];
  final List<Duration?> openedStartAts = [];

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
  Duration get duration => Duration.zero;
  @override
  bool get isPlaying => false;
  @override
  double get volume => 100;

  void emitError(String message) => _err.add(message);
  void emitDuration(Duration d) => _dur.add(d);

  @override
  Future<void> open(
    String uri, {
    Map<String, String> headers = const {},
    Duration? startAt,
    String? httpProxy,
  }) async {
    openedUris.add(uri);
    openedStartAts.add(startAt);
    // Simulate real media_kit behavior: playing=true emits immediately on open(play: true)
    // BEFORE network stream headers arrive; must NOT suppress startup retry/fallback!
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

class _FilterAndRetryBackend with HubBackendStub implements LumenBackend {
  final List<String> calls = [];

  List<MediaRefDto> _makeItems(String prefix, int page, int count) {
    return List.generate(count, (i) {
      final n = (page - 1) * count + i + 1;
      return MediaRefDto(
        sourceId: 'otakudesu',
        id: '$prefix-$n',
        kind: 'anime',
        title: '$prefix Judul $n',
        url: 'https://example.test/$prefix/$n',
      );
    });
  }

  @override
  String coreVersion() => 'Lumen Core v0.2.0';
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
          id: 'otakudesu',
          name: 'Otakudesu',
          version: '0.2.0',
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
    calls.add('popular:$page');
    return MediaPageDto(items: _makeItems('Pop', page, 2), hasNext: false);
  }

  @override
  Future<MediaPageDto> extLatest(String extId, int page) async {
    calls.add('latest:$page');
    return MediaPageDto(items: _makeItems('New', page, 2), hasNext: false);
  }

  @override
  Future<MediaPageDto> extSearch(String extId, String query, int page) async {
    calls.add('search:$query:$page');
    return MediaPageDto(items: _makeItems('Cari', page, 2), hasNext: false);
  }

  @override
  Future<List<FilterDefDto>> extFilters(String extId) async => const [
        FilterDefDto(
          key: 'genre',
          label: 'Genre',
          kind: 'select',
          options: [
            FilterOptionDto(value: '', label: 'Semua genre'),
            FilterOptionDto(value: 'action', label: 'Action'),
            FilterOptionDto(value: 'comedy', label: 'Comedy'),
          ],
          defaultValue: '',
        ),
        FilterDefDto(
          key: 'status',
          label: 'Status',
          kind: 'select',
          options: [
            FilterOptionDto(value: '', label: 'Semua status'),
            FilterOptionDto(value: 'ongoing', label: 'Ongoing'),
            FilterOptionDto(value: 'complete', label: 'Selesai'),
          ],
          defaultValue: '',
        ),
      ];

  @override
  Future<MediaPageDto> extSearchFiltered(
    String extId,
    String query,
    Map<String, String> filters,
    int page,
  ) async {
    final sorted = filters.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final encoded = sorted.map((e) => '${e.key}=${e.value}').join('&');
    calls.add('filtered:$query:$encoded:$page');
    return MediaPageDto(
      items: _makeItems('Filtered-$encoded', page, 2),
      hasNext: page < 2,
    );
  }

  @override
  Future<List<GlobalSearchGroupDto>> searchGlobal(String kind, String query) async =>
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
        'last_kind': 'anime',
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
            url: 'https://rule34video.com/get_file/1080p.mp4/?v-acctoken=aaa',
            kind: 'mp4',
            quality: '1080p',
            server: 'Rule34Video',
            headers: {
              'Referer': 'https://rule34video.com/',
              'User-Agent': 'Mozilla/5.0',
            },
            subtitles: [],
          ),
          VideoSourceDto(
            url: 'https://rule34video.com/get_file/720p.mp4/?v-acctoken=bbb',
            kind: 'mp4',
            quality: '720p',
            server: 'Rule34Video',
            headers: {
              'Referer': 'https://rule34video.com/',
              'User-Agent': 'Mozilla/5.0',
            },
            subtitles: [],
          ),
        ],
        resumePositionMs: 25000,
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

const _animeSource = InstalledExtensionDto(
  id: 'otakudesu',
  name: 'Otakudesu',
  version: '0.2.0',
  kinds: ['anime'],
  abiVersion: 1,
  enabled: true,
  settings: {},
  health: 'healthy',
);

Widget _wrap(Widget child) => MaterialApp(
      theme: LumenTheme.light(),
      home: Scaffold(body: child),
    );

void main() {
  test('LumenPlayerController auto-retries once then falls back to next quality',
      () async {
    final backend = _FilterAndRetryBackend();
    final appController = AppController(backend: backend);
    await appController.bootstrap();

    final engine = _TestPlayerEngine();
    final messages = <String>[];
    final controller = LumenPlayerController(
      appController: appController,
      media: const MediaRefDto(
        sourceId: 'rule34video',
        id: '123/demo',
        kind: 'video',
        title: 'Demo Video',
        url: 'https://rule34video.com/video/123/demo/',
      ),
      episodes: const [EpisodeDto(id: '123/demo', number: 1, title: 'Demo')],
      initialEpisodeIndex: 0,
      engineFactory: () => engine,
      onMessage: messages.add,
    );

    await controller.loadCurrentEpisode();
    expect(engine.openedUris, [
      'https://rule34video.com/get_file/1080p.mp4/?v-acctoken=aaa',
    ]);
    expect(engine.openedStartAts, [const Duration(milliseconds: 25000)]);

    // First failure (including duplicate burst error line) -> silent retry after 450ms on 1080p.
    engine.emitError('tcp: connection reset');
    engine.emitError('Failed to open https://rule34video.com/get_file/1080p.mp4/?v-acctoken=aaa');
    await Future<void>.delayed(const Duration(milliseconds: 520));
    expect(messages, isEmpty);
    expect(engine.openedUris.length, 2);
    expect(engine.openedUris.last, contains('1080p.mp4'));

    // Second failure on 1080p -> auto-fallback to 720p with friendly notice.
    engine.emitError('Failed to open https://rule34video.com/get_file/1080p.mp4/?v-acctoken=aaa');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(controller.selectedSourceIndex, 1);
    expect(messages, ['Mencoba sumber cadangan (720p)...']);
    expect(engine.openedUris.length, 3);
    expect(engine.openedUris.last, contains('720p.mp4'));

    // Simulate 720p succeeding once duration arrives.
    engine.emitDuration(const Duration(seconds: 120));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(controller.error, isNull);

    await controller.close();
    controller.dispose();
  });

  testWidgets(
      'SourceHomeScreen applies filters via sheet, paginates, removes chip, and resets',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final backend = _FilterAndRetryBackend();
    final controller = AppController(backend: backend);
    await controller.bootstrap();

    await tester.pumpWidget(
      _wrap(
        SourceHomeScreen(
          controller: controller,
          source: _animeSource,
          onBack: () {},
          onOpenMedia: (_) {},
          onSearchInSource: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(backend.calls, ['popular:1']);
    expect(find.text('Filter'), findsOneWidget);

    // Open filter sheet and select Action + Ongoing.
    await tester.tap(find.text('Filter'));
    await tester.pumpAndSettle();
    expect(find.text('Filter · Otakudesu'), findsOneWidget);

    await tester.tap(find.text('Action'));
    await tester.tap(find.text('Ongoing'));
    await tester.tap(find.text('Terapkan'));
    await tester.pumpAndSettle();

    expect(
      backend.calls,
      ['popular:1', 'filtered::genre=action&status=ongoing:1'],
    );
    expect(find.text('Filter · 2'), findsOneWidget);
    // Main header stays clean: active filter chips live inside the Filter sheet.
    expect(find.text('Genre: Action'), findsNothing);
    expect(find.text('Status: Ongoing'), findsNothing);

    // Load page 2 of filtered results.
    await tester.tap(find.text('Muat lebih banyak'));
    await tester.pumpAndSettle();
    expect(
      backend.calls,
      [
        'popular:1',
        'filtered::genre=action&status=ongoing:1',
        'filtered::genre=action&status=ongoing:2',
      ],
    );
    expect(find.text('Semua halaman sudah dimuat.'), findsOneWidget);

    // Re-open Filter sheet: active chips appear in a single horizontal row inside.
    await tester.tap(find.text('Filter · 2'));
    await tester.pumpAndSettle();
    expect(find.text('Genre: Action'), findsOneWidget);
    expect(find.text('Status: Ongoing'), findsOneWidget);

    // Remove one chip inside the Filter sheet and apply -> re-fetches with remaining filter.
    await tester.tap(find.text('Status: Ongoing'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Terapkan'));
    await tester.pumpAndSettle();
    expect(backend.calls.last, 'filtered::genre=action:1');
    expect(find.text('Filter · 1'), findsOneWidget);

    // Reset all filters inside Filter sheet -> back to Populer.
    await tester.tap(find.text('Filter · 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Terapkan'));
    await tester.pumpAndSettle();
    expect(backend.calls.last, 'popular:1');
    expect(find.text('Filter'), findsOneWidget);
  });

  testWidgets('SearchScreen single-source runs with initialFilters and paginates',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final backend = _FilterAndRetryBackend();
    final controller = AppController(backend: backend);
    await controller.bootstrap();

    await tester.pumpWidget(
      _wrap(
        SearchScreen(
          controller: controller,
          initialQuery: 'naruto',
          sourceFilter: _animeSource,
          initialFilters: const {'genre': 'action'},
          onBack: () {},
          onOpenMedia: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(backend.calls, ['filtered:naruto:genre=action:1']);
    expect(find.text('Filter · 1'), findsOneWidget);
    expect(find.text('Genre: Action'), findsNothing);

    await tester.tap(find.text('Muat lebih banyak'));
    await tester.pumpAndSettle();

    expect(
      backend.calls,
      ['filtered:naruto:genre=action:1', 'filtered:naruto:genre=action:2'],
    );
    expect(find.text('4 hasil'), findsOneWidget);
  });
}
