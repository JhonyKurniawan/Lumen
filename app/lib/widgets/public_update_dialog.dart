import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../platform/android_platform.dart';
import '../platform/public_updater.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import 'app_update_dialog.dart';
import 'lumen_controls.dart';
import 'lumen_icons.dart';

class PublicUpdateCoordinator {
  PublicUpdateCoordinator._();

  static String? _promptedVersion;
  static bool _dialogOpen = false;

  @visibleForTesting
  static void resetForTest() {
    _promptedVersion = null;
    _dialogOpen = false;
  }

  static Future<void> checkAndPrompt({
    required BuildContext context,
    bool manual = false,
    Future<PendingPublicUpdate?> Function()? checker,
    Future<String> Function(
      PublicReleaseArtifact artifact, {
      void Function(int received, int total)? onProgress,
    })?
        downloader,
    Future<String?> Function(String filePath)? apkInstaller,
    Future<void> Function(String exePath)? windowsInstaller,
    VoidCallback? exitApp,
  }) async {
    if (_dialogOpen) return;

    PendingPublicUpdate? update;
    try {
      update = await (checker ?? PublicUpdater.checkLatestUpdate)();
    } catch (e) {
      if (manual && context.mounted) {
        final clean = e.toString().replaceFirst('Exception: ', '');
        showLumenToast(context, 'Gagal memeriksa pembaruan: $clean');
      }
      return;
    }

    if (!context.mounted) return;
    if (update == null) {
      if (manual) {
        showLumenToast(context, 'Lumen sudah versi terbaru (v$kAppVersion)');
      }
      return;
    }

    if (!manual && _promptedVersion == update.latestVersion) {
      return;
    }
    _promptedVersion = update.latestVersion;
    _dialogOpen = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => _PublicUpdateDialog(
          update: update!,
          downloader: downloader ??
              (a, {onProgress}) =>
                  PublicUpdater.downloadArtifact(a, onProgress: onProgress),
          apkInstaller: apkInstaller ?? AndroidPlatform.installApk,
          windowsInstaller:
              windowsInstaller ?? PublicUpdater.launchWindowsInstaller,
          exitApp: exitApp ?? () => exit(0),
        ),
      );
    } finally {
      _dialogOpen = false;
    }
  }
}

class _PublicUpdateDialog extends StatefulWidget {
  const _PublicUpdateDialog({
    required this.update,
    required this.downloader,
    required this.apkInstaller,
    required this.windowsInstaller,
    required this.exitApp,
  });

  final PendingPublicUpdate update;
  final Future<String> Function(
    PublicReleaseArtifact artifact, {
    void Function(int received, int total)? onProgress,
  }) downloader;
  final Future<String?> Function(String filePath) apkInstaller;
  final Future<void> Function(String exePath) windowsInstaller;
  final VoidCallback exitApp;

  @override
  State<_PublicUpdateDialog> createState() => _PublicUpdateDialogState();
}

class _PublicUpdateDialogState extends State<_PublicUpdateDialog> {
  bool _busy = false;
  double? _progress;
  String? _downloadedPath;
  String? _statusMessage;
  String? _error;

  Future<void> _downloadAndInstall() async {
    setState(() {
      _busy = true;
      _error = null;
      _progress = _downloadedPath == null ? 0.0 : null;
      _statusMessage = _downloadedPath == null
          ? 'Mengunduh pembaruan Lumen v${widget.update.latestVersion}...'
          : 'Menjalankan installer...';
    });
    try {
      final path = _downloadedPath ??
          await widget.downloader(
            widget.update.artifact,
            onProgress: (received, total) {
              if (!mounted) return;
              final pct = total > 0 ? (received / total).clamp(0.0, 1.0) : null;
              final pctText =
                  pct != null ? ' ${(pct * 100).round()}%' : '';
              final sizeText = total > 0
                  ? ' (${formatUpdateSize(received)} / ${formatUpdateSize(total)})'
                  : ' (${formatUpdateSize(received)})';
              setState(() {
                _progress = pct;
                _statusMessage = 'Mengunduh$pctText$sizeText';
              });
            },
          );
      _downloadedPath = path;
      if (!mounted) return;

      if (widget.update.isWindows) {
        setState(() {
          _progress = null;
          _statusMessage = 'Menjalankan installer Windows...';
        });
        await widget.windowsInstaller(path);
        if (!mounted) return;
        Navigator.of(context).pop();
        widget.exitApp();
        return;
      }

      setState(() {
        _progress = null;
        _statusMessage = 'Membuka installer Android...';
      });
      final outcome = await widget.apkInstaller(path);
      if (!mounted) return;
      if (outcome == 'permission_required') {
        setState(() {
          _busy = false;
          _statusMessage =
              'Aktifkan izin "Pasang aplikasi tidak dikenal" untuk Lumen di pengaturan, lalu tekan Pasang sekarang.';
        });
      } else {
        Navigator.of(context).pop();
        showLumenToast(context, 'Installer pembaruan Lumen dibuka');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progress = null;
        _statusMessage = null;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final sizeLabel = formatUpdateSize(widget.update.artifact.sizeBytes);
    final actionLabel = _busy
        ? 'Mengunduh...'
        : (_downloadedPath != null ? 'Pasang sekarang' : 'Unduh & pasang');

    return AlertDialog(
      backgroundColor: colors.surface,
      title: Row(
        children: [
          LumenIcon(LumenIconName.download, size: 22, color: colors.accentInk),
          const SizedBox(width: 10),
          const Expanded(child: Text('Pembaruan Lumen tersedia')),
        ],
      ),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Versi baru v${widget.update.latestVersion} ($sizeLabel) tersedia untuk ${widget.update.platformLabel}.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 6),
              Text(
                'Versi terpasang saat ini: v${widget.update.currentVersion}',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: colors.textMuted),
              ),
              if (widget.update.notes.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.surface2,
                    borderRadius: BorderRadius.circular(LumenTokens.radiusSm),
                    border: Border.all(color: colors.line),
                  ),
                  child: Text(
                    widget.update.notes,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
              if (_busy) ...[
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
                  child: LinearProgressIndicator(
                    value: _progress,
                    minHeight: 6,
                    backgroundColor: colors.surface2,
                    valueColor: AlwaysStoppedAnimation<Color>(colors.accentInk),
                  ),
                ),
              ],
              if (_statusMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _statusMessage!,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: colors.accentInk),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LumenIcon(LumenIconName.info, size: 16, color: colors.danger),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _error!,
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: colors.danger),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Nanti'),
        ),
        LumenButton(
          label: actionLabel,
          icon: LumenIconName.download,
          onPressed: _busy ? null : () => unawaited(_downloadAndInstall()),
        ),
      ],
    );
  }
}
