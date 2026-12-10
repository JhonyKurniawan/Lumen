import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../platform/android_platform.dart';
import '../src/rust/api/dto.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import 'lumen_controls.dart';
import 'lumen_icons.dart';

bool isNewerAppUpdate(AndroidAppBuildInfo local, AppUpdateDto remote) {
  final remoteSha = remote.sha256.trim().toLowerCase();
  if (remoteSha.isEmpty) return false;
  final localSha = local.apkSha256.trim().toLowerCase();
  if (localSha.isNotEmpty && localSha == remoteSha) {
    return false;
  }
  if (remote.versionCode > 0 &&
      local.versionCode > 0 &&
      remote.versionCode < local.versionCode) {
    return false;
  }
  return true;
}

String formatUpdateSize(int bytes) {
  if (bytes <= 0) return '-';
  final mb = bytes / (1024 * 1024);
  if (mb >= 1) return '${mb.toStringAsFixed(1)} MB';
  final kb = bytes / 1024;
  return '${kb.toStringAsFixed(0)} KB';
}

class AppUpdateCoordinator {
  AppUpdateCoordinator._();

  static String? _promptedSha256;
  static bool _dialogOpen = false;

  @visibleForTesting
  static void resetForTest() {
    _promptedSha256 = null;
    _dialogOpen = false;
  }

  static Future<void> checkAndPrompt({
    required BuildContext context,
    required AppController controller,
    bool manual = false,
    Future<AndroidAppBuildInfo?> Function()? buildInfoLoader,
    Future<String?> Function(String filePath)? apkInstaller,
  }) async {
    if (_dialogOpen) return;
    final loader = buildInfoLoader ?? AndroidPlatform.getAppBuildInfo;
    final local = await loader();
    if (local == null) {
      if (manual && context.mounted) {
        showLumenToast(context, 'Pembaruan APK hanya tersedia di Android');
      }
      return;
    }

    AppUpdateDto? remote;
    try {
      remote = await controller.backend.hubCheckAppUpdate(local.abi);
    } catch (e) {
      if (manual && context.mounted) {
        showLumenToast(context, 'Gagal memeriksa pembaruan: $e');
      }
      return;
    }

    if (!context.mounted) return;
    if (remote == null) {
      if (manual) {
        showLumenToast(context, 'Belum ada berkas APK pembaruan di PC Hub');
      }
      return;
    }

    if (!isNewerAppUpdate(local, remote)) {
      if (manual) {
        showLumenToast(
          context,
          'Lumen sudah versi terbaru (v${local.versionName})',
        );
      }
      return;
    }

    if (!manual && _promptedSha256 == remote.sha256) {
      return;
    }
    _promptedSha256 = remote.sha256;
    _dialogOpen = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => _AppUpdateDialog(
          controller: controller,
          local: local,
          remote: remote!,
          apkInstaller: apkInstaller ?? AndroidPlatform.installApk,
        ),
      );
    } finally {
      _dialogOpen = false;
    }
  }
}

class _AppUpdateDialog extends StatefulWidget {
  const _AppUpdateDialog({
    required this.controller,
    required this.local,
    required this.remote,
    required this.apkInstaller,
  });

  final AppController controller;
  final AndroidAppBuildInfo local;
  final AppUpdateDto remote;
  final Future<String?> Function(String filePath) apkInstaller;

  @override
  State<_AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<_AppUpdateDialog> {
  bool _busy = false;
  String? _downloadedPath;
  String? _statusMessage;
  String? _error;

  Future<void> _downloadAndInstall() async {
    setState(() {
      _busy = true;
      _error = null;
      _statusMessage = _downloadedPath == null
          ? 'Mengunduh APK dari ${widget.remote.pcName}...'
          : 'Membuka installer Android...';
    });
    try {
      final path = _downloadedPath ??
          await widget.controller.backend.hubDownloadAppUpdate(
            widget.local.abi,
            expectedSha256: widget.remote.sha256,
          );
      _downloadedPath = path;
      if (!mounted) return;
      setState(() => _statusMessage = 'Membuka installer Android...');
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
        _statusMessage = null;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final sizeLabel = formatUpdateSize(widget.remote.sizeBytes);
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
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Versi baru v${widget.remote.versionName} ($sizeLabel) tersedia di ${widget.remote.pcName}.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 6),
            Text(
              'Versi terpasang saat ini: v${widget.local.versionName} · ABI ${widget.local.abi}',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: colors.textMuted),
            ),
            if (_busy) ...[
              const SizedBox(height: 14),
              const LinearProgressIndicator(),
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
