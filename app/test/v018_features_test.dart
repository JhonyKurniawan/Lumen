import 'dart:async';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show Int64List;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/platform/system_media_controls.dart';
import 'package:lumen_app/player/player_controller.dart';
import 'package:lumen_app/player/player_engine.dart';
import 'package:lumen_app/screens/category_settings_section.dart';
import 'package:lumen_app/screens/library_screen.dart';
import 'package:lumen_app/screens/search_screen.dart';
import 'package:lumen_app/screens/source_home_screen.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';
import 'package:lumen_app/theme/lumen_theme.dart';
import 'package:lumen_app/widgets/category_picker_sheet.dart';

import 'hub_stub_mixin.dart';

class _FakeSystemAdapter implements SystemMediaAdapter {
  _FakeSystemAdapter({
    required this.osVolume,
    required this.osBrightness,
  });

  double osVolume;
  double osBrightness;
  double? windowBrightness;
  bool restoredBrightness = false;

  @override
  Future<double?> getSystemVolume() async => osVolume;

  @override
  Future<bool> setSystemVolume(double volume0To1) async {
    osVolume = volume0To1;
    return true;
  }

  @override
  Future<double?> getSystemBrightness() async => osBrightness;

  @override
  Future<bool> setWindowBrightness(double brightness0To1) async {
    windowBrightness = brightness0To1;
    restoredBrightness = false;
    return true;
  }

  @override
  Future<void> restoreWindowBrightness() async {
    windowBrightness = null;
    restoredBrightness = true;
  }
}

class _FakeEngine implements LumenPlayerEngine {
  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration>.broadcast();
  final _play = StreamController<bool>.broadcast();
  final _buf = StreamController<bool>.broadcast();
  final _err = StreamController<String>.broadcast();
  double lastEngineVolume = 100;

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
  bool get isPlaying => false;
  @override
  double get volume => lastEngineVolume;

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
  Future<void> setVolume(double volume0To200) async {
    lastEngineVolume = volume0To200;
  }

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

class _V018FakeBackend with HubBackendStub implements LumenBackend {
  final Map<String, String> settings = {
    'theme': 'light',
    'library_view': 'grid',
    'last_kind': 'anime',
  };

  int _nextCatId = 100;
  final Map<String, List<CategoryDto>> categoriesByKind = {
    'anime': [
      const CategoryDto(id: 1, kind: 'anime', name: 'Action', sortOrder: 0),
      const CategoryDto(id: 2, kind: 'anime', name: 'Comedy', sortOrder: 1),
      const CategoryDto(id: 3, kind: 'anime', name: 'Drama', sortOrder: 2),
    ],
    'video': List.generate(
      15,
      (i) => CategoryDto(
        id: 20 + i,
        kind: 'video',
        name: 'Kategori ${i + 1}',
        sortOrder: i,
      ),
    ),
    'film': [],
  };

  final Map<String, MediaRefDto> libraryMedia = {};
  final Map<String, List<int>> mediaCats = {};
  final Set<String> downloadedKeys = {};
  final List<(String, bool)> deletedLog = [];
  final List<String> reorderedLog = [];

  void seedLibraryItem(
    MediaRefDto media,
    List<int> cats, {
    bool downloaded = false,
  }) {
    final k = '${media.sourceId}:${media.id}';
    libraryMedia[k] = media;
    mediaCats[k] = List.of(cats);
    if (downloaded) downloadedKeys.add(k);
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
  Future<List<AvailableExtensionDto>> listAvailableExtensions() async => const [];
  @override
  Future<List<InstalledExtensionDto>> listInstalledExtensions() async => const [
        InstalledExtensionDto(
          id: 'ext_a',
          name: 'AlphaAnime',
          version: '0.2.0',
          kinds: ['anime'],
          abiVersion: 1,
          enabled: true,
          settings: {},
          health: 'healthy',
        ),
        InstalledExtensionDto(
          id: 'ext_b',
          name: 'BetaAnime',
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
      const MediaPageDto(items: [], hasNext: false);
  @override
  Future<MediaPageDto> extSearch(String extId, String query, int page) async =>
      extPopular(extId, page);
  @override
  Future<List<FilterDefDto>> extFilters(String extId) async => const [
        FilterDefDto(
          key: 'genre',
          label: 'Genre',
          kind: 'select',
          options: [
            FilterOptionDto(value: '', label: 'Semua'),
            FilterOptionDto(value: 'action', label: 'Action'),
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
  ) async =>
      extPopular(extId, page);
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
    final baseEntries = libraryMedia.entries.where((e) {
      if (e.value.kind != kind) return false;
      if (sourceFilter != null && e.value.sourceId != sourceFilter) {
        return false;
      }
      final hasDl = downloadedKeys.contains(e.key);
      if (downloadFilter == 'downloaded' && !hasDl) return false;
      if (downloadFilter == 'not_downloaded' && hasDl) return false;
      return true;
    }).toList();

    final allCats = List<CategoryDto>.of(categoriesByKind[kind] ?? const []);
    final isFiltered = sourceFilter != null || downloadFilter != 'all';
    final visibleCats = isFiltered
        ? allCats
            .where((c) => baseEntries
                .any((e) => (mediaCats[e.key] ?? const []).contains(c.id)))
            .toList()
        : allCats;

    final hasFav = baseEntries.any((e) => (mediaCats[e.key] ?? const []).isEmpty);

    final matching = baseEntries.where((e) {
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
        downloadedCount: downloadedKeys.contains(e.key) ? 1 : 0,
      );
    }).toList();

    return LibraryViewDto(
      items: matching,
      categories: visibleCats,
      hasVirtualFavorites: hasFav,
    );
  }

  @override
  Future<List<CategoryDto>> listCategories(String kind) async =>
      List.of(categoriesByKind[kind] ?? const []);

  @override
  Future<CategoryDto> createCategory(String kind, String name) async {
    final list = categoriesByKind.putIfAbsent(kind, () => []);
    final created = CategoryDto(
      id: ++_nextCatId,
      kind: kind,
      name: name,
      sortOrder: list.length,
    );
    list.add(created);
    return created;
  }

  @override
  Future<void> renameCategory(int categoryId, String newName) async {
    for (final list in categoriesByKind.values) {
      final idx = list.indexWhere((c) => c.id == categoryId);
      if (idx >= 0) {
        final old = list[idx];
        list[idx] = CategoryDto(
          id: old.id,
          kind: old.kind,
          name: newName,
          sortOrder: old.sortOrder,
        );
      }
    }
  }

  @override
  Future<void> reorderCategories(String kind, List<int> orderedIds) async {
    reorderedLog.add('$kind:${orderedIds.join(',')}');
    final list = categoriesByKind[kind];
    if (list == null) return;
    final byId = {for (final c in list) c.id: c};
    final next = <CategoryDto>[];
    for (var i = 0; i < orderedIds.length; i++) {
      final c = byId[orderedIds[i]];
      if (c != null) {
        next.add(CategoryDto(id: c.id, kind: c.kind, name: c.name, sortOrder: i));
      }
    }
    categoriesByKind[kind] = next;
  }

  @override
  Future<void> deleteCategory(int categoryId) async {
    for (final list in categoriesByKind.values) {
      list.removeWhere((c) => c.id == categoryId);
    }
  }

  @override
  Future<int> addToLibrary(MediaRefDto media, List<int> categoryIds) async {
    final k = '${media.sourceId}:${media.id}';
    libraryMedia[k] = media;
    mediaCats[k] = List.of(categoryIds);
    return 1;
  }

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
  }) async {
    final k = '$sourceId:$remoteId';
    deletedLog.add((k, deleteFiles));
    libraryMedia.remove(k);
    mediaCats.remove(k);
    if (deleteFiles) downloadedKeys.remove(k);
  }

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
      downloadedKeys.contains('$sourceId:$remoteId');
  @override
  Future<int> runAutoDeleteNow() async => 0;
}

Widget _wrap(Widget child) => MaterialApp(
      theme: LumenTheme.light(),
      home: Scaffold(body: child),
    );

void main() {
  test('LumenPlayerController syncs system volume/brightness and restores on exit',
      () async {
    final adapter = _FakeSystemAdapter(osVolume: 0.40, osBrightness: 0.25);
    SystemMediaControls.setAdapterForTest(adapter);
    addTearDown(() => SystemMediaControls.setAdapterForTest(null));

    final backend = _V018FakeBackend();
    final appCtrl = AppController(backend: backend);
    await appCtrl.bootstrap();
    final engine = _FakeEngine();

    final player = LumenPlayerController(
      appController: appCtrl,
      media: const MediaRefDto(
        sourceId: 'ext_a',
        id: 'v1',
        kind: 'video',
        title: 'Demo',
        url: 'https://example.test/v1',
      ),
      episodes: const [EpisodeDto(id: 'v1', number: 1, title: 'Demo')],
      initialEpisodeIndex: 0,
      engineFactory: () => engine,
    );

    await player.snapshotSystemControls();
    expect(player.volume, closeTo(40.0, 0.01));
    expect(player.brightness, closeTo(0.25, 0.01));
    expect(player.usesNativeBrightness, isTrue);
    expect(engine.lastEngineVolume, closeTo(100.0, 0.01));

    // Raise volume to 75% -> updates OS volume to 0.75, engine stays unity 100%.
    await player.setVolume(75);
    expect(adapter.osVolume, closeTo(0.75, 0.01));
    expect(engine.lastEngineVolume, closeTo(100.0, 0.01));

    // Boost volume if platform supports >100% (Android) or clamp at 100% (Windows).
    await player.setVolume(150);
    expect(adapter.osVolume, closeTo(1.0, 0.01));
    expect(engine.lastEngineVolume, closeTo(player.maxVolume > 100 ? 150.0 : 100.0, 0.01));

    // Change brightness -> updates native window brightness.
    player.adjustBrightness(0.60);
    await Future<void>.delayed(Duration.zero);
    expect(adapter.windowBrightness, closeTo(0.85, 0.01));

    // Exit / close -> restores original OS volume (0.40) and system brightness.
    await player.close();
    expect(adapter.osVolume, closeTo(0.40, 0.01));
    expect(adapter.restoredBrightness, isTrue);
    player.dispose();
  });

  testWidgets(
      'Category picker sheet with 15 categories keeps Batal/Simpan pinned on 375x667',
      (tester) async {
    tester.view.physicalSize = const Size(375, 667);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final backend = _V018FakeBackend();
    final controller = AppController(backend: backend);
    await controller.bootstrap();

    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (ctx) => Center(
            child: ElevatedButton(
              onPressed: () => showCategoryPickerSheet(
                context: ctx,
                controller: controller,
                media: const MediaRefDto(
                  sourceId: 'r34',
                  id: 'vid-1',
                  kind: 'video',
                  title: 'Long Video Title For Mobile Test',
                  url: 'https://example.test/vid-1',
                ),
              ),
              child: const Text('Buka'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('category_picker_list_scroll')), findsOneWidget);
    expect(find.text('Buat kategori baru'), findsOneWidget);
    expect(find.text('Batal'), findsOneWidget);
    expect(find.text('Simpan'), findsOneWidget);

    // Ensure Batal & Simpan buttons fit completely inside 667px screen height!
    final simpanRect = tester.getRect(find.text('Simpan'));
    final batalRect = tester.getRect(find.text('Batal'));
    expect(simpanRect.bottom, lessThanOrEqualTo(667.0));
    expect(batalRect.bottom, lessThanOrEqualTo(667.0));

    // Scroll down the category list to reach Kategori 15.
    await tester.scrollUntilVisible(
      find.text('Kategori 15'),
      120,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey('category_picker_list_scroll')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('Kategori 15'), findsOneWidget);
  });

  testWidgets('CategorySettingsSection supports add, rename, reorder & delete',
      (tester) async {
    tester.view.physicalSize = const Size(375, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final backend = _V018FakeBackend();
    final controller = AppController(backend: backend);
    await controller.bootstrap();

    await tester.pumpWidget(
      _wrap(SingleChildScrollView(child: CategorySettingsSection(controller: controller))),
    );
    await tester.pumpAndSettle();

    expect(find.text('Action'), findsOneWidget);
    expect(find.text('Comedy'), findsOneWidget);

    // Reorder via drag-and-drop: drag Comedy (id=2) grip handle smoothly above Action (id=1).
    expect(find.byKey(const ValueKey('cat_up_2')), findsNothing);
    expect(find.byKey(const ValueKey('cat_down_1')), findsNothing);
    final dragHandle = find.byKey(const ValueKey('cat_drag_2'));
    expect(dragHandle, findsOneWidget);
    final start = tester.getCenter(dragHandle);
    final target = Offset(
      start.dx,
      tester.getCenter(find.byKey(const ValueKey('cat_row_1'))).dy,
    );
    final gesture = await tester.startGesture(start);
    await tester.pump();
    for (var s = 1; s <= 8; s++) {
      await gesture.moveTo(Offset.lerp(start, target, s / 8)!);
      await tester.pump(const Duration(milliseconds: 24));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(backend.reorderedLog.last, 'anime:2,1,3');

    // Add new category.
    await tester.tap(find.byKey(const ValueKey('category_settings_add_btn')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('category_settings_name_field')),
      'Sci-Fi',
    );
    await tester.tap(find.text('Tambah').last);
    await tester.pumpAndSettle();
    expect(find.text('Sci-Fi'), findsOneWidget);

    // Rename Action (id=1) -> Aksi.
    await tester.tap(find.byKey(const ValueKey('cat_rename_1')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('category_settings_name_field')),
      'Aksi',
    );
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(find.text('Aksi'), findsOneWidget);

    // Delete Drama (id=3).
    await tester.tap(find.byKey(const ValueKey('cat_delete_3')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hapus'));
    await tester.pumpAndSettle();
    expect(find.text('Drama'), findsNothing);
  });

  testWidgets(
      'LibraryScreen persists filters across remount, hides empty categories & supports bulk delete/category',
      (tester) async {
    tester.view.physicalSize = const Size(400, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final backend = _V018FakeBackend();
    backend.seedLibraryItem(
      const MediaRefDto(
        sourceId: 'ext_a',
        id: 'm1',
        kind: 'anime',
        title: 'Alpha Action',
        url: 'https://example.test/m1',
      ),
      [1],
      downloaded: true,
    );
    backend.seedLibraryItem(
      const MediaRefDto(
        sourceId: 'ext_b',
        id: 'm2',
        kind: 'anime',
        title: 'Beta Comedy',
        url: 'https://example.test/m2',
      ),
      [2],
    );

    final controller = AppController(backend: backend);
    await controller.bootstrap();

    Widget buildLibrary(Key key) => _wrap(
          LibraryScreen(
            key: key,
            controller: controller,
            onOpenMedia: (_) {},
            onOpenBrowse: () {},
            onOpenSearch: () {},
          ),
        );

    await tester.pumpWidget(buildLibrary(const ValueKey('lib_mount_1')));
    await tester.pumpAndSettle();

    // Unfiltered: both Action and Comedy category chips are shown.
    expect(find.text('Action'), findsOneWidget);
    expect(find.text('Comedy'), findsOneWidget);

    // Filter by AlphaAnime (ext_a) -> Comedy has 0 matching items, so it must disappear!
    await tester.tap(find.byTooltip('Urutkan dan filter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Semua ekstensi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AlphaAnime').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Terapkan'));
    await tester.pumpAndSettle();

    expect(find.text('Alpha Action'), findsOneWidget);
    expect(find.text('Beta Comedy'), findsNothing);
    expect(find.text('Action'), findsOneWidget);
    expect(find.text('Comedy'), findsNothing);

    // Simulate switching bottom tab & returning (remount with new Key) -> filter MUST persist!
    await tester.pumpWidget(_wrap(const SizedBox.shrink()));
    await tester.pumpAndSettle();
    await tester.pumpWidget(buildLibrary(const ValueKey('lib_mount_2')));
    await tester.pumpAndSettle();

    expect(find.text('Alpha Action'), findsOneWidget);
    expect(find.text('Beta Comedy'), findsNothing);
    expect(find.text('Comedy'), findsNothing);

    // Long-press Alpha Action -> enters multi-select mode -> bulk change category to Drama (3).
    await tester.longPress(find.text('Alpha Action'));
    await tester.pumpAndSettle();
    expect(find.text('1 dipilih'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('library_bulk_category_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Drama'));
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(backend.mediaCats['ext_a:m1'], [3]);

    // Bulk delete with downloaded item -> shows download checkbox + deletes with deleteFiles=true.
    await tester.longPress(find.text('Alpha Action'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('library_bulk_delete_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bulk_delete_files_checkbox')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('bulk_delete_files_checkbox')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bulk_delete_confirm_btn')));
    await tester.pumpAndSettle();

    expect(backend.deletedLog, [('ext_a:m1', true)]);
  });

  testWidgets(
      'SourceHomeScreen & SearchScreen show focus-gated search clear X and support multi-select add to library',
      (tester) async {
    tester.view.physicalSize = const Size(420, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final backend = _V018FakeBackend();
    final controller = AppController(backend: backend);
    await controller.bootstrap();
    final source = controller.installedExtensions.first;

    // 1) SearchScreen with initial query: X is hidden until user clicks/focuses the field.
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

    expect(find.byKey(const ValueKey('search_clear_btn')), findsNothing);
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('search_clear_btn')), findsOneWidget);

    // Tap X -> clears search text immediately & hides X.
    await tester.tap(find.byKey(const ValueKey('search_clear_btn')));
    await tester.pumpAndSettle();
    expect(find.text('star'), findsNothing);
    expect(find.byKey(const ValueKey('search_clear_btn')), findsNothing);

    // 2) SourceHomeScreen multi-select -> checkboxes + Tambah ke Library adds both items!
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

    await tester.longPress(find.text('Star Blade').last);
    await tester.pumpAndSettle();
    expect(find.text('1 dipilih'), findsOneWidget);

    await tester.tap(find.text('Moon Runner'));
    await tester.pumpAndSettle();
    expect(find.text('2 dipilih'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ext_bulk_add_library_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Action'));
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();

    expect(backend.libraryMedia.containsKey('ext_a:ep-1'), isTrue);
    expect(backend.libraryMedia.containsKey('ext_a:ep-2'), isTrue);
    expect(backend.mediaCats['ext_a:ep-1'], [1]);
    expect(backend.mediaCats['ext_a:ep-2'], [1]);
  });
}
