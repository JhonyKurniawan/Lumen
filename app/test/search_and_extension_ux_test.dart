import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/screens/extensions_screen.dart';
import 'package:lumen_app/screens/search_screen.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';
import 'package:lumen_app/theme/lumen_theme.dart';
import 'package:lumen_app/widgets/lumen_controls.dart';

import 'hub_stub_mixin.dart';

// Valid 1x1 transparent PNG bytes.
final _samplePngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

class _UxFakeBackend with HubBackendStub implements LumenBackend {
  _UxFakeBackend({
    required this.installed,
    required this.available,
    this.initialKind = 'video',
    this.cachedIconPath,
  });

  final List<InstalledExtensionDto> installed;
  final List<AvailableExtensionDto> available;
  final String initialKind;
  final String? cachedIconPath;
  final List<String> calls = [];

  List<MediaRefDto> _makeItems(
    String sourceId,
    String kind,
    String prefix,
    int page,
    int count,
  ) {
    return List.generate(count, (i) {
      final n = (page - 1) * count + i + 1;
      return MediaRefDto(
        sourceId: sourceId,
        id: '$sourceId-$prefix-$n',
        kind: kind,
        title: '$prefix Item $n',
        url: 'https://example.test/$sourceId/$n',
      );
    });
  }

  @override
  String coreVersion() => 'Lumen Core v0.2.1';
  @override
  Future<void> initCore(String appDir) async {}
  @override
  Future<List<RepoDto>> listRepos() async => const [
        RepoDto(
          url: 'file:///E:/dist/repo/index.json',
          name: 'Lumen Lokal',
          publicKey: 'abcd',
        ),
      ];
  @override
  Future<RepoDto> addRepo(String url) => throw UnimplementedError();
  @override
  Future<List<AvailableExtensionDto>> listAvailableExtensions() async =>
      List.of(available);
  @override
  Future<List<InstalledExtensionDto>> listInstalledExtensions() async =>
      List.of(installed);

  @override
  Future<InstalledExtensionDto> installExtension(String extId) async {
    final avail = available.firstWhere((e) => e.id == extId);
    final updated = InstalledExtensionDto(
      id: avail.id,
      name: avail.name,
      version: avail.version,
      kinds: avail.kinds,
      abiVersion: avail.abiVersion,
      enabled: true,
      repoUrl: avail.repoUrl,
      settings: const {},
      health: 'healthy',
      sha256: avail.sha256,
      iconUrl: avail.iconUrl,
    );
    installed.removeWhere((e) => e.id == extId);
    installed.add(updated);
    return updated;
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
  Future<List<FilterDefDto>> extFilters(String extId) async => const [
        FilterDefDto(
          key: 'sort',
          label: 'Urutkan',
          kind: 'select',
          options: [
            FilterOptionDto(value: '', label: 'Default'),
            FilterOptionDto(value: 'rating', label: 'Rating tertinggi'),
          ],
          defaultValue: '',
        ),
      ];

  @override
  Future<MediaPageDto> extSearch(String extId, String query, int page) async {
    calls.add('extSearch:$extId:$query:$page');
    final kind = installed.firstWhere((e) => e.id == extId).kinds.first;
    return MediaPageDto(
      items: _makeItems(extId, kind, 'Hasil', page, 6),
      hasNext: page < 2,
    );
  }

  @override
  Future<List<GlobalSearchGroupDto>> searchGlobal(String kind, String query) async {
    calls.add('searchGlobal:$kind:$query');
    final matching =
        installed.where((e) => e.enabled && e.kinds.contains(kind)).toList();
    return [
      for (final ext in matching)
        GlobalSearchGroupDto(
          sourceId: ext.id,
          sourceName: ext.name,
          items: _makeItems(ext.id, kind, ext.name, 1, 6),
          hasNext: true,
        ),
    ];
  }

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
  Future<Map<String, String>> getAllSettings() async => {
        'theme': 'light',
        'last_kind': initialKind,
      };
  @override
  Future<void> setSetting(String key, String value) async {}
  @override
  Future<String?> cacheCoverImage(String url) async => cachedIconPath;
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

Widget _wrap(Widget child) => MaterialApp(
      theme: LumenTheme.light(),
      home: Scaffold(body: child),
    );

void main() {
  testWidgets(
      'ExtensionsScreen hides Perbarui and shows Terpasang badge once updated',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tmpDir = Directory.systemTemp.createTempSync('lumen_ext_icon_test_');
    addTearDown(() => tmpDir.deleteSync(recursive: true));
    final pngFile = File('${tmpDir.path}/r34v.png')
      ..writeAsBytesSync(_samplePngBytes);

    final backend = _UxFakeBackend(
      cachedIconPath: pngFile.path,
      installed: [
        const InstalledExtensionDto(
          id: 'rule34video',
          name: 'Rule34Video',
          version: '0.2.0',
          kinds: ['video'],
          abiVersion: 1,
          enabled: true,
          settings: {},
          health: 'healthy',
          sha256: 'oldhash',
          iconUrl: 'https://rule34video.com/apple-touch-icon.png',
        ),
      ],
      available: [
        const AvailableExtensionDto(
          repoUrl: 'file:///E:/dist/repo/index.json',
          id: 'rule34video',
          name: 'Rule34Video',
          version: '0.2.1',
          abiVersion: 1,
          kinds: ['video'],
          sha256: 'newhash',
          iconUrl: 'https://rule34video.com/apple-touch-icon.png',
        ),
        const AvailableExtensionDto(
          repoUrl: 'file:///E:/dist/repo/index.json',
          id: 'otakudesu',
          name: 'Otakudesu',
          version: '0.2.1',
          abiVersion: 1,
          kinds: ['anime'],
          sha256: 'otakuhash',
          iconUrl: 'https://otakudesu.blog/wp-content/uploads/2017/06/Logo-1.png',
        ),
      ],
    );

    final controller = AppController(backend: backend);
    await controller.bootstrap();

    await tester.pumpWidget(_wrap(ExtensionsScreen(controller: controller)));
    await tester.pumpAndSettle();

    // Switch to Tersedia tab.
    await tester.tap(find.text('Tersedia'));
    await tester.pumpAndSettle();

    expect(find.text('Video · v0.2.0 → v0.2.1'), findsOneWidget);
    expect(find.text('Perbarui'), findsOneWidget);
    expect(find.text('Pasang'), findsOneWidget);

    // Tap Perbarui -> updates to v0.2.1 + newhash -> Perbarui MUST disappear, replaced by Terpasang badge.
    await tester.tap(find.text('Perbarui'));
    await tester.pumpAndSettle();

    expect(find.text('Perbarui'), findsNothing);
    expect(find.text('Video · v0.2.1'), findsOneWidget);
    // "Terpasang" appears in the segmented tab AND as the status pill for Rule34Video.
    expect(find.text('Terpasang'), findsNWidgets(2));
    expect(find.text('Pasang'), findsOneWidget);
  });

  testWidgets(
      'Global SearchScreen with 1 active source upgrades to paginated vertical grid + Filter',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final backend = _UxFakeBackend(
      initialKind: 'video',
      installed: [
        const InstalledExtensionDto(
          id: 'rule34video',
          name: 'Rule34Video',
          version: '0.2.1',
          kinds: ['video'],
          abiVersion: 1,
          enabled: true,
          settings: {},
          health: 'healthy',
        ),
      ],
      available: const [],
    );
    final controller = AppController(backend: backend);
    await controller.bootstrap();

    await tester.pumpWidget(
      _wrap(
        SearchScreen(
          controller: controller,
          initialQuery: 'blender',
          onBack: () {},
          onOpenMedia: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(backend.calls, ['extSearch:rule34video:blender:1']);
    expect(find.byType(SliverGrid), findsOneWidget);
    expect(find.text('Filter'), findsOneWidget);
    expect(find.text('6 hasil'), findsOneWidget);
    expect(find.text('Muat lebih banyak'), findsOneWidget);

    await tester.tap(find.text('Muat lebih banyak'));
    await tester.pumpAndSettle();

    expect(
      backend.calls,
      ['extSearch:rule34video:blender:1', 'extSearch:rule34video:blender:2'],
    );
    expect(find.text('12 hasil'), findsOneWidget);
    expect(find.text('Semua halaman sudah dimuat.'), findsOneWidget);
  });

  testWidgets(
      'Global SearchScreen with 2+ Film/Anime sources renders vertical GridViews and Lihat semua drilldown',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final backend = _UxFakeBackend(
      initialKind: 'film',
      installed: [
        const InstalledExtensionDto(
          id: 'film-a',
          name: 'Film Alpha',
          version: '0.1.0',
          kinds: ['film'],
          abiVersion: 1,
          enabled: true,
          settings: {},
          health: 'healthy',
        ),
        const InstalledExtensionDto(
          id: 'film-b',
          name: 'Film Beta',
          version: '0.1.0',
          kinds: ['film'],
          abiVersion: 1,
          enabled: true,
          settings: {},
          health: 'healthy',
        ),
      ],
      available: const [],
    );
    final controller = AppController(backend: backend);
    await controller.bootstrap();

    InstalledExtensionDto? drilledSource;
    String? drilledQuery;

    await tester.pumpWidget(
      _wrap(
        SearchScreen(
          controller: controller,
          initialQuery: 'matrix',
          onBack: () {},
          onOpenMedia: (_) {},
          onOpenSourceSearch: (src, q) {
            drilledSource = src;
            drilledQuery = q;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(backend.calls, ['searchGlobal:film:matrix']);
    expect(find.byType(GridView), findsNWidgets(2));
    expect(find.text('Lihat semua'), findsNWidgets(2));
    expect(find.text('Lihat lebih banyak di Film Alpha'), findsOneWidget);

    await tester.tap(find.text('Lihat semua').first);
    await tester.pumpAndSettle();

    expect(drilledSource?.id, 'film-a');
    expect(drilledQuery, 'matrix');
  });

  testWidgets('LumenSourceMark renders cached website PNG icon and falls back cleanly',
      (tester) async {
    final tmpDir = Directory.systemTemp.createTempSync('lumen_icon_test_');
    addTearDown(() => tmpDir.deleteSync(recursive: true));
    final pngFile = File('${tmpDir.path}/site_icon.png')
      ..writeAsBytesSync(_samplePngBytes);

    await tester.pumpWidget(
      _wrap(
        Row(
          children: [
            LumenSourceMark(
              id: 'rule34video',
              name: 'Rule34Video',
              iconUrl: 'https://rule34video.com/apple-touch-icon.png',
              cacheLoader: (_) async => pngFile.path,
            ),
            const LumenSourceMark(
              id: 'noicon',
              name: 'TanpaIkon',
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsOneWidget);
    expect(find.text('T'), findsOneWidget);
  });
}
