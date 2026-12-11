import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../platform/android_platform.dart';
import '../platform/desktop_webview.dart';
import '../platform/secure_store.dart';
import '../src/rust/api/dto.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import 'lumen_controls.dart';
import 'lumen_icons.dart';

bool isChallengeError(String? error) {
  if (error == null || error.isEmpty) return false;
  final lower = error.toLowerCase();
  return lower.contains('(challenge)') ||
      lower.contains('verifikasi anti-bot') ||
      lower.contains('cloudflare');
}

String? resolveSourceSiteUrl(
  InstalledExtensionDto? ext, {
  String? fallbackUrl,
}) {
  final customBase = ext?.settings['base_url']?.trim() ?? '';
  if (customBase.startsWith('http://') || customBase.startsWith('https://')) {
    return customBase;
  }
  final fb = fallbackUrl?.trim() ?? '';
  if (fb.startsWith('http://') || fb.startsWith('https://')) {
    return fb;
  }
  final icon = ext?.iconUrl?.trim() ?? '';
  if (icon.startsWith('http://') || icon.startsWith('https://')) {
    final uri = Uri.tryParse(icon);
    if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
      return '${uri.scheme}://${uri.host}/';
    }
  }
  return null;
}

/// Normalizes manual cookie input: if the user pasted only the raw `cf_clearance`
/// token value without a `name=` prefix, prepends `cf_clearance=` automatically.
String normalizeChallengeCookieInput(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  if (trimmed.startsWith('{') || trimmed.startsWith('[')) return trimmed;
  if (trimmed.contains(';')) return trimmed;
  final eq = trimmed.indexOf('=');
  if (eq <= 0 || eq > 48) {
    return 'cf_clearance=$trimmed';
  }
  final namePart = trimmed.substring(0, eq).trim();
  if (namePart.isEmpty || namePart.contains(' ')) {
    return 'cf_clearance=$trimmed';
  }
  return trimmed;
}

/// Lets the user solve an anti-bot/Cloudflare challenge manually in WebView (Android
/// & Windows Edge WebView2), saving only session cookies in encrypted SecureStore.
Future<bool> runChallengeVerificationFlow({
  required BuildContext context,
  required AppController controller,
  required String sourceId,
  String? sourceName,
  String? fallbackUrl,
}) async {
  InstalledExtensionDto? matched;
  for (final ext in controller.installedExtensions) {
    if (ext.id == sourceId) {
      matched = ext;
      break;
    }
  }
  final displayName = sourceName ?? matched?.name ?? sourceId;
  final siteUrl = resolveSourceSiteUrl(matched, fallbackUrl: fallbackUrl);
  if (siteUrl == null || siteUrl.isEmpty) {
    showLumenToast(context, 'Alamat situs $displayName tidak ditemukan');
    return false;
  }

  String? cookies;
  String domainUrl = siteUrl;
  String? customUa;
  bool verifiedInWebView = false;

  if (Platform.isAndroid) {
    final res = await AndroidPlatform.openLoginWebView(
      url: siteUrl,
      title: 'Verifikasi · $displayName',
      sessionCookieName: 'cf_clearance',
    );
    if (res == null) return false;
    cookies = res.cookies;
    domainUrl = res.domainUrl;
    customUa = res.userAgent;
    verifiedInWebView = true;
  } else if (await DesktopWebView.ensureAvailable()) {
    try {
      final res = await DesktopWebView.openVerification(
        url: siteUrl,
        title: 'Verifikasi · $displayName',
        cookieName: 'cf_clearance',
      );
      if (res == null) return false;
      cookies = res.cookies;
      domainUrl = res.domainUrl;
      customUa = res.userAgent;
      verifiedInWebView = true;
    } on PlatformException catch (e) {
      if (!context.mounted) return false;
      showLumenToast(
        context,
        'WebView2 gagal (${e.code}): ${e.message ?? 'tidak diketahui'}',
      );
      final savedUa = controller.settings['ext_ua:$sourceId'] ?? '';
      final res = await showDialog<({String cookies, String userAgent})>(
        context: context,
        builder: (ctx) => _DesktopChallengeDialog(
          sourceName: displayName,
          siteUrl: siteUrl,
          initialUserAgent: savedUa,
        ),
      );
      if (res == null || res.cookies.trim().isEmpty) return false;
      cookies = normalizeChallengeCookieInput(res.cookies);
      customUa = res.userAgent.trim();
    }
  } else {
    if (!context.mounted) return false;
    final savedUa = controller.settings['ext_ua:$sourceId'] ?? '';
    final res = await showDialog<({String cookies, String userAgent})>(
      context: context,
      builder: (ctx) => _DesktopChallengeDialog(
        sourceName: displayName,
        siteUrl: siteUrl,
        initialUserAgent: savedUa,
      ),
    );
    if (res == null || res.cookies.trim().isEmpty) return false;
    cookies = normalizeChallengeCookieInput(res.cookies);
    customUa = res.userAgent.trim();
  }

  try {
    if (cookies.isNotEmpty) {
      await controller.backend.setSession(sourceId, domainUrl, cookies);
      final payload = jsonEncode({'domainUrl': domainUrl, 'cookies': cookies});
      await SecureStore.write(
        controller.backend,
        'session:$sourceId',
        payload,
      );
    }
    if (customUa.isNotEmpty) {
      await controller.updateSetting('ext_ua:$sourceId', customUa);
    }
    if (verifiedInWebView) {
      await controller.updateSetting('ext_wv_verified:$sourceId', 'true');
    }
    if (context.mounted) {
      showLumenToast(context, 'Verifikasi $displayName berhasil disimpan');
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      showLumenToast(context, 'Gagal menyimpan verifikasi: $e');
    }
    return false;
  }
}

class _DesktopChallengeDialog extends StatefulWidget {
  const _DesktopChallengeDialog({
    required this.sourceName,
    required this.siteUrl,
    required this.initialUserAgent,
  });

  final String sourceName;
  final String siteUrl;
  final String initialUserAgent;

  @override
  State<_DesktopChallengeDialog> createState() =>
      _DesktopChallengeDialogState();
}

class _DesktopChallengeDialogState extends State<_DesktopChallengeDialog> {
  final _cookieCtrl = TextEditingController();
  late final _uaCtrl = TextEditingController(text: widget.initialUserAgent);

  @override
  void dispose() {
    _cookieCtrl.dispose();
    _uaCtrl.dispose();
    super.dispose();
  }

  Future<void> _openInBrowser() async {
    try {
      if (Platform.isWindows) {
        await Process.start('cmd', ['/c', 'start', '', widget.siteUrl]);
      } else if (Platform.isMacOS) {
        await Process.start('open', [widget.siteUrl]);
      } else {
        await Process.start('xdg-open', [widget.siteUrl]);
      }
    } catch (e) {
      if (mounted) {
        showLumenToast(context, 'Gagal membuka browser: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    return AlertDialog(
      backgroundColor: colors.surface,
      title: Text('Verifikasi · ${widget.sourceName}'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Situs meminta verifikasi anti-bot (Cloudflare). Buka situs di browser, selesaikan verifikasi sendiri, lalu tempel cookie sesi (misalnya cf_clearance=...) dari DevTools → Network → Request Headers.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  LumenButton(
                    label: 'Buka situs di browser',
                    icon: LumenIconName.browse,
                    onPressed: () => unawaited(_openInBrowser()),
                  ),
                  TextButton(
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: widget.siteUrl),
                      );
                      if (context.mounted) {
                        showLumenToast(context, 'URL situs disalin');
                      }
                    },
                    child: const Text('Salin URL'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _cookieCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Cookie sesi (bukan password)',
                  hintText: 'cf_clearance=...; ...',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _uaCtrl,
                decoration: const InputDecoration(
                  labelText: 'User-Agent browser (opsional)',
                  hintText: 'Tempel jika Cloudflare memeriksa User-Agent',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        LumenButton(
          label: 'Simpan & coba lagi',
          onPressed: () => Navigator.of(context).pop((
            cookies: _cookieCtrl.text.trim(),
            userAgent: _uaCtrl.text.trim(),
          )),
        ),
      ],
    );
  }
}
