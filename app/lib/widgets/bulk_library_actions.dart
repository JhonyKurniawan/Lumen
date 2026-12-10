import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../shell/navigation_model.dart';
import '../src/rust/api/dto.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import 'category_picker_sheet.dart';
import 'duplicate_verify_dialog.dart';
import 'lumen_icons.dart';

String mediaSelectionKey(String sourceId, String mediaId) =>
    '$sourceId:$mediaId';

/// Responsive contextual multi-select bar that wraps cleanly at 375px.
class SelectionActionBar extends StatelessWidget {
  const SelectionActionBar({
    super.key,
    required this.selectedCount,
    required this.allSelected,
    required this.onCancel,
    required this.onToggleSelectAll,
    required this.actions,
  });

  final int selectedCount;
  final bool allSelected;
  final VoidCallback onCancel;
  final VoidCallback onToggleSelectAll;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    return Container(
      key: const ValueKey('selection_action_bar'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surface2,
        borderRadius: BorderRadius.circular(LumenTokens.radiusLg),
        border: Border.all(color: colors.accentInk.withValues(alpha: 0.35)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Wrap(
            spacing: 4,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Tooltip(
                message: 'Keluar mode pilih',
                child: InkWell(
                  key: const ValueKey('selection_cancel_btn'),
                  onTap: onCancel,
                  borderRadius: BorderRadius.circular(18),
                  child: SizedBox(
                    width: 32,
                    height: 32,
                    child: Center(
                      child: LumenIcon(
                        LumenIconName.close,
                        size: 18,
                        color: colors.text,
                      ),
                    ),
                  ),
                ),
              ),
              Text(
                '$selectedCount dipilih',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              TextButton(
                key: const ValueKey('selection_toggle_all_btn'),
                onPressed: onToggleSelectAll,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(36, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  allSelected ? 'Batal semua' : 'Pilih semua',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: colors.accentInk,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: actions,
          ),
        ],
      ),
    );
  }
}

/// Bulk-deletes selected Library entries, showing a download-file deletion
/// checkbox whenever at least one selected entry has offline files.
Future<bool> confirmAndBulkDeleteFromLibrary({
  required BuildContext context,
  required AppController controller,
  required List<LibraryItemDto> selectedItems,
}) async {
  if (selectedItems.isEmpty) return false;

  var anyDownloaded = selectedItems.any((e) => e.downloadedCount > 0);
  if (!anyDownloaded) {
    for (final entry in selectedItems) {
      try {
        if (await controller.backend.hasDownloadedFiles(
          entry.media.sourceId,
          entry.media.id,
        )) {
          anyDownloaded = true;
          break;
        }
      } catch (_) {
        // Non-fatal fallback.
      }
    }
  }
  if (!context.mounted) return false;

  final colors = LumenColors.of(context);
  final deleteFiles = await showDialog<bool>(
    context: context,
    barrierColor: colors.scrim,
    builder: (ctx) {
      var removeDownloads = false;
      return StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          title: Text('Hapus ${selectedItems.length} judul dari Library?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                anyDownloaded
                    ? 'Beberapa judul terpilih memiliki file unduhan offline di perangkat.'
                    : 'Judul terpilih akan dihapus dari Library.',
                style: Theme.of(ctx).textTheme.bodyMedium,
              ),
              if (anyDownloaded) ...[
                const SizedBox(height: 12),
                InkWell(
                  key: const ValueKey('bulk_delete_files_checkbox'),
                  onTap: () =>
                      setDialogState(() => removeDownloads = !removeDownloads),
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Checkbox(
                          value: removeDownloads,
                          activeColor: colors.danger,
                          onChanged: (v) => setDialogState(
                            () => removeDownloads = v ?? false,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            'Hapus juga file unduhan offline',
                            style: Theme.of(ctx).textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(null),
              child: const Text('Batal'),
            ),
            TextButton(
              key: const ValueKey('bulk_delete_confirm_btn'),
              onPressed: () => Navigator.of(ctx).pop(removeDownloads),
              child: Text(
                'Hapus',
                style: TextStyle(
                  color: colors.danger,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  if (deleteFiles == null || !context.mounted) return false;

  try {
    for (final entry in selectedItems) {
      await controller.backend.removeFromLibrary(
        entry.media.sourceId,
        entry.media.id,
        deleteFiles: deleteFiles,
      );
    }
    controller.bumpLibraryRevision();
    if (context.mounted) {
      showLumenToast(
        context,
        '${selectedItems.length} judul dihapus dari Library',
      );
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      showLumenToast(context, 'Gagal menghapus sebagian judul: $e');
    }
    return false;
  }
}

/// Bulk-changes Library categories for all selected items.
Future<bool> bulkChangeLibraryCategories({
  required BuildContext context,
  required AppController controller,
  required ContentKind kind,
  required List<LibraryItemDto> selectedItems,
}) async {
  if (selectedItems.isEmpty) return false;
  final chosen = await showBulkCategoryPickerSheet(
    context: context,
    controller: controller,
    kind: kind,
    itemCount: selectedItems.length,
    title: 'Ganti kategori',
    confirmLabel: 'Simpan',
  );
  if (chosen == null || !context.mounted) return false;

  try {
    for (final entry in selectedItems) {
      await controller.backend.setMediaCategories(
        entry.media.sourceId,
        entry.media.id,
        chosen,
      );
    }
    controller.bumpLibraryRevision();
    if (context.mounted) {
      showLumenToast(
        context,
        'Kategori diperbarui untuk ${selectedItems.length} judul',
      );
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      showLumenToast(context, 'Gagal mengganti kategori: $e');
    }
    return false;
  }
}

/// Adds multiple extension items to Library using the standard duplicate check
/// and category picker flow.
Future<int> addMultipleToLibraryWithFlow({
  required BuildContext context,
  required AppController controller,
  required List<MediaRefDto> selectedItems,
}) async {
  if (selectedItems.isEmpty) return 0;

  final byKind = <ContentKind, List<MediaRefDto>>{};
  for (final item in selectedItems) {
    final k = AppController.kindFromKey(item.kind);
    byKind.putIfAbsent(k, () => []).add(item);
  }

  var totalSaved = 0;
  for (final entry in byKind.entries) {
    if (!context.mounted) break;
    final kind = entry.key;
    final approved = <MediaRefDto>[];
    final existingMap = <String, bool>{};

    for (final media in entry.value) {
      if (!context.mounted) return totalSaved;
      final existing = await controller.backend
          .getMediaLibraryCategories(media.sourceId, media.id);
      if (!context.mounted) return totalSaved;
      final key = mediaSelectionKey(media.sourceId, media.id);
      existingMap[key] = existing != null;

      if (existing == null) {
        try {
          final duplicates = await controller.backend.findLibraryDuplicates(
            media,
          );
          if (!context.mounted) return totalSaved;
          if (duplicates.isNotEmpty) {
            final ok = await confirmDuplicateBeforeSave(
              context: context,
              controller: controller,
              media: media,
              matches: duplicates,
            );
            if (!ok) continue;
          }
        } catch (_) {
          // Non-fatal: proceed if duplicate check fails.
        }
      }
      approved.add(media);
    }

    if (approved.isEmpty || !context.mounted) continue;

    final chosen = await showBulkCategoryPickerSheet(
      context: context,
      controller: controller,
      kind: kind,
      itemCount: approved.length,
      title: 'Tambah ke Library',
      confirmLabel: 'Simpan',
    );
    if (chosen == null || !context.mounted) break;

    for (final media in approved) {
      final key = mediaSelectionKey(media.sourceId, media.id);
      if (existingMap[key] == true) {
        await controller.backend.setMediaCategories(
          media.sourceId,
          media.id,
          chosen,
        );
      } else {
        await controller.backend.addToLibrary(media, chosen);
        final cover = media.coverUrl;
        if (cover != null && cover.isNotEmpty) {
          unawaited(controller.backend.cacheCoverImage(cover));
        }
      }
      totalSaved++;
    }
  }

  if (totalSaved > 0) {
    controller.bumpLibraryRevision();
    if (context.mounted) {
      showLumenToast(context, '$totalSaved judul ditambahkan ke Library');
    }
  }
  return totalSaved;
}
