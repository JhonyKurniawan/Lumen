import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/platform/system_media_controls.dart';
import 'package:lumen_app/player/player_controller.dart';
import 'package:lumen_app/player/player_engine.dart';
import 'package:lumen_app/player/verified_seek.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';

import 'hub_stub_mixin.dart';

class _SlowBufferEngine implements LumenPlayerEngine {
  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration>.broadcast();
  final _play = StreamController<bool>.broadcast();
  final _buf = StreamController<bool>.broadcast();
  final _err = StreamController<String>.broadcast();

  Duration _curPos = Duration.zero;
  Duration _curDur = Duration.zero;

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
  Duration get position => _curPos;
  @override
  Duration get duration => _curDur;
  @override
  bool get isPlaying => true;
  @override
  double get volume => 100;

  void emitDuration(Duration d) {
    _curDur = d;
    _dur.add(d);
  }

  void emitBuffering(bool b) => _buf.add(b);

  void emitPosition(Duration p) {
    _curPos = p;
    _pos.add(p);
  }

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

class _ResumeBackend with HubBackendStub implements LumenBackend {
  final List<int> savedPositionsMs = [];

  @override
  String coreVersion() => 'Lumen Core v0.2.2';
  @override
  Future<void> initCore(String appDir) async {}
  @override
  Future<List<RepoDto>> listRepos() async => const [];
  @override
  Future<RepoDto> addRepo(String url) => throw UnimplementedError();
  @override
  Future<List<AvailableExtensionDto>> listAvailableExtensions() async => const [];
  @override
  Future<List<InstalledExtensionDto>> listInstalledExtensions() async => const [];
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
  Future<Map<String, String>> getAllSettings() async => const {'theme': 'light'};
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
            url: 'https://cdn.example/video.m4s',
            kind: 'mp4',
            quality: '720p',
            server: 'Bilibili',
            headers: {
              'Referer': 'https://www.bilibili.tv/',
              'X-Lumen-Audio-Url': 'https://cdn.example/audio.m4s',
            },
            subtitles: [],
          ),
        ],
        resumePositionMs: 120_000,
        durationMs: 1_440_000,
      );

  @override
  Future<void> saveProgress(
    MediaRefDto media,
    EpisodeDto episode,
    int positionMs,
    int durationMs,
  ) async {
    savedPositionsMs.add(positionMs);
  }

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

void main() {
  test(
      'VerifiedSeekCoordinator waits for buffering to end, never cancels in-flight seeks, and lands accurately',
      () async {
    var clock = DateTime(2026, 12, 10, 8, 0, 0);
    var dur = Duration.zero;
    var pos = Duration.zero;
    var buffering = true;
    final seeks = <Duration>[];
    var landed = false;

    final coord = VerifiedSeekCoordinator(
      startAt: const Duration(minutes: 2),
      getDuration: () => dur,
      getPosition: () => pos,
      isBuffering: () => buffering,
      now: () => clock,
      pollInterval: const Duration(hours: 1), // drive deterministically via evaluate()
      performSeek: (target) async {
        seeks.add(target);
      },
      onLanded: () => landed = true,
    );

    coord.start();

    // Stream emits duration while still buffering (t = 0.5s .. 3.0s) -> MUST NOT burn seeks!
    clock = clock.add(const Duration(milliseconds: 500));
    dur = const Duration(minutes: 24);
    coord.onDuration(dur);
    clock = clock.add(const Duration(seconds: 2));
    coord.evaluate();
    expect(seeks, isEmpty);

    // Buffering finishes and stream starts ticking at 00:00.5 -> fires ONE clean seek!
    buffering = false;
    pos = const Duration(milliseconds: 500);
    coord.onBuffering(false);
    coord.onPosition(pos);
    await Future<void>.delayed(Duration.zero);
    expect(seeks, [const Duration(minutes: 2)]);

    // libmpv starts buffering the HTTP Range seek for 4 seconds -> MUST NOT cancel/re-seek!
    buffering = true;
    coord.onBuffering(true);
    clock = clock.add(const Duration(seconds: 4));
    coord.evaluate();
    expect(seeks.length, 1);

    // Suppose first seek was ignored and playback resumes at 00:01 -> retries cleanly after cooldown!
    buffering = false;
    pos = const Duration(seconds: 1);
    coord.onBuffering(false);
    coord.onPosition(pos);
    await Future<void>.delayed(Duration.zero);
    expect(seeks.length, 2);

    // Second seek lands on a keyframe at 01:57 (3s before 02:00, within 6s tolerance) -> landed!
    pos = const Duration(minutes: 1, seconds: 57);
    coord.onPosition(pos);
    expect(landed, isTrue);
    expect(coord.isActive, isFalse);
  });

  test('VerifiedSeekCoordinator finishes immediately with 0 seeks when native Media.start lands',
      () {
    var landed = false;
    final seeks = <Duration>[];
    final coord = VerifiedSeekCoordinator(
      startAt: const Duration(minutes: 2),
      getDuration: () => const Duration(minutes: 24),
      getPosition: () => const Duration(minutes: 2),
      isBuffering: () => false,
      pollInterval: const Duration(hours: 1),
      performSeek: (t) async => seeks.add(t),
      onLanded: () => landed = true,
    );

    coord.start();
    expect(landed, isTrue);
    expect(seeks, isEmpty);
  });

  test('parseStreamHeaders extracts X-Lumen-Audio-Url and User-Agent without leaking internal headers',
      () {
    final parsed = parseStreamHeaders(const {
      'Referer': 'https://www.bilibili.tv/',
      'Origin': 'https://www.bilibili.tv',
      'User-Agent': 'Mozilla/5.0',
      'X-Lumen-Audio-Url': 'https://cdn.test/audio.m4s',
      'X-Lumen-Internal': 'ignored',
    });
    expect(parsed.userAgent, 'Mozilla/5.0');
    expect(parsed.audioUrl, 'https://cdn.test/audio.m4s');
    expect(parsed.httpHeaders, {
      'Referer': 'https://www.bilibili.tv/',
      'Origin': 'https://www.bilibili.tv',
    });
  });

  test('LumenPlayerController holds resume timestamp during slow seek and accepts 5s keyframe offset',
      () async {
    final backend = _ResumeBackend();
    final appCtrl = AppController(backend: backend);
    await appCtrl.bootstrap();
    final engine = _SlowBufferEngine();

    final player = LumenPlayerController(
      appController: appCtrl,
      media: const MediaRefDto(
        sourceId: 'bilibili',
        id: '4801720334425088',
        kind: 'video',
        title: 'Demo Bilibili',
        url: 'https://www.bilibili.tv/id/video/4801720334425088',
      ),
      episodes: const [EpisodeDto(id: '4801720334425088', number: 1, title: 'Demo')],
      initialEpisodeIndex: 0,
      engineFactory: () => engine,
    );

    await player.loadCurrentEpisode();
    expect(player.position, const Duration(minutes: 2));

    // Transient 00:01 tick while seek is pending must NOT snap UI back to 00:01 or overwrite SQLite.
    engine.emitDuration(const Duration(minutes: 24));
    engine.emitBuffering(true);
    engine.emitPosition(const Duration(seconds: 1));
    await Future<void>.delayed(Duration.zero);
    expect(player.position, const Duration(minutes: 2));
    await player.saveProgressNow();
    expect(backend.savedPositionsMs, isEmpty);

    // Once seek lands on keyframe at 01:56 (4s before 02:00), position updates cleanly & saves work!
    engine.emitBuffering(false);
    engine.emitPosition(const Duration(minutes: 1, seconds: 56));
    await Future<void>.delayed(Duration.zero);
    expect(player.position, const Duration(minutes: 1, seconds: 56));

    await player.saveProgressNow();
    expect(backend.savedPositionsMs, [116_000]);

    await player.close();
    player.dispose();
  });

  test('SystemMediaControls leaves Windows desktop system master volume untouched',
      () async {
    SystemMediaControls.setAdapterForTest(null);
    if (!Platform.isAndroid) {
      expect(await SystemMediaControls.getSystemVolume(), isNull);
      expect(await SystemMediaControls.setSystemVolume(0.5), isFalse);
      expect(await SystemMediaControls.getSystemBrightness(), isNull);
    }
  });
}
