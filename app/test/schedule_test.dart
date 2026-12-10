import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/main.dart';
import 'package:lumen_app/shell/navigation_model.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';

import 'hub_stub_mixin.dart';

class _ScheduleFakeBackend with HubBackendStub implements LumenBackend {
  final Map<String, String> _settings = {
    'theme': 'light',
    'library_view': 'grid',
    'last_kind': 'anime',
    'notif_new_episode': 'true',
    'notif_late': 'false',
  };
  bool emitNewEpOnPoll = false;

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
  Future<List<ScheduleEntryDto>> listLibrarySchedule(
    String kind,
    int tzOffsetMinutes,
  ) async =>
      const [
        ScheduleEntryDto(
          media: MediaRefDto(
            sourceId: 'otakudesu',
            id: 'frieren',
            kind: 'anime',
            title: 'Frieren',
            url: 'https://otakudesu.blog/anime/frieren/',
          ),
          predictedWeekday: 1,
          predictedMinute: 21 * 60,
          confidence: 0.92,
          status: 'on_time',
          nextCheckAt: 2000,
          lastEpisodeNumber: 4,
          observationCount: 4,
        ),
        ScheduleEntryDto(
          media: MediaRefDto(
            sourceId: 'otakudesu',
            id: 'youjo-senki',
            kind: 'anime',
            title: 'Youjo Senki S2',
            url: 'https://otakudesu.blog/anime/youjo-senki/',
          ),
          predictedWeekday: 4,
          predictedMinute: 22 * 60 + 30,
          confidence: 0.8,
          status: 'late',
          nextCheckAt: 2000,
          lastEpisodeNumber: 1,
          observationCount: 3,
        ),
        ScheduleEntryDto(
          media: MediaRefDto(
            sourceId: 'otakudesu',
            id: 'hiatus-show',
            kind: 'anime',
            title: 'Zom 100',
            url: 'https://otakudesu.blog/anime/zom-100/',
          ),
          predictedWeekday: 6,
          predictedMinute: 18 * 60,
          confidence: 0.5,
          status: 'hiatus',
          nextCheckAt: 2000,
          lastEpisodeNumber: 9,
          observationCount: 3,
        ),
      ];

  @override
  Future<List<ScheduleNotificationDto>> pollScheduleNow(
    int tzOffsetMinutes, {
    bool forceAll = false,
  }) async {
    if (!emitNewEpOnPoll) return const [];
    return const [
      ScheduleNotificationDto(
        kind: 'new_episode',
        sourceId: 'otakudesu',
        mediaId: 'frieren',
        title: 'Frieren',
        episodeNumber: 5,
        episodeTitle: 'Langkah Baru',
        detectedAt: 5000,
      ),
    ];
  }
}

void main() {
  testWidgets(
    'F7 UI: Jadwal (perkiraan) badges, explicit poll alert only on real new ep, notification toggles',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final backend = _ScheduleFakeBackend();
      final ctrl = AppController(backend: backend);
      await ctrl.bootstrap();

      await tester.pumpWidget(
        LumenApp(
          controller: ctrl,
          initialDestination: NavDestination.library,
        ),
      );
      await tester.pumpAndSettle();

      // Open Jadwal (perkiraan) from Library topbar icon.
      await tester.tap(find.byTooltip('Jadwal (perkiraan)'));
      await tester.pumpAndSettle();

      expect(find.text('Jadwal (perkiraan)'), findsOneWidget);
      expect(find.text('Frieren'), findsOneWidget);
      expect(find.text('Perkiraan Selasa · 21:00 · konsisten'), findsOneWidget);
      expect(find.text('Perkiraan'), findsOneWidget);
      expect(find.text('Terlambat'), findsOneWidget);
      expect(find.text('Hiatus'), findsOneWidget);

      // Poll when no new episode -> quiet message, NO false release notification.
      await tester.tap(find.text('Cek sekarang'));
      await tester.pumpAndSettle();
      expect(
        find.text('Belum ada episode baru yang terdeteksi'),
        findsOneWidget,
      );

      // Now backend actually detects Episode 5 -> release toast appears.
      backend.emitNewEpOnPoll = true;
      await tester.tap(find.text('Cek sekarang'));
      await tester.pumpAndSettle();
      expect(find.text('Frieren Ep 5 sudah rilis'), findsOneWidget);

      // Navigate to Settings -> Notifikasi toggles work and persist.
      await tester.tap(find.text('Setting').first);
      await tester.pumpAndSettle();
      expect(find.text('Episode baru'), findsOneWidget);
      expect(find.text('Rilis terlambat'), findsOneWidget);
      expect(backend._settings['notif_late'], 'false');
    },
  );
}
