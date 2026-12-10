import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

import '../src/rust/api.dart' as rust_api;
import '../src/rust/api/dto.dart';

abstract class LumenBackend {
  String coreVersion();
  int dbSchemaVersion();
  Future<void> initCore(String appDir);

  Future<List<RepoDto>> listRepos();
  Future<RepoDto> addRepo(String url);
  Future<List<AvailableExtensionDto>> listAvailableExtensions();
  Future<List<InstalledExtensionDto>> listInstalledExtensions();
  Future<InstalledExtensionDto> installExtension(String extId);
  Future<void> uninstallExtension(String extId);
  Future<void> setExtensionEnabled(String extId, bool enabled);
  Future<void> setExtensionSetting(String extId, String key, String value);

  Future<List<HomeSectionDto>> extHome(String extId, int page);
  Future<MediaPageDto> extPopular(String extId, int page);
  Future<MediaPageDto> extLatest(String extId, int page);
  Future<List<FilterDefDto>> extFilters(String extId);
  Future<MediaPageDto> extSearch(String extId, String query, int page);
  Future<MediaPageDto> extSearchFiltered(
    String extId,
    String query,
    Map<String, String> filters,
    int page,
  );
  Future<List<GlobalSearchGroupDto>> searchGlobal(String kind, String query);
  Future<MediaDetailsDto> extDetails(String extId, String mediaId);
  Future<List<EpisodeDto>> extEpisodes(String extId, String mediaId);
  Future<List<MediaRefDto>> extRelated(String extId, String mediaId);
  Future<List<ScheduleDayDto>> extSchedule(String extId);
  Future<List<VideoSourceDto>> extVideos(String extId, String episodeId);

  Future<LibraryViewDto> getLibrary({
    required String kind,
    required String categoryMode,
    int? categoryId,
    required String sort,
    required String downloadFilter,
    String? sourceFilter,
  });
  Future<List<CategoryDto>> listCategories(String kind);
  Future<CategoryDto> createCategory(String kind, String name);
  Future<void> renameCategory(int categoryId, String newName);
  Future<void> deleteCategory(int categoryId);
  Future<void> reorderCategories(String kind, List<int> orderedIds);
  Future<int> addToLibrary(MediaRefDto media, List<int> categoryIds);
  Future<void> setMediaCategories(
    String sourceId,
    String remoteId,
    List<int> categoryIds,
  );
  Future<List<int>?> getMediaLibraryCategories(
    String sourceId,
    String remoteId,
  );
  Future<void> removeFromLibrary(
    String sourceId,
    String remoteId, {
    required bool deleteFiles,
  });
  Future<List<ContinueWatchingDto>> getContinueWatching(String kind);
  Future<List<EpisodeProgressDto>> getMediaEpisodeProgress(
    String sourceId,
    String remoteId,
  );
  Future<List<HistoryEntryDto>> getLocalHistory(String kind, int page);
  Future<List<String>> listLibraryKeys();
  Future<CachedMediaBundleDto> getCachedMediaBundle(
    String sourceId,
    String remoteId,
  );
  Future<List<LibraryDuplicateMatchDto>> findLibraryDuplicates(
    MediaRefDto media, {
    List<String> extraTitles = const [],
    String? synopsis,
  });

  Future<Map<String, String>> getAllSettings();
  Future<void> setSetting(String key, String value);
  Future<String?> cacheCoverImage(String url);
  Future<String> testDnsConnection();
  Future<String?> getActiveDohProxyUrl();
  Future<void> registerAndroidWebViewFetcher(int port, String token);

  Future<PlaybackResolutionDto> resolvePlayback(
    MediaRefDto media,
    EpisodeDto episode,
  );
  Future<void> saveProgress(
    MediaRefDto media,
    EpisodeDto episode,
    int positionMs,
    int durationMs,
  );
  Future<void> saveSkipMark(
    String sourceId,
    String remoteId, {
    int? introStartMs,
    int? introEndMs,
    int? outroStartMs,
  });

  Future<DownloadItemDto> enqueueDownload(
    MediaRefDto media,
    EpisodeDto episode, {
    String? quality,
    String? server,
    String? targetOverride,
  });
  Future<List<DownloadItemDto>> listDownloads({String? kind});
  Future<void> pauseDownload(int downloadId);
  Future<void> resumeDownload(int downloadId);
  Future<void> cancelDownload(int downloadId);
  Future<List<String>> getDownloadedEpisodes(String sourceId, String remoteId);
  Future<bool> hasDownloadedFiles(String sourceId, String remoteId);
  Future<int> runAutoDeleteNow();

  Future<HubOverviewDto> hubOverview();
  Future<PairingQrDto> hubPairingQr();
  Future<PairedHubDto> hubPair(String qrJson, String deviceName);
  Future<int> hubConnectPaired({
    required String host,
    required int port,
    required String certSha256,
    required String deviceToken,
    required String pcName,
  });
  Future<void> hubDisconnect();
  Future<List<PeerInfoDto>> hubPeers();
  Future<void> hubForgetPeer(String deviceId);
  Future<void> hubRenamePeer(String deviceId, String newName);
  Future<List<DiscoveredHubDto>> hubDiscoverLan();
  Future<SyncSummaryDto> hubSyncNow();
  Future<int> hubFlushWaitingDownloads();
  Future<List<DownloadItemDto>> hubListRemoteDownloads();
  Future<List<RemoteFileDto>> hubListRemoteFiles();
  Future<AppUpdateDto?> hubCheckAppUpdate(String abi);
  Future<String> hubDownloadAppUpdate(String abi, {String? expectedSha256});
  Future<bool> getWindowsAutostart();
  Future<void> setWindowsAutostart(bool enabled);

  Future<List<ScheduleEntryDto>> listLibrarySchedule(
    String kind,
    int tzOffsetMinutes,
  );
  Future<List<ScheduleNotificationDto>> pollScheduleNow(
    int tzOffsetMinutes, {
    bool forceAll = false,
  });
  Future<List<ScheduleNotificationDto>> drainScheduleNotifications();

  Future<List<AccountExtensionDto>> listAccountExtensions();
  Future<LoginInfoDto?> extLoginInfo(String extId);
  Future<int> setSession(String extId, String domainUrl, String cookies);
  Future<void> clearSession(String extId);
  Future<String> sessionStatus(String extId);
  Future<AccountHistoryPageDto> extAccountHistory(String extId, int page);
  Future<void> extPushProgress(
    String extId,
    String episodeId,
    int positionMs,
    int durationMs,
  );
  Future<void> desktopSecureWrite(String key, String value);
  Future<String?> desktopSecureRead(String key);
  Future<void> desktopSecureDelete(String key);

  Future<String> getEffectiveDownloadDir();
  Future<RelocateDownloadsDto> changeDownloadDir(String newDir);
  Future<String> getDefaultBackupPath();
  Future<String> exportBackupToFile(String outputPath);
  Future<RestoreSummaryDto> importBackupFromFile(String inputPath);
}

class RustLumenBackend implements LumenBackend {
  @override
  String coreVersion() => rust_api.coreVersion();

  @override
  int dbSchemaVersion() => rust_api.dbSchemaVersion().toInt();

  @override
  Future<void> initCore(String appDir) => rust_api.initCore(appDir: appDir);

  @override
  Future<List<RepoDto>> listRepos() => rust_api.listRepos();

  @override
  Future<RepoDto> addRepo(String url) => rust_api.addRepo(url: url);

  @override
  Future<List<AvailableExtensionDto>> listAvailableExtensions() =>
      rust_api.listAvailableExtensions();

  @override
  Future<List<InstalledExtensionDto>> listInstalledExtensions() =>
      rust_api.listInstalledExtensions();

  @override
  Future<InstalledExtensionDto> installExtension(String extId) =>
      rust_api.installExtension(extId: extId);

  @override
  Future<void> uninstallExtension(String extId) =>
      rust_api.uninstallExtension(extId: extId);

  @override
  Future<void> setExtensionEnabled(String extId, bool enabled) =>
      rust_api.setExtensionEnabled(extId: extId, enabled: enabled);

  @override
  Future<void> setExtensionSetting(String extId, String key, String value) =>
      rust_api.setExtensionSetting(extId: extId, key: key, value: value);

  @override
  Future<List<HomeSectionDto>> extHome(String extId, int page) =>
      rust_api.extHome(extId: extId, page: page);

  @override
  Future<MediaPageDto> extPopular(String extId, int page) =>
      rust_api.extPopular(extId: extId, page: page);

  @override
  Future<MediaPageDto> extLatest(String extId, int page) =>
      rust_api.extLatest(extId: extId, page: page);

  @override
  Future<List<FilterDefDto>> extFilters(String extId) =>
      rust_api.extFilters(extId: extId);

  @override
  Future<MediaPageDto> extSearch(String extId, String query, int page) =>
      rust_api.extSearch(extId: extId, query: query, page: page);

  @override
  Future<MediaPageDto> extSearchFiltered(
    String extId,
    String query,
    Map<String, String> filters,
    int page,
  ) =>
      rust_api.extSearchFiltered(
        extId: extId,
        query: query,
        filters: filters,
        page: page,
      );

  @override
  Future<List<GlobalSearchGroupDto>> searchGlobal(String kind, String query) =>
      rust_api.searchGlobal(kind: kind, query: query);

  @override
  Future<MediaDetailsDto> extDetails(String extId, String mediaId) =>
      rust_api.extDetails(extId: extId, mediaId: mediaId);

  @override
  Future<List<EpisodeDto>> extEpisodes(String extId, String mediaId) =>
      rust_api.extEpisodes(extId: extId, mediaId: mediaId);

  @override
  Future<List<MediaRefDto>> extRelated(String extId, String mediaId) =>
      rust_api.extRelated(extId: extId, mediaId: mediaId);

  @override
  Future<List<ScheduleDayDto>> extSchedule(String extId) =>
      rust_api.extSchedule(extId: extId);

  @override
  Future<List<VideoSourceDto>> extVideos(String extId, String episodeId) =>
      rust_api.extVideos(extId: extId, episodeId: episodeId);

  @override
  Future<LibraryViewDto> getLibrary({
    required String kind,
    required String categoryMode,
    int? categoryId,
    required String sort,
    required String downloadFilter,
    String? sourceFilter,
  }) =>
      rust_api.getLibrary(
        kind: kind,
        categoryMode: categoryMode,
        categoryId: categoryId,
        sort: sort,
        downloadFilter: downloadFilter,
        sourceFilter: sourceFilter,
      );

  @override
  Future<List<CategoryDto>> listCategories(String kind) =>
      rust_api.listCategories(kind: kind);

  @override
  Future<CategoryDto> createCategory(String kind, String name) =>
      rust_api.createCategory(kind: kind, name: name);

  @override
  Future<void> renameCategory(int categoryId, String newName) =>
      rust_api.renameCategory(categoryId: categoryId, newName: newName);

  @override
  Future<void> deleteCategory(int categoryId) =>
      rust_api.deleteCategory(categoryId: categoryId);

  @override
  Future<void> reorderCategories(String kind, List<int> orderedIds) =>
      rust_api.reorderCategories(
        kind: kind,
        orderedIds: Int64List.fromList(orderedIds),
      );

  @override
  Future<int> addToLibrary(MediaRefDto media, List<int> categoryIds) =>
      rust_api.addToLibrary(
        media: media,
        categoryIds: Int64List.fromList(categoryIds),
      );

  @override
  Future<void> setMediaCategories(
    String sourceId,
    String remoteId,
    List<int> categoryIds,
  ) =>
      rust_api.setMediaCategories(
        sourceId: sourceId,
        remoteId: remoteId,
        categoryIds: Int64List.fromList(categoryIds),
      );

  @override
  Future<List<int>?> getMediaLibraryCategories(
    String sourceId,
    String remoteId,
  ) async {
    final raw = await rust_api.getMediaLibraryCategories(
      sourceId: sourceId,
      remoteId: remoteId,
    );
    return raw?.map((e) => e.toInt()).toList();
  }

  @override
  Future<void> removeFromLibrary(
    String sourceId,
    String remoteId, {
    required bool deleteFiles,
  }) =>
      rust_api.removeFromLibrary(
        sourceId: sourceId,
        remoteId: remoteId,
        deleteFiles: deleteFiles,
      );

  @override
  Future<List<ContinueWatchingDto>> getContinueWatching(String kind) =>
      rust_api.getContinueWatching(kind: kind);

  @override
  Future<List<EpisodeProgressDto>> getMediaEpisodeProgress(
    String sourceId,
    String remoteId,
  ) =>
      rust_api.getMediaEpisodeProgress(
        sourceId: sourceId,
        remoteId: remoteId,
      );

  @override
  Future<List<HistoryEntryDto>> getLocalHistory(String kind, int page) =>
      rust_api.getLocalHistory(kind: kind, page: page);

  @override
  Future<List<String>> listLibraryKeys() => rust_api.listLibraryKeys();

  @override
  Future<CachedMediaBundleDto> getCachedMediaBundle(
    String sourceId,
    String remoteId,
  ) =>
      rust_api.getCachedMediaBundle(sourceId: sourceId, remoteId: remoteId);

  @override
  Future<List<LibraryDuplicateMatchDto>> findLibraryDuplicates(
    MediaRefDto media, {
    List<String> extraTitles = const [],
    String? synopsis,
  }) =>
      rust_api.findLibraryDuplicates(
        media: media,
        extraTitles: extraTitles,
        synopsis: synopsis,
      );

  @override
  Future<Map<String, String>> getAllSettings() => rust_api.getAllSettings();

  @override
  Future<void> setSetting(String key, String value) =>
      rust_api.setSetting(key: key, value: value);

  @override
  Future<String?> cacheCoverImage(String url) async {
    try {
      return await rust_api.cacheCoverImage(url: url);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String> testDnsConnection() => rust_api.testDnsConnection();

  @override
  Future<String?> getActiveDohProxyUrl() => rust_api.getActiveDohProxyUrl();

  @override
  Future<void> registerAndroidWebViewFetcher(int port, String token) =>
      rust_api.registerAndroidWebviewFetcher(port: port, token: token);

  @override
  Future<PlaybackResolutionDto> resolvePlayback(
    MediaRefDto media,
    EpisodeDto episode,
  ) =>
      rust_api.resolvePlayback(media: media, episode: episode);

  @override
  Future<void> saveProgress(
    MediaRefDto media,
    EpisodeDto episode,
    int positionMs,
    int durationMs,
  ) =>
      rust_api.saveProgress(
        media: media,
        episode: episode,
        positionMs: positionMs,
        durationMs: durationMs,
      );

  @override
  Future<void> saveSkipMark(
    String sourceId,
    String remoteId, {
    int? introStartMs,
    int? introEndMs,
    int? outroStartMs,
  }) =>
      rust_api.saveSkipMark(
        sourceId: sourceId,
        remoteId: remoteId,
        introStartMs: introStartMs,
        introEndMs: introEndMs,
        outroStartMs: outroStartMs,
      );

  @override
  Future<DownloadItemDto> enqueueDownload(
    MediaRefDto media,
    EpisodeDto episode, {
    String? quality,
    String? server,
    String? targetOverride,
  }) =>
      rust_api.enqueueDownload(
        media: media,
        episode: episode,
        quality: quality,
        server: server,
        targetOverride: targetOverride,
      );

  @override
  Future<List<DownloadItemDto>> listDownloads({String? kind}) =>
      rust_api.listDownloads(kind: kind);

  @override
  Future<void> pauseDownload(int downloadId) =>
      rust_api.pauseDownload(downloadId: downloadId);

  @override
  Future<void> resumeDownload(int downloadId) =>
      rust_api.resumeDownload(downloadId: downloadId);

  @override
  Future<void> cancelDownload(int downloadId) =>
      rust_api.cancelDownload(downloadId: downloadId);

  @override
  Future<List<String>> getDownloadedEpisodes(
    String sourceId,
    String remoteId,
  ) =>
      rust_api.getDownloadedEpisodes(
        sourceId: sourceId,
        remoteId: remoteId,
      );

  @override
  Future<bool> hasDownloadedFiles(String sourceId, String remoteId) =>
      rust_api.hasDownloadedFiles(sourceId: sourceId, remoteId: remoteId);

  @override
  Future<int> runAutoDeleteNow() => rust_api.runAutoDeleteNow();

  @override
  Future<HubOverviewDto> hubOverview() => rust_api.hubOverview();

  @override
  Future<PairingQrDto> hubPairingQr() => rust_api.hubPairingQr();

  @override
  Future<PairedHubDto> hubPair(String qrJson, String deviceName) =>
      rust_api.hubPair(qrJson: qrJson, deviceName: deviceName);

  @override
  Future<int> hubConnectPaired({
    required String host,
    required int port,
    required String certSha256,
    required String deviceToken,
    required String pcName,
  }) =>
      rust_api.hubConnectPaired(
        host: host,
        port: port,
        certSha256: certSha256,
        deviceToken: deviceToken,
        pcName: pcName,
      );

  @override
  Future<void> hubDisconnect() => rust_api.hubDisconnect();

  @override
  Future<List<PeerInfoDto>> hubPeers() => rust_api.hubPeers();

  @override
  Future<void> hubForgetPeer(String deviceId) =>
      rust_api.hubForgetPeer(deviceId: deviceId);

  @override
  Future<void> hubRenamePeer(String deviceId, String newName) =>
      rust_api.hubRenamePeer(deviceId: deviceId, newName: newName);

  @override
  Future<List<DiscoveredHubDto>> hubDiscoverLan() => rust_api.hubDiscoverLan();

  @override
  Future<SyncSummaryDto> hubSyncNow() => rust_api.hubSyncNow();

  @override
  Future<int> hubFlushWaitingDownloads() => rust_api.hubFlushWaitingDownloads();

  @override
  Future<List<DownloadItemDto>> hubListRemoteDownloads() =>
      rust_api.hubListRemoteDownloads();

  @override
  Future<List<RemoteFileDto>> hubListRemoteFiles() =>
      rust_api.hubListRemoteFiles();

  @override
  Future<AppUpdateDto?> hubCheckAppUpdate(String abi) =>
      rust_api.hubCheckAppUpdate(abi: abi);

  @override
  Future<String> hubDownloadAppUpdate(String abi, {String? expectedSha256}) =>
      rust_api.hubDownloadAppUpdate(abi: abi, expectedSha256: expectedSha256);

  @override
  Future<bool> getWindowsAutostart() => rust_api.getWindowsAutostart();

  @override
  Future<void> setWindowsAutostart(bool enabled) =>
      rust_api.setWindowsAutostart(enabled: enabled);

  @override
  Future<List<ScheduleEntryDto>> listLibrarySchedule(
    String kind,
    int tzOffsetMinutes,
  ) =>
      rust_api.listLibrarySchedule(
        kind: kind,
        tzOffsetMinutes: tzOffsetMinutes,
      );

  @override
  Future<List<ScheduleNotificationDto>> pollScheduleNow(
    int tzOffsetMinutes, {
    bool forceAll = false,
  }) =>
      rust_api.pollScheduleNow(
        tzOffsetMinutes: tzOffsetMinutes,
        forceAll: forceAll,
      );

  @override
  Future<List<ScheduleNotificationDto>> drainScheduleNotifications() =>
      rust_api.drainScheduleNotifications();

  @override
  Future<List<AccountExtensionDto>> listAccountExtensions() =>
      rust_api.listAccountExtensions();

  @override
  Future<LoginInfoDto?> extLoginInfo(String extId) =>
      rust_api.extLoginInfo(extId: extId);

  @override
  Future<int> setSession(String extId, String domainUrl, String cookies) =>
      rust_api.setSession(
        extId: extId,
        domainUrl: domainUrl,
        cookies: cookies,
      );

  @override
  Future<void> clearSession(String extId) =>
      rust_api.clearSession(extId: extId);

  @override
  Future<String> sessionStatus(String extId) =>
      rust_api.sessionStatus(extId: extId);

  @override
  Future<AccountHistoryPageDto> extAccountHistory(String extId, int page) =>
      rust_api.extAccountHistory(extId: extId, page: page);

  @override
  Future<void> extPushProgress(
    String extId,
    String episodeId,
    int positionMs,
    int durationMs,
  ) =>
      rust_api.extPushProgress(
        extId: extId,
        episodeId: episodeId,
        positionMs: positionMs,
        durationMs: durationMs,
      );

  @override
  Future<void> desktopSecureWrite(String key, String value) =>
      rust_api.desktopSecureWrite(key: key, value: value);

  @override
  Future<String?> desktopSecureRead(String key) =>
      rust_api.desktopSecureRead(key: key);

  @override
  Future<void> desktopSecureDelete(String key) =>
      rust_api.desktopSecureDelete(key: key);

  @override
  Future<String> getEffectiveDownloadDir() =>
      rust_api.getEffectiveDownloadDir();

  @override
  Future<RelocateDownloadsDto> changeDownloadDir(String newDir) =>
      rust_api.changeDownloadDir(newDir: newDir);

  @override
  Future<String> getDefaultBackupPath() => rust_api.getDefaultBackupPath();

  @override
  Future<String> exportBackupToFile(String outputPath) =>
      rust_api.exportBackupToFile(outputPath: outputPath);

  @override
  Future<RestoreSummaryDto> importBackupFromFile(String inputPath) =>
      rust_api.importBackupFromFile(inputPath: inputPath);
}
