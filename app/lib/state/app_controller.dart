import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../platform/android_platform.dart';
import '../shell/navigation_model.dart';
import '../src/rust/api/dto.dart';
import '../theme/lumen_theme.dart';
import 'lumen_backend.dart';

class LibraryFilterState {
  const LibraryFilterState({
    this.sort = 'name',
    this.dlFilter = 'all',
    this.sourceFilter = 'all',
    this.categoryMode = 'all',
    this.selectedCategoryId,
  });

  final String sort;
  final String dlFilter;
  final String sourceFilter;
  final String categoryMode;
  final int? selectedCategoryId;
}

class AppController extends ChangeNotifier {
  AppController({
    required this.backend,
    ThemeMode initialThemeMode = ThemeMode.light,
    this.onDownloadsChanged,
  }) : _themeMode = initialThemeMode;

  final LumenBackend backend;
  final VoidCallback? onDownloadsChanged;

  static String get localBadgeLabel => Platform.isAndroid ? 'Di HP' : 'Di PC';
  static String get localOriginLabel =>
      Platform.isAndroid ? 'offline dari HP' : 'offline dari PC';
  static String get localDownloadingLabel =>
      Platform.isAndroid ? 'Mengunduh di HP' : 'Mengunduh di PC';

  ThemeMode _themeMode;
  Map<String, String> _settings = {
    'theme': 'light',
    'library_view': 'grid',
    'last_kind': 'anime',
    'player_auto_next': 'true',
    'player_auto_skip': 'false',
    'player_auto_rotate': 'true',
    'player_default_quality': 'highest',
    'player_complete_threshold': '90',
    'player_speed': '1x',
    'dl_where_lan': 'pc',
    'dl_where_away': 'queue',
    'dl_auto_delete': 'false',
    'dl_auto_delete_days': '7',
    'dns_provider': 'system',
    'dns_custom_url': '',
    'hub_close_to_tray': 'false',
    'notif_new_episode': 'true',
    'notif_late': 'false',
  };
  List<InstalledExtensionDto> _installedExtensions = const [];
  Set<String> _libraryKeys = const {};
  ContentKind _activeKind = ContentKind.anime;
  int _libraryRevision = 0;

  ThemeMode get themeMode => _themeMode;
  Map<String, String> get settings => _settings;
  List<InstalledExtensionDto> get installedExtensions => _installedExtensions;
  Set<String> get libraryKeys => _libraryKeys;
  bool isInLibrary(String sourceId, String mediaId) =>
      _libraryKeys.contains('$sourceId:$mediaId');
  ContentKind get activeKind => _activeKind;
  int get libraryRevision => _libraryRevision;
  bool get isGridView => _settings['library_view'] != 'list';

  /// Whether PC Hub & sync features are enabled.
  /// Honors explicit `hub_enabled` (`true`/`false`); when unset (e.g. upgrading
  /// from an older version), stays enabled if already paired to a PC host and
  /// defaults to off for fresh installs.
  bool get isHubEnabled {
    final explicit = _settings['hub_enabled'];
    if (explicit != null) return explicit == 'true';
    return (_settings['hub_paired_host'] ?? '').trim().isNotEmpty;
  }

  List<ContentKind> get visibleKinds {
    final present = <ContentKind>{};
    for (final ext in _installedExtensions) {
      if (!ext.enabled) continue;
      for (final raw in ext.kinds) {
        present.add(kindFromKey(raw));
      }
    }
    if (present.isEmpty) return const [ContentKind.anime];
    return ContentKind.values.where(present.contains).toList();
  }

  Future<void> bootstrap() async {
    try {
      final loaded = await backend.getAllSettings();
      _settings = {..._settings, ...loaded};
      _themeMode =
          _settings['theme'] == 'dark' ? ThemeMode.dark : ThemeMode.light;
      _activeKind = kindFromKey(_settings['last_kind'] ?? 'anime');
    } catch (_) {
      // Keep defaults if settings table is not yet readable.
    }
    await refreshExtensions();
    await refreshLibraryKeys();
  }

  Future<void> refreshLibraryKeys() async {
    try {
      final keys = await backend.listLibraryKeys();
      _libraryKeys = keys.toSet();
      notifyListeners();
    } catch (_) {
      // Non-fatal in minimal test stubs.
    }
  }

  Future<void> refreshExtensions() async {
    try {
      _installedExtensions = await backend.listInstalledExtensions();
      final visible = visibleKinds;
      if (!visible.contains(_activeKind)) {
        _activeKind = visible.first;
      }
      notifyListeners();
    } catch (_) {
      notifyListeners();
    }
  }

  Future<void> setActiveKind(ContentKind kind) async {
    if (_activeKind == kind) return;
    _activeKind = kind;
    _settings['last_kind'] = kindKey(kind);
    notifyListeners();
    await _persistSetting('last_kind', kindKey(kind));
  }

  Future<void> updateSetting(String key, String value) async {
    _settings = {..._settings, key: value};
    if (key == 'theme') {
      _themeMode = value == 'dark' ? ThemeMode.dark : ThemeMode.light;
    }
    notifyListeners();
    await _persistSetting(key, value);
    if (key == 'player_complete_threshold') {
      bumpLibraryRevision();
    }
    if (Platform.isAndroid &&
        (key == 'dns_provider' || key == 'dns_custom_url')) {
      try {
        final proxyUrl = await backend.getActiveDohProxyUrl();
        await AndroidPlatform.setWebViewProxy(proxyUrl);
      } catch (_) {
        // Non-fatal if proxy sync fails.
      }
    }
  }

  Future<RelocateDownloadsDto> changeDownloadDir(String newDir) async {
    final trimmed = newDir.trim();
    final summary = await backend.changeDownloadDir(trimmed);
    _settings = {..._settings, 'dl_dir': trimmed};
    if (summary.movedCount > 0) {
      _libraryRevision++;
      onDownloadsChanged?.call();
    }
    notifyListeners();
    return summary;
  }

  void bumpLibraryRevision() {
    _libraryRevision++;
    onDownloadsChanged?.call();
    notifyListeners();
    unawaited(refreshLibraryKeys());
  }

  LibraryFilterState getLibraryFilter(ContentKind kind) {
    final k = kindKey(kind);
    final rawCatId = _settings['lib_cat_id:$k'];
    final parsedCatId =
        rawCatId != null && rawCatId.isNotEmpty ? int.tryParse(rawCatId) : null;
    final catMode = _settings['lib_cat_mode:$k'] ?? 'all';
    return LibraryFilterState(
      sort: _settings['lib_sort:$k'] ?? 'name',
      dlFilter: _settings['lib_dl:$k'] ?? 'all',
      sourceFilter: _settings['lib_src:$k'] ?? 'all',
      categoryMode:
          (catMode == 'category' && parsedCatId == null) ? 'all' : catMode,
      selectedCategoryId: catMode == 'category' ? parsedCatId : null,
    );
  }

  Future<void> saveLibraryFilter(
    ContentKind kind,
    LibraryFilterState state,
  ) async {
    final k = kindKey(kind);
    final updates = <String, String>{
      'lib_sort:$k': state.sort,
      'lib_dl:$k': state.dlFilter,
      'lib_src:$k': state.sourceFilter,
      'lib_cat_mode:$k': state.categoryMode,
      'lib_cat_id:$k': state.selectedCategoryId?.toString() ?? '',
    };
    final changed = <String, String>{};
    for (final entry in updates.entries) {
      if (_settings[entry.key] != entry.value) {
        changed[entry.key] = entry.value;
      }
    }
    if (changed.isEmpty) return;
    _settings = {..._settings, ...changed};
    for (final entry in changed.entries) {
      await _persistSetting(entry.key, entry.value);
    }
  }

  Future<void> _persistSetting(String key, String value) async {
    try {
      await backend.setSetting(key, value);
    } catch (_) {
      // Settings save errors are non-fatal for immediate UI responsiveness.
    }
  }

  static String kindKey(ContentKind kind) {
    switch (kind) {
      case ContentKind.anime:
        return 'anime';
      case ContentKind.film:
        return 'film';
      case ContentKind.video:
        return 'video';
    }
  }

  static ContentKind kindFromKey(String key) {
    switch (key) {
      case 'film':
        return ContentKind.film;
      case 'video':
        return ContentKind.video;
      default:
        return ContentKind.anime;
    }
  }

  static String kindLabel(String key) {
    switch (key) {
      case 'film':
        return 'Film';
      case 'video':
        return 'Video';
      default:
        return 'Anime';
    }
  }
}

void showLumenToast(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final width = MediaQuery.sizeOf(context).width;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        message,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white),
      ),
      backgroundColor: LumenTokens.playerBg,
      elevation: 2,
      behavior: SnackBarBehavior.floating,
      width: width >= 480 ? 420 : null,
      margin: width < 480 ? const EdgeInsets.fromLTRB(16, 0, 16, 78) : null,
      duration: const Duration(milliseconds: 2400),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
    ),
  );
}
