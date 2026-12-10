import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/main.dart';
import 'package:lumen_app/platform/android_platform.dart';
import 'package:lumen_app/screens/hub_pairing_dialogs.dart';
import 'package:lumen_app/shell/navigation_model.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';
import 'package:lumen_app/widgets/app_update_dialog.dart';

import 'hub_stub_mixin.dart';

class _HubDistBackend with HubBackendStub implements LumenBackend {
  final Map<String, String> _settings = {
    'theme': 'light',
    'library_view': 'grid',
    'last_kind': 'anime',
  };

  List<InstalledExtensionDto> installed = [
    const InstalledExtensionDto(
      id: 'samehadaku',
      name: 'Samehadaku',
      version: '0.1.0',
      kinds: ['anime'],
      abiVersion: 1,
      enabled: true,
      repoUrl: 'hub://PC Rumah',
      sha256: 'old-sha',
      settings: {},
      health: 'healthy',
    ),
  ];

  final List<AvailableExtensionDto> available = [
    const AvailableExtensionDto(
      repoUrl: 'hub://PC Rumah',
      id: 'samehadaku',
      name: 'Samehadaku',
      version: '0.1.1',
      abiVersion: 1,
      kinds: ['anime'],
      sha256: 'new-sha',
    ),
    const AvailableExtensionDto(
      repoUrl: 'hub://PC Rumah',
      id: 'otakudesu',
      name: 'Otakudesu',
      version: '0.1.0',
      abiVersion: 1,
      kinds: ['anime'],
      sha256: 'ota-sha',
    ),
  ];

  AppUpdateDto? pendingUpdate;
  int downloadCalls = 0;
  final List<String> installedIds = [];
  String? lastPairedQr;
  String? lastPairedDeviceName;

  @override
  String coreVersion() => 'Lumen Core v0.1.0';
  @override
  Future<void> initCore(String appDir) async {}
  @override
  Future<List<RepoDto>> listRepos() async => const [];
  @override
  Future<RepoDto> addRepo(String url) async =>
      RepoDto(url: url, name: 'Manual', publicKey: '00');
  @override
  Future<List<AvailableExtensionDto>> listAvailableExtensions() async =>
      List.of(available);
  @override
  Future<List<InstalledExtensionDto>> listInstalledExtensions() async =>
      List.of(installed);
  @override
  Future<InstalledExtensionDto> installExtension(String extId) async {
    installedIds.add(extId);
    final found = available.firstWhere((e) => e.id == extId);
    final updated = InstalledExtensionDto(
      id: found.id,
      name: found.name,
      version: found.version,
      kinds: found.kinds,
      abiVersion: found.abiVersion,
      enabled: true,
      repoUrl: found.repoUrl,
      sha256: found.sha256,
      settings: const {},
      health: 'healthy',
    );
    installed.removeWhere((e) => e.id == extId);
    installed.add(updated);
    return updated;
  }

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
        origin: 'online',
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
  Future<HubOverviewDto> hubOverview() async => const HubOverviewDto(
        deviceId: 'hp-test',
        serverRunning: false,
        serverPeerCount: 0,
        pairedConnected: true,
        pairedPcName: 'PC Rumah',
        pairedHost: '192.168.0.188',
        pairedPort: 41777,
        pairedReachable: true,
        waitingPcCount: 0,
      );

  @override
  Future<AppUpdateDto?> hubCheckAppUpdate(String abi) async => pendingUpdate;

  @override
  Future<PairedHubDto> hubPair(String qrJson, String deviceName) async {
    lastPairedQr = qrJson;
    lastPairedDeviceName = deviceName;
    return const PairedHubDto(
      host: '192.168.0.188',
      port: 41777,
      certSha256: 'aabbcc',
      deviceToken: 'tok-auto',
      pcName: 'PC Rumah',
    );
  }

  @override
  Future<String> hubDownloadAppUpdate(
    String abi, {
    String? expectedSha256,
  }) async {
    downloadCalls++;
    return '/data/user/0/com.lumen.lumen_app/files/cache/updates/lumen-update.apk';
  }
}

void main() {
  test('isNewerAppUpdate detects newer version and changed SHA-256 without downgrading', () {
    const local = AndroidAppBuildInfo(
      versionName: '0.1.0',
      versionCode: 2001,
      abi: 'arm64-v8a',
      apkSha256: 'aaaa',
    );
    const same = AppUpdateDto(
      versionName: '0.1.0',
      versionCode: 2001,
      abi: 'arm64-v8a',
      filename: 'Lumen-0.1.0-android-arm64-v8a.apk',
      sha256: 'AAAA',
      sizeBytes: 40000000,
      modifiedMs: 1000,
      pcName: 'PC Rumah',
    );
    const newer = AppUpdateDto(
      versionName: '0.1.1',
      versionCode: 2002,
      abi: 'arm64-v8a',
      filename: 'Lumen-0.1.1-android-arm64-v8a.apk',
      sha256: 'bbbb',
      sizeBytes: 42000000,
      modifiedMs: 2000,
      pcName: 'PC Rumah',
    );
    const older = AppUpdateDto(
      versionName: '0.0.9',
      versionCode: 1999,
      abi: 'arm64-v8a',
      filename: 'Lumen-0.0.9-android-arm64-v8a.apk',
      sha256: 'cccc',
      sizeBytes: 40000000,
      modifiedMs: 500,
      pcName: 'PC Rumah',
    );

    expect(isNewerAppUpdate(local, same), isFalse);
    expect(isNewerAppUpdate(local, newer), isTrue);
    expect(isNewerAppUpdate(local, older), isFalse);
  });

  testWidgets(
      'ExtensionsScreen auto-lists PC Hub catalog without manual repo URL and shows inline update button',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final backend = _HubDistBackend();
    final ctrl = AppController(backend: backend);
    await ctrl.bootstrap();

    await tester.pumpWidget(
      LumenApp(
        controller: ctrl,
        initialDestination: NavDestination.extensions,
      ),
    );
    await tester.pumpAndSettle();

    // Installed tab shows Perbarui right next to Samehadaku (0.1.0 -> 0.1.1).
    expect(find.text('Samehadaku'), findsOneWidget);
    expect(find.text('Perbarui'), findsOneWidget);

    // Switch to Tersedia tab: PC Hub catalog appears automatically at the top.
    await tester.tap(find.text('Tersedia'));
    await tester.pumpAndSettle();

    expect(find.text('Katalog otomatis · PC Rumah'), findsOneWidget);
    expect(find.text('Otakudesu'), findsOneWidget);
    expect(find.text('Pasang'), findsOneWidget);

    await tester.tap(find.text('Pasang'));
    await tester.pumpAndSettle();

    expect(backend.installedIds, contains('otakudesu'));
  });

  testWidgets(
      'AppUpdateCoordinator prompts on newer PC Hub APK, handles permission flow, and launches installer',
      (tester) async {
    AppUpdateCoordinator.resetForTest();
    final backend = _HubDistBackend()
      ..pendingUpdate = const AppUpdateDto(
        versionName: '0.1.1',
        versionCode: 2002,
        abi: 'arm64-v8a',
        filename: 'Lumen-0.1.1-android-arm64-v8a.apk',
        sha256: 'new-apk-sha256',
        sizeBytes: 47 * 1024 * 1024,
        modifiedMs: 5000,
        pcName: 'PC Rumah',
      );
    final ctrl = AppController(backend: backend);
    await ctrl.bootstrap();

    await tester.pumpWidget(LumenApp(controller: ctrl));
    await tester.pumpAndSettle();

    final installOutcomes = ['permission_required', 'started'];
    final installedPaths = <String>[];
    final ctx = tester.element(find.byType(Scaffold).first);

    final promptFuture = AppUpdateCoordinator.checkAndPrompt(
      context: ctx,
      controller: ctrl,
      buildInfoLoader: () async => const AndroidAppBuildInfo(
        versionName: '0.1.0',
        versionCode: 2001,
        abi: 'arm64-v8a',
        apkSha256: 'old-apk-sha256',
      ),
      apkInstaller: (path) async {
        installedPaths.add(path);
        return installOutcomes.removeAt(0);
      },
    );
    await tester.pumpAndSettle();

    expect(find.text('Pembaruan Lumen tersedia'), findsOneWidget);
    expect(find.textContaining('v0.1.1'), findsOneWidget);
    expect(find.text('Unduh & pasang'), findsOneWidget);

    // First tap downloads APK and handles missing unknown-sources permission.
    await tester.tap(find.text('Unduh & pasang'));
    await tester.pumpAndSettle();
    expect(backend.downloadCalls, 1);
    expect(find.text('Pasang sekarang'), findsOneWidget);

    // Second tap reuses downloaded APK without downloading again and starts installer.
    await tester.tap(find.text('Pasang sekarang'));
    await tester.pumpAndSettle();
    await promptFuture;

    expect(backend.downloadCalls, 1);
    expect(installedPaths.length, 2);
    expect(find.text('Pembaruan Lumen tersedia'), findsNothing);
  });

  testWidgets(
      'pairWithPcAuto scans QR and pairs automatically using default device name without manual form',
      (tester) async {
    final backend = _HubDistBackend();
    final ctrl = AppController(backend: backend);
    await ctrl.bootstrap();

    await tester.pumpWidget(LumenApp(controller: ctrl));
    await tester.pumpAndSettle();

    final ctx = tester.element(find.byType(Scaffold).first);
    const scannedPayload =
        '{"host":"192.168.0.188","port":41777,"cert_sha256":"aabb","pairing_code":"654321","pc_name":"PC Rumah","expires_at_ms":9999999999999}';

    final paired = await pairWithPcAuto(
      ctx,
      ctrl,
      qrScanner: () async => const AndroidQrScanResult(
        status: 'scanned',
        qrJson: scannedPayload,
        deviceName: 'Infinix ZERO 30',
      ),
    );

    expect(paired, isNotNull);
    expect(paired!.pcName, 'PC Rumah');
    expect(backend.lastPairedQr, scannedPayload);
    expect(backend.lastPairedDeviceName, 'Infinix ZERO 30');
    expect(find.text('Data QR pairing (JSON)'), findsNothing);
  });
}
