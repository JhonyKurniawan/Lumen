import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../shell/navigation_model.dart';
import '../src/rust/api/dto.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import '../widgets/bulk_library_actions.dart';
import '../widgets/challenge_dialog.dart';
import '../widgets/extension_filter_sheet.dart';
import '../widgets/lumen_controls.dart';
import '../widgets/lumen_icons.dart';
import '../widgets/lumen_motion.dart';
import '../widgets/lumen_search_field.dart';
import '../widgets/media_cards.dart';
import '../widgets/pagination_footer.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.controller,
    required this.initialQuery,
    this.sourceFilter,
    this.initialFilters = const {},
    required this.onBack,
    required this.onOpenMedia,
    this.onOpenSourceSearch,
  });

  final AppController controller;
  final String initialQuery;
  final InstalledExtensionDto? sourceFilter;
  final Map<String, String> initialFilters;
  final VoidCallback onBack;
  final ValueChanged<MediaRefDto> onOpenMedia;
  final void Function(InstalledExtensionDto source, String query)?
      onOpenSourceSearch;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  late final TextEditingController _queryCtrl =
      TextEditingController(text: widget.initialQuery);
  final _scrollCtrl = ScrollController();
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasNext = false;
  int _page = 1;
  int _requestGen = 0;
  String _activeQuery = '';
  DateTime? _lastLoadFinishedAt;
  String? _error;
  String? _loadMoreError;
  List<GlobalSearchGroupDto> _groups = const [];
  List<FilterDefDto> _filterDefs = const [];
  late Map<String, String> _activeFilters =
      Map<String, String>.from(widget.initialFilters);
  bool _selectionMode = false;
  final Map<String, MediaRefDto> _selectedItems = {};

  void _enterSelectionWith(MediaRefDto item) {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _selectionMode = true;
      _selectedItems[mediaSelectionKey(item.sourceId, item.id)] = item;
    });
  }

  void _handleItemLongPress(MediaRefDto item) {
    if (_selectionMode) {
      unawaited(HapticFeedback.selectionClick());
      _toggleSelectItem(item);
    } else {
      _enterSelectionWith(item);
    }
  }

  void _toggleSelectionMode() {
    setState(() {
      _selectionMode = !_selectionMode;
      if (!_selectionMode) _selectedItems.clear();
    });
  }

  bool get _isMobileViewport =>
      Platform.isAndroid ||
      MediaQuery.sizeOf(context).width < LumenTokens.breakpointTablet;

  void _toggleSelectItem(MediaRefDto item) {
    final key = mediaSelectionKey(item.sourceId, item.id);
    final autoExit = _isMobileViewport;
    setState(() {
      if (_selectedItems.containsKey(key)) {
        _selectedItems.remove(key);
        if (autoExit && _selectedItems.isEmpty) {
          _selectionMode = false;
        }
      } else {
        _selectedItems[key] = item;
      }
    });
  }

  void _exitSelectionMode() {
    if (!_selectionMode && _selectedItems.isEmpty) return;
    setState(() {
      _selectionMode = false;
      _selectedItems.clear();
    });
  }

  List<MediaRefDto> _allVisibleItems() =>
      [for (final g in _groups) ...g.items];

  Future<void> _bulkAddToLibrary() async {
    if (_selectedItems.isEmpty) return;
    final saved = await addMultipleToLibraryWithFlow(
      context: context,
      controller: widget.controller,
      selectedItems: _selectedItems.values.toList(),
    );
    if (saved > 0 && mounted) {
      _exitSelectionMode();
    }
  }

  InstalledExtensionDto? get _effectiveSingleSource {
    if (widget.sourceFilter != null) return widget.sourceFilter;
    final kindKey = AppController.kindKey(widget.controller.activeKind);
    final active = widget.controller.installedExtensions
        .where((e) => e.enabled && e.kinds.contains(kindKey))
        .toList();
    return active.length == 1 ? active.first : null;
  }

  InstalledExtensionDto? _findInstalledSource(String sourceId) {
    for (final ext in widget.controller.installedExtensions) {
      if (ext.id == sourceId) return ext;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    final single = _effectiveSingleSource;
    if (single != null) {
      unawaited(_loadFilters(single));
    }
    if (widget.initialQuery.trim().isNotEmpty ||
        (single != null && _activeFilters.isNotEmpty)) {
      _runSearch();
    }
  }

  Future<void> _loadFilters(InstalledExtensionDto? single) async {
    if (single == null) return;
    try {
      final defs = await widget.controller.backend.extFilters(single.id);
      if (!mounted || _effectiveSingleSource?.id != single.id) return;
      setState(() => _filterDefs = defs);
    } catch (_) {
      // Non-fatal: search still works without filter definitions.
    }
  }

  Future<void> _openFilterSheet() async {
    final single = _effectiveSingleSource;
    if (single == null || _filterDefs.isEmpty) return;
    final updated = await showExtensionFilterSheet(
      context,
      sourceName: single.name,
      defs: _filterDefs,
      initialValues: _activeFilters,
    );
    if (!mounted || updated == null) return;
    setState(() => _activeFilters = updated);
    if (_queryCtrl.text.trim().isNotEmpty || _activeFilters.isNotEmpty) {
      unawaited(_runSearch());
    } else {
      setState(() {
        _groups = const [];
        _hasNext = false;
        _error = null;
      });
    }
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _queryCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_effectiveSingleSource == null) return;
    if (shouldAutoLoadNextPage(
      controller: _scrollCtrl,
      loading: _loading,
      loadingMore: _loadingMore,
      hasNext: _hasNext,
      loadMoreError: _loadMoreError,
      lastLoadFinishedAt: _lastLoadFinishedAt,
    )) {
      unawaited(_loadMoreSingleSource());
    }
  }

  Future<void> _runSearch() async {
    final q = _queryCtrl.text.trim();
    final single = _effectiveSingleSource;
    final filters = Map<String, String>.from(_activeFilters);
    if (q.isEmpty && (single == null || filters.isEmpty)) return;
    final gen = ++_requestGen;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _hasNext = false;
      _page = 1;
      _activeQuery = q;
      _lastLoadFinishedAt = null;
      _error = null;
      _loadMoreError = null;
    });
    if (_scrollCtrl.hasClients) {
      _scrollCtrl.jumpTo(0);
    }
    try {
      List<GlobalSearchGroupDto> groups;
      var hasNext = false;
      if (single != null) {
        final page = filters.isNotEmpty
            ? await widget.controller.backend
                .extSearchFiltered(single.id, q, filters, 1)
            : await widget.controller.backend.extSearch(single.id, q, 1);
        hasNext = page.hasNext && page.items.isNotEmpty;
        groups = [
          GlobalSearchGroupDto(
            sourceId: single.id,
            sourceName: single.name,
            items: page.items,
            hasNext: hasNext,
          ),
        ];
      } else {
        final kind = AppController.kindKey(widget.controller.activeKind);
        groups = await widget.controller.backend.searchGlobal(kind, q);
      }
      if (!mounted || gen != _requestGen) return;
      setState(() {
        _groups = groups;
        _hasNext = hasNext;
        _page = 1;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || gen != _requestGen) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _loadMoreSingleSource() async {
    final single = _effectiveSingleSource;
    if (single == null ||
        _loading ||
        _loadingMore ||
        !_hasNext ||
        (_activeQuery.isEmpty && _activeFilters.isEmpty)) {
      return;
    }
    final gen = _requestGen;
    final filters = Map<String, String>.from(_activeFilters);
    final nextPage = _page + 1;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      final page = filters.isNotEmpty
          ? await widget.controller.backend
              .extSearchFiltered(single.id, _activeQuery, filters, nextPage)
          : await widget.controller.backend
              .extSearch(single.id, _activeQuery, nextPage);
      if (!mounted || gen != _requestGen) return;
      final existing = _groups.isNotEmpty ? _groups.first.items : const <MediaRefDto>[];
      final seen = existing.map((e) => e.id).toSet();
      final fresh = page.items.where((item) => seen.add(item.id)).toList();
      final nextHasNext = page.hasNext && fresh.isNotEmpty;
      setState(() {
        _groups = [
          GlobalSearchGroupDto(
            sourceId: single.id,
            sourceName: single.name,
            items: [...existing, ...fresh],
            hasNext: nextHasNext,
          ),
        ];
        _page = nextPage;
        _hasNext = nextHasNext;
        _loadingMore = false;
        _lastLoadFinishedAt = DateTime.now();
      });
    } catch (e) {
      if (!mounted || gen != _requestGen) return;
      setState(() {
        _loadMoreError = e.toString();
        _loadingMore = false;
      });
    }
  }

  Future<void> _solveChallengeFor(String sourceId, String? sourceName) async {
    final ok = await runChallengeVerificationFlow(
      context: context,
      controller: widget.controller,
      sourceId: sourceId,
      sourceName: sourceName,
    );
    if (ok && mounted) {
      unawaited(_runSearch());
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final kinds = widget.controller.visibleKinds;
    final single = _effectiveSingleSource;
    final isVideo = widget.sourceFilter != null
        ? widget.sourceFilter!.kinds.contains('video')
        : widget.controller.activeKind == ContentKind.video;

    final width = MediaQuery.sizeOf(context).width;
    final isMobile = Platform.isAndroid || width < LumenTokens.breakpointTablet;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: LumenTokens.headerPadding(width),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  LumenIconButton(
                    icon: LumenIconName.back,
                    tooltip: 'Kembali',
                    onPressed: widget.onBack,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: LumenSearchField(
                      controller: _queryCtrl,
                      hintText: widget.sourceFilter != null
                          ? 'Cari di ${widget.sourceFilter!.name}'
                          : 'Cari di semua website',
                      onSubmitted: (_) => _runSearch(),
                      height: 46,
                      iconSize: 20,
                    ),
                  ),
                  if (!isMobile && _allVisibleItems().isNotEmpty) ...[
                    const SizedBox(width: 4),
                    LumenIconButton(
                      key: const ValueKey('search_select_mode_btn'),
                      icon: LumenIconName.checklist,
                      tooltip: 'Pilih banyak',
                      color: _selectionMode ? colors.accentInk : colors.text,
                      onPressed: _toggleSelectionMode,
                    ),
                  ],
                  if (single != null && _filterDefs.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    ExtensionFilterButton(
                      activeCount: _activeFilters.length,
                      onTap: () => unawaited(_openFilterSheet()),
                    ),
                  ],
                ],
              ),
              LumenAnimatedReveal(
                visible: _selectionMode,
                child: SelectionActionBar(
                  selectedCount: _selectedItems.length,
                  allSelected: _allVisibleItems().isNotEmpty &&
                      _allVisibleItems().every(
                        (e) => _selectedItems
                            .containsKey(mediaSelectionKey(e.sourceId, e.id)),
                      ),
                  onCancel: _exitSelectionMode,
                  onToggleSelectAll: () {
                    final all = _allVisibleItems();
                    final allPicked = all.isNotEmpty &&
                        all.every(
                          (e) => _selectedItems
                              .containsKey(mediaSelectionKey(e.sourceId, e.id)),
                        );
                    final autoExit = _isMobileViewport;
                    setState(() {
                      if (allPicked) {
                        _selectedItems.clear();
                        if (autoExit) _selectionMode = false;
                      } else {
                        for (final e in all) {
                          _selectedItems[mediaSelectionKey(e.sourceId, e.id)] =
                              e;
                        }
                      }
                    });
                  },
                  actions: [
                    LumenButton(
                      key: const ValueKey('ext_bulk_add_library_btn'),
                      label: 'Tambah ke Library',
                      icon: LumenIconName.bookmark,
                      onPressed:
                          _selectedItems.isEmpty ? null : _bulkAddToLibrary,
                    ),
                  ],
                ),
              ),
              if (widget.sourceFilter == null && kinds.length > 1) ...[
                const SizedBox(height: 12),
                LumenSegmentedTabs<ContentKind>(
                  options: [
                    for (final k in kinds) LumenSegmentedOption(k, k.label),
                  ],
                  selected: widget.controller.activeKind,
                  onSelect: (k) async {
                    await widget.controller.setActiveKind(k);
                    if (!mounted) return;
                    setState(() {
                      _activeFilters = const {};
                      _filterDefs = const [];
                    });
                    final nextSingle = _effectiveSingleSource;
                    if (nextSingle != null) {
                      unawaited(_loadFilters(nextSingle));
                    }
                    await _runSearch();
                  },
                ),
              ],
              const SizedBox(height: 18),
            ],
          ),
        ),
        Expanded(
          child: ClipRect(
            child: Material(
              type: MaterialType.transparency,
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Padding(
                          padding: LumenTokens.contentPadding(width),
                          child: LumenErrorView(
                            message: _error!,
                            onRetry: _runSearch,
                            secondaryLabel:
                                single != null && isChallengeError(_error)
                                    ? 'Verifikasi di WebView'
                                    : null,
                            onSecondaryAction:
                                single != null && isChallengeError(_error)
                                    ? () => unawaited(
                                          _solveChallengeFor(
                                            single.id,
                                            single.name,
                                          ),
                                        )
                                    : null,
                          ),
                        )
                      : _groups.isEmpty
                          ? Center(
                              child: Text(
                                _queryCtrl.text.trim().isEmpty
                                    ? 'Ketik judul untuk mulai mencari.'
                                    : 'Tidak ada ekstensi aktif untuk jenis ini.',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(color: colors.textMuted),
                              ),
                            )
                          : single != null
                              ? _buildSingleSourceGrid(
                                  context,
                                  _groups.first,
                                  isVideo,
                                )
                              : ListView.separated(
                                  padding: LumenTokens.contentPadding(width),
                                  itemCount: _groups.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(height: 22),
                                  itemBuilder: (context, idx) {
                                    final group = _groups[idx];
                                    final matchedExt =
                                        _findInstalledSource(group.sourceId);
                                    return _SearchGroupSection(
                                      group: group,
                                      controller: widget.controller,
                                      isVideo: isVideo,
                                      screenWidth: width,
                                      selectionMode: _selectionMode,
                                      selectedKeys: _selectedItems.keys.toSet(),
                                      cacheLoader: widget
                                          .controller.backend.cacheCoverImage,
                                      onOpenMedia: (m) => _selectionMode
                                          ? _toggleSelectItem(m)
                                          : widget.onOpenMedia(m),
                                      onLongPressMedia: _handleItemLongPress,
                                      onRetry: _runSearch,
                                      onSolveChallenge:
                                          isChallengeError(group.error)
                                              ? () => unawaited(
                                                    _solveChallengeFor(
                                                      group.sourceId,
                                                      group.sourceName,
                                                    ),
                                                  )
                                              : null,
                                      onOpenAll: matchedExt != null &&
                                              widget.onOpenSourceSearch != null
                                          ? () => widget.onOpenSourceSearch!(
                                                matchedExt,
                                                _activeQuery,
                                              )
                                          : null,
                                    );
                                  },
                                ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSingleSourceGrid(
    BuildContext context,
    GlobalSearchGroupDto group,
    bool isVideo,
  ) {
    final colors = LumenColors.of(context);
    if (group.items.isEmpty) {
      return Center(
        child: Text(
          'Tidak ada hasil di ${group.sourceName}.',
          style: Theme.of(context)
              .textTheme
              .bodyMedium
              ?.copyWith(color: colors.textMuted),
        ),
      );
    }
    final width = MediaQuery.sizeOf(context).width;
    final minExtent = isVideo
        ? 220.0
        : (width >= LumenTokens.breakpointTablet ? 150.0 : 118.0);
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) => CustomScrollView(
      controller: _scrollCtrl,
      slivers: [
        SliverPadding(
          padding: LumenTokens.contentPadding(width),
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          group.sourceName,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${group.items.length} hasil',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
              SliverGrid(
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: minExtent + 40,
                  mainAxisSpacing: 18,
                  crossAxisSpacing: 14,
                  childAspectRatio: isVideo ? 0.98 : 0.47,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, idx) {
                    final item = group.items[idx];
                    final key = mediaSelectionKey(item.sourceId, item.id);
                    return MediaPosterCard(
                      media: item,
                      meta: group.sourceName,
                      inLibrary:
                          widget.controller.isInLibrary(item.sourceId, item.id),
                      selectionMode: _selectionMode,
                      selected: _selectedItems.containsKey(key),
                      cacheLoader: widget.controller.backend.cacheCoverImage,
                      onLongPress: () => _handleItemLongPress(item),
                      onTap: () => _selectionMode
                          ? _toggleSelectItem(item)
                          : widget.onOpenMedia(item),
                    );
                  },
                  childCount: group.items.length,
                ),
              ),
              SliverToBoxAdapter(
                child: LumenPaginationFooter(
                  currentPage: _page,
                  hasNext: _hasNext,
                  loadingMore: _loadingMore,
                  error: _loadMoreError,
                  hasItems: group.items.isNotEmpty,
                  onLoadMore: () => unawaited(_loadMoreSingleSource()),
                ),
              ),
            ],
          ),
        ),
      ],
      ),
    );
  }
}

class _SearchGroupSection extends StatelessWidget {
  const _SearchGroupSection({
    required this.group,
    required this.controller,
    required this.isVideo,
    required this.screenWidth,
    required this.cacheLoader,
    required this.onOpenMedia,
    required this.onRetry,
    this.selectionMode = false,
    this.selectedKeys = const {},
    this.onLongPressMedia,
    this.onSolveChallenge,
    this.onOpenAll,
  });

  final GlobalSearchGroupDto group;
  final AppController controller;
  final bool isVideo;
  final double screenWidth;
  final CoverCacheLoader cacheLoader;
  final ValueChanged<MediaRefDto> onOpenMedia;
  final VoidCallback onRetry;
  final bool selectionMode;
  final Set<String> selectedKeys;
  final ValueChanged<MediaRefDto>? onLongPressMedia;
  final VoidCallback? onSolveChallenge;
  final VoidCallback? onOpenAll;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final minExtent = isVideo
        ? 220.0
        : (screenWidth >= LumenTokens.breakpointTablet ? 150.0 : 118.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                group.sourceName,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${group.items.length} hasil',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (onOpenAll != null && group.items.isNotEmpty) ...[
              const SizedBox(width: 8),
              TextButton(
                onPressed: onOpenAll,
                child: Text(
                  'Lihat semua',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: colors.accentInk,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        if (group.error != null)
          LumenErrorView(
            title: 'Gagal mencari di ${group.sourceName}',
            message: group.error!,
            onRetry: onRetry,
            secondaryLabel:
                onSolveChallenge != null ? 'Verifikasi di WebView' : null,
            onSecondaryAction: onSolveChallenge,
          )
        else if (group.items.isEmpty)
          Text(
            'Tidak ada hasil.',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: colors.textMuted),
          )
        else ...[
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: minExtent + 40,
              mainAxisSpacing: 18,
              crossAxisSpacing: 14,
              childAspectRatio: isVideo ? 0.98 : 0.47,
            ),
            itemCount: group.items.length,
            itemBuilder: (context, idx) {
              final item = group.items[idx];
              return AnimatedBuilder(
                animation: controller,
                builder: (context, _) => MediaPosterCard(
                  media: item,
                  meta: group.sourceName,
                  inLibrary: controller.isInLibrary(item.sourceId, item.id),
                  selectionMode: selectionMode,
                  selected: selectedKeys
                      .contains(mediaSelectionKey(item.sourceId, item.id)),
                  cacheLoader: cacheLoader,
                  onLongPress: onLongPressMedia != null
                      ? () => onLongPressMedia!(item)
                      : null,
                  onTap: () => onOpenMedia(item),
                ),
              );
            },
          ),
          if (group.hasNext == true && onOpenAll != null) ...[
            const SizedBox(height: 14),
            Center(
              child: LumenButton(
                label: 'Lihat lebih banyak di ${group.sourceName}',
                ghost: true,
                onPressed: onOpenAll,
              ),
            ),
          ],
        ],
      ],
    );
  }
}
