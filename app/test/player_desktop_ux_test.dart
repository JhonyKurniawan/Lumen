import 'dart:async';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/main.dart';
import 'package:lumen_app/player/player_engine.dart';
import 'package:lumen_app/player/player_screen.dart';
import 'package:lumen_app/shell/navigation_model.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';

import 'hub_stub_mixin.dart';

class _TrackingPlayerEngine implements LumenPlayerEngine {
  _TrackingPlayerEngine(this.log);

  final _EngineLog log;
  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration>.broadcast();
  final _play = StreamController<bool>.broadcast();
  final _buf = StreamController<bool>.broadcast();
  final _err = StreamController<String>.broadcast();

  Duration _position = const Duration(seconds: 30);
  final Duration _duration = const Duration(seconds: 120);
  bool _playing = true;
  double _volume = 100;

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
  Duration get position => _position;
  @override
  Duration get duration => _duration;
  @override
  bool get isPlaying => _playing;
  @override
  double get volume => _volume;

  @override
  Future<void> open(
    String uri, {
    Map<String, String> headers = const {},
    Duration? startAt,
    String? httpProxy,
  }) async {
    log.openedUris.add(uri);
    _playing = true;
    _dur.add(_duration);
    _pos.add(_position);
    _play.add(true);
  }

  @override
  Future<void> play() async {
    _playing = true;
    _play.add(true);
    log.playCalls++;
  }

  @override
  Future<void> pause() async {
    _playing = false;
    _play.add(false);
    log.pauseCalls++;
  }

  @override
  Future<void> seek(Duration position) async {
    _position = position;
    _pos.add(position);
    log.seeks.add(position);
  }

  @override
  Future<void> setRate(double rate) async {}

  @override
  Future<void> setVolume(double volume0To100) async {
    _volume = volume0To100.clamp(0.0, 100.0);
    log.volumes.add(_volume);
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
    log.disposeCalls++;
    await _pos.close();
    await _dur.close();
    await _play.close();
    await _buf.close();
    await _err.close();
  }
}

class _EngineLog {
  int created = 0;
  int disposeCalls = 0;
  int playCalls = 0;
  int pauseCalls = 0;
  final List<String> openedUris = [];
  final List<double> volumes = [];
  final List<Duration> seeks = [];
}

class _UxFakeBackend with HubBackendStub implements LumenBackend {
  final mainVideo = const MediaRefDto(
    sourceId: 'rule34video',
    id: '4700001/video-utama',
    kind: 'video',
    title: 'Video Utama Desktop UX',
    url: 'https://rule34video.com/video/4700001/video-utama/',
  );

  late final List<MediaRefDto> relatedItems = List.generate(
    20,
    (i) => MediaRefDto(
      sourceId: 'rule34video',
      id: '470010$i/terkait-$i',
      kind: 'video',
      title: 'Video Terkait #$i',
      url: 'https://rule34video.com/video/470010$i/terkait-$i/',
    ),
  );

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
  Future<MediaPageDto> extPopular(String extId, int page) async =>
      MediaPageDto(items: [mainVideo], hasNext: false);
  @override
  Future<MediaPageDto> extLatest(String extId, int page) async =>
      MediaPageDto(items: [mainVideo], hasNext: false);
  @override
  Future<MediaPageDto> extSearch(String extId, String query, int page) async =>
      const MediaPageDto(items: [], hasNext: false);
  @override
  Future<List<GlobalSearchGroupDto>> searchGlobal(String kind, String query) async =>
      const [];

  @override
  Future<MediaDetailsDto> extDetails(String extId, String mediaId) async =>
      MediaDetailsDto(
        reference: mainVideo,
        synopsis: List.filled(25, 'Paragraf deskripsi panjang untuk uji scroll kiri.').join('\n\n'),
        genres: const ['3D', 'Animasi', '60fps'],
        duration: '2:00',
        uploader: 'StudioDemo',
      );

  @override
  Future<List<EpisodeDto>> extEpisodes(String extId, String mediaId) async => [
        EpisodeDto(id: mediaId, number: 1, title: mainVideo.title),
      ];
  @override
  Future<List<MediaRefDto>> extRelated(String extId, String mediaId) async =>
      relatedItems;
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
  ) async =>
      PlaybackResolutionDto(
        origin: 'online',
        sources: [
          VideoSourceDto(
            url: 'https://rule34video.com/get_file/1/tok/video_1080p.mp4',
            kind: 'mp4',
            quality: '1080p',
            server: 'Rule34Video',
            headers: {'Referer': media.url},
            subtitles: const [],
          ),
        ],
        resumePositionMs: 0,
        durationMs: 120000,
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
  Future<List<String>> getDownloadedEpisodes(String sourceId, String remoteId) async =>
      const [];
  @override
  Future<bool> hasDownloadedFiles(String sourceId, String remoteId) async => false;
  @override
  Future<int> runAutoDeleteNow() async => 0;
}

Future<_EngineLog> _openDesktopVideoPage(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final backend = _UxFakeBackend();
  final controller = AppController(backend: backend);
  await controller.bootstrap();
  final log = _EngineLog();

  await tester.pumpWidget(
    LumenApp(
      controller: controller,
      initialDestination: NavDestination.browse,
      playerEngineFactory: () {
        log.created++;
        return _TrackingPlayerEngine(log);
      },
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Rule34Video'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Video Utama Desktop UX'));
  await tester.pumpAndSettle();
  return log;
}

void main() {
  testWidgets('dual-pane desktop VideoPageScreen scrolls independently',
      (tester) async {
    await _openDesktopVideoPage(tester);

    final primary = tester
        .widget<SingleChildScrollView>(find.byKey(const ValueKey('video_primary_scroll')))
        .controller!;
    final related = tester
        .widget<ListView>(find.byKey(const ValueKey('video_related_scroll')))
        .controller!;

    expect(primary.position.maxScrollExtent, greaterThan(0));
    expect(related.position.maxScrollExtent, greaterThan(0));
    expect(find.text('20'), findsOneWidget);
    expect(find.text('60fps'), findsOneWidget);

    related.jumpTo(250);
    await tester.pump();
    expect(related.offset, 250);
    expect(primary.offset, 0);

    primary.jumpTo(180);
    await tester.pump();
    expect(primary.offset, 180);
    expect(related.offset, 250);
  });

  testWidgets('volume slider, mute toggle, seamless fullscreen, shortcuts & hover work',
      (tester) async {
    final log = await _openDesktopVideoPage(tester);
    expect(log.created, 1);
    expect(log.openedUris.length, 1);

    // Volume slider visible on desktop inline player.
    final sliderFinder = find.byKey(const ValueKey('player_volume_slider'));
    expect(sliderFinder, findsOneWidget);

    // Drag/tap slider near middle -> changes volume.
    await tester.tap(sliderFinder);
    await tester.pump();
    expect(log.volumes, isNotEmpty);
    final midVol = log.volumes.last;
    expect(midVol, inInclusiveRange(30, 70));

    // Press M -> mute, press M again -> restore previous volume.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    await tester.pump();
    expect(log.volumes.last, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    await tester.pump();
    expect(log.volumes.last, closeTo(midVol, 0.1));

    // Space toggles pause/play, arrows seek & change volume.
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(log.pauseCalls, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(log.playCalls, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(log.seeks.last, const Duration(seconds: 40));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(log.volumes.last, closeTo(midVol + 5, 0.1));

    // Auto-hide after 4s while playing, then reveal on mouse hover.
    await tester.pump(const Duration(seconds: 5));
    final hiddenOpacity = tester.widget<AnimatedOpacity>(
      find.byType(AnimatedOpacity).first,
    );
    expect(hiddenOpacity.opacity, 0.0);

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: tester.getCenter(find.byType(InlinePlayerView)));
    await tester.pump();
    await gesture.moveBy(const Offset(12, 8));
    await tester.pump();
    final shownOpacity = tester.widget<AnimatedOpacity>(
      find.byKey(const ValueKey('player_overlay_opacity')),
    );
    expect(shownOpacity.opacity, 1.0);

    // Moving mouse outside non-fullscreen inline player hides controls immediately
    // (no 4-second wait), including while paused.
    final playerRect = tester.getRect(find.byType(InlinePlayerView));
    await gesture.moveTo(Offset(playerRect.right + 40, playerRect.center.dy));
    await tester.pump();
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.byKey(const ValueKey('player_overlay_opacity')),
          )
          .opacity,
      0.0,
    );

    // Pause while cursor is inside, then leave player -> still hides immediately.
    await gesture.moveTo(playerRect.center);
    await tester.pump();
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.byKey(const ValueKey('player_overlay_opacity')),
          )
          .opacity,
      1.0,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.pump();
    await gesture.moveTo(Offset(playerRect.right + 40, playerRect.center.dy));
    await tester.pump();
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.byKey(const ValueKey('player_overlay_opacity')),
          )
          .opacity,
      0.0,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.pump();

    // Seamless fullscreen via F (and exit via Esc) reuses the SAME player controller.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pumpAndSettle();
    expect(find.byType(FullPlayerScreen), findsOneWidget);
    expect(log.created, 1);
    expect(log.openedUris.length, 1);
    expect(log.disposeCalls, 0);

    // In fullscreen mode, pointer exit keeps controls visible (normal 4s timer).
    await gesture.moveTo(const Offset(400, 300));
    await tester.pump();
    await gesture.removePointer();
    await tester.pump();
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.byKey(const ValueKey('player_overlay_opacity')),
          )
          .opacity,
      1.0,
    );
    await tester.pump(const Duration(seconds: 5));
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.byKey(const ValueKey('player_overlay_opacity')),
          )
          .opacity,
      0.0,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(FullPlayerScreen), findsNothing);
    expect(log.created, 1);
    expect(log.openedUris.length, 1);
    expect(log.disposeCalls, 0);

    // Flush timers (hideTimer / hudTimer / progressTimer) cleanly on unmount.
    await tester.pump(const Duration(seconds: 5));
  });
}
