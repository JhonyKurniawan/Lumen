import 'dart:async';
import 'dart:io';

import '../state/lumen_backend.dart';
import 'android_platform.dart';

/// Polls active downloads on Android and keeps DownloadForegroundService alive
/// with up-to-date progress until the queue becomes idle.
class DownloadServiceMonitor {
  DownloadServiceMonitor(this._backend);

  final LumenBackend _backend;
  Timer? _timer;
  bool _serviceRunning = false;
  bool _syncing = false;

  void trigger() {
    if (!Platform.isAndroid) return;
    unawaited(_syncOnce());
    _timer ??= Timer.periodic(
      const Duration(seconds: 1),
      (_) => unawaited(_syncOnce()),
    );
  }

  Future<void> _syncOnce() async {
    if (_syncing) return;
    _syncing = true;
    try {
      final list = await _backend.listDownloads();
      final active = list
          .where((d) => d.state == 'downloading' || d.state == 'queued')
          .toList();
      if (active.isEmpty) {
        if (_serviceRunning) {
          _serviceRunning = false;
          await AndroidPlatform.updateDownloadService(activeCount: 0);
        }
        _timer?.cancel();
        _timer = null;
        return;
      }

      final current = active.firstWhere(
        (d) => d.state == 'downloading',
        orElse: () => active.first,
      );
      final total = current.bytesTotal;
      final pct = (total != null && total > 0)
          ? ((current.bytesDone * 100) ~/ total).clamp(0, 100)
          : -1;
      final epNum = current.episodeNumber == current.episodeNumber.truncateToDouble()
          ? current.episodeNumber.toInt().toString()
          : current.episodeNumber.toStringAsFixed(1);
      final label = current.media.kind == 'anime'
          ? '${current.media.title} · Ep $epNum'
          : current.media.title;

      _serviceRunning = true;
      await AndroidPlatform.updateDownloadService(
        activeCount: active.length,
        title: label,
        progressPercent: pct,
      );
    } catch (_) {
      // Transient polling errors must not crash the monitor.
    } finally {
      _syncing = false;
    }
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}
