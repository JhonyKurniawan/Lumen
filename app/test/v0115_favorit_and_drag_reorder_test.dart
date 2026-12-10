import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show Int64List;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/screens/category_settings_section.dart';
import 'package:lumen_app/screens/library_screen.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';
import 'package:lumen_app/theme/lumen_theme.dart';

import 'hub_stub_mixin.dart';

class _V0115FakeBackend with HubBackendStub implements LumenBackend {
  final Map<String, String> settings = {
    'theme': 'light',
    'library_view': 'grid',
    'last_kind': 'anime',
  };

  final Map<String, List<CategoryDto>> categoriesByKind = {
    'anime': [
      const CategoryDto(id: 1, kind: 'anime', name: 'Isekai', sortOrder: 0),
      const CategoryDto(id: 2, kind: 'anime', name: 'Shounen', sortOrder: 1),
      const CategoryDto(id: 3, kind: 'anime', name: 'Slice of Life', sortOrder: 2),
    ],
    'film': [],
    'video': [],
  };

  final Map<String, MediaRefDto> libraryMedia = {};
  final Map<String, List<int>> mediaCats = {};
  final List<String> reorderedLog = [];

  void seedItem(MediaRefDto media, List<int> cats) {
    final key = '${media.sourceId}:${media.id}';
    libraryMedia[key] = media;
    mediaCats[key] = List.of(cats);
  }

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
          id: 'ext_anime',
          name: 'AlphaAnime',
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
  Future<MediaPageDto> extPopular(String extId, int page) async =>
      const MediaPageDto(items: [], hasNext: false);
  @override
  Future<MediaPageDto> extLatest(String extId, int page) async =>
      const MediaPageDto(items: [], hasNext: false);
  @override
  Future<MediaPageDto> extSearch(String extId, String query, int page) async =>
      const MediaPageDto(items: [], hasNext: false);
  @override
  Future<List<FilterDefDto>> extFilters(String extId) async => const [];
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
  }) async {
    final entries =
        libraryMedia.entries.where((e) => e.value.kind == kind).toList();
    final hasFav = entries.any((e) => (mediaCats[e.key] ?? const []).isEmpty);
    final matching = entries.where((e) {
      final cats = mediaCats[e.key] ?? const <int>[];
      if (categoryMode == 'favorit') return cats.isEmpty;
      if (categoryMode == 'category' && categoryId != null) {
        return cats.contains(categoryId);
      }
      return true;
    }).map((e) {
      return LibraryItemDto(
        mediaId: e.key.hashCode,
        media: e.value,
        categoryIds: Int64List.fromList(mediaCats[e.key] ?? const <int>[]),
        addedAt: 1,
        progressPercent: 0,
        downloadedCount: 0,
      );
    }).toList();

    return LibraryViewDto(
      items: matching,
      categories: List.of(categoriesByKind[kind] ?? const []),
      hasVirtualFavorites: hasFav,
    );
  }

  @override
  Future<List<CategoryDto>> listCategories(String kind) async =>
      List.of(categoriesByKind[kind] ?? const []);
  @override
  Future<CategoryDto> createCategory(String kind, String name) =>
      throw UnimplementedError();
  @override
  Future<void> renameCategory(int categoryId, String newName) async {}

  @override
  Future<void> reorderCategories(String kind, List<int> orderedIds) async {
    reorderedLog.add('$kind:${orderedIds.join(',')}');
    final list = categoriesByKind[kind];
    if (list == null) return;
    final byId = {for (final c in list) c.id: c};
    categoriesByKind[kind] = [
      for (var i = 0; i < orderedIds.length; i++)
        if (byId[orderedIds[i]] != null)
          CategoryDto(
            id: orderedIds[i],
            kind: kind,
            name: byId[orderedIds[i]]!.name,
            sortOrder: i,
          ),
    ];
  }

  @override
  Future<void> deleteCategory(int categoryId) async {}
  @override
  Future<int> addToLibrary(MediaRefDto media, List<int> categoryIds) async => 1;
  @override
  Future<void> setMediaCategories(
    String sourceId,
    String remoteId,
    List<int> categoryIds,
  ) async {
    mediaCats['$sourceId:$remoteId'] = List.of(categoryIds);
  }

  @override
  Future<List<int>?> getMediaLibraryCategories(
    String sourceId,
    String remoteId,
  ) async =>
      mediaCats['$sourceId:$remoteId'];
  @override
  Future<List<String>> listLibraryKeys() async => libraryMedia.keys.toList();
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
  Future<List<String>> getDownloadedEpisodes(String sourceId, String remoteId) async =>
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

Future<void> _smoothDrag(
  WidgetTester tester,
  Offset start,
  Offset end, {
  bool longPress = false,
  int steps = 10,
}) async {
  final gesture = await tester.startGesture(start);
  if (longPress) {
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
  } else {
    await tester.pump();
  }
  for (var i = 1; i <= steps; i++) {
    await gesture.moveTo(Offset.lerp(start, end, i / steps)!);
    await tester.pump(const Duration(milliseconds: 24));
  }
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  for (final width in [375.0, 1280.0]) {
    testWidgets(
      'LibraryScreen shows Favorit chip immediately after Semua and before custom categories at ${width.toInt()}px',
      (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final backend = _V0115FakeBackend();
        backend.seedItem(
          const MediaRefDto(
            sourceId: 'ext_anime',
            id: 'fav-1',
            kind: 'anime',
            title: 'Starlight Solo',
            url: 'https://example.test/fav-1',
          ),
          const [],
        );
        backend.seedItem(
          const MediaRefDto(
            sourceId: 'ext_anime',
            id: 'cat-1',
            kind: 'anime',
            title: 'Isekai Chronicles',
            url: 'https://example.test/cat-1',
          ),
          const [1],
        );

        final controller = AppController(backend: backend);
        await controller.bootstrap();

        await tester.pumpWidget(
          _wrap(
            LibraryScreen(
              controller: controller,
              onOpenMedia: (_) {},
              onOpenSearch: () {},
              onOpenBrowse: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('library_category_favorit')),
          findsOneWidget,
        );
        expect(find.text('Favorit'), findsOneWidget);
        expect(find.text('Favorit · sementara'), findsNothing);

        final semuaRect = tester.getRect(find.text('Semua'));
        final favoritRect = tester.getRect(
          find.byKey(const ValueKey('library_category_favorit')),
        );
        final isekaiRect = tester.getRect(find.text('Isekai'));

        expect(semuaRect.right, lessThan(favoritRect.left));
        expect(favoritRect.right, lessThan(isekaiRect.left));

        // Tapping Favorit filters Library to uncategorized items only.
        await tester.tap(find.byKey(const ValueKey('library_category_favorit')));
        await tester.pumpAndSettle();
        expect(find.text('Starlight Solo'), findsOneWidget);
        expect(find.text('Isekai Chronicles'), findsNothing);
      },
    );
  }

  testWidgets(
    'CategorySettingsSection removes arrows, configures auto-scroll, and persists drag reorders (grip + hold-drag)',
    (tester) async {
      tester.view.physicalSize = const Size(375, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final backend = _V0115FakeBackend();
      final controller = AppController(backend: backend);
      await controller.bootstrap();

      await tester.pumpWidget(
        _wrap(
          SingleChildScrollView(
            child: CategorySettingsSection(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Up/down arrow buttons must be completely gone.
      expect(find.byKey(const ValueKey('cat_up_1')), findsNothing);
      expect(find.byKey(const ValueKey('cat_up_2')), findsNothing);
      expect(find.byKey(const ValueKey('cat_down_1')), findsNothing);
      expect(find.byKey(const ValueKey('cat_down_2')), findsNothing);

      // Hint text and ReorderableListView configuration.
      expect(
        find.text('Tahan dan geser kategori untuk mengubah urutan'),
        findsOneWidget,
      );
      final listFinder = find.byKey(const ValueKey('category_reorder_list'));
      expect(listFinder, findsOneWidget);
      final listWidget = tester.widget<ReorderableListView>(listFinder);
      expect(listWidget.autoScrollerVelocityScalar, isNotNull);
      expect(listWidget.autoScrollerVelocityScalar!, greaterThan(0));
      expect(listWidget.buildDefaultDragHandles, isFalse);

      // 1. Immediate drag DOWN via grip handle: move Isekai (id=1) below Shounen (id=2).
      final grip1 = tester.getCenter(find.byKey(const ValueKey('cat_drag_1')));
      final row2Bottom =
          tester.getBottomLeft(find.byKey(const ValueKey('cat_row_2'))).dy;
      await _smoothDrag(
        tester,
        grip1,
        Offset(grip1.dx, row2Bottom - 10),
      );
      expect(backend.reorderedLog.last, 'anime:2,1,3');

      // 2. Delayed hold-and-drag UP via row body: hold Slice of Life (id=3) and move above Shounen (id=2).
      final row3Text = tester.getCenter(find.text('Slice of Life'));
      final topRowY =
          tester.getCenter(find.byKey(const ValueKey('cat_row_2'))).dy;
      await _smoothDrag(
        tester,
        row3Text,
        Offset(row3Text.dx, topRowY),
        longPress: true,
      );
      expect(backend.reorderedLog.last, 'anime:3,2,1');
    },
  );

  testWidgets(
    'CategorySettingsSection long list (15 items) stays bounded, overflow-free at 375/768/1280px, and supports scroll + reorder',
    (tester) async {
      final backend = _V0115FakeBackend();
      backend.categoriesByKind['anime'] = List.generate(
        15,
        (i) => CategoryDto(
          id: i + 1,
          kind: 'anime',
          name: 'Kategori ${i + 1}',
          sortOrder: i,
        ),
      );
      final controller = AppController(backend: backend);
      await controller.bootstrap();

      for (final size in const [
        Size(375, 800),
        Size(768, 900),
        Size(1280, 800),
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          _wrap(
            SingleChildScrollView(
              child: CategorySettingsSection(controller: controller),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester.takeException(),
          isNull,
          reason: 'Zero overflow expected at ${size.width.toInt()}px',
        );
        final listFinder = find.byKey(const ValueKey('category_reorder_list'));
        expect(listFinder, findsOneWidget);
        final listSize = tester.getSize(listFinder);
        expect(listSize.height, lessThanOrEqualTo(360.0));
      }

      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Scroll inside bounded ReorderableListView to reveal Kategori 15, then drag it above Kategori 14.
      final listScrollable = find.descendant(
        of: find.byKey(const ValueKey('category_reorder_list')),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text('Kategori 15'),
        120,
        scrollable: listScrollable,
      );
      await tester.pumpAndSettle();
      expect(find.text('Kategori 15'), findsOneWidget);

      final grip15 = tester.getCenter(find.byKey(const ValueKey('cat_drag_15')));
      final row14Y =
          tester.getCenter(find.byKey(const ValueKey('cat_row_14'))).dy;
      await _smoothDrag(
        tester,
        grip15,
        Offset(grip15.dx, row14Y),
      );

      expect(
        backend.reorderedLog.last,
        'anime:1,2,3,4,5,6,7,8,9,10,11,12,13,15,14',
      );
    },
  );
}
