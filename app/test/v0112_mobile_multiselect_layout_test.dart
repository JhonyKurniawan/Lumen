import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show Int64List;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/screens/library_screen.dart';
import 'package:lumen_app/screens/search_screen.dart';
import 'package:lumen_app/screens/source_home_screen.dart';
import 'package:lumen_app/shell/navigation_model.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';
import 'package:lumen_app/theme/lumen_theme.dart';
import 'package:lumen_app/widgets/bulk_library_actions.dart';
import 'package:lumen_app/widgets/lumen_controls.dart';
import 'package:lumen_app/widgets/media_cards.dart';

import 'hub_stub_mixin.dart';

class _V0112FakeBackend with HubBackendStub implements LumenBackend {
  final Map<String, String> settings = {
    'theme': 'light',
    'library_view': 'grid',
    'last_kind': 'anime',
  };

  final List<LibraryItemDto> libraryItems = [
    LibraryItemDto(
      mediaId: 1,
      media: const MediaRefDto(
        sourceId: 'ext_anime_1',
        id: 'a-1',
        kind: 'anime',
        title: 'Sky Blade',
        url: 'https://example.test/a-1',
      ),
      categoryIds: Int64List.fromList([1]),
      addedAt: 1,
      progressPercent: 25,
      downloadedCount: 0,
    ),
    LibraryItemDto(
      mediaId: 2,
      media: const MediaRefDto(
        sourceId: 'ext_anime_1',
        id: 'a-2',
        kind: 'anime',
        title: 'Cloud Runner',
        url: 'https://example.test/a-2',
      ),
      categoryIds: Int64List.fromList([1]),
      addedAt: 2,
      progressPercent: 0,
      downloadedCount: 1,
    ),
  ];

  @override
  String coreVersion() => 'Lumen Core v0.2.1';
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
  Future<List<InstalledExtensionDto>> listInstalledExtensions() async => const [
        InstalledExtensionDto(
          id: 'ext_anime_1',
          name: 'AlphaAnime',
          version: '0.2.0',
          kinds: ['anime'],
          abiVersion: 1,
          enabled: true,
          settings: {},
          health: 'healthy',
        ),
        InstalledExtensionDto(
          id: 'ext_anime_2',
          name: 'BetaAnime',
          version: '0.2.0',
          kinds: ['anime'],
          abiVersion: 1,
          enabled: true,
          settings: {},
          health: 'healthy',
        ),
        InstalledExtensionDto(
          id: 'ext_film_1',
          name: 'CineFilm',
          version: '0.2.0',
          kinds: ['film'],
          abiVersion: 1,
          enabled: true,
          settings: {},
          health: 'healthy',
        ),
        InstalledExtensionDto(
          id: 'ext_video_1',
          name: 'ClipHub',
          version: '0.2.0',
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
  Future<void> setExtensionSetting(
    String extId,
    String key,
    String value,
  ) async {}
  @override
  Future<List<HomeSectionDto>> extHome(String extId, int page) async =>
      const [];

  @override
  Future<MediaPageDto> extPopular(String extId, int page) async => MediaPageDto(
        items: [
          MediaRefDto(
            sourceId: extId,
            id: 'ep-1',
            kind: 'anime',
            title: 'Star Blade',
            url: 'https://example.test/1',
          ),
          MediaRefDto(
            sourceId: extId,
            id: 'ep-2',
            kind: 'anime',
            title: 'Moon Runner',
            url: 'https://example.test/2',
          ),
        ],
        hasNext: false,
      );

  @override
  Future<MediaPageDto> extLatest(String extId, int page) async =>
      extPopular(extId, page);
  @override
  Future<MediaPageDto> extSearch(String extId, String query, int page) async =>
      extPopular(extId, page);
  @override
  Future<List<FilterDefDto>> extFilters(String extId) async => const [];
  @override
  Future<MediaPageDto> extSearchFiltered(
    String extId,
    String query,
    Map<String, String> filters,
    int page,
  ) async =>
      extPopular(extId, page);
  @override
  Future<List<GlobalSearchGroupDto>> searchGlobal(
    String kind,
    String query,
  ) async =>
      const [
        GlobalSearchGroupDto(
          sourceId: 'ext_anime_1',
          sourceName: 'AlphaAnime',
          items: [
            MediaRefDto(
              sourceId: 'ext_anime_1',
              id: 'g-1',
              kind: 'anime',
              title: 'Global Hit',
              url: 'https://example.test/g-1',
            ),
          ],
          hasNext: false,
        ),
        GlobalSearchGroupDto(
          sourceId: 'ext_anime_2',
          sourceName: 'BetaAnime',
          items: [
            MediaRefDto(
              sourceId: 'ext_anime_2',
              id: 'g-2',
              kind: 'anime',
              title: 'Beta Hit',
              url: 'https://example.test/g-2',
            ),
          ],
          hasNext: false,
        ),
      ];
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
  Future<List<ScheduleDayDto>> extSchedule(String extId) async => [
        ScheduleDayDto(
          weekday: 'Senin',
          items: [
            MediaRefDto(
              sourceId: extId,
              id: 'sched-1',
              kind: 'anime',
              title: 'Schedule Show',
              url: 'https://example.test/sched-1',
            ),
          ],
        ),
      ];

  @override
  Future<LibraryViewDto> getLibrary({
    required String kind,
    required String categoryMode,
    int? categoryId,
    required String sort,
    required String downloadFilter,
    String? sourceFilter,
  }) async {
    return LibraryViewDto(
      items: libraryItems.where((e) => e.media.kind == kind).toList(),
      categories: const [
        CategoryDto(id: 1, kind: 'anime', name: 'Action', sortOrder: 0),
      ],
      hasVirtualFavorites: false,
    );
  }

  @override
  Future<List<CategoryDto>> listCategories(String kind) async => const [
        CategoryDto(id: 1, kind: 'anime', name: 'Action', sortOrder: 0),
      ];
  @override
  Future<CategoryDto> createCategory(String kind, String name) =>
      throw UnimplementedError();
  @override
  Future<void> renameCategory(int categoryId, String newName) async {}
  @override
  Future<void> reorderCategories(String kind, List<int> orderedIds) async {}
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
  Future<List<String>> listLibraryKeys() async => const [];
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

Widget _wrap(Widget child) => MaterialApp(
      theme: LumenTheme.light(),
      home: Scaffold(body: child),
    );

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets(
      'LibraryScreen mobile (375x812): hides checklist button, aligns sort/view right of Anime/Film/Video tabs, and enters multi-select via long-press in Grid & List view',
      (tester) async {
    _setViewport(tester, const Size(375, 812));

    final backend = _V0112FakeBackend();
    final controller = AppController(backend: backend);
    await controller.bootstrap();

    await tester.pumpWidget(
      _wrap(
        LibraryScreen(
          controller: controller,
          onOpenMedia: (_) {},
          onOpenBrowse: () {},
          onOpenSearch: () {},
          onOpenDownloads: () {},
          onOpenSchedule: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('library_select_mode_btn')), findsNothing);
    expect(find.text('Anime'), findsOneWidget);
    expect(find.text('Film'), findsOneWidget);
    expect(find.text('Video'), findsOneWidget);

    final titleRect = tester.getRect(find.text('Library'));
    final tabsRect =
        tester.getRect(find.byType(LumenSegmentedTabs<ContentKind>));
    final sortRect = tester.getRect(find.byTooltip('Urutkan dan filter'));
    final viewRect = tester.getRect(find.byTooltip('Ganti tampilan'));

    // Sort & view-toggle moved out of title row and sit directly to the right of tabs.
    expect(sortRect.top, greaterThan(titleRect.bottom));
    expect(sortRect.left, greaterThan(tabsRect.right));
    expect(viewRect.left, greaterThanOrEqualTo(sortRect.right - 0.5));
    expect((sortRect.center.dy - tabsRect.center.dy).abs(), lessThan(8.0));
    expect((viewRect.center.dy - tabsRect.center.dy).abs(), lessThan(8.0));
    expect(viewRect.right, lessThanOrEqualTo(375.0));

    // Grid view long-press enters multi-select with 1 selected.
    expect(find.byType(MediaPosterCard), findsNWidgets(2));
    await tester.longPress(find.text('Sky Blade'));
    await tester.pumpAndSettle();
    expect(find.byType(SelectionActionBar), findsOneWidget);
    expect(find.text('1 dipilih'), findsOneWidget);

    // Exit selection mode and switch to List view.
    await tester.tap(find.byKey(const ValueKey('selection_cancel_btn')));
    await tester.pumpAndSettle();
    expect(find.byType(SelectionActionBar), findsNothing);

    await tester.tap(find.byTooltip('Ganti tampilan'));
    await tester.pumpAndSettle();
    expect(find.byType(MediaListTile), findsNWidgets(2));

    // List view long-press enters multi-select with 1 selected, then toggles item 2.
    await tester.longPress(find.text('Sky Blade'));
    await tester.pumpAndSettle();
    expect(find.byType(SelectionActionBar), findsOneWidget);
    expect(find.text('1 dipilih'), findsOneWidget);

    await tester.longPress(find.text('Cloud Runner'));
    await tester.pumpAndSettle();
    expect(find.text('2 dipilih'), findsOneWidget);

    await tester.longPress(find.text('Cloud Runner'));
    await tester.pumpAndSettle();
    expect(find.text('1 dipilih'), findsOneWidget);
  });

  testWidgets(
      'LibraryScreen layout has zero RenderFlex overflow at 375px, 768px, and 1280px; desktop shows checklist button',
      (tester) async {
    final backend = _V0112FakeBackend();
    final controller = AppController(backend: backend);
    await controller.bootstrap();

    for (final entry in <(Size, bool)>[
      (const Size(375, 812), false),
      (const Size(768, 1024), true),
      (const Size(1280, 800), true),
    ]) {
      final (size, expectSelectBtn) = entry;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        _wrap(
          LibraryScreen(
            key: ValueKey('lib_${size.width.toInt()}'),
            controller: controller,
            onOpenMedia: (_) {},
            onOpenBrowse: () {},
            onOpenSearch: () {},
            onOpenDownloads: () {},
            onOpenSchedule: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.takeException(),
        isNull,
        reason: 'Zero overflow expected at width ${size.width}',
      );
      expect(
        find.byKey(const ValueKey('library_select_mode_btn')),
        expectSelectBtn ? findsOneWidget : findsNothing,
      );

      final tabsRect =
          tester.getRect(find.byType(LumenSegmentedTabs<ContentKind>));
      final sortRect = tester.getRect(find.byTooltip('Urutkan dan filter'));
      final viewRect = tester.getRect(find.byTooltip('Ganti tampilan'));
      expect(sortRect.left, greaterThan(tabsRect.right));
      expect((sortRect.center.dy - tabsRect.center.dy).abs(), lessThan(8.0));
      expect((viewRect.center.dy - tabsRect.center.dy).abs(), lessThan(8.0));
      expect(viewRect.right, lessThanOrEqualTo(size.width));
    }

    // Desktop (1280x800): clicking checklist button enters multi-select.
    await tester.tap(find.byKey(const ValueKey('library_select_mode_btn')));
    await tester.pumpAndSettle();
    expect(find.byType(SelectionActionBar), findsOneWidget);

    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });

  testWidgets(
      'SourceHomeScreen: mobile (375x812) hides checklist button and supports long-press in Grid & Schedule; desktop (1280x800) shows checklist button',
      (tester) async {
    final backend = _V0112FakeBackend();
    final controller = AppController(backend: backend);
    await controller.bootstrap();
    final source = controller.installedExtensions.first;

    // Mobile 375x812
    _setViewport(tester, const Size(375, 812));
    await tester.pumpWidget(
      _wrap(
        SourceHomeScreen(
          controller: controller,
          source: source,
          onBack: () {},
          onOpenMedia: (_) {},
          onSearchInSource: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('source_select_mode_btn')), findsNothing);

    // Grid item long-press enters multi-select with 1 selected.
    await tester.longPress(find.text('Moon Runner'));
    await tester.pumpAndSettle();
    expect(find.byType(SelectionActionBar), findsOneWidget);
    expect(find.text('1 dipilih'), findsOneWidget);

    // Exit selection mode and verify Schedule tab item long-press.
    await tester.tap(find.byKey(const ValueKey('selection_cancel_btn')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Jadwal (perkiraan)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jadwal (perkiraan)'));
    await tester.pumpAndSettle();

    await tester.longPress(find.text('Schedule Show'));
    await tester.pumpAndSettle();
    expect(find.byType(SelectionActionBar), findsOneWidget);
    expect(find.text('1 dipilih'), findsOneWidget);

    // Desktop 1280x800
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    await tester.pumpWidget(
      _wrap(
        SourceHomeScreen(
          key: const ValueKey('source_desktop'),
          controller: controller,
          source: source,
          onBack: () {},
          onOpenMedia: (_) {},
          onSearchInSource: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('source_select_mode_btn')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('source_select_mode_btn')));
    await tester.pumpAndSettle();
    expect(find.byType(SelectionActionBar), findsOneWidget);
  });

  testWidgets(
      'SearchScreen: mobile (375x812) hides checklist button and supports long-press in single-source & global search; desktop (1280x800) shows checklist button',
      (tester) async {
    final backend = _V0112FakeBackend();
    final controller = AppController(backend: backend);
    await controller.bootstrap();
    final source = controller.installedExtensions.first;

    // Mobile 375x812 — Single-source search
    _setViewport(tester, const Size(375, 812));
    await tester.pumpWidget(
      _wrap(
        SearchScreen(
          controller: controller,
          initialQuery: 'star',
          sourceFilter: source,
          onBack: () {},
          onOpenMedia: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('search_select_mode_btn')), findsNothing);

    await tester.longPress(find.text('Star Blade'));
    await tester.pumpAndSettle();
    expect(find.byType(SelectionActionBar), findsOneWidget);
    expect(find.text('1 dipilih'), findsOneWidget);

    // Mobile 375x812 — Global search
    await tester.pumpWidget(
      _wrap(
        SearchScreen(
          key: const ValueKey('search_global_mobile'),
          controller: controller,
          initialQuery: 'hit',
          onBack: () {},
          onOpenMedia: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('search_select_mode_btn')), findsNothing);

    await tester.longPress(find.text('Global Hit'));
    await tester.pumpAndSettle();
    expect(find.byType(SelectionActionBar), findsOneWidget);
    expect(find.text('1 dipilih'), findsOneWidget);

    // Desktop 1280x800 — Single-source search
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    await tester.pumpWidget(
      _wrap(
        SearchScreen(
          key: const ValueKey('search_desktop'),
          controller: controller,
          initialQuery: 'star',
          sourceFilter: source,
          onBack: () {},
          onOpenMedia: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('search_select_mode_btn')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('search_select_mode_btn')));
    await tester.pumpAndSettle();
    expect(find.byType(SelectionActionBar), findsOneWidget);
  });
}
