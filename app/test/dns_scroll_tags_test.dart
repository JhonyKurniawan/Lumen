import 'package:flutter_test/flutter_test.dart';
import 'package:lumen_app/screens/detail_screen.dart';
import 'package:lumen_app/screens/extensions_screen.dart';
import 'package:lumen_app/screens/network_settings_section.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';
import 'package:lumen_app/theme/lumen_theme.dart';
import 'package:lumen_app/widgets/challenge_dialog.dart';
import 'package:lumen_app/widgets/tag_filter_matcher.dart';
import 'package:material_ui/material_ui.dart';

import 'hub_stub_mixin.dart';

class _UxFakeBackend with HubBackendStub implements LumenBackend {
  final Map<String, String> settingsStore = {
    'dns_provider': 'system',
    'dns_custom_url': '',
  };
  final List<InstalledExtensionDto> installed = [];
  late final List<AvailableExtensionDto> available = [
    for (var i = 1; i <= 14; i++)
      AvailableExtensionDto(
        id: 'ext_$i',
        name: 'Sumber Demo $i',
        version: '0.1.0',
        kinds: const ['video'],
        abiVersion: 1,
        sha256: 'sha_$i',
        repoUrl: 'file:///index.json',
      ),
  ];

  @override
  String coreVersion() => 'Lumen Core Test';
  @override
  int dbSchemaVersion() => 3;
  @override
  Future<void> initCore(String appDir) async {}

  @override
  Future<List<RepoDto>> listRepos() async => const [
        RepoDto(
          url: 'file:///index.json',
          name: 'Lumen Lokal',
          publicKey: 'pk',
        ),
      ];
  @override
  Future<RepoDto> addRepo(String url) async =>
      RepoDto(url: url, name: 'Repo', publicKey: 'pk');
  @override
  Future<List<AvailableExtensionDto>> listAvailableExtensions() async =>
      List.of(available);
  @override
  Future<List<InstalledExtensionDto>> listInstalledExtensions() async =>
      List.of(installed);
  @override
  Future<InstalledExtensionDto> installExtension(String extId) async {
    final entry = available.firstWhere((e) => e.id == extId);
    final dto = InstalledExtensionDto(
      id: entry.id,
      name: entry.name,
      version: entry.version,
      kinds: entry.kinds,
      abiVersion: 1,
      enabled: true,
      sha256: entry.sha256,
      settings: const {},
      health: 'ok',
    );
    installed.removeWhere((e) => e.id == extId);
    installed.add(dto);
    return dto;
  }

  @override
  Future<void> uninstallExtension(String extId) async {
    installed.removeWhere((e) => e.id == extId);
  }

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
  Future<List<FilterDefDto>> extFilters(String extId) async => const [];
  @override
  Future<MediaPageDto> extSearch(String extId, String query, int page) async =>
      const MediaPageDto(items: [], hasNext: false);
  @override
  Future<MediaPageDto> extSearchFiltered(
    String extId,
    String query,
    Map<String, String> filters,
    int page,
  ) async =>
      const MediaPageDto(items: [], hasNext: false);
  @override
  Future<List<GlobalSearchGroupDto>> searchGlobal(String kind, String query) async =>
      const [];
  @override
  Future<MediaDetailsDto> extDetails(String extId, String mediaId) async =>
      const MediaDetailsDto(
        reference: MediaRefDto(
          sourceId: 'samehadaku',
          id: 'one-piece',
          kind: 'anime',
          title: 'One Piece',
          url: 'https://v2.samehadaku.how/anime/one-piece/',
        ),
        synopsis: 'Petualangan bajak laut.',
        genres: ['Action', 'Adventure', 'Shounen'],
      );
  @override
  Future<List<EpisodeDto>> extEpisodes(String extId, String mediaId) async =>
      const [EpisodeDto(id: 'ep-1', number: 1, title: 'Episode 1')];
  @override
  Future<List<MediaRefDto>> extRelated(String extId, String mediaId) async =>
      const [];
  @override
  Future<List<ScheduleDayDto>> extSchedule(String extId) async => const [];
  @override
  Future<List<VideoSourceDto>> extVideos(String extId, String episodeId) async =>
      const [];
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
        categories: [],
        items: [],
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
  Future<Map<String, String>> getAllSettings() async => Map.of(settingsStore);
  @override
  Future<void> setSetting(String key, String value) async {
    settingsStore[key] = value;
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
        sources: [],
        resumePositionMs: 0,
        durationMs: 0,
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

void main() {
  test('matchTagToExtensionFilter resolves select, slug fallback, numeric fallback, and text', () {
    const selectDefs = [
      FilterDefDto(
        key: 'genre',
        label: 'Genre',
        kind: 'select',
        options: [
          FilterOptionDto(value: '', label: 'Semua'),
          FilterOptionDto(value: 'action', label: 'Action'),
          FilterOptionDto(value: 'slice-of-life', label: 'Slice of Life'),
        ],
        defaultValue: '',
      ),
    ];

    final m1 = matchTagToExtensionFilter(selectDefs, 'Action');
    expect(m1.filters, {'genre': 'action'});
    expect(m1.query, isEmpty);

    final m2 = matchTagToExtensionFilter(selectDefs, '#slice of life');
    expect(m2.filters, {'genre': 'slice-of-life'});

    // Unlisted genre on a slug-based select (e.g. Samehadaku "Love Polygon")
    // must still map to the genre filter slug instead of falling back to title search.
    final m3 = matchTagToExtensionFilter(selectDefs, 'Love Polygon');
    expect(m3.filters, {'genre': 'love-polygon'});
    expect(m3.query, isEmpty);

    // Numeric-ID category select (e.g. Pornhub c=101) matches known categories
    // and falls back to keyword search for freeform tags.
    const numericSelectDefs = [
      FilterDefDto(
        key: 'category',
        label: 'Kategori',
        kind: 'select',
        options: [
          FilterOptionDto(value: '', label: 'Semua'),
          FilterOptionDto(value: '101', label: 'Animation'),
          FilterOptionDto(value: '202', label: 'Documentary'),
        ],
        defaultValue: '',
      ),
    ];
    final mNumMatch = matchTagToExtensionFilter(numericSelectDefs, 'Animation');
    expect(mNumMatch.filters, {'category': '101'});
    expect(mNumMatch.query, isEmpty);

    final mNumTag = matchTagToExtensionFilter(numericSelectDefs, 'timelapse');
    expect(mNumTag.filters, isEmpty);
    expect(mNumTag.query, 'timelapse');

    const textDefs = [
      FilterDefDto(
        key: 'tag',
        label: 'Tag',
        kind: 'text',
        options: [],
        defaultValue: '',
      ),
    ];
    final m4 = matchTagToExtensionFilter(textDefs, '#animated');
    expect(m4.filters, {'tag': 'animated'});
    expect(m4.query, isEmpty);
  });

  test('isChallengeError detects Challenge error messages', () {
    expect(
      isChallengeError(
        'kesalahan runtime ekstensi: ekstensi mengembalikan error (Challenge): situs meminta verifikasi anti-bot',
      ),
      isTrue,
    );
    expect(isChallengeError('HTTP 500 saat memuat halaman'), isFalse);

    expect(
      normalizeChallengeCookieInput('CpvoFkBVcZ18K6AsZAP5cNRBVi12345'),
      'cf_clearance=CpvoFkBVcZ18K6AsZAP5cNRBVi12345',
    );
    expect(
      normalizeChallengeCookieInput('cf_clearance=abc123; sid=xyz'),
      'cf_clearance=abc123; sid=xyz',
    );
  });

  testWidgets('Extensions Tersedia preserves scroll position after Pasang', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final backend = _UxFakeBackend();
    final ctrl = AppController(backend: backend);
    await ctrl.bootstrap();

    await tester.pumpWidget(
      MaterialApp(
        theme: LumenTheme.light(),
        home: Scaffold(body: ExtensionsScreen(controller: ctrl)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Tersedia'));
    await tester.pumpAndSettle();

    final scrollViewFinder = find.byKey(const PageStorageKey('ext_available_scroll'));
    expect(scrollViewFinder, findsOneWidget);
    final scrollView = tester.widget<SingleChildScrollView>(scrollViewFinder);
    scrollView.controller!.jumpTo(320);
    await tester.pumpAndSettle();
    expect(scrollView.controller!.offset, greaterThanOrEqualTo(300));

    // Install a visible item in the scrolled area and verify scroll does not jump back to top.
    final pasangButtons = find.text('Pasang');
    await tester.tap(pasangButtons.at(6));
    await tester.pumpAndSettle();

    expect(backend.installed.length, 1);
    expect(scrollView.controller!.offset, greaterThanOrEqualTo(250));
  });

  testWidgets('DetailScreen genre chips are clickable and emit onTapTag', (
    tester,
  ) async {
    final backend = _UxFakeBackend();
    final ctrl = AppController(backend: backend);
    await ctrl.bootstrap();

    String? tappedSource;
    String? tappedTag;

    await tester.pumpWidget(
      MaterialApp(
        theme: LumenTheme.light(),
        home: Scaffold(
          body: DetailScreen(
            controller: ctrl,
            media: const MediaRefDto(
              sourceId: 'samehadaku',
              id: 'one-piece',
              kind: 'anime',
              title: 'One Piece',
              url: 'https://v2.samehadaku.how/anime/one-piece/',
            ),
            onBack: () {},
            onPlay: (_) {},
            onTapTag: (src, tag) {
              tappedSource = src;
              tappedTag = tag;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Action'));
    await tester.pump();
    expect(tappedSource, 'samehadaku');
    expect(tappedTag, 'Action');
  });

  testWidgets('NetworkSettingsSection switches DNS provider and shows custom field', (
    tester,
  ) async {
    final backend = _UxFakeBackend();
    final ctrl = AppController(backend: backend);
    await ctrl.bootstrap();

    await tester.pumpWidget(
      MaterialApp(
        theme: LumenTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: AnimatedBuilder(
              animation: ctrl,
              builder: (context, _) => NetworkSettingsSection(controller: ctrl),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Jaringan & DNS'), findsOneWidget);
    expect(find.text('Bawaan perangkat'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('dns_provider_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cloudflare (1.1.1.1)').last);
    await tester.pumpAndSettle();
    expect(backend.settingsStore['dns_provider'], 'cloudflare');

    await tester.tap(find.byKey(const ValueKey('dns_provider_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom DoH').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dns_custom_url_field')), findsOneWidget);
  });
}
