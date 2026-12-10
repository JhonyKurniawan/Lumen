import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:lumen_app/main.dart';
import 'package:lumen_app/shell/navigation_model.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/src/rust/frb_generated.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';
import 'package:lumen_app/widgets/download_gate.dart';

import 'hub_stub_mixin.dart';

class _HubUiBackend with HubBackendStub implements LumenBackend {
  final Map<String, String> _settings = {
    'theme': 'light',
    'library_view': 'grid',
    'last_kind': 'anime',
    'hub_enabled': 'true',
    'dl_where_lan': 'ask',
    'dl_where_away': 'queue',
    'hub_close_to_tray': 'false',
  };
  final List<PeerInfoDto> peers = [
    const PeerInfoDto(
      deviceId: 'hp-pixel-01',
      name: 'HP Pixel',
      certFingerprint: 'aabbccdd',
    ),
  ];
  bool paired = false;
  int waitingCount = 0;
  String? lastTargetOverride;
  bool autostart = false;

  @override
  String coreVersion() => 'Lumen Core v0.1.0';
  @override
  Future<void> initCore(String appDir) async {}
  @override
  Future<List<RepoDto>> listRepos() async => const [];
  @override
  Future<RepoDto> addRepo(String url) async =>
      RepoDto(url: url, name: 'Repo', publicKey: '00');
  @override
  Future<List<AvailableExtensionDto>> listAvailableExtensions() async =>
      const [];
  @override
  Future<List<InstalledExtensionDto>> listInstalledExtensions() async =>
      const [];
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
  Future<MediaPageDto> extPopular(String extId, int page) async =>
      const MediaPageDto(items: [], hasNext: false);
  @override
  Future<MediaPageDto> extLatest(String extId, int page) async =>
      const MediaPageDto(items: [], hasNext: false);
  @override
  Future<MediaPageDto> extSearch(String extId, String query, int page) async =>
      const MediaPageDto(items: [], hasNext: false);
  @override
  Future<List<GlobalSearchGroupDto>> searchGlobal(
    String kind,
    String query,
  ) async =>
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
      const LibraryViewDto(
        items: [],
        categories: [],
        hasVirtualFavorites: false,
      );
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
  Future<List<int>?> getMediaLibraryCategories(
    String sourceId,
    String remoteId,
  ) async =>
      const [];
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
        origin: 'hub',
        sources: [],
        resumePositionMs: 0,
        durationMs: 0,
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
  }) async {
    lastTargetOverride = targetOverride;
    if (targetOverride == 'pc') {
      waitingCount++;
      return DownloadItemDto(
        id: 1,
        media: media,
        episodeId: episode.id,
        episodeNumber: episode.number,
        location: 'pc',
        state: 'waiting_pc',
        bytesDone: 0,
        createdAt: 1000,
      );
    }
    return DownloadItemDto(
      id: 1,
      media: media,
      episodeId: episode.id,
      episodeNumber: episode.number,
      location: 'hp',
      state: 'queued',
      bytesDone: 0,
      createdAt: 1000,
    );
  }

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

  @override
  Future<HubOverviewDto> hubOverview() async => HubOverviewDto(
        deviceId: 'pc-test-01',
        serverRunning: true,
        serverHost: '192.168.1.10',
        serverPort: 41777,
        serverPcName: 'PC Studio',
        serverCertSha256:
            '11223344556677889900aabbccddeeff11223344556677889900aabbccddeeff',
        serverPeerCount: peers.length,
        pairedConnected: paired,
        pairedPcName: paired ? 'PC Studio' : null,
        pairedHost: paired ? '192.168.1.10' : null,
        pairedPort: paired ? 41777 : null,
        pairedReachable: paired,
        waitingPcCount: waitingCount,
      );

  @override
  Future<List<PeerInfoDto>> hubPeers() async => List.of(peers);

  @override
  Future<void> hubForgetPeer(String deviceId) async {
    peers.removeWhere((p) => p.deviceId == deviceId);
  }

  @override
  Future<void> hubRenamePeer(String deviceId, String newName) async {
    for (var i = 0; i < peers.length; i++) {
      if (peers[i].deviceId == deviceId) {
        peers[i] = PeerInfoDto(
          deviceId: peers[i].deviceId,
          name: newName,
          certFingerprint: peers[i].certFingerprint,
          lastSyncHlc: peers[i].lastSyncHlc,
        );
      }
    }
  }

  @override
  Future<PairedHubDto> hubPair(String qrJson, String deviceName) async {
    paired = true;
    return const PairedHubDto(
      host: '192.168.1.10',
      port: 41777,
      certSha256:
          '11223344556677889900aabbccddeeff11223344556677889900aabbccddeeff',
      deviceToken: 'tok-live',
      pcName: 'PC Studio',
    );
  }

  @override
  Future<SyncSummaryDto> hubSyncNow() async {
    final f = waitingCount;
    waitingCount = 0;
    return SyncSummaryDto(
      pushed: 2,
      pulledApplied: 1,
      pulledStale: 0,
      pulledDuplicate: 0,
      flushedDownloads: f,
    );
  }

  @override
  Future<int> hubFlushWaitingDownloads() async {
    final f = waitingCount;
    waitingCount = 0;
    return f;
  }

  @override
  Future<bool> getWindowsAutostart() async => autostart;

  @override
  Future<void> setWindowsAutostart(bool enabled) async {
    autostart = enabled;
  }
}

void main() {
  testWidgets('F6 UI: QR pairing dialog, peer disconnect, client pair & ask-target gate',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final backend = _HubUiBackend();
    final ctrl = AppController(backend: backend);
    await ctrl.bootstrap();

    await tester.pumpWidget(
      LumenApp(
        controller: ctrl,
        initialDestination: NavDestination.settings,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('PC Hub & sinkron'), findsOneWidget);
    expect(find.text('PC Studio'), findsOneWidget);
    expect(find.text('HP Pixel'), findsOneWidget);

    // Open QR pairing dialog and verify real QrImageView renders with 6-digit code.
    await tester.tap(find.text('Tampilkan QR'));
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('Kode: 123456'), findsOneWidget);
    await tester.tap(find.text('Tutup'));
    await tester.pumpAndSettle();

    // Rename paired peer right from Desktop settings.
    await tester.tap(find.text('Ubah nama'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Infinix Kamar');
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(find.text('Infinix Kamar'), findsOneWidget);

    // Forget paired peer.
    await tester.tap(find.text('Putuskan').first);
    await tester.pumpAndSettle();
    expect(find.text('Infinix Kamar'), findsNothing);

    // Pair as client via QR JSON dialog.
    await tester.tap(find.text('Pasangkan QR'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).last,
      '{"host":"192.168.1.10","port":41777,"cert_sha256":"aaaa","pairing_code":"123456","pc_name":"PC Studio","expires_at_ms":9999999999999}',
    );
    await tester.tap(find.text('Pasangkan'));
    await tester.pumpAndSettle();
    expect(find.text('Sinkron'), findsOneWidget);

    // Test dl_where_lan == 'ask' modal sheet routing to PC -> waiting_pc toast!
    final ctx = tester.element(find.text('Setting').last);
    final dlFuture = startGatedDownload(
      context: ctx,
      controller: ctrl,
      media: const MediaRefDto(
        sourceId: 'otakudesu',
        id: 'frieren',
        kind: 'anime',
        title: 'Frieren',
        url: 'https://otakudesu.blog/anime/frieren/',
      ),
      episode: const EpisodeDto(id: 'ep-1', number: 1),
    );
    await tester.pumpAndSettle();
    expect(find.text('Simpan unduhan di mana?'), findsOneWidget);
    await tester.tap(find.text('PC Hub').last);
    await tester.pumpAndSettle();
    expect(await dlFuture, isTrue);
    expect(backend.lastTargetOverride, 'pc');
    expect(find.text('PC tidak terjangkau · diantrekan ke PC'), findsOneWidget);
  });

  test('F6 live Rust core DLL: desktop Hub start, QR pair, sync & bad QR rejected',
      () async {
    final dll = File('../core/target/debug/lumen_core.dll');
    if (!dll.existsSync()) {
      markTestSkipped('lumen_core.dll belum dibangun');
      return;
    }
    try {
      await RustLib.init(
        externalLibrary: ExternalLibrary.open(dll.absolute.path),
      );
    } catch (_) {
      // Already initialized by an earlier test in the same isolate.
    }
    final tmp = Directory.systemTemp.createTempSync('lumen_f6_test_');
    addTearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });

    final backend = RustLumenBackend();
    await backend.initCore(tmp.path);
    final ovInitial = await backend.hubOverview();
    expect(ovInitial.serverRunning, isFalse);

    await backend.setSetting('hub_enabled', 'true');
    final ov = await backend.hubOverview();
    expect(ov.serverRunning, isTrue);
    expect(ov.serverPort, isNotNull);
    expect(ov.serverCertSha256?.length, 64);

    // Generate pairing QR and pair loopback against own Hub server.
    final qr = await backend.hubPairingQr();
    expect(qr.pairingCode.length, 6);

    final loopbackQr = qr.qrJson.replaceFirst(
      '"host":"${qr.host}"',
      '"host":"127.0.0.1"',
    );
    final creds = await backend.hubPair(loopbackQr, 'Flutter Live Test');
    expect(creds.deviceToken, isNotEmpty);

    // Reusing one-time pairing code MUST fail.
    await expectLater(
      backend.hubPair(loopbackQr, 'Second Device'),
      throwsA(anything),
    );

    final peers = await backend.hubPeers();
    expect(peers.length, 1);
    expect(peers.first.name, 'Flutter Live Test');

    // Sync roundtrip works cleanly and returns summary.
    final summary = await backend.hubSyncNow();
    expect(summary.pushed, greaterThanOrEqualTo(0));

    // Forget peer revokes access immediately.
    await backend.hubForgetPeer(peers.first.deviceId);
    await expectLater(backend.hubSyncNow(), throwsA(anything));
    await backend.hubDisconnect();

    // Disabling PC Hub stops the desktop server cleanly.
    await backend.setSetting('hub_enabled', 'false');
    final ovOff = await backend.hubOverview();
    expect(ovOff.serverRunning, isFalse);
  });
}
