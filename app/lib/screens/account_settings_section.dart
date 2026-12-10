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
import '../widgets/lumen_controls.dart';
import '../widgets/lumen_icons.dart';

/// Prompts the user to authenticate on an extension's website without ever asking
/// for, reading, or storing passwords — only session cookies are kept in SecureStore.
Future<bool> runExtensionLoginFlow({
  required BuildContext context,
  required AppController controller,
  required AccountExtensionDto ext,
}) async {
  final info = ext.loginInfo;
  final loginUrl = info?.loginUrl ?? '';
  if (loginUrl.isEmpty) {
    showLumenToast(context, '${ext.name} belum menyediakan URL login');
    return false;
  }

  String? cookies;
  String domainUrl = loginUrl;

  if (Platform.isAndroid) {
    final res = await AndroidPlatform.openLoginWebView(
      url: loginUrl,
      title: 'Login · ${ext.name}',
      successUrlContains: info?.successUrlContains,
      sessionCookieName: info?.sessionCookieName,
    );
    if (res == null) return false;
    cookies = res.cookies;
    domainUrl = res.domainUrl;
    if (res.userAgent.isNotEmpty) {
      await controller.updateSetting('ext_ua:${ext.id}', res.userAgent);
    }
  } else if (await DesktopWebView.ensureAvailable()) {
    try {
      final res = await DesktopWebView.openVerification(
        url: loginUrl,
        title: 'Login · ${ext.name}',
        cookieName: info?.sessionCookieName ?? '',
        successUrlContains: info?.successUrlContains,
      );
      if (res == null) return false;
      cookies = res.cookies;
      domainUrl = res.domainUrl;
      if (res.userAgent.isNotEmpty) {
        await controller.updateSetting('ext_ua:${ext.id}', res.userAgent);
      }
    } on PlatformException catch (e) {
      if (!context.mounted) return false;
      showLumenToast(
        context,
        'WebView2 gagal (${e.code}): ${e.message ?? 'tidak diketahui'}',
      );
      cookies = await _showDesktopCookieSessionDialog(
        context,
        extName: ext.name,
        loginUrl: loginUrl,
      );
      if (cookies == null || cookies.trim().isEmpty) return false;
    }
  } else {
    if (!context.mounted) return false;
    cookies = await _showDesktopCookieSessionDialog(
      context,
      extName: ext.name,
      loginUrl: loginUrl,
    );
    if (cookies == null || cookies.trim().isEmpty) return false;
  }

  try {
    await controller.backend.setSession(ext.id, domainUrl, cookies);
    final payload = jsonEncode({'domainUrl': domainUrl, 'cookies': cookies});
    await SecureStore.write(controller.backend, 'session:${ext.id}', payload);
    if (context.mounted) {
      showLumenToast(context, 'Sesi ${ext.name} tersimpan aman');
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      showLumenToast(context, 'Gagal menyimpan sesi: $e');
    }
    return false;
  }
}

Future<String?> _showDesktopCookieSessionDialog(
  BuildContext context, {
  required String extName,
  required String loginUrl,
}) {
  return showDialog<String>(
    context: context,
    builder: (ctx) => _DesktopCookieSessionDialog(
      extName: extName,
      loginUrl: loginUrl,
    ),
  );
}

class _DesktopCookieSessionDialog extends StatefulWidget {
  const _DesktopCookieSessionDialog({
    required this.extName,
    required this.loginUrl,
  });

  final String extName;
  final String loginUrl;

  @override
  State<_DesktopCookieSessionDialog> createState() =>
      _DesktopCookieSessionDialogState();
}

class _DesktopCookieSessionDialogState
    extends State<_DesktopCookieSessionDialog> {
  final _ctrl = TextEditingController();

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
      title: Text('Login · ${widget.extName}'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Buka halaman login asli di browser, selesaikan login atau captcha sendiri, lalu tempel header cookie sesi di sini. Lumen tidak pernah meminta atau menyimpan password.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.loginUrl,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: colors.accentInk),
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: widget.loginUrl),
                      );
                      if (context.mounted) {
                        showLumenToast(context, 'URL login disalin');
                      }
                    },
                    child: const Text('Salin URL'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _ctrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Cookie sesi (bukan password)',
                  hintText: 'session_id=...; token=...',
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
          label: 'Simpan sesi',
          onPressed: () => Navigator.of(context).pop(_ctrl.text.trim()),
        ),
      ],
    );
  }
}

class AccountSettingsSection extends StatelessWidget {
  const AccountSettingsSection({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Akun website', style: Theme.of(context).textTheme.headlineSmall),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: colors.surface2,
                borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
                border: Border.all(color: colors.line),
              ),
              child: Text(
                'Segera hadir',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: colors.accentInk,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        LumenPanel(
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  LumenIcon(
                    LumenIconName.user,
                    size: 22,
                    color: colors.textMuted,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sinkronisasi akun website segera hadir',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Fitur login & sinkronisasi akun per situs sedang disiapkan untuk pembaruan berikutnya.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}
