import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/main.dart';
import 'package:lumen_app/shell/navigation_model.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';

import 'hub_stub_mixin.dart';

class _AccountFakeBackend with HubBackendStub implements LumenBackend {
  String _status = 'none';
  final Map<String, String> secureStore = {};
  bool expireNextFetch = false;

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
  Future<List<InstalledExtensionDto>> listInstalledExtensions() async => const [
        InstalledExtensionDto(
          id: 'demo-auth',
          name: 'DemoStream',
          version: '0.1.0',
          kinds: ['anime'],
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
      const [
        HistoryEntryDto(
          id: 1,
          media: MediaRefDto(
            sourceId: 'otakudesu',
            id: 'local-show',
            kind: 'anime',
            title: 'Anime Lokal Saja',
            url: 'https://otakudesu.blog/anime/local-show/',
          ),
          episodeRemoteId: 'ep-2',
          episodeNumber: 2,
          positionMs: 120000,
          watchedAt: 1000,
        ),
      ];

  @override
  Future<Map<String, String>> getAllSettings() async => const {
        'theme': 'light',
        'library_view': 'grid',
        'last_kind': 'anime',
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
  Future<List<AccountExtensionDto>> listAccountExtensions() async => [
        AccountExtensionDto(
          id: 'demo-auth',
          name: 'DemoStream',
          supportsLogin: true,
          supportsAccountHistory: true,
          supportsPushProgress: true,
          sessionStatus: _status,
          loginInfo: const LoginInfoDto(
            loginUrl: 'https://demo.example.test/login',
            successUrlContains: '/account',
            sessionCookieName: 'lumen_sid',
          ),
        ),
      ];

  @override
  Future<int> setSession(String extId, String domainUrl, String cookies) async {
    _status = 'active';
    return 1;
  }

  @override
  Future<void> clearSession(String extId) async {
    _status = 'none';
  }

  @override
  Future<String> sessionStatus(String extId) async => _status;

  @override
  Future<AccountHistoryPageDto> extAccountHistory(
    String extId,
    int page,
  ) async {
    if (expireNextFetch) {
      _status = 'expired';
      throw Exception('AUTH_REQUIRED: sesi habis, silakan login ulang');
    }
    return const AccountHistoryPageDto(
      items: [
        AccountHistoryItemDto(
          media: MediaRefDto(
            sourceId: 'demo-auth',
            id: 'acct-show',
            kind: 'anime',
            title: 'Anime Dari Akun Web',
            url: 'https://demo.example.test/anime/acct-show',
          ),
          episodeId: 'ep-7',
          episodeNumber: 7,
        ),
      ],
      hasNext: false,
    );
  }

  @override
  Future<void> desktopSecureWrite(String key, String value) async {
    secureStore[key] = value;
  }

  @override
  Future<String?> desktopSecureRead(String key) async => secureStore[key];

  @override
  Future<void> desktopSecureDelete(String key) async {
    secureStore.remove(key);
  }
}

void main() {
  testWidgets(
    'Akun website shows Segera hadir in Settings and History while local History remains intact',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final backend = _AccountFakeBackend();
      final ctrl = AppController(backend: backend);
      await ctrl.bootstrap();

      await tester.pumpWidget(
        LumenApp(
          controller: ctrl,
          initialDestination: NavDestination.settings,
        ),
      );
      await tester.pumpAndSettle();

      // Settings -> Akun website shows Segera hadir placeholder.
      expect(find.text('Akun website'), findsOneWidget);
      expect(find.text('Segera hadir'), findsOneWidget);
      expect(find.text('Sinkronisasi akun website segera hadir'), findsOneWidget);

      // Switch to History -> local tab shows local title.
      await tester.tap(find.text('History').first);
      await tester.pumpAndSettle();
      expect(find.text('Anime Lokal Saja'), findsOneWidget);

      // Switch to "Dari akun website" -> shows Segera hadir card cleanly.
      await tester.tap(find.text('Dari akun website'));
      await tester.pumpAndSettle();
      expect(find.text('Segera hadir'), findsOneWidget);
      expect(find.text('Riwayat akun website segera hadir'), findsOneWidget);
      expect(find.text('Anime Lokal Saja'), findsNothing);
    },
  );
}
