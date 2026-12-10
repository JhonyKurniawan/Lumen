import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/lumen_backend.dart';

mixin HubBackendStub implements LumenBackend {
  @override
  int dbSchemaVersion() => 1;

  @override
  Future<void> reorderCategories(String kind, List<int> orderedIds) async {}

  @override
  Future<List<String>> listLibraryKeys() async => const [];

  @override
  Future<List<EpisodeProgressDto>> getMediaEpisodeProgress(
    String sourceId,
    String remoteId,
  ) async =>
      const [];

  @override
  Future<CachedMediaBundleDto> getCachedMediaBundle(
    String sourceId,
    String remoteId,
  ) async =>
      const CachedMediaBundleDto(
        details: null,
        episodes: [],
        inLibrary: false,
      );

  @override
  Future<List<LibraryDuplicateMatchDto>> findLibraryDuplicates(
    MediaRefDto media, {
    List<String> extraTitles = const [],
    String? synopsis,
  }) async =>
      const [];

  @override
  Future<List<FilterDefDto>> extFilters(String extId) async => const [];

  @override
  Future<List<VideoSourceDto>> extVideos(String extId, String episodeId) async =>
      const [];

  @override
  Future<MediaPageDto> extSearchFiltered(
    String extId,
    String query,
    Map<String, String> filters,
    int page,
  ) =>
      extSearch(extId, query, page);

  @override
  Future<HubOverviewDto> hubOverview() async => const HubOverviewDto(
        deviceId: 'test-device',
        serverRunning: false,
        serverPeerCount: 0,
        pairedConnected: false,
        pairedReachable: false,
        waitingPcCount: 0,
      );

  @override
  Future<PairingQrDto> hubPairingQr() async => const PairingQrDto(
        qrJson:
            '{"host":"192.168.1.10","port":41777,"cert_sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","pairing_code":"123456","pc_name":"PC Test","expires_at_ms":9999999999999}',
        host: '192.168.1.10',
        port: 41777,
        certSha256:
            'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        pairingCode: '123456',
        pcName: 'PC Test',
        expiresAtMs: 9999999999999,
      );

  @override
  Future<PairedHubDto> hubPair(String qrJson, String deviceName) async =>
      const PairedHubDto(
        host: '192.168.1.10',
        port: 41777,
        certSha256:
            'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        deviceToken: 'tok-test',
        pcName: 'PC Test',
      );

  @override
  Future<int> hubConnectPaired({
    required String host,
    required int port,
    required String certSha256,
    required String deviceToken,
    required String pcName,
  }) async =>
      0;

  @override
  Future<void> hubDisconnect() async {}

  @override
  Future<List<PeerInfoDto>> hubPeers() async => const [];

  @override
  Future<void> hubForgetPeer(String deviceId) async {}

  @override
  Future<void> hubRenamePeer(String deviceId, String newName) async {}

  @override
  Future<List<DiscoveredHubDto>> hubDiscoverLan() async => const [];

  @override
  Future<SyncSummaryDto> hubSyncNow() async => const SyncSummaryDto(
        pushed: 0,
        pulledApplied: 0,
        pulledStale: 0,
        pulledDuplicate: 0,
        flushedDownloads: 0,
      );

  @override
  Future<int> hubFlushWaitingDownloads() async => 0;

  @override
  Future<List<DownloadItemDto>> hubListRemoteDownloads() async => const [];

  @override
  Future<List<RemoteFileDto>> hubListRemoteFiles() async => const [];

  @override
  Future<AppUpdateDto?> hubCheckAppUpdate(String abi) async => null;

  @override
  Future<String> hubDownloadAppUpdate(String abi, {String? expectedSha256}) async =>
      '/tmp/lumen-update.apk';

  @override
  Future<String> testDnsConnection() async => 'Aktif · 93.184.216.34 · 35 ms';

  @override
  Future<String?> getActiveDohProxyUrl() async => null;

  @override
  Future<void> registerAndroidWebViewFetcher(int port, String token) async {}

  @override
  Future<bool> getWindowsAutostart() async => false;

  @override
  Future<void> setWindowsAutostart(bool enabled) async {}

  @override
  Future<List<ScheduleEntryDto>> listLibrarySchedule(
    String kind,
    int tzOffsetMinutes,
  ) async =>
      const [];

  @override
  Future<List<ScheduleNotificationDto>> pollScheduleNow(
    int tzOffsetMinutes, {
    bool forceAll = false,
  }) async =>
      const [];

  @override
  Future<List<ScheduleNotificationDto>> drainScheduleNotifications() async =>
      const [];

  @override
  Future<List<AccountExtensionDto>> listAccountExtensions() async => const [];

  @override
  Future<LoginInfoDto?> extLoginInfo(String extId) async => null;

  @override
  Future<int> setSession(String extId, String domainUrl, String cookies) async =>
      1;

  @override
  Future<void> clearSession(String extId) async {}

  @override
  Future<String> sessionStatus(String extId) async => 'none';

  @override
  Future<AccountHistoryPageDto> extAccountHistory(
    String extId,
    int page,
  ) async =>
      const AccountHistoryPageDto(items: [], hasNext: false);

  @override
  Future<void> extPushProgress(
    String extId,
    String episodeId,
    int positionMs,
    int durationMs,
  ) async {}

  @override
  Future<void> desktopSecureWrite(String key, String value) async {}

  @override
  Future<String?> desktopSecureRead(String key) async => null;

  @override
  Future<void> desktopSecureDelete(String key) async {}

  @override
  Future<String> getEffectiveDownloadDir() async => 'C:\\Users\\Test\\Videos\\Lumen';

  @override
  Future<RelocateDownloadsDto> changeDownloadDir(String newDir) async {
    await setSetting('dl_dir', newDir);
    return RelocateDownloadsDto(
      movedCount: 0,
      failedCount: 0,
      skippedActive: 0,
      newDir: newDir.isEmpty ? 'C:\\Users\\Test\\Videos\\Lumen' : newDir,
    );
  }

  @override
  Future<String> getDefaultBackupPath() async =>
      'C:\\Users\\Test\\Lumen\\backups\\lumen-backup.json';

  @override
  Future<String> exportBackupToFile(String outputPath) async => outputPath;

  @override
  Future<RestoreSummaryDto> importBackupFromFile(String inputPath) async =>
      const RestoreSummaryDto(
        categories: 0,
        libraryEntries: 0,
        progressItems: 0,
        historyItems: 0,
        skipMarks: 0,
        repos: 0,
        settings: 0,
      );
}
