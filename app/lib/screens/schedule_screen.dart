import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../platform/android_platform.dart';
import '../src/rust/api/dto.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import '../widgets/lumen_controls.dart';
import '../widgets/lumen_icons.dart';
import '../widgets/media_cards.dart';

Future<void> deliverScheduleNotifications(
  List<ScheduleNotificationDto> items, {
  BuildContext? context,
}) async {
  if (items.isEmpty) return;
  for (var i = 0; i < items.length; i++) {
    final n = items[i];
    final ep = n.episodeNumber != null ? _fmtEp(n.episodeNumber!) : '';
    final isLate = n.kind == 'late';
    final title = isLate ? 'Rilis terlambat · ${n.title}' : n.title;
    final body = isLate
        ? 'Episode ${ep.isEmpty ? "baru" : ep} belum terdeteksi (lewat perkiraan).'
        : 'Episode $ep sudah rilis${n.episodeTitle != null && n.episodeTitle!.isNotEmpty ? " · ${n.episodeTitle}" : ""}';
    await AndroidPlatform.showEpisodeNotification(
      id: 7200 + (n.mediaId.hashCode.abs() % 500) + i,
      title: title,
      body: body,
    );
  }
  if (context != null && context.mounted) {
    final first = items.first;
    final msg = items.length == 1
        ? (first.kind == 'late'
            ? '${first.title} terlambat dari perkiraan'
            : '${first.title} Ep ${_fmtEp(first.episodeNumber ?? 0)} sudah rilis')
        : '${items.length} pembaruan episode baru terdeteksi';
    showLumenToast(context, msg);
  }
}

class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({
    super.key,
    required this.controller,
    required this.onBack,
    required this.onOpenMedia,
  });

  final AppController controller;
  final VoidCallback onBack;
  final ValueChanged<MediaRefDto> onOpenMedia;

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  bool _loading = true;
  bool _polling = false;
  String? _error;
  List<ScheduleEntryDto> _entries = const [];

  int get _tzOffsetMinutes => DateTime.now().timeZoneOffset.inMinutes;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await widget.controller.backend.listLibrarySchedule(
        'anime',
        _tzOffsetMinutes,
      );
      if (!mounted) return;
      setState(() {
        _entries = list;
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

  Future<void> _pollNow() async {
    setState(() => _polling = true);
    try {
      await AndroidPlatform.requestNotificationPermission();
      final alerts = await widget.controller.backend.pollScheduleNow(
        _tzOffsetMinutes,
        forceAll: true,
      );
      await _load();
      if (!mounted) return;
      if (alerts.isEmpty) {
        showLumenToast(context, 'Belum ada episode baru yang terdeteksi');
      } else {
        await deliverScheduleNotifications(alerts, context: context);
      }
    } catch (e) {
      if (mounted) showLumenToast(context, 'Gagal memeriksa jadwal: $e');
    } finally {
      if (mounted) setState(() => _polling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final width = MediaQuery.sizeOf(context).width;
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
                  LumenIconButton(
                    icon: LumenIconName.back,
                    tooltip: 'Kembali',
                    onPressed: widget.onBack,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Jadwal (perkiraan)',
                      style: Theme.of(context).textTheme.displaySmall,
                    ),
                  ),
                  LumenButton(
                    icon: LumenIconName.refresh,
                    label: _polling ? 'Memeriksa...' : 'Cek sekarang',
                    ghost: true,
                    onPressed: _polling ? null : _pollNow,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: colors.surface2,
                  borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
                ),
                child: Row(
                  children: [
                    LumenIcon(
                      LumenIconName.info,
                      size: 18,
                      color: colors.textMuted,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Jam rilis di bawah adalah perkiraan dari pola observasi sebelumnya. Notifikasi hanya muncul setelah episode baru benar-benar terdeteksi.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Padding(
                      padding: contentPad,
                      child: LumenErrorView(message: _error!, onRetry: _load),
                    )
                  : _entries.isEmpty
                      ? Center(
                          child: Text(
                            'Belum ada judul ongoing di Library untuk dipantau.',
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(color: colors.textMuted),
                          ),
                        )
                      : ListView.separated(
                          padding: contentPad,
                          itemCount: _entries.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, idx) => _ScheduleCard(
                            entry: _entries[idx],
                            cacheLoader:
                                widget.controller.backend.cacheCoverImage,
                            onTap: () => widget.onOpenMedia(_entries[idx].media),
                          ),
                        ),
        ),
      ],
    );
  }
}

class _ScheduleCard extends StatelessWidget {
  const _ScheduleCard({
    required this.entry,
    required this.cacheLoader,
    required this.onTap,
  });

  final ScheduleEntryDto entry;
  final CoverCacheLoader cacheLoader;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final slotLabel = entry.predictedWeekday != null &&
            entry.predictedMinute != null
        ? 'Perkiraan ${_weekdayName(entry.predictedWeekday!.toInt())} · ${_fmtTime(entry.predictedMinute!.toInt())}'
        : 'Menunggu observasi rilis';
    final confLabel = entry.observationCount >= 3
        ? (entry.confidence >= 0.75 ? 'konsisten' : 'cukup konsisten')
        : '${entry.observationCount} observasi';
    final epText = entry.lastEpisodeNumber != null
        ? 'Terakhir Ep ${_fmtEp(entry.lastEpisodeNumber!)}'
        : entry.media.sourceId;

    final (badgeLabel, badgeBg, badgeFg) = switch (entry.status) {
      'late' => (
          'Terlambat',
          colors.danger.withValues(alpha: 0.14),
          colors.danger
        ),
      'hiatus' => ('Hiatus', colors.surface2, colors.textMuted),
      _ => (
          'Perkiraan',
          colors.accent.withValues(alpha: 0.28),
          colors.accentInk
        ),
    };

    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
            border: Border.all(color: colors.line),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 50,
                child: CachedCoverImage(
                  title: entry.media.title,
                  url: entry.media.coverUrl,
                  cacheLoader: cacheLoader,
                  aspectRatio: 2 / 3,
                  borderRadius: LumenTokens.radiusSm,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.media.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$slotLabel · $confLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      epText,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: colors.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
                ),
                child: Text(
                  badgeLabel,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: badgeFg,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _weekdayName(int wd) {
  const names = [
    'Senin',
    'Selasa',
    'Rabu',
    'Kamis',
    'Jumat',
    'Sabtu',
    'Minggu',
  ];
  return names[wd.clamp(0, 6)];
}

String _fmtTime(int minuteOfDay) {
  final h = (minuteOfDay ~/ 60).clamp(0, 23).toString().padLeft(2, '0');
  final m = (minuteOfDay % 60).clamp(0, 59).toString().padLeft(2, '0');
  return '$h:$m';
}

String _fmtEp(double n) =>
    n == n.truncateToDouble() ? n.toInt().toString() : n.toStringAsFixed(1);
