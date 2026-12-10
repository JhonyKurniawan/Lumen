import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/screens/search_screen.dart';
import 'package:lumen_app/screens/source_home_screen.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';
import 'package:lumen_app/theme/lumen_theme.dart';
import 'package:lumen_app/widgets/pagination_footer.dart';

import 'hub_stub_mixin.dart';

class _PagedFakeBackend with HubBackendStub implements LumenBackend {
  _PagedFakeBackend({
    this.pageSize = 20,
    this.failPopularPage2Once = false,
  });

  final int pageSize;
  bool failPopularPage2Once;
  final List<String> calls = [];

  List<MediaRefDto> _makeItems(String prefix, int page, int count, {String kind = 'video'}) {
    return List.generate(count, (i) {
      final n = (page - 1) * count + i + 1;
      return MediaRefDto(
        sourceId: kind == 'video' ? 'rule34video' : 'otakudesu',
        id: '$prefix-$n',
        kind: kind,
        title: '$prefix Item $n',
        url: 'https://example.test/$prefix/$n',
      );
    });
  }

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
    if (page == 2 && failPopularPage2Once) {
      failPopularPage2Once = false;
      throw Exception('timeout halaman 2');
    }
    if (page == 1) {
      return MediaPageDto(
        items: _makeItems('Pop', 1, pageSize),
        hasNext: true,
      );
    }
    if (page == 2) {
      // Include one duplicate from page 1 to verify deduplication.
      final fresh = List.generate(4, (i) {
        final n = pageSize + i + 1;
        return MediaRefDto(
          sourceId: 'rule34video',
          id: 'Pop-$n',
          kind: 'video',
          title: 'Pop Item $n',
          url: 'https://example.test/Pop/$n',
        );
      });
      return MediaPageDto(
        items: [_makeItems('Pop', 1, 1).first, ...fresh],
        hasNext: false,
      );
    }
    return const MediaPageDto(items: [], hasNext: false);
  }

  @override
  Future<MediaPageDto> extLatest(String extId, int page) async {
    calls.add('latest:$page');
    return MediaPageDto(
      items: _makeItems('New', page, 2),
      hasNext: page < 2,
    );
  }

  @override
  Future<MediaPageDto> extSearch(String extId, String query, int page) async {
    calls.add('search:$query:$page');
    return MediaPageDto(
      items: _makeItems('Find', page, 2),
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
  ) =>
      throw UnimplementedError();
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

const _videoSource = InstalledExtensionDto(
  id: 'rule34video',
  name: 'Rule34Video',
  version: '0.1.0',
  kinds: ['video'],
  abiVersion: 1,
  enabled: true,
  settings: {},
  health: 'healthy',
);

Widget _wrap(Widget child) => MaterialApp(
      theme: LumenTheme.dark(),
      home: Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: child)),
    );

void main() {
  testWidgets('SourceHomeScreen auto-loads page 2 near bottom and deduplicates',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final backend = _PagedFakeBackend(pageSize: 20);
    final controller = AppController(backend: backend);
    await controller.bootstrap();

    await tester.pumpWidget(
      _wrap(
        SourceHomeScreen(
          controller: controller,
          source: _videoSource,
          onBack: () {},
          onOpenMedia: (_) {},
          onSearchInSource: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(backend.calls, ['popular:1']);

    final scrollable = tester.widget<CustomScrollView>(find.byType(CustomScrollView));
    final sc = scrollable.controller!;
    expect(sc.position.maxScrollExtent, greaterThan(0));

    // Jump near the bottom -> triggers auto-load once.
    sc.jumpTo(sc.position.maxScrollExtent - 100);
    await tester.pumpAndSettle();

    expect(backend.calls, ['popular:1', 'popular:2']);
    sc.jumpTo(sc.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(find.text('Pop Item 24'), findsOneWidget);
    expect(find.text('Semua halaman sudah dimuat.'), findsOneWidget);
  });

  testWidgets('SourceHomeScreen stops auto-load on error and retries manually',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final backend = _PagedFakeBackend(pageSize: 20, failPopularPage2Once: true);
    final controller = AppController(backend: backend);
    await controller.bootstrap();

    await tester.pumpWidget(
      _wrap(
        SourceHomeScreen(
          controller: controller,
          source: _videoSource,
          onBack: () {},
          onOpenMedia: (_) {},
          onSearchInSource: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    final sc = tester.widget<CustomScrollView>(find.byType(CustomScrollView)).controller!;
    sc.jumpTo(sc.position.maxScrollExtent);
    await tester.pumpAndSettle();

    expect(backend.calls, ['popular:1', 'popular:2']);
    expect(find.text('Coba lagi'), findsOneWidget);

    // Extra scroll ticks while error is visible must NOT spam auto-load.
    sc.jumpTo(sc.position.maxScrollExtent - 50);
    sc.jumpTo(sc.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(backend.calls, ['popular:1', 'popular:2']);

    // Manual retry succeeds.
    await tester.ensureVisible(find.text('Coba lagi'));
    await tester.tap(find.text('Coba lagi'));
    await tester.pumpAndSettle();
    expect(backend.calls, ['popular:1', 'popular:2', 'popular:2']);
    sc.jumpTo(sc.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(find.text('Pop Item 24'), findsOneWidget);
    expect(find.text('Semua halaman sudah dimuat.'), findsOneWidget);
  });

  testWidgets('Manual fallback button works without scrollbar and tab switch resets',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final backend = _PagedFakeBackend(pageSize: 2);
    final controller = AppController(backend: backend);
    await controller.bootstrap();

    await tester.pumpWidget(
      _wrap(
        SourceHomeScreen(
          controller: controller,
          source: _videoSource,
          onBack: () {},
          onOpenMedia: (_) {},
          onSearchInSource: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    // No runaway auto-load when content fits on screen.
    expect(backend.calls, ['popular:1']);
    expect(find.text('Muat lebih banyak'), findsOneWidget);

    await tester.tap(find.text('Muat lebih banyak'));
    await tester.pumpAndSettle();
    expect(backend.calls, ['popular:1', 'popular:2']);

    // Switching tab resets back to page 1 of Terbaru.
    await tester.tap(find.text('Terbaru'));
    await tester.pumpAndSettle();
    expect(backend.calls, ['popular:1', 'popular:2', 'latest:1']);
    expect(find.text('Muat lebih banyak'), findsOneWidget);
  });

  testWidgets('Single-source SearchScreen renders grid with load more pagination',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final backend = _PagedFakeBackend(pageSize: 2);
    final controller = AppController(backend: backend);
    await controller.bootstrap();

    await tester.pumpWidget(
      _wrap(
        SearchScreen(
          controller: controller,
          initialQuery: 'sfm',
          sourceFilter: _videoSource,
          onBack: () {},
          onOpenMedia: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(backend.calls, ['search:sfm:1']);
    expect(find.text('2 hasil'), findsOneWidget);
    expect(find.text('Muat lebih banyak'), findsOneWidget);

    await tester.tap(find.text('Muat lebih banyak'));
    await tester.pumpAndSettle();

    expect(backend.calls, ['search:sfm:1', 'search:sfm:2']);
    expect(find.text('4 hasil'), findsOneWidget);
    expect(find.text('Semua halaman sudah dimuat.'), findsOneWidget);
  });

  testWidgets(
      'LumenPaginationFooter shows simple Loading text and compact mobile SourceHomeScreen has no title banner',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrap(
        LumenPaginationFooter(
          currentPage: 1,
          hasNext: true,
          loadingMore: true,
          error: null,
          hasItems: true,
          onLoadMore: () {},
        ),
      ),
    );
    expect(find.text('Loading...'), findsOneWidget);
    expect(find.textContaining('Memuat halaman'), findsNothing);

    final backend = _PagedFakeBackend(pageSize: 4);
    final controller = AppController(backend: backend);
    await controller.bootstrap();
    await tester.pumpWidget(
      _wrap(
        SourceHomeScreen(
          controller: controller,
          source: _videoSource,
          onBack: () {},
          onOpenMedia: (_) {},
          onSearchInSource: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tampilan Lumen dari data ekstensi'), findsNothing);
    expect(find.text('Populer'), findsOneWidget);
    expect(find.text('Terbaru'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
  });
}
