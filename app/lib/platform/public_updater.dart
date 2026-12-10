import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../config/app_config.dart';
import 'android_platform.dart';

class PublicReleaseArtifact {
  const PublicReleaseArtifact({
    required this.filename,
    required this.url,
    required this.sha256,
    required this.sizeBytes,
    this.versionCode = 0,
  });

  final String filename;
  final String url;
  final String sha256;
  final int sizeBytes;
  final int versionCode;

  factory PublicReleaseArtifact.fromJson(Map<String, dynamic> json) {
    return PublicReleaseArtifact(
      filename: json['filename']?.toString().trim() ?? '',
      url: json['url']?.toString().trim() ?? '',
      sha256: json['sha256']?.toString().trim().toLowerCase() ?? '',
      sizeBytes: (json['size_bytes'] as num?)?.toInt() ?? 0,
      versionCode: (json['version_code'] as num?)?.toInt() ?? 0,
    );
  }
}

class PublicReleaseManifest {
  const PublicReleaseManifest({
    required this.versionName,
    required this.notes,
    this.windows,
    this.androidByAbi = const {},
  });

  final String versionName;
  final String notes;
  final PublicReleaseArtifact? windows;
  final Map<String, PublicReleaseArtifact> androidByAbi;

  factory PublicReleaseManifest.fromJson(Map<String, dynamic> json) {
    final winRaw = json['windows'];
    final androidRaw = json['android'];
    final androidMap = <String, PublicReleaseArtifact>{};
    if (androidRaw is Map) {
      for (final entry in androidRaw.entries) {
        if (entry.value is Map) {
          androidMap[entry.key.toString()] = PublicReleaseArtifact.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
        }
      }
    }
    return PublicReleaseManifest(
      versionName: json['version_name']?.toString().trim() ?? '',
      notes: json['notes']?.toString().trim() ?? '',
      windows: winRaw is Map
          ? PublicReleaseArtifact.fromJson(Map<String, dynamic>.from(winRaw))
          : null,
      androidByAbi: androidMap,
    );
  }
}

class PendingPublicUpdate {
  const PendingPublicUpdate({
    required this.currentVersion,
    required this.latestVersion,
    required this.notes,
    required this.artifact,
    required this.platformLabel,
    required this.isWindows,
  });

  final String currentVersion;
  final String latestVersion;
  final String notes;
  final PublicReleaseArtifact artifact;
  final String platformLabel;
  final bool isWindows;
}

/// Compares semantic versions like `0.2.0` vs `0.1.18` (ignores optional leading
/// `v` and `+build` suffix). Returns `> 0` when [a] is newer than [b].
int compareSemver(String a, String b) {
  List<int> parse(String raw) {
    var clean = raw.trim().toLowerCase();
    if (clean.startsWith('v')) clean = clean.substring(1);
    final plus = clean.indexOf('+');
    if (plus >= 0) clean = clean.substring(0, plus);
    final dash = clean.indexOf('-');
    if (dash >= 0) clean = clean.substring(0, dash);
    return clean
        .split('.')
        .map((p) => int.tryParse(p.trim()) ?? 0)
        .toList(growable: false);
  }

  final pa = parse(a);
  final pb = parse(b);
  final len = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < len; i++) {
    final va = i < pa.length ? pa[i] : 0;
    final vb = i < pb.length ? pb[i] : 0;
    if (va != vb) return va.compareTo(vb);
  }
  return 0;
}

class PublicUpdater {
  const PublicUpdater._();

  static Future<String> _defaultFetchText(Uri uri) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(uri);
      req.followRedirects = true;
      req.headers.set(HttpHeaders.userAgentHeader, 'Lumen/$kAppVersion');
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final resp = await req.close().timeout(const Duration(seconds: 20));
      if (resp.statusCode != HttpStatus.ok) {
        throw HttpException(
          'HTTP ${resp.statusCode} saat memeriksa pembaruan',
          uri: uri,
        );
      }
      return await resp.transform(utf8.decoder).join();
    } finally {
      client.close();
    }
  }

  /// Checks GitHub Releases `release-manifest.json` and returns a
  /// [PendingPublicUpdate] if a newer build exists for the current platform.
  static Future<PendingPublicUpdate?> checkLatestUpdate({
    String? manifestUrl,
    Future<String> Function(Uri uri)? fetchText,
    Future<AndroidAppBuildInfo?> Function()? androidInfoLoader,
    String? currentVersionOverride,
    bool? isWindowsOverride,
    bool? isAndroidOverride,
  }) async {
    final uri = Uri.parse(manifestUrl ?? kReleaseManifestUrl);
    final body = await (fetchText ?? _defaultFetchText)(uri);
    final decoded = jsonDecode(body);
    if (decoded is! Map) {
      throw const FormatException('Format manifest rilis tidak valid');
    }
    final manifest = PublicReleaseManifest.fromJson(
      Map<String, dynamic>.from(decoded),
    );
    if (manifest.versionName.isEmpty) return null;

    final isWindows = isWindowsOverride ?? Platform.isWindows;
    final isAndroid = isAndroidOverride ?? Platform.isAndroid;

    if (isWindows) {
      final artifact = manifest.windows;
      final current = currentVersionOverride ?? kAppVersion;
      if (artifact == null || artifact.url.isEmpty || artifact.sha256.isEmpty) {
        return null;
      }
      if (compareSemver(manifest.versionName, current) <= 0) {
        return null;
      }
      return PendingPublicUpdate(
        currentVersion: current,
        latestVersion: manifest.versionName,
        notes: manifest.notes,
        artifact: artifact,
        platformLabel: 'Windows x64',
        isWindows: true,
      );
    }

    if (isAndroid) {
      final local =
          await (androidInfoLoader ?? AndroidPlatform.getAppBuildInfo)();
      if (local == null) return null;
      final artifact = manifest.androidByAbi[local.abi];
      if (artifact == null || artifact.url.isEmpty || artifact.sha256.isEmpty) {
        return null;
      }
      final localSha = local.apkSha256.trim().toLowerCase();
      if (localSha.isNotEmpty && localSha == artifact.sha256) {
        return null;
      }
      final newerByCode = artifact.versionCode > 0 &&
          local.versionCode > 0 &&
          artifact.versionCode > local.versionCode;
      final newerBySemver =
          compareSemver(manifest.versionName, local.versionName) > 0;
      if (!newerByCode && !newerBySemver) {
        return null;
      }
      return PendingPublicUpdate(
        currentVersion: local.versionName,
        latestVersion: manifest.versionName,
        notes: manifest.notes,
        artifact: artifact,
        platformLabel: 'Android · ${local.abi}',
        isWindows: false,
      );
    }

    return null;
  }

  /// Downloads [artifact] with incremental progress reporting and strict SHA-256
  /// verification before returning the local file path.
  static Future<String> downloadArtifact(
    PublicReleaseArtifact artifact, {
    void Function(int received, int total)? onProgress,
    Directory? targetDir,
  }) async {
    final uri = Uri.parse(artifact.url);
    Directory dir;
    if (targetDir != null) {
      dir = targetDir;
    } else if (Platform.isAndroid) {
      // Android FileProvider & AppUpdater.installApk only permit files inside
      // <filesDir>/cache/updates.
      final paths = await AndroidPlatform.getStoragePaths();
      final base = paths?.appDir ?? Directory.systemTemp.path;
      dir = Directory(
        '$base${Platform.pathSeparator}cache${Platform.pathSeparator}updates',
      );
    } else {
      dir = Directory(
        '${Directory.systemTemp.path}${Platform.pathSeparator}lumen_updates',
      );
    }
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    final safeName = artifact.filename.isNotEmpty
        ? artifact.filename.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_')
        : 'lumen_update.bin';
    final outFile = File('${dir.path}${Platform.pathSeparator}$safeName');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.getUrl(uri);
      req.followRedirects = true;
      req.headers.set(HttpHeaders.userAgentHeader, 'Lumen/$kAppVersion');
      final resp = await req.close();
      if (resp.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Gagal mengunduh pembaruan (HTTP ${resp.statusCode})',
          uri: uri,
        );
      }
      final total = resp.contentLength > 0
          ? resp.contentLength
          : artifact.sizeBytes;
      final sink = outFile.openWrite();
      final digestChunks = <Digest>[];
      final hashSink = sha256.startChunkedConversion(
        _SingleDigestSink(digestChunks.add),
      );
      var received = 0;
      try {
        await for (final chunk in resp) {
          sink.add(chunk);
          hashSink.add(chunk);
          received += chunk.length;
          onProgress?.call(received, total);
        }
        await sink.flush();
      } finally {
        await sink.close();
        hashSink.close();
      }
      final computed =
          digestChunks.isNotEmpty ? digestChunks.first.toString().toLowerCase() : '';
      final expected = artifact.sha256.trim().toLowerCase();
      if (expected.isNotEmpty && computed != expected) {
        if (outFile.existsSync()) await outFile.delete();
        throw const FormatException(
          'Verifikasi SHA-256 gagal; berkas pembaruan tidak valid',
        );
      }
      return outFile.path;
    } finally {
      client.close();
    }
  }

  /// Launches the downloaded Windows Inno Setup installer in silent upgrade mode
  /// so it closes Lumen, replaces binaries cleanly, and relaunches the app.
  static Future<void> launchWindowsInstaller(String exePath) async {
    await Process.start(
      exePath,
      const ['/SILENT', '/CLOSEAPPLICATIONS', '/RESTARTAPPLICATIONS'],
      mode: ProcessStartMode.detached,
    );
  }
}

class _SingleDigestSink implements Sink<Digest> {
  _SingleDigestSink(this._onDigest);
  final void Function(Digest) _onDigest;

  @override
  void add(Digest data) => _onDigest(data);

  @override
  void close() {}
}
