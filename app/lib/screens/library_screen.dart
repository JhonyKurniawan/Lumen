import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../shell/navigation_model.dart';
import '../src/rust/api/dto.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import '../widgets/bulk_library_actions.dart';
import '../widgets/lumen_controls.dart';
import '../widgets/lumen_dropdown.dart';
import '../widgets/lumen_icons.dart';
import '../widgets/lumen_motion.dart';
import '../widgets/media_cards.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    super.key,
    required this.controller,
    required this.onOpenMedia,
    this.onResumeWatching,
    required this.onOpenBrowse,
    required this.onOpenSearch,
    this.onOpenDownloads,
    this.onOpenSchedule,
  });

  final AppController controller;
  final ValueChanged<MediaRefDto> onOpenMedia;
  final ValueChanged<ContinueWatchingDto>? onResumeWatching;
  final VoidCallback onOpenBrowse;
  final VoidCallback onOpenSearch;
  final VoidCallback? onOpenDownloads;
  final VoidCallback? onOpenSchedule;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  String _categoryMode = 'all';
  int? _selectedCategoryId;
  String _sort = 'name';
  String _dlFilter = 'all';
  String _sourceFilter = 'all';

  bool _loading = true;
  String? _error;
  LibraryViewDto? _view;
  List<ContinueWatchingDto> _continueItems = const [];
  int _activeDownloads = 0;
  ContentKind? _lastKind;
  int _lastRevision = -1;
  bool _selectionMode = false;
  final Set<String> _selectedKeys = {};

  final _continueScrollCtrl = ScrollController();
  final _categoryScrollCtrl = ScrollController();

  void _hydrateFilters(ContentKind kind) {
    final saved = widget.controller.getLibraryFilter(kind);
    _sort = saved.sort;
    _dlFilter = saved.dlFilter;
    _sourceFilter = saved.sourceFilter;
    _categoryMode = saved.categoryMode;
    _selectedCategoryId = saved.selectedCategoryId;
  }

  void _persistFilters() {
    unawaited(
      widget.controller.saveLibraryFilter(
        widget.controller.activeKind,
        LibraryFilterState(
          sort: _sort,
          dlFilter: _dlFilter,
          sourceFilter: _sourceFilter,
          categoryMode: _categoryMode,
          selectedCategoryId: _selectedCategoryId,
        ),
      ),
    );
  }

  void _enterSelectionWith(String key) {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _selectionMode = true;
      _selectedKeys.add(key);
    });
  }

  void _onItemLongPress(String key) {
    if (_selectionMode) {
      _toggleSelectKey(key);
    } else {
      _enterSelectionWith(key);
    }
  }

  void _toggleSelectionMode() {
    setState(() {
      _selectionMode = !_selectionMode;
      if (!_selectionMode) _selectedKeys.clear();
    });
  }

  bool get _isMobileViewport =>
      Platform.isAndroid ||
      MediaQuery.sizeOf(context).width < LumenTokens.breakpointTablet;

  void _toggleSelectKey(String key) {
    final autoExit = _isMobileViewport;
    setState(() {
      if (!_selectedKeys.remove(key)) {
        _selectedKeys.add(key);
      } else if (autoExit && _selectedKeys.isEmpty) {
        _selectionMode = false;
      }
    });
  }

  void _exitSelectionMode() {
    if (!_selectionMode && _selectedKeys.isEmpty) return;
    setState(() {
      _selectionMode = false;
      _selectedKeys.clear();
    });
  }

  List<LibraryItemDto> _selectedEntries() {
    final items = _view?.items ?? const <LibraryItemDto>[];
    return items
        .where(
          (e) => _selectedKeys
              .contains(mediaSelectionKey(e.media.sourceId, e.media.id)),
        )
        .toList();
  }

  Future<void> _bulkChangeCategory() async {
    final selected = _selectedEntries();
    if (selected.isEmpty) return;
    final ok = await bulkChangeLibraryCategories(
      context: context,
      controller: widget.controller,
      kind: widget.controller.activeKind,
      selectedItems: selected,
    );
    if (ok && mounted) _exitSelectionMode();
  }

  Future<void> _bulkDelete() async {
    final selected = _selectedEntries();
    if (selected.isEmpty) return;
    final ok = await confirmAndBulkDeleteFromLibrary(
      context: context,
      controller: widget.controller,
      selectedItems: selected,
    );
    if (ok && mounted) _exitSelectionMode();
  }

  @override
  void initState() {
    super.initState();
    _hydrateFilters(widget.controller.activeKind);
    widget.controller.addListener(_onControllerChanged);
    _load();
  }

  @override
  void dispose() {
    _continueScrollCtrl.dispose();
    _categoryScrollCtrl.dispose();
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (_lastKind != widget.controller.activeKind) {
      _hydrateFilters(widget.controller.activeKind);
      _selectionMode = false;
      _selectedKeys.clear();
      if (_categoryScrollCtrl.hasClients) {
        _categoryScrollCtrl.jumpTo(0);
      }
      _load();
    } else if (_lastRevision != widget.controller.libraryRevision) {
      _load();
    } else {
      if (mounted) setState(() {});
    }
  }

  Future<void> _load() async {
    _lastKind = widget.controller.activeKind;
    _lastRevision = widget.controller.libraryRevision;
    final showInitialSpinner = _view == null;
    setState(() {
      if (showInitialSpinner) _loading = true;
      _error = null;
    });
    try {
      final kind = AppController.kindKey(widget.controller.activeKind);
      var view = await widget.controller.backend.getLibrary(
        kind: kind,
        categoryMode: _categoryMode,
        categoryId: _selectedCategoryId,
        sort: _sort,
        downloadFilter: _dlFilter,
        sourceFilter: _sourceFilter == 'all' ? null : _sourceFilter,
      );
      final missingCategory = _categoryMode == 'category' &&
          !view.categories.any((c) => c.id == _selectedCategoryId);
      final missingFavorit =
          _categoryMode == 'favorit' && !view.hasVirtualFavorites;
      if (missingFavorit || missingCategory) {
        _categoryMode = 'all';
        _selectedCategoryId = null;
        _persistFilters();
        view = await widget.controller.backend.getLibrary(
          kind: kind,
          categoryMode: 'all',
          sort: _sort,
          downloadFilter: _dlFilter,
          sourceFilter: _sourceFilter == 'all' ? null : _sourceFilter,
        );
      }
      final cont = await widget.controller.backend.getContinueWatching(kind);
      final allDl = await widget.controller.backend.listDownloads();
      var activeCount = allDl.where((d) => d.state != 'done').length;
      if (widget.controller.isHubEnabled &&
          (widget.controller.settings['hub_paired_host'] ?? '')
              .trim()
              .isNotEmpty) {
        try {
          final remoteDl =
              await widget.controller.backend.hubListRemoteDownloads();
          final localKeys = allDl
              .map((d) => '${d.media.sourceId}:${d.media.id}:${d.episodeId}')
              .toSet();
          activeCount += remoteDl
              .where(
                (d) =>
                    d.state != 'done' &&
                    !localKeys.contains(
                      '${d.media.sourceId}:${d.media.id}:${d.episodeId}',
                    ),
              )
              .length;
        } catch (_) {
          // PC Hub unreachable; keep local active download count.
        }
      }
      if (!mounted) return;
      final validKeys = view.items
          .map((e) => mediaSelectionKey(e.media.sourceId, e.media.id))
          .toSet();
      setState(() {
        _view = view;
        _continueItems = cont;
        _activeDownloads = activeCount;
        _selectedKeys.retainAll(validKeys);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _openSortFilterSheet() async {
    var sort = _sort;
    var dl = _dlFilter;
    final kindKey = AppController.kindKey(widget.controller.activeKind);
    final sources = widget.controller.installedExtensions
        .where((e) => e.enabled && e.kinds.contains(kindKey))
        .toList();
    var src = sources.any((s) => s.id == _sourceFilter) ? _sourceFilter : 'all';

    await showLumenSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Urutkan & filter',
                style: Theme.of(ctx).textTheme.headlineSmall,
              ),
              const SizedBox(height: 14),
              Text('Urutkan', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 8),
              LumenSegmentedTabs<String>(
                options: const [
                  LumenSegmentedOption('name', 'Nama'),
                  LumenSegmentedOption('added', 'Ditambahkan'),
                  LumenSegmentedOption('watched', 'Terakhir ditonton'),
                ],
                selected: sort,
                onSelect: (v) => setModalState(() => sort = v),
              ),
              const SizedBox(height: 16),
              Text('Unduhan', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 8),
              LumenSegmentedTabs<String>(
                options: const [
                  LumenSegmentedOption('all', 'Semua'),
                  LumenSegmentedOption('downloaded', 'Sudah diunduh'),
                  LumenSegmentedOption('not_downloaded', 'Belum diunduh'),
                ],
                selected: dl,
                onSelect: (v) => setModalState(() => dl = v),
              ),
              if (sources.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text('Ekstensi', style: Theme.of(ctx).textTheme.titleMedium),
                const SizedBox(height: 8),
                LumenDropdown<String>(
                  expanded: true,
                  value: src,
                  options: [
                    const LumenDropdownOption('all', 'Semua ekstensi'),
                    for (final s in sources) LumenDropdownOption(s.id, s.name),
                  ],
                  onChanged: (v) => setModalState(() => src = v),
                ),
              ],
              const SizedBox(height: 20),
              LumenButton(
                label: 'Terapkan',
                expand: true,
                onPressed: () {
                  Navigator.of(ctx).pop();
                  setState(() {
                    _sort = sort;
                    _dlFilter = dl;
                    _sourceFilter = src;
                  });
                  _persistFilters();
                  _load();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final kinds = widget.controller.visibleKinds;
    final isGrid = widget.controller.isGridView;
    final filtered = _dlFilter != 'all' || _sourceFilter != 'all';
    final width = MediaQuery.sizeOf(context).width;
    final isMobile = Platform.isAndroid || width < LumenTokens.breakpointTablet;

    final contentPad = LumenTokens.contentPadding(width);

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
                  Expanded(
                    child: Text(
                      'Library',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.displaySmall,
                    ),
                  ),
                  LumenIconButton(
                    icon: LumenIconName.search,
                    tooltip: 'Cari',
                    onPressed: widget.onOpenSearch,
                  ),
                  if (widget.onOpenSchedule != null &&
                      widget.controller.activeKind == ContentKind.anime)
                    LumenIconButton(
                      icon: LumenIconName.clock,
                      tooltip: 'Jadwal (perkiraan)',
                      onPressed: widget.onOpenSchedule!,
                    ),
                  if (widget.onOpenDownloads != null)
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        LumenIconButton(
                          icon: LumenIconName.download,
                          tooltip: 'Antrean download',
                          onPressed: widget.onOpenDownloads!,
                        ),
                        if (_activeDownloads > 0)
                          Positioned(
                            right: 2,
                            top: 2,
                            child: Container(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 5),
                              constraints: const BoxConstraints(
                                minWidth: 16,
                                minHeight: 16,
                              ),
                              decoration: BoxDecoration(
                                color: colors.accentInk,
                                borderRadius: BorderRadius.circular(
                                  LumenTokens.radiusPill,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                '$_activeDownloads',
                                style: TextStyle(
                                  color: colors.bg,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  if (!isMobile)
                    LumenIconButton(
                      key: const ValueKey('library_select_mode_btn'),
                      icon: LumenIconName.checklist,
                      tooltip: 'Pilih banyak',
                      color: _selectionMode ? colors.accentInk : colors.text,
                      onPressed: _toggleSelectionMode,
                    ),
                ],
              ),
              LumenAnimatedReveal(
                visible: _selectionMode,
                child: SelectionActionBar(
                  selectedCount: _selectedKeys.length,
                  allSelected: (_view?.items.isNotEmpty ?? false) &&
                      _selectedKeys.length == (_view?.items.length ?? 0),
                  onCancel: _exitSelectionMode,
                  onToggleSelectAll: () {
                    final items = _view?.items ?? const <LibraryItemDto>[];
                    final autoExit = _isMobileViewport;
                    setState(() {
                      if (_selectedKeys.length == items.length &&
                          items.isNotEmpty) {
                        _selectedKeys.clear();
                        if (autoExit) _selectionMode = false;
                      } else {
                        _selectedKeys
                          ..clear()
                          ..addAll(
                            items.map(
                              (e) => mediaSelectionKey(
                                e.media.sourceId,
                                e.media.id,
                              ),
                            ),
                          );
                      }
                    });
                  },
                  actions: [
                    LumenButton(
                      key: const ValueKey('library_bulk_category_btn'),
                      label: 'Ganti kategori',
                      icon: LumenIconName.bookmark,
                      ghost: true,
                      onPressed:
                          _selectedKeys.isEmpty ? null : _bulkChangeCategory,
                    ),
                    LumenButton(
                      key: const ValueKey('library_bulk_delete_btn'),
                      label: 'Hapus',
                      icon: LumenIconName.trash,
                      ghost: true,
                      danger: true,
                      onPressed: _selectedKeys.isEmpty ? null : _bulkDelete,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  if (kinds.length > 1) ...[
                    Flexible(
                      child: LumenSegmentedTabs<ContentKind>(
                        options: [
                          for (final k in kinds)
                            LumenSegmentedOption(k, k.label),
                        ],
                        selected: widget.controller.activeKind,
                        onSelect: widget.controller.setActiveKind,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  LumenIconButton(
                    icon: LumenIconName.sort,
                    tooltip: 'Urutkan dan filter',
                    color: filtered ? colors.accentInk : colors.text,
                    onPressed: _openSortFilterSheet,
                  ),
                  LumenIconButton(
                    icon: isGrid ? LumenIconName.list : LumenIconName.grid,
                    tooltip: 'Ganti tampilan',
                    onPressed: () => widget.controller.updateSetting(
                      'library_view',
                      isGrid ? 'list' : 'grid',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
        Expanded(
          child: ClipRect(
            key: const ValueKey('library_scroll_clip'),
            child: Material(
              type: MaterialType.transparency,
              child: (_loading && _view == null)
                  ? const Center(child: CircularProgressIndicator())
                  : (_error != null && _view == null)
                      ? Padding(
                          padding: contentPad,
                          child:
                              LumenErrorView(message: _error!, onRetry: _load),
                        )
                      : _buildContent(context, colors, width, isGrid),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildContent(
    BuildContext context,
    LumenColors colors,
    double width,
    bool isGrid,
  ) {
    final view = _view;
    if (view == null) return const SizedBox.shrink();
    final isVideo = widget.controller.activeKind == ContentKind.video;
    final minExtent = isVideo
        ? 220.0
        : (width >= LumenTokens.breakpointTablet ? 150.0 : 118.0);

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: LumenTokens.contentPadding(width),
          sliver: SliverMainAxisGroup(
            slivers: [
              if (_continueItems.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Lanjutkan menonton',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 96,
                    child: _HorizontalMouseWheelScroll(
                      controller: _continueScrollCtrl,
                      child: ListView.separated(
                        key: const ValueKey('continue_watching_list'),
                        controller: _continueScrollCtrl,
                        scrollDirection: Axis.horizontal,
                        itemCount: _continueItems.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 12),
                        itemBuilder: (context, idx) {
                          final item = _continueItems[idx];
                          return _ContinueCard(
                            item: item,
                            cacheLoader:
                                widget.controller.backend.cacheCoverImage,
                            onTap: () => widget.onResumeWatching != null
                                ? widget.onResumeWatching!(item)
                                : widget.onOpenMedia(item.media),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: _HorizontalMouseWheelScroll(
              controller: _categoryScrollCtrl,
              child: SingleChildScrollView(
                key: const PageStorageKey('library_category_strip'),
                controller: _categoryScrollCtrl,
                scrollDirection: Axis.horizontal,
                child: Row(
                children: [
                  LumenCategoryChip(
                    label: 'Semua',
                    selected: _categoryMode == 'all',
                    onTap: () {
                      setState(() {
                        _categoryMode = 'all';
                        _selectedCategoryId = null;
                      });
                      _persistFilters();
                      _load();
                    },
                  ),
                  if (view.hasVirtualFavorites) ...[
                    const SizedBox(width: 8),
                    LumenCategoryChip(
                      key: const ValueKey('library_category_favorit'),
                      label: 'Favorit',
                      dashed: true,
                      selected: _categoryMode == 'favorit',
                      onTap: () {
                        setState(() {
                          _categoryMode = 'favorit';
                          _selectedCategoryId = null;
                        });
                        _persistFilters();
                        _load();
                      },
                    ),
                  ],
                  for (final cat in view.categories) ...[
                    const SizedBox(width: 8),
                    LumenCategoryChip(
                      label: cat.name,
                      selected: _categoryMode == 'category' &&
                          _selectedCategoryId == cat.id,
                      onTap: () {
                        setState(() {
                          _categoryMode = 'category';
                          _selectedCategoryId = cat.id;
                        });
                        _persistFilters();
                        _load();
                      },
                    ),
                  ],
                ],
              ),
              ),
            ),
          ),
        ),
        if (view.items.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Belum ada judul di sini.',
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: colors.textMuted),
                  ),
                  const SizedBox(height: 12),
                  LumenButton(
                    label: 'Cari di Browse',
                    onPressed: widget.onOpenBrowse,
                  ),
                ],
              ),
            ),
          )
        else if (isGrid)
          SliverGrid(
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: minExtent + 40,
              mainAxisSpacing: 18,
              crossAxisSpacing: 14,
              childAspectRatio: isVideo ? 0.98 : 0.47,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, idx) {
                final entry = view.items[idx];
                final key = mediaSelectionKey(entry.media.sourceId, entry.media.id);
                return MediaPosterCard(
                  media: entry.media,
                  meta: entry.media.sourceId,
                  progressPercent: entry.progressPercent,
                  downloadedBadge: entry.downloadedCount > 0
                      ? AppController.localBadgeLabel
                      : null,
                  selectionMode: _selectionMode,
                  selected: _selectedKeys.contains(key),
                  cacheLoader: widget.controller.backend.cacheCoverImage,
                  onLongPress: () => _onItemLongPress(key),
                  onTap: () => _selectionMode
                      ? _toggleSelectKey(key)
                      : widget.onOpenMedia(entry.media),
                );
              },
              childCount: view.items.length,
            ),
          )
        else
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, idx) {
                final entry = view.items[idx];
                final key = mediaSelectionKey(entry.media.sourceId, entry.media.id);
                return MediaListTile(
                  media: entry.media,
                  subtitle: entry.downloadedCount > 0
                      ? '${entry.media.sourceId} · tersedia offline'
                      : entry.media.sourceId,
                  selectionMode: _selectionMode,
                  selected: _selectedKeys.contains(key),
                  cacheLoader: widget.controller.backend.cacheCoverImage,
                  onLongPress: () => _onItemLongPress(key),
                  onTap: () => _selectionMode
                      ? _toggleSelectKey(key)
                      : widget.onOpenMedia(entry.media),
                );
              },
              childCount: view.items.length,
            ),
          ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({
    required this.item,
    required this.cacheLoader,
    required this.onTap,
  });

  final ContinueWatchingDto item;
  final CoverCacheLoader cacheLoader;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final epNum = item.episodeNumber == item.episodeNumber.truncateToDouble()
        ? item.episodeNumber.toInt().toString()
        : item.episodeNumber.toStringAsFixed(1);
    final meta = item.media.kind == 'anime'
        ? 'Episode $epNum · ${item.progressPercent}%'
        : '${item.progressPercent}%';

    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LumenTokens.radiusLg),
        side: BorderSide(color: colors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        hoverColor: colors.surface2,
        child: SizedBox(
          width: 290,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
          children: [
            SizedBox(
              width: 118,
              child: Stack(
                children: [
                  CachedCoverImage(
                    title: item.media.title,
                    url: item.media.coverUrl,
                    cacheLoader: cacheLoader,
                    aspectRatio: 16 / 9,
                    borderRadius: LumenTokens.radiusSm,
                  ),
                  if (item.media.kind == 'video' &&
                      (item.media.duration?.trim().isNotEmpty ?? false))
                    Positioned(
                      right: 4,
                      bottom: 7,
                      child: VideoDurationBadge(
                        duration: item.media.duration!.trim(),
                        compact: true,
                      ),
                    ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: LinearProgressIndicator(
                      value: (item.progressPercent / 100).clamp(0.0, 1.0),
                      minHeight: 4,
                      backgroundColor: Colors.white.withValues(alpha: 0.45),
                      valueColor: AlwaysStoppedAnimation<Color>(colors.accent),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.media.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
          ),
        ),
      ),
    );
  }
}

class _HorizontalMouseWheelScroll extends StatelessWidget {
  const _HorizontalMouseWheelScroll({
    required this.controller,
    required this.child,
  });

  final ScrollController controller;
  final Widget child;

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !controller.hasClients) return;
    final pos = controller.position;
    if (pos.maxScrollExtent <= 0) return;

    final delta = event.scrollDelta.dx != 0
        ? event.scrollDelta.dx
        : event.scrollDelta.dy;
    if (delta == 0) return;

    GestureBinding.instance.pointerSignalResolver.register(event, (resolved) {
      if (resolved is! PointerScrollEvent || !controller.hasClients) return;
      final p = controller.position;
      final step = resolved.scrollDelta.dx != 0
          ? resolved.scrollDelta.dx
          : resolved.scrollDelta.dy;
      final target =
          (p.pixels + step).clamp(p.minScrollExtent, p.maxScrollExtent);
      if (target != p.pixels) {
        controller.jumpTo(target);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final baseBehavior = ScrollConfiguration.of(context);
    return Listener(
      onPointerSignal: _onPointerSignal,
      child: ScrollConfiguration(
        behavior: baseBehavior.copyWith(
          dragDevices: const {
            PointerDeviceKind.touch,
            PointerDeviceKind.mouse,
            PointerDeviceKind.trackpad,
            PointerDeviceKind.stylus,
            PointerDeviceKind.invertedStylus,
          },
        ),
        child: child,
      ),
    );
  }
}
