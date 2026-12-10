import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../platform/android_platform.dart';
import '../src/rust/api/dto.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import 'category_picker_sheet.dart';
import 'lumen_controls.dart';
import 'lumen_icons.dart';

/// Enforces the Library gate before queueing a download, offers a resolution /
/// server picker when multiple sources are available, and routes the target
/// (`pc`, `hp`, or `waiting_pc`) according to the user's Download settings when
/// paired with a PC Hub.
Future<bool> startGatedDownload({
  required BuildContext context,
  required AppController controller,
  required MediaRefDto media,
  required EpisodeDto episode,
  String? quality,
  String? server,
}) async {
  final existingCats = await controller.backend
      .getMediaLibraryCategories(media.sourceId, media.id);
  if (!context.mounted) return false;

  if (existingCats == null) {
    final saved = await showCategoryPickerSheet(
      context: context,
      controller: controller,
      media: media,
      titleOverride: 'Simpan ke Library dulu',
      note:
          'Unduhan selalu terhubung ke Library. Pilih kategori atau biarkan kosong untuk Favorit sementara.',
      confirmLabel: 'Simpan & download',
    );
    if (!saved || !context.mounted) {
      return false;
    }
  }

  var chosenQuality = quality;
  var chosenServer = server;
  if (chosenQuality == null && chosenServer == null) {
    final options = await _fetchDownloadOptions(
      context,
      controller,
      media.sourceId,
      episode.id,
    );
    if (!context.mounted) return false;

    if (options.length > 1) {
      final picked = await _pickDownloadQuality(context, options);
      if (picked == null || !context.mounted) {
        return false;
      }
      chosenQuality = picked.quality;
      chosenServer = picked.server;
    } else if (options.length == 1) {
      chosenQuality = options.first.quality;
      chosenServer = options.first.server;
    }
  }

  String? targetOverride;
  final hasPaired = controller.isHubEnabled &&
      (controller.settings['hub_paired_host'] ?? '').trim().isNotEmpty;
  final whereLan = controller.settings['dl_where_lan'] ?? 'pc';
  if (hasPaired && whereLan == 'ask') {
    final picked = await _pickDownloadTarget(context);
    if (picked == null || !context.mounted) return false;
    targetOverride = picked;
  }

  try {
    await AndroidPlatform.requestNotificationPermission();
    final item = await controller.backend.enqueueDownload(
      media,
      episode,
      quality: chosenQuality,
      server: chosenServer,
      targetOverride: targetOverride,
    );
    controller.bumpLibraryRevision();
    if (context.mounted) {
      final qSuffix = (chosenQuality != null && chosenQuality.isNotEmpty)
          ? ' ($chosenQuality)'
          : '';
      final msg = switch (item.state) {
        'waiting_pc' => 'PC tidak terjangkau · diantrekan ke PC$qSuffix',
        _ when item.location == 'pc' && hasPaired =>
          'Dikirim ke antrean PC Hub$qSuffix',
        _ => 'Masuk ke antrean download$qSuffix',
      };
      showLumenToast(context, msg);
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      showLumenToast(context, 'Gagal memulai download: $e');
    }
    return false;
  }
}

class _DownloadQualityOption {
  const _DownloadQualityOption({
    required this.quality,
    required this.server,
    required this.kind,
  });

  final String? quality;
  final String server;
  final String kind;

  String get displayTitle {
    final q = quality?.trim();
    if (q != null && q.isNotEmpty) return q;
    return server;
  }

  String get displaySubtitle {
    final parts = <String>[
      if (quality != null && quality!.trim().isNotEmpty) server,
      kind.toUpperCase(),
    ];
    return parts.join(' · ');
  }
}

Future<List<_DownloadQualityOption>> _fetchDownloadOptions(
  BuildContext context,
  AppController controller,
  String sourceId,
  String episodeId,
) async {
  var dialogShown = false;
  final timer = Timer(const Duration(milliseconds: 180), () {
    if (!context.mounted) return;
    dialogShown = true;
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) {
          final colors = LumenColors.of(ctx);
          return Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(LumenTokens.radiusLg),
                border: Border.all(color: colors.line),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2.2),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Memuat pilihan resolusi…',
                    style: Theme.of(ctx).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  });

  try {
    final sources = await controller.backend.extVideos(sourceId, episodeId);
    return _dedupeAndSortOptions(sources);
  } catch (_) {
    // Allow download queueing to proceed even if source lookup fails temporarily
    // (e.g., offline PC-Hub queue mode).
    return const [];
  } finally {
    timer.cancel();
    if (dialogShown && context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
    }
  }
}

List<_DownloadQualityOption> _dedupeAndSortOptions(
  List<VideoSourceDto> sources,
) {
  final seen = <String>{};
  final out = <_DownloadQualityOption>[];
  for (final src in sources) {
    final q = src.quality?.trim();
    final key =
        '${(q ?? '').toLowerCase()}|${src.server.trim().toLowerCase()}|${src.kind.toLowerCase()}';
    if (!seen.add(key)) continue;
    out.add(
      _DownloadQualityOption(
        quality: (q != null && q.isNotEmpty) ? q : null,
        server: src.server.trim().isEmpty ? 'Default' : src.server.trim(),
        kind: src.kind,
      ),
    );
  }
  out.sort((a, b) {
    final rankDiff = _qualityRank(b.quality).compareTo(_qualityRank(a.quality));
    if (rankDiff != 0) return rankDiff;
    if (a.kind != b.kind) {
      if (a.kind == 'mp4') return -1;
      if (b.kind == 'mp4') return 1;
    }
    return a.server.toLowerCase().compareTo(b.server.toLowerCase());
  });
  return out;
}

int _qualityRank(String? quality) {
  if (quality == null || quality.isEmpty) return -1;
  final lower = quality.toLowerCase();
  if (lower.contains('4k') || lower.contains('2160')) return 2160;
  if (lower.contains('1440') || lower.contains('2k')) return 1440;
  final match = RegExp(r'(\d{3,4})p?').firstMatch(lower);
  if (match != null) {
    return int.tryParse(match.group(1)!) ?? 0;
  }
  return 0;
}

Future<_DownloadQualityOption?> _pickDownloadQuality(
  BuildContext context,
  List<_DownloadQualityOption> options,
) {
  final colors = LumenColors.of(context);
  return showLumenSheet<_DownloadQualityOption>(
    context: context,
    builder: (ctx) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(ctx).height * 0.65,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Pilih resolusi download',
              style: Theme.of(ctx).textTheme.headlineSmall,
            ),
            const SizedBox(height: 4),
            Text(
              'Pilih kualitas dan server yang ingin diunduh.',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            for (final opt in options)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: InkWell(
                  onTap: () => Navigator.of(ctx).pop(opt),
                  borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surface2,
                      borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
                      border: Border.all(color: colors.line),
                    ),
                    child: Row(
                      children: [
                        LumenIcon(
                          LumenIconName.download,
                          size: 18,
                          color: colors.accentInk,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                opt.displayTitle,
                                style: Theme.of(ctx).textTheme.titleMedium,
                              ),
                              if (opt.displaySubtitle.isNotEmpty)
                                Text(
                                  opt.displaySubtitle,
                                  style: Theme.of(ctx).textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

Future<String?> _pickDownloadTarget(BuildContext context) {
  final colors = LumenColors.of(context);
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: colors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(LumenTokens.radiusLg),
      ),
    ),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Simpan unduhan di mana?',
              style: Theme.of(ctx).textTheme.headlineSmall,
            ),
            const SizedBox(height: 6),
            Text(
              'Pilih lokasi penyimpanan untuk episode ini.',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            ListTile(
              leading: LumenIcon(LumenIconName.pc, color: colors.accentInk),
              title: const Text('PC Hub'),
              subtitle: const Text('Unduh di PC atau antrekan jika sedang jauh'),
              onTap: () => Navigator.of(ctx).pop('pc'),
            ),
            ListTile(
              leading: LumenIcon(LumenIconName.phone, color: colors.textMuted),
              title: const Text('Perangkat ini'),
              subtitle: const Text('Simpan langsung untuk tonton offline'),
              onTap: () => Navigator.of(ctx).pop('hp'),
            ),
          ],
        ),
      ),
    ),
  );
}
