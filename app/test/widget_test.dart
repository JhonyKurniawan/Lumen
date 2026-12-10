import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/main.dart';
import 'package:lumen_app/shell/navigation_model.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/src/rust/frb_generated.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';
import 'package:lumen_app/theme/lumen_theme.dart';

import 'hub_stub_mixin.dart';

class _FakeBackend with HubBackendStub implements LumenBackend {
  _FakeBackend({this.failNetwork = false});

  final bool failNetwork;
  final Map<String, String> _settings = {
    'theme': 'light',
    'library_view': 'grid',
    'last_kind': 'anime',
    'player_auto_next': 'true',
    'player_auto_skip': 'false',
    'player_speed': '1x',
    'dl_where_lan': 'pc',
    'dl_where_away': 'queue',
    'dl_auto_delete': 'false',
    'dl_auto_delete_days': '7',
  };
  final List<CategoryDto> _cats = [
    const CategoryDto(id: 1, kind: 'anime', name: 'Lagi ditonton', sortOrder: 0),
  ];
  final Map<String, List<int>> _libCats = {};
  final Map<String, MediaRefDto> _libMedia = {};

  final MediaRefDto sampleAnime = const MediaRefDto(
    sourceId: 'otakudesu',
    id: 'sayonara-lara-sub-indo',
    kind: 'anime',
    title: 'Sayonara Lara',
    coverUrl: null,
    url: 'https://otakudesu.blog/anime/sayonara-lara-sub-indo/',
  );

  @override
  String coreVersion() => 'Lumen Core v0.1.0';

  @override
  Future<void> initCore(String appDir) async {}

  @override
  Future<List<RepoDto>> listRepos() async => const [
        RepoDto(
          url: 'https://repo.example.test/index.json',
          name: 'Repo Contoh',
          publicKey: 'abcd',
        ),
      ];

  @override
  Future<RepoDto> addRepo(String url) async =>
      RepoDto(url: url, name: 'Repo Baru', publicKey: 'abcd');

  @override
  Future<List<AvailableExtensionDto>> listAvailableExtensions() async => const [
        AvailableExtensionDto(
          repoUrl: 'https://repo.example.test/index.json',
          id: 'otakudesu',
          name: 'Otakudesu',
          version: '0.1.0',
          abiVersion: 1,
          kinds: ['anime'],
          sha256: 'deadbeef',
        ),
      ];

  @override
  Future<List<InstalledExtensionDto>> listInstalledExtensions() async => const [
        InstalledExtensionDto(
          id: 'otakudesu',
          name: 'Otakudesu',
          version: '0.1.0',
          kinds: ['anime'],
          abiVersion: 1,
          enabled: true,
          repoUrl: 'https://repo.example.test/index.json',
          settings: {'base_url': 'https://otakudesu.blog'},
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
  Future<void> setExtensionSetting(String extId, String key, String value) async {}

  @override
  Future<List<HomeSectionDto>> extHome(String extId, int page) async {
    if (failNetwork) throw Exception('Jaringan terputus saat memuat beranda');
    return [HomeSectionDto(title: 'On-going Terbaru', items: [sampleAnime])];
  }

  @override
  Future<MediaPageDto> extPopular(String extId, int page) async {
    if (failNetwork) throw Exception('Jaringan terputus saat memuat daftar');
    return MediaPageDto(items: [sampleAnime], hasNext: true);
  }

  @override
  Future<MediaPageDto> extLatest(String extId, int page) async {
    if (failNetwork) throw Exception('Jaringan terputus');
    return MediaPageDto(items: [sampleAnime], hasNext: true);
  }

  @override
  Future<MediaPageDto> extSearch(String extId, String query, int page) async {
    if (failNetwork) throw Exception('Gagal parse hasil pencarian');
    return MediaPageDto(items: [sampleAnime], hasNext: false);
  }

  @override
  Future<List<GlobalSearchGroupDto>> searchGlobal(String kind, String query) async =>
      [
        GlobalSearchGroupDto(
          sourceId: 'otakudesu',
          sourceName: 'Otakudesu',
          items: [sampleAnime],
        ),
      ];

  @override
  Future<MediaDetailsDto> extDetails(String extId, String mediaId) async {
    if (failNetwork) throw Exception('Gagal memuat detail anime');
    return MediaDetailsDto(
      reference: sampleAnime,
      synopsis: 'Kisah putri duyung Lara di darat.',
      genres: const ['Drama', 'Romance'],
      status: 'Completed',
      year: 2026,
      rating: 7.65,
      duration: '24 Menit',
    );
  }

  @override
  Future<List<EpisodeDto>> extEpisodes(String extId, String mediaId) async =>
      const [
        EpisodeDto(id: 'ep-1', number: 1, title: 'Sayonara Lara Episode 1'),
        EpisodeDto(id: 'ep-2', number: 2, title: 'Sayonara Lara Episode 2'),
      ];

  @override
  Future<List<MediaRefDto>> extRelated(String extId, String mediaId) async =>
      const [];

  @override
  Future<List<ScheduleDayDto>> extSchedule(String extId) async => [
        ScheduleDayDto(weekday: 'Senin', items: [sampleAnime]),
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
    final hasFav = _libCats.values.any((c) => c.isEmpty);
    final items = <LibraryItemDto>[];
    var id = 1;
    for (final entry in _libMedia.entries) {
      final cats = _libCats[entry.key] ?? const [];
      final match = categoryMode == 'all' ||
          (categoryMode == 'favorit' && cats.isEmpty) ||
          (categoryMode == 'category' && categoryId != null && cats.contains(categoryId));
      if (match) {
        items.add(
          LibraryItemDto(
            mediaId: id++,
            media: entry.value,
            addedAt: 1000,
            categoryIds: Int64List.fromList(cats),
            downloadedCount: 0,
          ),
        );
      }
    }
    return LibraryViewDto(
      items: items,
      categories: _cats,
      hasVirtualFavorites: hasFav,
    );
  }

  @override
  Future<List<CategoryDto>> listCategories(String kind) async => _cats;

  @override
  Future<CategoryDto> createCategory(String kind, String name) async {
    if (name.trim().toLowerCase() == 'favorit') {
      throw Exception("nama 'Favorit' dicadangkan untuk kategori sementara");
    }
    final cat = CategoryDto(
      id: _cats.length + 1,
      kind: kind,
      name: name.trim(),
      sortOrder: _cats.length,
    );
    _cats.add(cat);
    return cat;
  }

  @override
  Future<void> renameCategory(int categoryId, String newName) async {}

  @override
  Future<void> deleteCategory(int categoryId) async {}

  @override
  Future<int> addToLibrary(MediaRefDto media, List<int> categoryIds) async {
    _libMedia[media.id] = media;
    _libCats[media.id] = List.of(categoryIds);
    return 1;
  }

  @override
  Future<void> setMediaCategories(
    String sourceId,
    String remoteId,
    List<int> categoryIds,
  ) async {
    _libCats[remoteId] = List.of(categoryIds);
  }

  @override
  Future<List<int>?> getMediaLibraryCategories(
    String sourceId,
    String remoteId,
  ) async =>
      _libCats[remoteId];

  @override
  Future<void> removeFromLibrary(
    String sourceId,
    String remoteId, {
    required bool deleteFiles,
  }) async {
    _libMedia.remove(remoteId);
    _libCats.remove(remoteId);
  }

  @override
  Future<List<ContinueWatchingDto>> getContinueWatching(String kind) async =>
      const [];

  @override
  Future<List<HistoryEntryDto>> getLocalHistory(String kind, int page) async =>
      const [];

  @override
  Future<Map<String, String>> getAllSettings() async => Map.of(_settings);

  @override
  Future<void> setSetting(String key, String value) async {
    _settings[key] = value;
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
            url: 'https://video.example.test/720p.mp4',
            kind: 'mp4',
            quality: '720p',
            server: 'otakuwatch7',
            headers: {},
            subtitles: [
              SubtitleDto(
                url: 'https://video.example.test/id.vtt',
                lang: 'id',
                label: 'Indonesia',
                format: 'vtt',
              ),
            ],
          ),
          VideoSourceDto(
            url: 'https://video.example.test/480p.mp4',
            kind: 'mp4',
            quality: '480p',
            server: 'odstream',
            headers: {},
            subtitles: [],
          ),
        ],
        resumePositionMs: 0,
        durationMs: 1440000,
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
  }) async =>
      DownloadItemDto(
        id: 1,
        media: media,
        episodeId: episode.id,
        episodeNumber: episode.number,
        episodeTitle: episode.title,
        location: 'pc',
        state: 'queued',
        bytesDone: 0,
        createdAt: 1000,
      );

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

Future<void> _loadBundledFont() async {
  final loader = FontLoader('Plus Jakarta Sans');
  for (final file in const [
    'assets/fonts/PlusJakartaSans-Regular.ttf',
    'assets/fonts/PlusJakartaSans-SemiBold.ttf',
    'assets/fonts/PlusJakartaSans-Bold.ttf',
    'assets/fonts/PlusJakartaSans-ExtraBold.ttf',
  ]) {
    final bytes = File(file).readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

Future<void> _saveScreenshot(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String outPath,
) async {
  await tester.runAsync(() async {
    final boundary =
        boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    await File(outPath).writeAsBytes(data!.buffer.asUint8List());
  });
}

void main() {
  testWidgets('error jaringan tampil ramah dengan tombol coba lagi',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(backend: _FakeBackend(failNetwork: true));
    await controller.bootstrap();

    await tester.pumpWidget(
      LumenApp(controller: controller, initialDestination: NavDestination.browse),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Otakudesu'));
    await tester.pumpAndSettle();

    expect(find.text('Gagal memuat data'), findsOneWidget);
    expect(find.text('Coba lagi'), findsOneWidget);
  });

  testWidgets('setting tema terang/gelap dan responsif 375/768/1280 tanpa overflow',
      (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1.0;

    final fake = _FakeBackend();
    await fake.addToLibrary(fake.sampleAnime, const []);
    final controller = AppController(backend: fake);
    await controller.bootstrap();

    final screenshotDir = Platform.environment['LUMEN_F2_SCREENSHOT_DIR'];
    if (screenshotDir != null && screenshotDir.isNotEmpty) {
      await tester.runAsync(_loadBundledFont);
    }

    Future<void> checkScreen(
      NavDestination dest,
      Size size,
      String? fileName,
    ) async {
      final key = GlobalKey();
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: LumenApp(controller: controller, initialDestination: dest),
        ),
      );
      await tester.pumpAndSettle();
      if (screenshotDir != null && screenshotDir.isNotEmpty && fileName != null) {
        await _saveScreenshot(tester, key, '$screenshotDir/$fileName');
      }
    }

    for (final entry in const [
      (NavDestination.library, 'library'),
      (NavDestination.browse, 'browse'),
      (NavDestination.history, 'history'),
      (NavDestination.extensions, 'extensions'),
      (NavDestination.settings, 'settings'),
    ]) {
      await checkScreen(entry.$1, const Size(375, 812), 'f2_${entry.$2}_375.png');
      await checkScreen(entry.$1, const Size(768, 900), 'f2_${entry.$2}_768.png');
      await checkScreen(entry.$1, const Size(1280, 800), 'f2_${entry.$2}_1280.png');
    }

    // Verify theme switch in Settings.
    await checkScreen(NavDestination.settings, const Size(1280, 800), null);
    await tester.tap(find.text('Gelap'));
    await tester.pumpAndSettle();
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, LumenColors.dark.bg);
  });

  testWidgets('alur nyata Browse Otakudesu -> Detail -> Library (Favorit & kategori)',
      (tester) async {
    final repoUrl = Platform.environment['LUMEN_E2E_REPO_URL'];
    final screenshotDir = Platform.environment['LUMEN_F2_SCREENSHOT_DIR'];
    final dllFile = File('build/windows/x64/runner/Debug/lumen_core.dll');
    if (repoUrl == null || repoUrl.isEmpty || !dllFile.existsSync()) {
      return;
    }

    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 800);

    final tempDir = Directory.systemTemp.createTempSync('lumen_f2_e2e_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    final backend = RustLumenBackend();
    await tester.runAsync(() async {
      await _loadBundledFont();
      await RustLib.init(
        externalLibrary: ExternalLibrary.open(dllFile.absolute.path),
      );
      await backend.initCore(tempDir.path);
      await backend.addRepo(repoUrl);
      await backend.installExtension('otakudesu');
    });

    final controller = AppController(backend: backend);
    await tester.runAsync(controller.bootstrap);

    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: LumenApp(
          controller: controller,
          initialDestination: NavDestination.browse,
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> waitFor(Finder finder, {int maxSeconds = 20}) async {
      final limit = maxSeconds * 5;
      for (var i = 0; i < limit; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (finder.evaluate().isNotEmpty) return;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
      }
      await tester.pump();
    }

    // 1. Buka Otakudesu dari Browse.
    expect(find.text('Otakudesu'), findsOneWidget);
    await tester.tap(find.text('Otakudesu'));
    await waitFor(find.text('Sorotan'));
    expect(find.text('Sorotan'), findsOneWidget);
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
    await tester.pump();
    if (screenshotDir != null && screenshotDir.isNotEmpty) {
      await _saveScreenshot(tester, key, '$screenshotDir/f2_e2e_otakudesu_home.png');
    }

    // 2. Buka detail judul pertama (kartu Sorotan).
    await tester.tap(find.text('Sorotan'));
    await waitFor(find.text('Tambah ke Library'));
    expect(find.text('Tambah ke Library'), findsOneWidget);
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pump();
    if (screenshotDir != null && screenshotDir.isNotEmpty) {
      await _saveScreenshot(tester, key, '$screenshotDir/f2_e2e_detail.png');
    }

    // 3. Tambah ke Library TANPA kategori -> harus tampil di Favorit sementara.
    await tester.tap(find.text('Tambah ke Library'));
    await waitFor(find.text('Simpan'));
    await tester.tap(find.text('Simpan'));
    await waitFor(find.text('Favorit'));
    expect(find.text('Favorit'), findsOneWidget);

    // Pindah ke Library dan pastikan chip Favorit tampil.
    await tester.tap(find.text('Library').first);
    await waitFor(find.byKey(const ValueKey('library_category_favorit')));
    expect(
      find.byKey(const ValueKey('library_category_favorit')),
      findsOneWidget,
    );
    expect(find.text('Favorit'), findsOneWidget);
    expect(find.text('Favorit · sementara'), findsNothing);
    if (screenshotDir != null && screenshotDir.isNotEmpty) {
      await _saveScreenshot(tester, key, '$screenshotDir/f2_e2e_library_favorit.png');
    }

    // 4. Buka judul dari Library, buat kategori baru "Tontonan utama", simpan -> Favorit hilang!
    await tester.tap(find.text('otakudesu').first);
    await waitFor(find.text('Favorit'));
    await tester.tap(find.text('Favorit'));
    await waitFor(find.text('Simpan'));
    await tester.enterText(find.byType(TextField), 'Tontonan utama');
    await tester.tap(find.text('Simpan'));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find.text('Simpan').evaluate().isEmpty) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
    }
    await tester.pumpAndSettle();

    await tester.tap(find.text('Library').first);
    await waitFor(find.text('Tontonan utama'));
    expect(find.text('Tontonan utama'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('library_category_favorit')),
      findsNothing,
    );
    expect(find.text('Favorit'), findsNothing);
    expect(find.text('Favorit · sementara'), findsNothing);
    if (screenshotDir != null && screenshotDir.isNotEmpty) {
      await _saveScreenshot(tester, key, '$screenshotDir/f2_e2e_library_kategori.png');
    }
  });
}
