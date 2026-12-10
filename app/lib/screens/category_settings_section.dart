import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../shell/navigation_model.dart';
import '../src/rust/api/dto.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import '../widgets/lumen_controls.dart';
import '../widgets/lumen_icons.dart';

class CategorySettingsSection extends StatefulWidget {
  const CategorySettingsSection({super.key, required this.controller});

  final AppController controller;

  @override
  State<CategorySettingsSection> createState() =>
      _CategorySettingsSectionState();
}

class _CategorySettingsSectionState extends State<CategorySettingsSection> {
  static const double _rowExtent = 56.0;
  static const double _maxListHeight = 360.0;
  static const double _autoScrollVelocityScalar = 50.0;

  final ScrollController _listScrollCtrl = ScrollController();
  ContentKind _kind = ContentKind.anime;
  List<CategoryDto> _categories = const [];
  bool _loading = true;
  bool _busy = false;
  int _lastRev = -1;

  @override
  void initState() {
    super.initState();
    _lastRev = widget.controller.libraryRevision;
    widget.controller.addListener(_onControllerChanged);
    _load();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _listScrollCtrl.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (widget.controller.libraryRevision != _lastRev) {
      _lastRev = widget.controller.libraryRevision;
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final list = await widget.controller.backend
          .listCategories(AppController.kindKey(_kind));
      if (!mounted) return;
      setState(() {
        _categories = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showLumenToast(context, 'Gagal memuat kategori: $e');
    }
  }

  Future<void> _handleReorder(int oldIndex, int newIndex) async {
    if (_busy ||
        oldIndex == newIndex ||
        oldIndex < 0 ||
        oldIndex >= _categories.length ||
        newIndex < 0 ||
        newIndex >= _categories.length) {
      return;
    }
    final next = List<CategoryDto>.of(_categories);
    final item = next.removeAt(oldIndex);
    next.insert(newIndex, item);
    setState(() {
      _categories = next;
      _busy = true;
    });
    try {
      await widget.controller.backend.reorderCategories(
        AppController.kindKey(_kind),
        next.map((c) => c.id).toList(),
      );
      widget.controller.bumpLibraryRevision();
    } catch (e) {
      if (mounted) showLumenToast(context, 'Gagal mengubah urutan: $e');
      await _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _proxyDecorator(
    Widget child,
    int index,
    Animation<double> animation,
  ) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, innerChild) {
        final colors = LumenColors.of(context);
        final reduced = MediaQuery.disableAnimationsOf(context);
        final t = reduced
            ? (animation.value > 0 ? 1.0 : 0.0)
            : LumenTokens.motionCurve.transform(animation.value);
        final scale = reduced ? 1.0 : (lerpDouble(1.0, 1.02, t) ?? 1.0);
        final borderColor = Color.lerp(
              colors.line,
              colors.accentInk.withValues(alpha: 0.45),
              t,
            ) ??
            colors.accentInk;
        final radius = BorderRadius.circular(LumenTokens.radiusMd);

        return Transform.scale(
          scale: scale,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: radius,
              boxShadow: BoxShadow.lerpList(null, colors.cardShadow, t),
            ),
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: radius,
                border: Border.all(color: borderColor, width: 1.2),
              ),
              child: ClipRRect(
                borderRadius: radius,
                child: Material(
                  type: MaterialType.transparency,
                  child: innerChild,
                ),
              ),
            ),
          ),
        );
      },
      child: child,
    );
  }

  Future<void> _addCategory() async {
    final kindKey = AppController.kindKey(_kind);
    final name = await _promptCategoryName(
      title: 'Tambah kategori ${AppController.kindLabel(kindKey)}',
      confirmLabel: 'Tambah',
    );
    if (name == null || name.isEmpty) return;
    setState(() => _busy = true);
    try {
      await widget.controller.backend.createCategory(kindKey, name);
      widget.controller.bumpLibraryRevision();
      await _load();
      if (mounted) showLumenToast(context, 'Kategori "$name" ditambahkan');
    } catch (e) {
      if (mounted) showLumenToast(context, 'Gagal menambah kategori: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _renameCategory(CategoryDto cat) async {
    final name = await _promptCategoryName(
      title: 'Ubah nama kategori',
      initialValue: cat.name,
      confirmLabel: 'Simpan',
    );
    if (name == null || name.isEmpty || name == cat.name) return;
    setState(() => _busy = true);
    try {
      await widget.controller.backend.renameCategory(cat.id, name);
      widget.controller.bumpLibraryRevision();
      await _load();
      if (mounted) showLumenToast(context, 'Kategori diubah menjadi "$name"');
    } catch (e) {
      if (mounted) showLumenToast(context, 'Gagal mengganti nama: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteCategory(CategoryDto cat) async {
    final colors = LumenColors.of(context);
    final ok = await showDialog<bool>(
      context: context,
      barrierColor: colors.scrim,
      builder: (ctx) => AlertDialog(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text('Hapus kategori "${cat.name}"?'),
        content: const Text(
          'Judul di dalam kategori ini tidak ikut dihapus dari Library. Judul tanpa kategori lain akan pindah ke Favorit.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('Hapus', style: TextStyle(color: colors.danger)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.controller.backend.deleteCategory(cat.id);
      widget.controller.bumpLibraryRevision();
      await _load();
      if (mounted) showLumenToast(context, 'Kategori "${cat.name}" dihapus');
    } catch (e) {
      if (mounted) showLumenToast(context, 'Gagal menghapus kategori: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _promptCategoryName({
    required String title,
    String initialValue = '',
    required String confirmLabel,
  }) {
    final colors = LumenColors.of(context);
    return showDialog<String>(
      context: context,
      barrierColor: colors.scrim,
      builder: (ctx) => _CategoryNameDialog(
        title: title,
        initialValue: initialValue,
        confirmLabel: confirmLabel,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Kategori Library', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 10),
        LumenPanel(
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      LumenSegmentedTabs<ContentKind>(
                        options: const [
                          LumenSegmentedOption(ContentKind.anime, 'Anime'),
                          LumenSegmentedOption(ContentKind.film, 'Film'),
                          LumenSegmentedOption(ContentKind.video, 'Video'),
                        ],
                        selected: _kind,
                        onSelect: (k) {
                          if (k == _kind) return;
                          if (_listScrollCtrl.hasClients) {
                            _listScrollCtrl.jumpTo(0);
                          }
                          setState(() {
                            _kind = k;
                            _loading = true;
                          });
                          _load();
                        },
                      ),
                      LumenButton(
                        key: const ValueKey('category_settings_add_btn'),
                        label: 'Tambah',
                        icon: LumenIconName.plus,
                        ghost: true,
                        onPressed: _busy ? null : _addCategory,
                      ),
                    ],
                  ),
                  if (!_loading && _categories.length > 1) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Tahan dan geser kategori untuk mengubah urutan',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else if (_categories.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Belum ada kategori untuk ${AppController.kindLabel(AppController.kindKey(_kind))}. Tambah kategori di atas atau saat menyimpan judul.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              )
            else
              ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(LumenTokens.radiusLg - 1),
                ),
                child: SizedBox(
                  height: math.min(
                    _categories.length * _rowExtent,
                    _maxListHeight,
                  ),
                  child: ReorderableListView.builder(
                    key: const ValueKey('category_reorder_list'),
                    scrollController: _listScrollCtrl,
                    primary: false,
                    padding: EdgeInsets.zero,
                    physics: const ClampingScrollPhysics(),
                    buildDefaultDragHandles: false,
                    itemExtent: _rowExtent,
                    autoScrollerVelocityScalar: _autoScrollVelocityScalar,
                    proxyDecorator: _proxyDecorator,
                    onReorderStart: (_) =>
                        unawaited(HapticFeedback.mediumImpact()),
                    onReorderItem: _handleReorder,
                    itemCount: _categories.length,
                    itemBuilder: (context, i) {
                      final cat = _categories[i];
                      return _CategoryManageRow(
                        key: ValueKey('cat_row_${cat.id}'),
                        index: i,
                        cat: cat,
                        canDrag: !_busy && _categories.length > 1,
                        busy: _busy,
                        showDivider: i < _categories.length - 1,
                        onRename: () => _renameCategory(cat),
                        onDelete: () => _deleteCategory(cat),
                        colors: colors,
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _CategoryManageRow extends StatelessWidget {
  const _CategoryManageRow({
    super.key,
    required this.index,
    required this.cat,
    required this.canDrag,
    required this.busy,
    required this.showDivider,
    required this.onRename,
    required this.onDelete,
    required this.colors,
  });

  final int index;
  final CategoryDto cat;
  final bool canDrag;
  final bool busy;
  final bool showDivider;
  final VoidCallback onRename;
  final VoidCallback onDelete;
  final LumenColors colors;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: showDivider
            ? Border(bottom: BorderSide(color: colors.line))
            : null,
      ),
      child: Padding(
        padding: const EdgeInsets.only(left: 6, right: 10),
        child: Row(
          children: [
            ReorderableDragStartListener(
              key: ValueKey('cat_drag_${cat.id}'),
              index: index,
              enabled: canDrag,
              child: Semantics(
                label: 'Geser untuk mengubah urutan ${cat.name}',
                child: MouseRegion(
                  cursor: canDrag
                      ? SystemMouseCursors.grab
                      : SystemMouseCursors.basic,
                  child: ColoredBox(
                    color: Colors.transparent,
                    child: SizedBox(
                      width: 38,
                      height: double.infinity,
                      child: Center(
                        child: LumenIcon(
                          LumenIconName.dragHandle,
                          size: 18,
                          color: canDrag ? colors.textMuted : colors.line,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: ReorderableDelayedDragStartListener(
                index: index,
                enabled: canDrag,
                child: ColoredBox(
                  color: Colors.transparent,
                  child: SizedBox.expand(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        cat.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            _ActionIcon(
              key: ValueKey('cat_rename_${cat.id}'),
              icon: LumenIconName.edit,
              tooltip: 'Ganti nama',
              color: colors.textMuted,
              onTap: busy ? null : onRename,
            ),
            _ActionIcon(
              key: ValueKey('cat_delete_${cat.id}'),
              icon: LumenIconName.trash,
              tooltip: 'Hapus kategori',
              color: colors.danger,
              onTap: busy ? null : onDelete,
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionIcon extends StatelessWidget {
  const _ActionIcon({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.color,
    this.onTap,
  });

  final LumenIconName icon;
  final String tooltip;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: SizedBox(
          width: 34,
          height: 34,
          child: Center(child: LumenIcon(icon, size: 18, color: color)),
        ),
      ),
    );
  }
}

class _CategoryNameDialog extends StatefulWidget {
  const _CategoryNameDialog({
    required this.title,
    required this.initialValue,
    required this.confirmLabel,
  });

  final String title;
  final String initialValue;
  final String confirmLabel;

  @override
  State<_CategoryNameDialog> createState() => _CategoryNameDialogState();
}

class _CategoryNameDialogState extends State<_CategoryNameDialog> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    return AlertDialog(
      backgroundColor: colors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Text(widget.title),
      content: TextField(
        key: const ValueKey('category_settings_name_field'),
        controller: _ctrl,
        autofocus: true,
        onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
        decoration: const InputDecoration(hintText: 'Nama kategori'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        LumenButton(
          label: widget.confirmLabel,
          onPressed: () => Navigator.of(context).pop(_ctrl.text.trim()),
        ),
      ],
    );
  }
}
