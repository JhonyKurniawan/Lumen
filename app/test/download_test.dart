import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/main.dart';
import 'package:lumen_app/player/player_engine.dart';
import 'package:lumen_app/shell/navigation_model.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/src/rust/frb_generated.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';
import 'package:lumen_app/theme/lumen_theme.dart';

import 'hub_stub_mixin.dart';

class _SilentPlayerEngine implements LumenPlayerEngine {
  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration>.broadcast();
  final _play = StreamController<bool>.broadcast();
  final _buf = StreamController<bool>.broadcast();
  final _err = StreamController<String>.broadcast();
  final List<String> openedUris = [];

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
  Duration get duration => const Duration(minutes: 24);
  @override
  bool get isPlaying => true;
  @override
  double get volume => 100;

  @override
  Future<void> open(
    String uri, {
    Map<String, String> headers = const {},
    Duration? startAt,
    String? httpProxy,
  }) async {
    openedUris.add(uri);
    _dur.add(const Duration(minutes: 24));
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
      Container(color: LumenTokens.playerBg);

  @override
  Future<void> dispose() async {
    await _pos.close();
    await _dur.close();
    await _play.close();
    await _buf.close();
    await _err.close();
  }
}

class _DownloadFakeBackend with HubBackendStub implements LumenBackend {
  bool offline = false;
  bool? lastDeleteFilesFlag;
  int enqueueCalls = 0;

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
  final List<DownloadItemDto> _downloads = [];

  final MediaRefDto anime = const MediaRefDto(
    sourceId: 'otakudesu',
    id: 'sayonara-lara',
    kind: 'anime',
    title: 'Sayonara Lara',
    coverUrl: null,
    url: 'https://otakudesu.blog/anime/sayonara-lara/',
  );

  final EpisodeDto ep1 = const EpisodeDto(
    id: 'ep-1',
    number: 1,
    title: 'Pertemuan di Pantai',
  );

  void markAllDownloadsDone() {
    for (var i = 0; i < _downloads.length; i++) {
      final d = _downloads[i];
      _downloads[i] = DownloadItemDto(
        id: d.id,
        media: d.media,
        episodeId: d.episodeId,
        episodeNumber: d.episodeNumber,
        episodeTitle: d.episodeTitle,
        location: d.location,
        state: 'done',
        quality: '720p',
        server: 'otakuwatch7',
        path: r'C:\Videos\Lumen\anime\otakudesu\Sayonara Lara\Episode 1\video.mp4',
        bytesDone: 10_000_000,
        bytesTotal: 10_000_000,
        createdAt: d.createdAt,
        finishedAt: 2000,
      );
    }
  }

  @override
  String coreVersion() => 'Lumen Core v0.1.0';
  @override
  Future<void> initCore(String appDir) async {}
  @override
  Future<List<RepoDto>> listRepos() async => const [];
  @override
  Future<RepoDto> addRepo(String url) async =>
      RepoDto(url: url, name: 'Repo', publicKey: 'k');
  @override
  Future<List<AvailableExtensionDto>> listAvailableExtensions() async => const [];
  @override
  Future<List<InstalledExtensionDto>> listInstalledExtensions() async => const [
        InstalledExtensionDto(
          id: 'otakudesu',
          name: 'Otakudesu',
          version: '0.1.0',
          kinds: ['anime'],
          abiVersion: 1,
          enabled: true,
          repoUrl: 'https://repo.test/index.json',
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
    if (offline) throw Exception('Tidak ada koneksi internet');
    return [HomeSectionDto(title: 'Terbaru', items: [anime])];
  }

  @override
  Future<MediaPageDto> extPopular(String extId, int page) async =>
      MediaPageDto(items: [anime], hasNext: false);
  @override
  Future<MediaPageDto> extLatest(String extId, int page) async =>
      MediaPageDto(items: [anime], hasNext: false);
  @override
  Future<MediaPageDto> extSearch(String extId, String query, int page) async =>
      MediaPageDto(items: [anime], hasNext: false);
  @override
  Future<List<GlobalSearchGroupDto>> searchGlobal(String kind, String query) async =>
      const [];

  @override
  Future<MediaDetailsDto> extDetails(String extId, String mediaId) async {
    if (offline) throw Exception('Tidak ada koneksi internet');
    return MediaDetailsDto(
      reference: anime,
      synopsis: 'Kisah putri duyung Lara.',
      genres: const ['Drama'],
      status: 'Ongoing',
      year: 2026,
      rating: 8.1,
      duration: '24 Menit',
    );
  }

  @override
  Future<List<EpisodeDto>> extEpisodes(String extId, String mediaId) async {
    if (offline) throw Exception('Tidak ada koneksi internet');
    return [ep1];
  }

  @override
  Future<List<MediaRefDto>> extRelated(String extId, String mediaId) async => const [];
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
    final hasFav = _libCats.values.any((c) => c.isEmpty);
    final items = <LibraryItemDto>[];
    var id = 1;
    for (final entry in _libMedia.entries) {
      final dlCount = _downloads
          .where((d) => d.media.id == entry.key && d.state == 'done')
          .length;
      items.add(
        LibraryItemDto(
          mediaId: id++,
          media: entry.value,
          addedAt: 1000,
          categoryIds: Int64List.fromList(_libCats[entry.key] ?? const []),
          downloadedCount: dlCount,
        ),
      );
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
    final c = CategoryDto(id: _cats.length + 1, kind: kind, name: name, sortOrder: _cats.length);
    _cats.add(c);
    return c;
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
    lastDeleteFilesFlag = deleteFiles;
    _libMedia.remove(remoteId);
    _libCats.remove(remoteId);
    if (deleteFiles) {
      _downloads.removeWhere((d) => d.media.id == remoteId);
    }
  }

  @override
  Future<List<ContinueWatchingDto>> getContinueWatching(String kind) async => const [];
  @override
  Future<List<HistoryEntryDto>> getLocalHistory(String kind, int page) async => const [];
  @override
  Future<Map<String, String>> getAllSettings() async => Map.of(_settings);
  @override
  Future<void> setSetting(String key, String value) async => _settings[key] = value;
  @override
  Future<String?> cacheCoverImage(String url) async => null;

  @override
  Future<PlaybackResolutionDto> resolvePlayback(
    MediaRefDto media,
    EpisodeDto episode,
  ) async {
    final done = _downloads
        .where((d) => d.episodeId == episode.id && d.state == 'done')
        .toList();
    if (done.isNotEmpty) {
      return PlaybackResolutionDto(
        origin: 'local',
        sources: [
          VideoSourceDto(
            url: done.first.path!,
            kind: 'mp4',
            quality: '720p',
            server: 'Offline lokal',
            headers: const {},
            subtitles: const [],
          ),
        ],
        resumePositionMs: 0,
        durationMs: 1_440_000,
      );
    }
    if (offline) throw Exception('Tidak ada koneksi internet');
    return const PlaybackResolutionDto(
      origin: 'online',
      sources: [],
      resumePositionMs: 0,
      durationMs: 0,
    );
  }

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
  }) async {
    enqueueCalls++;
    if (!_libMedia.containsKey(media.id)) {
      throw Exception('judul harus disimpan ke Library terlebih dahulu');
    }
    final item = DownloadItemDto(
      id: _downloads.length + 1,
      media: media,
      episodeId: episode.id,
      episodeNumber: episode.number,
      episodeTitle: episode.title,
      location: 'pc',
      state: 'downloading',
      quality: '720p',
      server: 'otakuwatch7',
      bytesDone: 4_500_000,
      bytesTotal: 10_000_000,
      createdAt: 1000,
    );
    _downloads.add(item);
    return item;
  }

  @override
  Future<List<DownloadItemDto>> listDownloads({String? kind}) async =>
      List.of(_downloads);

  @override
  Future<void> pauseDownload(int downloadId) async {
    final idx = _downloads.indexWhere((d) => d.id == downloadId);
    if (idx < 0) return;
    final d = _downloads[idx];
    _downloads[idx] = DownloadItemDto(
      id: d.id,
      media: d.media,
      episodeId: d.episodeId,
      episodeNumber: d.episodeNumber,
      episodeTitle: d.episodeTitle,
      location: d.location,
      state: 'paused',
      quality: d.quality,
      server: d.server,
      bytesDone: d.bytesDone,
      bytesTotal: d.bytesTotal,
      createdAt: d.createdAt,
    );
  }

  @override
  Future<void> resumeDownload(int downloadId) async {
    final idx = _downloads.indexWhere((d) => d.id == downloadId);
    if (idx < 0) return;
    final d = _downloads[idx];
    _downloads[idx] = DownloadItemDto(
      id: d.id,
      media: d.media,
      episodeId: d.episodeId,
      episodeNumber: d.episodeNumber,
      episodeTitle: d.episodeTitle,
      location: d.location,
      state: 'downloading',
      quality: d.quality,
      server: d.server,
      bytesDone: d.bytesDone,
      bytesTotal: d.bytesTotal,
      createdAt: d.createdAt,
    );
  }

  @override
  Future<void> cancelDownload(int downloadId) async {
    _downloads.removeWhere((d) => d.id == downloadId);
  }

  @override
  Future<List<String>> getDownloadedEpisodes(
    String sourceId,
    String remoteId,
  ) async =>
      _downloads
          .where((d) => d.media.id == remoteId && d.state == 'done')
          .map((d) => d.episodeId)
          .toList();

  @override
  Future<bool> hasDownloadedFiles(String sourceId, String remoteId) async =>
      (await getDownloadedEpisodes(sourceId, remoteId)).isNotEmpty;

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

Future<void> _capture(WidgetTester tester, GlobalKey key, String path) async {
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    await File(path).writeAsBytes(data!.buffer.asUint8List());
  });
}

void main() {
  testWidgets(
      'F4: gerbang Library (batal = 0 download), antrean pause/resume, putar offline dari Library, hapus beserta file',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final screenshotDir = Platform.environment['LUMEN_F4_SCREENSHOT_DIR'];
    if (screenshotDir != null && screenshotDir.isNotEmpty) {
      await tester.runAsync(_loadBundledFont);
    }

    final backend = _DownloadFakeBackend();
    final controller = AppController(backend: backend);
    await controller.bootstrap();
    final engines = <_SilentPlayerEngine>[];
    final key = GlobalKey();

    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: LumenApp(
          controller: controller,
          initialDestination: NavDestination.browse,
          playerEngineFactory: () {
            final eng = _SilentPlayerEngine();
            engines.add(eng);
            return eng;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Browse -> Otakudesu -> Detail Sayonara Lara (NOT in Library yet!)
    await tester.tap(find.text('Otakudesu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sayonara Lara').first);
    await tester.pumpAndSettle();

    // 1. Tap download Ep 1 -> Library gate opens -> tap Batal -> ZERO download entries created!
    await tester.tap(find.byTooltip('Download Episode 1'));
    await tester.pumpAndSettle();
    expect(find.text('Simpan ke Library dulu'), findsOneWidget);
    expect(find.text('Simpan & download'), findsOneWidget);

    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    expect(backend.enqueueCalls, 0);
    expect(await backend.listDownloads(), isEmpty);

    // 2. Tap download Ep 1 again -> select "Lagi ditonton" -> tap "Simpan & download"
    await tester.tap(find.byTooltip('Download Episode 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lagi ditonton'));
    await tester.pump();
    await tester.tap(find.text('Simpan & download'));
    await tester.pumpAndSettle();

    expect(backend.enqueueCalls, 1);
    expect((await backend.listDownloads()).length, 1);

    // 3. Go to Library -> open Antrean download -> verify progress, Pause, Resume
    await tester.tap(find.text('Library').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Antrean download'));
    await tester.pumpAndSettle();

    expect(find.text('Antrean download'), findsOneWidget);
    expect(find.textContaining('Mengunduh di PC · 45%'), findsOneWidget);
    if (screenshotDir != null && screenshotDir.isNotEmpty) {
      await _capture(tester, key, '$screenshotDir/f4_downloads_queue.png');
    }

    await tester.tap(find.byTooltip('Jeda'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Dijeda · 45%'), findsOneWidget);

    await tester.tap(find.byTooltip('Lanjutkan'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Mengunduh di PC · 45%'), findsOneWidget);

    // 4. Mark download complete & TURN OFF INTERNET -> return to Library -> badge "Di PC" -> play offline!
    backend.markAllDownloadsDone();
    backend.offline = true;
    await tester.tap(find.byTooltip('Kembali'));
    await tester.pumpAndSettle();

    // Trigger refresh of Library after download done
    controller.bumpLibraryRevision();
    await tester.pumpAndSettle();
    expect(find.text('Di PC'), findsOneWidget);
    if (screenshotDir != null && screenshotDir.isNotEmpty) {
      await _capture(tester, key, '$screenshotDir/f4_library_badge_dipc.png');
    }

    // Open title from Library while completely OFFLINE!
    await tester.tap(find.text('Sayonara Lara'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Mode offline'), findsOneWidget);
    expect(find.text('Di PC'), findsOneWidget);

    // Play Episode 1 offline!
    await tester.tap(find.text('Episode 1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(engines.last.openedUris.last, contains('video.mp4'));
    expect(find.textContaining('offline dari PC'), findsOneWidget);

    // Exit player -> open Library category sheet -> Hapus dari Library -> confirm "Hapus juga file unduhan?"
    await tester.tap(find.byTooltip('Kembali'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lagi ditonton'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hapus dari Library'));
    await tester.pumpAndSettle();
    expect(find.text('Hapus juga file unduhan?'), findsOneWidget);
    if (screenshotDir != null && screenshotDir.isNotEmpty) {
      await _capture(tester, key, '$screenshotDir/f4_delete_files_dialog.png');
    }
    await tester.tap(find.text('Hapus beserta file'));
    await tester.pumpAndSettle();

    expect(backend.lastDeleteFilesFlag, true);
    expect(await backend.listDownloads(), isEmpty);
  });

  testWidgets('F4 live core: unduh 1 episode nyata via lumen_core.dll lalu putar offline tanpa ekstensi',
      (tester) async {
    final dllPath = Platform.environment['LUMEN_TEST_DLL'];
    final repoUrl = Platform.environment['LUMEN_TEST_REPO_URL'];
    if (dllPath == null ||
        dllPath.isEmpty ||
        repoUrl == null ||
        repoUrl.isEmpty) {
      return;
    }

    final tmpDir =
        await tester.runAsync(() => Directory.systemTemp.createTemp('lumen_f4_live_'));
    addTearDown(() async {
      await tmpDir?.delete(recursive: true);
    });

    await tester.runAsync(() async {
      await RustLib.init(externalLibrary: ExternalLibrary.open(dllPath));
      final backend = RustLumenBackend();
      await backend.initCore(tmpDir!.path);
      final dlDir = Directory('${tmpDir.path}${Platform.pathSeparator}dl');
      await backend.setSetting('dl_dir', dlDir.path);
      await backend.addRepo(repoUrl);
      await backend.installExtension('otakudesu');

      final search = await backend.extSearch('otakudesu', 'sayonara lara', 1);
      expect(search.items, isNotEmpty);
      final anime = search.items.first;
      final episodes = await backend.extEpisodes('otakudesu', anime.id);
      expect(episodes, isNotEmpty);
      final ep1 = episodes.first;

      // 1. Library gate in Rust core: enqueue BEFORE adding to Library must fail and leave 0 rows!
      var threw = false;
      try {
        await backend.enqueueDownload(anime, ep1);
      } catch (_) {
        threw = true;
      }
      expect(threw, isTrue);
      expect(await backend.listDownloads(), isEmpty);

      // 2. Add to Library and enqueue real Otakudesu episode (lowest available MP4/360p for fast test)
      await backend.addToLibrary(anime, const []);
      final resolvedOnline = await backend.resolvePlayback(anime, ep1);
      expect(resolvedOnline.sources, isNotEmpty);
      final mp4Sources =
          resolvedOnline.sources.where((s) => s.kind == 'mp4').toList();
      final chosen = mp4Sources.isNotEmpty
          ? mp4Sources.last
          : resolvedOnline.sources.first;

      final queued = await backend.enqueueDownload(
        anime,
        ep1,
        quality: chosen.quality,
        server: chosen.server,
      );
      expect(queued.id, greaterThan(0));

      // Wait until download finishes (up to 90s for real MP4 episode)
      DownloadItemDto? finalItem;
      for (var i = 0; i < 180; i++) {
        final list = await backend.listDownloads(kind: 'anime');
        final cur = list.firstWhere((d) => d.id == queued.id);
        if (cur.state == 'done') {
          finalItem = cur;
          break;
        }
        if (cur.state == 'failed') {
          fail('Real Otakudesu download failed: ${cur.error}');
        }
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      expect(finalItem, isNotNull);
      expect(finalItem!.path, isNotNull);
      expect(File(finalItem.path!).existsSync(), isTrue);
      expect(File(finalItem.path!).lengthSync(), greaterThan(100_000));

      // 3. Disable extension completely (simulating offline / no online resolution possible!)
      // and verify resolvePlayback returns origin == 'local' with the downloaded file!
      await backend.setExtensionEnabled('otakudesu', false);
      final offlineRes = await backend.resolvePlayback(anime, ep1);
      expect(offlineRes.origin, 'local');
      expect(offlineRes.sources.first.url, finalItem.path);

      // 4. Verify Library reflects downloadedCount == 1 and hasDownloadedFiles == true
      final lib = await backend.getLibrary(
        kind: 'anime',
        categoryMode: 'all',
        sort: 'name',
        downloadFilter: 'downloaded',
      );
      expect(lib.items.length, 1);
      expect(lib.items.first.downloadedCount, 1);
      expect(await backend.hasDownloadedFiles(anime.sourceId, anime.id), isTrue);

      // 5. Remove from Library WITH deleteFiles=true -> file on disk is deleted cleanly!
      await backend.removeFromLibrary(
        anime.sourceId,
        anime.id,
        deleteFiles: true,
      );
      expect(File(finalItem.path!).existsSync(), isFalse);
    });
  }, timeout: const Timeout(Duration(minutes: 3)));
}
