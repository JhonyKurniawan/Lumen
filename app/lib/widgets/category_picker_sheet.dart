import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../shell/navigation_model.dart';
import '../src/rust/api/dto.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import 'duplicate_verify_dialog.dart';
import 'lumen_controls.dart';
import 'lumen_icons.dart';

Future<bool> showCategoryPickerSheet({
  required BuildContext context,
  required AppController controller,
  required MediaRefDto media,
  MediaDetailsDto? details,
  int? episodeCount,
  String? titleOverride,
  String? note,
  String confirmLabel = 'Simpan',
}) async {
  final existing = await controller.backend
      .getMediaLibraryCategories(media.sourceId, media.id);
  if (!context.mounted) return false;

  if (existing == null) {
    try {
      final duplicates = await controller.backend.findLibraryDuplicates(
        media,
        synopsis: details?.synopsis,
      );
      if (!context.mounted) return false;
      if (duplicates.isNotEmpty) {
        final ok = await confirmDuplicateBeforeSave(
          context: context,
          controller: controller,
          media: media,
          details: details,
          episodeCount: episodeCount,
          matches: duplicates,
        );
        if (!ok || !context.mounted) return false;
      }
    } catch (_) {
      // Non-fatal: continue to category picker if duplicate scan fails.
    }
  }

  final categories = await controller.backend.listCategories(media.kind);
  if (!context.mounted) return false;

  final saved = await showLumenSheet<bool>(
    context: context,
    builder: (ctx) => _CategoryPickerContent(
      controller: controller,
      kind: media.kind,
      media: media,
      subtitle: '${media.title} · Library ${AppController.kindLabel(media.kind)}',
      initialInLibrary: existing != null,
      initialSelected: (existing ?? const <int>[]).toSet(),
      initialCategories: categories,
      title: titleOverride ??
          (existing != null ? 'Atur kategori' : 'Tambah ke Library'),
      note: note,
      confirmLabel: confirmLabel,
    ),
  );
  return saved ?? false;
}

/// Shows the pinned-footer category picker for multi-select bulk actions.
/// Returns the selected category IDs (empty list = Favorit sementara), or `null`
/// if cancelled.
Future<List<int>?> showBulkCategoryPickerSheet({
  required BuildContext context,
  required AppController controller,
  required ContentKind kind,
  required int itemCount,
  String title = 'Pilih kategori',
  String confirmLabel = 'Simpan',
  Set<int> initialSelected = const <int>{},
  String? note,
}) async {
  final kindKey = AppController.kindKey(kind);
  final categories = await controller.backend.listCategories(kindKey);
  if (!context.mounted) return null;

  return showLumenSheet<List<int>>(
    context: context,
    builder: (ctx) => _CategoryPickerContent(
      controller: controller,
      kind: kindKey,
      media: null,
      subtitle: '$itemCount judul dipilih · Library ${AppController.kindLabel(kindKey)}',
      initialInLibrary: false,
      initialSelected: initialSelected,
      initialCategories: categories,
      title: title,
      note: note,
      confirmLabel: confirmLabel,
      bulkMode: true,
    ),
  );
}

class _CategoryPickerContent extends StatefulWidget {
  const _CategoryPickerContent({
    required this.controller,
    required this.kind,
    required this.media,
    required this.subtitle,
    required this.initialInLibrary,
    required this.initialSelected,
    required this.initialCategories,
    required this.title,
    this.note,
    required this.confirmLabel,
    this.bulkMode = false,
  });

  final AppController controller;
  final String kind;
  final MediaRefDto? media;
  final String subtitle;
  final bool initialInLibrary;
  final Set<int> initialSelected;
  final List<CategoryDto> initialCategories;
  final String title;
  final String? note;
  final String confirmLabel;
  final bool bulkMode;

  @override
  State<_CategoryPickerContent> createState() => _CategoryPickerContentState();
}

class _CategoryPickerContentState extends State<_CategoryPickerContent> {
  final _newCatCtrl = TextEditingController();
  late List<CategoryDto> _categories = List.of(widget.initialCategories);
  late final Set<int> _selected = Set.of(widget.initialSelected);
  String? _inlineError;
  bool _saving = false;

  @override
  void dispose() {
    _newCatCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _inlineError = null;
    });
    try {
      final newName = _newCatCtrl.text.trim();
      if (newName.isNotEmpty) {
        final created = await widget.controller.backend
            .createCategory(widget.kind, newName);
        _categories = [..._categories, created];
        _selected.add(created.id);
      }

      if (widget.bulkMode) {
        if (mounted) Navigator.of(context).pop(_selected.toList());
        return;
      }

      final media = widget.media!;
      if (widget.initialInLibrary) {
        await widget.controller.backend.setMediaCategories(
          media.sourceId,
          media.id,
          _selected.toList(),
        );
      } else {
        await widget.controller.backend.addToLibrary(
          media,
          _selected.toList(),
        );
        final cover = media.coverUrl;
        if (cover != null && cover.isNotEmpty) {
          unawaited(widget.controller.backend.cacheCoverImage(cover));
        }
      }
      widget.controller.bumpLibraryRevision();
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _inlineError = e.toString();
          _saving = false;
        });
      }
    }
  }

  Future<void> _remove() async {
    final media = widget.media;
    if (media == null) return;
    setState(() => _saving = true);
    try {
      var deleteFiles = false;
      final hasFiles = await widget.controller.backend.hasDownloadedFiles(
        media.sourceId,
        media.id,
      );
      if (hasFiles && mounted) {
        final choice = await _confirmDeleteFilesDialog(context);
        if (choice == null) {
          if (mounted) setState(() => _saving = false);
          return;
        }
        deleteFiles = choice;
      }
      await widget.controller.backend.removeFromLibrary(
        media.sourceId,
        media.id,
        deleteFiles: deleteFiles,
      );
      widget.controller.bumpLibraryRevision();
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _inlineError = e.toString();
          _saving = false;
        });
      }
    }
  }

  Future<bool?> _confirmDeleteFilesDialog(BuildContext context) {
    final colors = LumenColors.of(context);
    return showDialog<bool>(
      context: context,
      barrierColor: colors.scrim,
      builder: (ctx) => AlertDialog(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('Hapus juga file unduhan?'),
        content: const Text(
          'Judul ini memiliki file offline di perangkat. Pilih apakah file unduhan ikut dihapus atau tetap disimpan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Simpan file'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              'Hapus beserta file',
              style: TextStyle(color: colors.danger),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 100;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.title, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 4),
        Text(
          widget.subtitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (widget.note != null && !keyboardOpen) ...[
          const SizedBox(height: 10),
          LumenNoteBanner(text: widget.note!),
        ],
        const SizedBox(height: 10),
        if (_categories.isNotEmpty)
          Flexible(
            child: SingleChildScrollView(
              key: const ValueKey('category_picker_list_scroll'),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final cat in _categories)
                    _CategoryOptionRow(
                      name: cat.name,
                      selected: _selected.contains(cat.id),
                      onTap: () => setState(() {
                        if (_selected.contains(cat.id)) {
                          _selected.remove(cat.id);
                        } else {
                          _selected.add(cat.id);
                        }
                      }),
                    ),
                ],
              ),
            ),
          ),
        if (!keyboardOpen) ...[
          const SizedBox(height: 10),
          LumenNoteBanner(
            text: _categories.isNotEmpty
                ? 'Tanpa memilih kategori, judul masuk ke Favorit (sementara). Favorit hilang sendiri saat kosong.'
                : 'Belum ada kategori. Judul akan masuk ke Favorit (sementara), atau buat kategori baru di bawah.',
          ),
        ],
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
            border: Border.all(color: colors.line),
          ),
          child: Row(
            children: [
              LumenIcon(LumenIconName.plus, size: 18, color: colors.textMuted),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  key: const ValueKey('category_picker_new_input'),
                  controller: _newCatCtrl,
                  onSubmitted: (_) => _save(),
                  decoration: const InputDecoration(
                    hintText: 'Buat kategori baru',
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 11),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_inlineError != null) ...[
          const SizedBox(height: 8),
          Text(
            _inlineError!,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: colors.danger),
          ),
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: LumenButton(
                label: 'Batal',
                ghost: true,
                expand: true,
                onPressed: _saving
                    ? null
                    : () => Navigator.of(context)
                        .pop(widget.bulkMode ? null : false),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: LumenButton(
                label: widget.confirmLabel,
                expand: true,
                onPressed: _saving ? null : _save,
              ),
            ),
          ],
        ),
        if (widget.initialInLibrary && !widget.bulkMode) ...[
          const SizedBox(height: 8),
          LumenButton(
            label: 'Hapus dari Library',
            icon: LumenIconName.trash,
            ghost: true,
            danger: true,
            expand: true,
            onPressed: _saving ? null : _remove,
          ),
        ],
      ],
    );
  }
}

class _CategoryOptionRow extends StatelessWidget {
  const _CategoryOptionRow({
    required this.name,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.line)),
        ),
        child: Row(
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: selected ? colors.accentInk : Colors.transparent,
                borderRadius: BorderRadius.circular(7),
                border: Border.all(
                  color: selected ? colors.accentInk : colors.line,
                  width: 2,
                ),
              ),
              child: selected
                  ? const Center(
                      child: LumenIcon(
                        LumenIconName.check,
                        size: 14,
                        color: Colors.white,
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                name,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
