import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/screens/data_about_settings_section.dart';
import 'package:lumen_app/screens/downloads_screen.dart';
import 'package:lumen_app/screens/settings_screen.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';
import 'package:lumen_app/theme/lumen_theme.dart';

import 'hub_stub_mixin.dart';

class _V0118FakeBackend with HubBackendStub implements LumenBackend {
  final Map<String, String> settings = {
    'theme': 'light',
    'library_view': 'grid',
    'last_kind': 'video',
    'hub_enabled': 'true',
    'hub_paired_host': '192.168.0.10',
    'hub_paired_port': '41777',
    'hub_paired_cert_sha256': 'aabbccdd',
    'hub_paired_pc_name': 'PC Studio',
  };

  final Map<String, String> secureStore = {
    'hub_device_token': 'tok-saved-123',
  };

  bool pairedConnected = true;
  int connectCalls = 0;
  int syncCalls = 0;
  final List<int> resumedIds = [];
  final List<int> pausedIds = [];
  final List<int> cancelledIds = [];

  List<DownloadItemDto> remoteDownloads = [
    const DownloadItemDto(
      id: -42,
      media: MediaRefDto(
        sourceId: 'rule34video',
        id: '3775137',
        kind: 'video',
        title: 'Some Overtime [NO WM]',
        url: 'https://rule34video.com/video/3775137/',
      ),
      episodeId: '3775137',
      episodeNumber: 1,
      location: 'pc',
      state: 'failed',
      bytesDone: 0,
      bytesTotal: 100 * 1024 * 1024,
      error: 'HTTP 502 saat memuat',
      createdAt: 1000,
    ),
  ];

  @override
  String coreVersion() => 'Lumen Core v0.2.1';
  @override
  Future<void> initCore(String appDir) async {}
  @override
  Future<List<RepoDto>> listRepos() async => const [];
  @override
  Future<RepoDto> addRepo(String url) => throw UnimplementedError();
  @override
  Future<List<AvailableExtensionDto>> listAvailableExtensions() async =>
      const [];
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
  Future<void> setExtensionSetting(String extId, String k, String v) async {}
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
  Future<MediaPageDto> extSearch(String extId, String q, int page) async =>
      const MediaPageDto(items: [], hasNext: false);
  @override
  Future<List<FilterDefDto>> extFilters(String extId) async => const [];
  @override
  Future<MediaPageDto> extSearchFiltered(
    String extId,
    String query,
    Map<String, String> filters,
    int page,
  ) async =>
      const MediaPageDto(items: [], hasNext: false);
  @override
  Future<List<GlobalSearchGroupDto>> searchGlobal(String k, String q) async =>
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
  Future<CategoryDto> createCategory(String kind, String name) =>
      throw UnimplementedError();
  @override
  Future<void> renameCategory(int categoryId, String newName) async {}
  @override
  Future<void> reorderCategories(String kind, List<int> orderedIds) async {}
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
  Future<List<String>> listLibraryKeys() async => const [];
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
  Future<Map<String, String>> getAllSettings() async => Map.of(settings);
  @override
  Future<void> setSetting(String key, String value) async {
    settings[key] = value;
    if (key == 'hub_enabled' && value == 'false') {
      pairedConnected = false;
    }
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
  Future<List<DownloadItemDto>> hubListRemoteDownloads() async =>
      List.of(remoteDownloads);

  @override
  Future<void> pauseDownload(int downloadId) async {
    pausedIds.add(downloadId);
    remoteDownloads = [
      for (final d in remoteDownloads)
        if (d.id == downloadId)
          DownloadItemDto(
            id: d.id,
            media: d.media,
            episodeId: d.episodeId,
            episodeNumber: d.episodeNumber,
            location: d.location,
            state: 'paused',
            bytesDone: d.bytesDone,
            bytesTotal: d.bytesTotal,
            createdAt: d.createdAt,
          )
        else
          d,
    ];
  }

  @override
  Future<void> resumeDownload(int downloadId) async {
    resumedIds.add(downloadId);
    remoteDownloads = [
      for (final d in remoteDownloads)
        if (d.id == downloadId)
          DownloadItemDto(
            id: d.id,
            media: d.media,
            episodeId: d.episodeId,
            episodeNumber: d.episodeNumber,
            location: d.location,
            state: 'downloading',
            bytesDone: 50 * 1024 * 1024,
            bytesTotal: 100 * 1024 * 1024,
            createdAt: d.createdAt,
          )
        else
          d,
    ];
  }

  @override
  Future<void> cancelDownload(int downloadId) async {
    cancelledIds.add(downloadId);
    remoteDownloads.removeWhere((d) => d.id == downloadId);
  }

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
  Future<String> getDefaultBackupPath() async {
    final custom = (settings['backup_dir'] ?? '').trim();
    final dir = custom.isNotEmpty ? custom : r'C:\Users\Test\Lumen\backups';
    return '$dir\\lumen-backup.json';
  }

  @override
  Future<String?> desktopSecureRead(String key) async => secureStore[key];

  @override
  Future<int> hubConnectPaired({
    required String host,
    required int port,
    required String certSha256,
    required String deviceToken,
    required String pcName,
  }) async {
    connectCalls++;
    pairedConnected = true;
    return 0;
  }

  @override
  Future<SyncSummaryDto> hubSyncNow() async {
    syncCalls++;
    return const SyncSummaryDto(
      pushed: 0,
      pulledApplied: 0,
      pulledStale: 0,
      pulledDuplicate: 0,
      flushedDownloads: 0,
    );
  }

  @override
  Future<HubOverviewDto> hubOverview() async => HubOverviewDto(
        deviceId: 'hp-01',
        serverRunning: false,
        serverPeerCount: 0,
        pairedConnected: pairedConnected,
        pairedPcName: settings['hub_paired_pc_name'],
        pairedHost: settings['hub_paired_host'],
        pairedPort: int.tryParse(settings['hub_paired_port'] ?? ''),
        pairedReachable: pairedConnected,
        waitingPcCount: 0,
      );
}

void main() {
  testWidgets(
    'Folder download lives in Download section and Folder backup lives in Data & backup and persists backup_dir',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final backend = _V0118FakeBackend();
      final ctrl = AppController(backend: backend);
      await ctrl.bootstrap();

      // DataAboutSettingsSection contains Folder backup (not Folder download).
      await tester.pumpWidget(
        MaterialApp(
          theme: LumenTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: DataAboutSettingsSection(controller: ctrl),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Folder download'), findsNothing);
      expect(find.text('Folder backup'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('setting_backup_folder_btn')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), r'E:\Backups\Lumen');
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();

      expect(backend.settings['backup_dir'], r'E:\Backups\Lumen');
      expect(find.text(r'E:\Backups\Lumen'), findsOneWidget);

      // SettingsScreen puts Folder download under Download.
      await tester.pumpWidget(
        MaterialApp(
          theme: LumenTheme.light(),
          home: Scaffold(body: SettingsScreen(controller: ctrl)),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('setting_download_folder_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('setting_backup_folder_btn')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Toggling PC Hub OFF -> ON preserves saved pairing data and auto-reconnects without re-pairing',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final backend = _V0118FakeBackend();
      final ctrl = AppController(backend: backend);
      await ctrl.bootstrap();

      await tester.pumpWidget(
        MaterialApp(
          theme: LumenTheme.light(),
          home: Scaffold(body: SettingsScreen(controller: ctrl)),
        ),
      );
      await tester.pumpAndSettle();

      final hubSwitch = find.byKey(const ValueKey('hub_enabled_switch'));
      expect(find.text('PC Studio'), findsOneWidget);

      // Toggle OFF -> hides Hub UI, keeps saved pairing credentials intact.
      await tester.tap(hubSwitch);
      await tester.pumpAndSettle();
      expect(backend.settings['hub_enabled'], 'false');
      expect(backend.settings['hub_paired_host'], '192.168.0.10');
      expect(backend.secureStore['hub_device_token'], 'tok-saved-123');
      expect(find.text('PC Studio'), findsNothing);

      // Toggle back ON -> auto-reconnects saved PC Hub and syncs immediately!
      await tester.tap(hubSwitch);
      await tester.pumpAndSettle();
      expect(backend.settings['hub_enabled'], 'true');
      expect(backend.connectCalls, 1);
      expect(backend.syncCalls, 1);
      expect(find.text('PC Studio'), findsOneWidget);
      expect(find.text('Terjangkau di 192.168.0.10:41777'), findsOneWidget);
    },
  );

  testWidgets(
    'DownloadsScreen controls remote PC Hub downloads (resume/pause/cancel) and syncs live MB progress',
    (tester) async {
      final backend = _V0118FakeBackend();
      final ctrl = AppController(backend: backend);
      await ctrl.bootstrap();

      await tester.pumpWidget(
        MaterialApp(
          theme: LumenTheme.light(),
          home: Scaffold(
            body: DownloadsScreen(controller: ctrl, onBack: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Some Overtime [NO WM]'), findsOneWidget);
      expect(find.textContaining('Gagal (Di PC)'), findsOneWidget);

      // Tap Resume (Lanjutkan) on failed remote PC download -> routes -42 & shows live progress!
      await tester.tap(find.byTooltip('Lanjutkan'));
      await tester.pumpAndSettle();
      expect(backend.resumedIds, [-42]);
      expect(
        find.textContaining('Mengunduh di PC · 50% · 50.0 MB / 100.0 MB'),
        findsOneWidget,
      );

      // Simulate PC advancing progress -> 1s live poll picks it up automatically on mobile!
      backend.remoteDownloads = [
        DownloadItemDto(
          id: -42,
          media: backend.remoteDownloads.first.media,
          episodeId: '3775137',
          episodeNumber: 1,
          location: 'pc',
          state: 'downloading',
          bytesDone: 80 * 1024 * 1024,
          bytesTotal: 100 * 1024 * 1024,
          createdAt: 1000,
        ),
      ];
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Mengunduh di PC · 80% · 80.0 MB / 100.0 MB'),
        findsOneWidget,
      );

      // Tap Pause -> routes -42.
      await tester.tap(find.byTooltip('Jeda'));
      await tester.pumpAndSettle();
      expect(backend.pausedIds, [-42]);
      expect(find.textContaining('Dijeda (Di PC) · 80%'), findsOneWidget);

      // Tap Cancel -> routes -42 and removes item.
      await tester.tap(find.byTooltip('Batalkan'));
      await tester.pumpAndSettle();
      expect(backend.cancelledIds, [-42]);
      expect(find.text('Tidak ada download yang berjalan.'), findsOneWidget);
    },
  );
}
