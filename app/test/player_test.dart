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

class _ControllablePlayerEngine implements LumenPlayerEngine {
  final _posCtrl = StreamController<Duration>.broadcast();
  final _durCtrl = StreamController<Duration>.broadcast();
  final _playCtrl = StreamController<bool>.broadcast();
  final _bufCtrl = StreamController<bool>.broadcast();
  final _errCtrl = StreamController<String>.broadcast();

  final List<String> openedUris = [];
  final List<Map<String, String>> openedHeaders = [];
  final List<Duration?> openedStartPositions = [];
  final List<SubtitleDto?> selectedSubtitles = [];
  final List<double> rates = [];

  Duration _position = Duration.zero;
  final Duration _duration = const Duration(minutes: 24);
  bool _playing = false;
  double _volume = 100.0;
  double lastSubtitleFontSize = 22.0;
  SubtitleStylePreset lastSubtitleStyle = SubtitleStylePreset.shadow;

  @override
  Stream<Duration> get positionStream => _posCtrl.stream;
  @override
  Stream<Duration> get durationStream => _durCtrl.stream;
  @override
  Stream<bool> get playingStream => _playCtrl.stream;
  @override
  Stream<bool> get bufferingStream => _bufCtrl.stream;
  @override
  Stream<String> get errorStream => _errCtrl.stream;

  @override
  Duration get position => _position;
  @override
  Duration get duration => _duration;
  @override
  bool get isPlaying => _playing;
  @override
  double get volume => _volume;

  void emitPosition(Duration pos) {
    _position = pos;
    if (!_posCtrl.isClosed) _posCtrl.add(pos);
  }

  @override
  Future<void> open(
    String uri, {
    Map<String, String> headers = const {},
    Duration? startAt,
    String? httpProxy,
  }) async {
    openedUris.add(uri);
    openedHeaders.add(Map.of(headers));
    openedStartPositions.add(startAt);
    _position = startAt ?? Duration.zero;
    _playing = true;
    _durCtrl.add(_duration);
    _posCtrl.add(_position);
    _playCtrl.add(true);
  }

  @override
  Future<void> play() async {
    _playing = true;
    if (!_playCtrl.isClosed) _playCtrl.add(true);
  }

  @override
  Future<void> pause() async {
    _playing = false;
    if (!_playCtrl.isClosed) _playCtrl.add(false);
  }

  @override
  Future<void> seek(Duration position) async {
    _position = position;
    if (!_posCtrl.isClosed) _posCtrl.add(position);
  }

  @override
  Future<void> setRate(double rate) async {
    rates.add(rate);
  }

  @override
  Future<void> setVolume(double volume0To100) async {
    _volume = volume0To100;
  }

  @override
  Future<void> setSubtitle(SubtitleDto? subtitle) async {
    selectedSubtitles.add(subtitle);
  }

  @override
  Widget buildVideoView({
    required double subtitleFontSize,
    required SubtitleStylePreset subtitleStyle,
  }) {
    lastSubtitleFontSize = subtitleFontSize;
    lastSubtitleStyle = subtitleStyle;
    return Container(
      color: LumenTokens.playerBg,
      alignment: Alignment.center,
      child: Text(
        'FRAME:${openedUris.isEmpty ? "idle" : openedUris.last}',
        style: const TextStyle(color: Colors.white24, fontSize: 13),
      ),
    );
  }

  @override
  Future<void> dispose() async {
    await _posCtrl.close();
    await _durCtrl.close();
    await _playCtrl.close();
    await _bufCtrl.close();
    await _errCtrl.close();
  }
}

class _PlaybackFakeBackend with HubBackendStub implements LumenBackend {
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

  final Map<String, int> savedPositionsMs = {};
  final List<HistoryEntryDto> history = [];
  SkipMarkDto? savedSkipMark;

  final MediaRefDto anime = const MediaRefDto(
    sourceId: 'otakudesu',
    id: 'sayonara-lara-sub-indo',
    kind: 'anime',
    title: 'Sayonara Lara',
    coverUrl: null,
    url: 'https://otakudesu.blog/anime/sayonara-lara-sub-indo/',
  );

  final List<EpisodeDto> episodes = const [
    EpisodeDto(id: 'ep-1', number: 1, title: 'Pertemuan di Pantai'),
    EpisodeDto(id: 'ep-2', number: 2, title: 'Hari Pertama di Darat'),
    EpisodeDto(id: 'ep-3', number: 3, title: 'Janji Musim Panas'),
  ];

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
  Future<List<HomeSectionDto>> extHome(String extId, int page) async => [
        HomeSectionDto(title: 'Terbaru', items: [anime]),
      ];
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
      [GlobalSearchGroupDto(sourceId: 'otakudesu', sourceName: 'Otakudesu', items: [anime])];
  @override
  Future<MediaDetailsDto> extDetails(String extId, String mediaId) async =>
      MediaDetailsDto(
        reference: anime,
        synopsis: 'Kisah putri duyung.',
        genres: const ['Drama'],
        status: 'Ongoing',
        year: 2026,
        rating: 8.1,
        duration: '24 Menit',
      );
  @override
  Future<List<EpisodeDto>> extEpisodes(String extId, String mediaId) async =>
      episodes;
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
  }) async =>
      const LibraryViewDto(items: [], categories: [], hasVirtualFavorites: false);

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
  Future<List<int>?> getMediaLibraryCategories(String sourceId, String remoteId) async =>
      null;
  @override
  Future<void> removeFromLibrary(
    String sourceId,
    String remoteId, {
    required bool deleteFiles,
  }) async {}

  @override
  Future<List<ContinueWatchingDto>> getContinueWatching(String kind) async {
    if (savedPositionsMs.isEmpty) return const [];
    final entry = savedPositionsMs.entries.last;
    final ep = episodes.firstWhere((e) => e.id == entry.key);
    return [
      ContinueWatchingDto(
        media: anime,
        episodeId: ep.id,
        episodeNumber: ep.number,
        positionMs: entry.value,
        durationMs: 1_440_000,
        progressPercent: ((entry.value * 100) / 1_440_000).round(),
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    ];
  }

  @override
  Future<List<HistoryEntryDto>> getLocalHistory(String kind, int page) async =>
      List.of(history);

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
  ) async {
    return PlaybackResolutionDto(
      origin: 'online',
      sources: [
        VideoSourceDto(
          url: 'https://stream.test/${episode.id}-720p.mp4',
          kind: 'mp4',
          quality: '720p',
          server: 'otakuwatch7hd',
          headers: const {'Referer': 'https://otakudesu.blog/'},
          subtitles: const [
            SubtitleDto(
              url: 'https://stream.test/id.vtt',
              lang: 'id',
              label: 'Indonesia',
              format: 'vtt',
            ),
            SubtitleDto(
              url: 'https://stream.test/en.vtt',
              lang: 'en',
              label: 'English',
              format: 'vtt',
            ),
          ],
        ),
        VideoSourceDto(
          url: 'https://stream.test/${episode.id}-480p.mp4',
          kind: 'mp4',
          quality: '480p',
          server: 'odstream',
          headers: const {'Referer': 'https://otakudesu.blog/'},
          subtitles: const [],
        ),
      ],
      resumePositionMs: savedPositionsMs[episode.id] ?? 0,
      durationMs: 1_440_000,
      skipMark: savedSkipMark,
    );
  }

  @override
  Future<void> saveProgress(
    MediaRefDto media,
    EpisodeDto episode,
    int positionMs,
    int durationMs,
  ) async {
    savedPositionsMs[episode.id] = positionMs;
    history.removeWhere((h) => h.episodeRemoteId == episode.id);
    history.insert(
      0,
      HistoryEntryDto(
        id: history.length + 1,
        media: media,
        episodeRemoteId: episode.id,
        episodeNumber: episode.number,
        episodeTitle: episode.title,
        positionMs: positionMs,
        watchedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  @override
  Future<void> saveSkipMark(
    String sourceId,
    String remoteId, {
    int? introStartMs,
    int? introEndMs,
    int? outroStartMs,
  }) async {
    savedSkipMark = SkipMarkDto(
      introStartMs: introStartMs,
      introEndMs: introEndMs,
      outroStartMs: outroStartMs,
    );
  }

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

Future<void> _capture(
  WidgetTester tester,
  GlobalKey key,
  String path,
) async {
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
      'F3 player: switch server/subtitle, resume progress, skip intro + auto-skip, auto-next + cancel, PiP',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final screenshotDir = Platform.environment['LUMEN_F3_SCREENSHOT_DIR'];
    if (screenshotDir != null && screenshotDir.isNotEmpty) {
      await tester.runAsync(_loadBundledFont);
    }

    final backend = _PlaybackFakeBackend();
    final controller = AppController(backend: backend);
    await controller.bootstrap();

    final engines = <_ControllablePlayerEngine>[];
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: LumenApp(
          controller: controller,
          initialDestination: NavDestination.browse,
          playerEngineFactory: () {
            final eng = _ControllablePlayerEngine();
            engines.add(eng);
            return eng;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open Otakudesu -> Sayonara Lara -> Tonton Ep 1
    await tester.tap(find.text('Otakudesu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sayonara Lara').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tonton Ep 1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(engines.length, 1);
    final eng1 = engines.last;
    expect(eng1.openedUris.last, 'https://stream.test/ep-1-720p.mp4');
    expect(eng1.openedHeaders.last['Referer'], 'https://otakudesu.blog/');

    // 1. Switch server/quality -> odstream 480p
    await tester.tap(find.byTooltip('Kualitas dan server'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('odstream · 480p'));
    await tester.pumpAndSettle();
    expect(eng1.openedUris.last, 'https://stream.test/ep-1-480p.mp4');

    // Switch back to otakuwatch7hd 720p (has subtitles) & configure subtitle track/size/style
    await tester.tap(find.byTooltip('Kualitas dan server'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('otakuwatch7hd · 720p'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Subtitle'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pump();
    await tester.tap(find.text('Besar'));
    await tester.pump();
    await tester.tap(find.text('Latar gelap'));
    await tester.pump();
    // Dismiss sheet
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(eng1.selectedSubtitles.last?.lang, 'en');
    expect(eng1.lastSubtitleFontSize, 28.0);
    expect(eng1.lastSubtitleStyle, SubtitleStylePreset.darkBox);

    // 2. Skip intro on Ep 1 at 01:00 -> jumps +85s to 02:25 and remembers skip_mark
    eng1.emitPosition(const Duration(seconds: 60));
    await tester.pump();
    await tester.pump();
    expect(find.text('Lewati intro +85 dtk'), findsOneWidget);
    if (screenshotDir != null && screenshotDir.isNotEmpty) {
      await _capture(tester, key, '$screenshotDir/f3_player_skip.png');
    }
    await tester.tap(find.text('Lewati intro +85 dtk'));
    await tester.pump();
    await tester.pump();
    expect(eng1.position.inSeconds, 145);
    expect(backend.savedSkipMark?.introStartMs, 60_000);
    expect(backend.savedSkipMark?.introEndMs, 145_000);

    // 3. Exit mid-episode at 06:00 -> saved -> reopen Ep 1 resumes at 06:00 (diff <= 10s)
    eng1.emitPosition(const Duration(minutes: 6));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byTooltip('Kembali'));
    await tester.pumpAndSettle();

    expect(backend.savedPositionsMs['ep-1'], 360_000);

    // Reopen Ep 1 from DetailScreen
    await tester.tap(find.text('Episode 1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final eng2 = engines.last;
    expect(eng2.openedStartPositions.last?.inMilliseconds, 360_000);

    // 4. Auto-next triggers near end of Ep 1, then cancel hides card
    eng2.emitPosition(const Duration(minutes: 23, seconds: 56));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Episode 2 diputar dalam 5 detik'), findsOneWidget);
    if (screenshotDir != null && screenshotDir.isNotEmpty) {
      await _capture(tester, key, '$screenshotDir/f3_player_autonext.png');
    }
    await tester.tap(find.text('Batal'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Episode 2 diputar dalam'), findsNothing);

    // 5. Move to Ep 2 -> remembered skip offer appears at 01:00
    await tester.tap(find.byTooltip('Episode berikutnya'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(eng2.openedUris.last, 'https://stream.test/ep-2-720p.mp4');
    eng2.emitPosition(const Duration(seconds: 60));
    await tester.pump();
    await tester.pump();
    expect(find.text('Lewati intro +85 dtk'), findsOneWidget);

    // 6. Enable auto-skip & advance via real 5s auto-next countdown to Ep 3!
    await controller.updateSetting('player_auto_skip', 'true');
    eng2.emitPosition(const Duration(minutes: 23, seconds: 56));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Episode 3 diputar dalam 5 detik'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 200));
    expect(eng2.openedUris.last, 'https://stream.test/ep-3-720p.mp4');

    // Emit position inside remembered intro window on Ep 3 -> auto-skips immediately to 145s!
    eng2.emitPosition(const Duration(seconds: 61));
    await tester.pump();
    await tester.pump();
    expect(eng2.position.inSeconds, 145);

    // 7. Wake auto-hidden controls & enter PiP -> persists while navigating to Library
    await tester.tapAt(const Offset(640, 400));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Picture in picture'));
    await tester.pumpAndSettle();
    expect(find.text('Buka player'), findsOneWidget);

    await tester.tap(find.text('Library').first);
    await tester.pumpAndSettle();
    expect(find.text('Lanjutkan menonton'), findsOneWidget);
    expect(find.text('Buka player'), findsOneWidget);
    if (screenshotDir != null && screenshotDir.isNotEmpty) {
      await _capture(tester, key, '$screenshotDir/f3_pip_library.png');
    }

    // Close PiP cleanly
    await tester.tap(find.byTooltip('Tutup mini player'));
    await tester.pumpAndSettle();
    expect(find.text('Buka player'), findsNothing);
  });

  testWidgets('F3 live core: resolve_playback Otakudesu & persist progress/skip di SQLite nyata',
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
        await tester.runAsync(() => Directory.systemTemp.createTemp('lumen_f3_live_'));
    addTearDown(() async {
      await tmpDir?.delete(recursive: true);
    });

    await tester.runAsync(() async {
      await RustLib.init(externalLibrary: ExternalLibrary.open(dllPath));
      final backend = RustLumenBackend();
      await backend.initCore(tmpDir!.path);
      await backend.addRepo(repoUrl);
      await backend.installExtension('otakudesu');

      final search = await backend.extSearch('otakudesu', 'sayonara lara', 1);
      expect(search.items, isNotEmpty);
      final anime = search.items.first;
      final episodes = await backend.extEpisodes('otakudesu', anime.id);
      expect(episodes.length, greaterThanOrEqualTo(2));

      // Resolve real playable video sources for Episode 1 via WASM + QuickJS!
      final ep1 = episodes.first;
      final res1 = await backend.resolvePlayback(anime, ep1);
      expect(res1.origin, 'online');
      expect(res1.sources, isNotEmpty);
      expect(res1.sources.first.url, startsWith('http'));

      // Save progress + skip mark on Ep 1
      await backend.saveProgress(anime, ep1, 412_000, 1_440_000);
      await backend.saveSkipMark(
        anime.sourceId,
        anime.id,
        introStartMs: 85_000,
        introEndMs: 170_000,
      );

      // Re-resolve Ep 1 -> resume position preserved!
      final res1Again = await backend.resolvePlayback(anime, ep1);
      expect(res1Again.resumePositionMs, 412_000);
      expect(res1Again.skipMark?.introStartMs, 85_000);
      expect(res1Again.skipMark?.introEndMs, 170_000);

      // Verify History and Continue Watching reflect real saved progress!
      final cont = await backend.getContinueWatching('anime');
      expect(cont, isNotEmpty);
      expect(cont.first.positionMs, 412_000);
      final hist = await backend.getLocalHistory('anime', 1);
      expect(hist, isNotEmpty);
      expect(hist.first.episodeRemoteId, ep1.id);
    });
  });
}
