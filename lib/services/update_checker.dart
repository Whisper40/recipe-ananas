import 'dart:convert';
import 'dart:io';

// flutter_quill utilise encore cette bibliothèque : passer à material_ui avec lui.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_app_installer/flutter_app_installer.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

const updateChannelStorageKey = 'recette_box_update_channel_v1';

enum UpdateChannel {
  stable('Stable'),
  beta('Beta');

  const UpdateChannel(this.label);

  final String label;

  static UpdateChannel fromStorage(String? value) {
    return value == UpdateChannel.beta.name
        ? UpdateChannel.beta
        : UpdateChannel.stable;
  }
}

/// Modèle pour une release GitHub.
class GitHubRelease {
  GitHubRelease({
    required this.tagName,
    required this.downloadUrl,
    required this.body,
    required this.createdAt,
  });

  final String tagName;
  final String downloadUrl;
  final String body;
  final DateTime createdAt;

  factory GitHubRelease.fromJson(Map<String, dynamic> json) {
    final assets = json['assets'] is List<dynamic>
        ? json['assets'] as List<dynamic>
        : const <dynamic>[];
    var downloadUrl = '';
    for (final asset in assets) {
      if (asset is! Map<String, dynamic>) continue;
      final candidate = asset['browser_download_url'];
      if (candidate is String && candidate.toLowerCase().endsWith('.apk')) {
        downloadUrl = candidate;
        break;
      }
    }

    return GitHubRelease(
      tagName: json['tag_name'] as String? ?? '',
      downloadUrl: downloadUrl,
      body: json['body'] as String? ?? '',
      createdAt:
          DateTime.tryParse(json['created_at'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

/// Convertit le versionCode Android encodé en numéro de build Flutter logique.
/// Les anciennes APK utilisaient directement le build (par exemple 9).
String logicalBuildNumber(PackageInfo info) {
  final versionCode = int.tryParse(info.buildNumber);
  if (versionCode == null || versionCode < 10_000) return info.buildNumber;
  return (versionCode % 100).toString();
}

/// Service de vérification et d’installation des mises à jour.
class UpdateChecker {
  final String owner;
  final String repo;
  final String? token;
  final http.Client? client;
  final Future<PackageInfo?> Function()? packageInfoProvider;
  UpdateChannel channel;

  UpdateChecker({
    required this.owner,
    required this.repo,
    this.token,
    this.client,
    this.packageInfoProvider,
    this.channel = UpdateChannel.stable,
  });

  Uri get _apiUri {
    final path = channel == UpdateChannel.stable
        ? '/repos/$owner/$repo/releases/latest'
        : '/repos/$owner/$repo/releases';
    return Uri.https('api.github.com', path, <String, String>{
      if (channel == UpdateChannel.beta) 'per_page': '20',
      'cache_bust': DateTime.now().millisecondsSinceEpoch.toString(),
    });
  }

  Future<GitHubRelease?> checkForUpdate() async {
    final requestClient = client ?? http.Client();
    try {
      final info =
          await (packageInfoProvider == null
                  ? PackageInfo.fromPlatform()
                  : packageInfoProvider!())
              .timeout(const Duration(seconds: 5));
      if (info == null) return null;

      final headers = <String, String>{
        'Accept': 'application/vnd.github+json',
        'Cache-Control': 'no-cache',
        'Pragma': 'no-cache',
        'X-GitHub-Api-Version': '2022-11-28',
      };
      if (token != null && token!.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }

      final response = await requestClient
          .get(_apiUri, headers: headers)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(response.body);
      final release = _releaseFromResponse(decoded);
      if (release == null || release.downloadUrl.isEmpty) return null;

      final current = _AppVersion.parse(info.version, logicalBuildNumber(info));
      final available = _AppVersion.parseTag(release.tagName);
      if (current == null || available == null) return null;
      return available.compareTo(current) > 0 ? release : null;
    } catch (_) {
      return null;
    } finally {
      if (client == null) requestClient.close();
    }
  }

  GitHubRelease? _releaseFromResponse(dynamic decoded) {
    if (channel == UpdateChannel.stable) {
      return decoded is Map<String, dynamic>
          ? GitHubRelease.fromJson(decoded)
          : null;
    }
    if (decoded is! List) return null;

    GitHubRelease? latestRelease;
    _AppVersion? latestVersion;
    for (final item in decoded) {
      if (item is! Map<String, dynamic> || item['draft'] == true) continue;
      final release = GitHubRelease.fromJson(item);
      if (release.tagName.isEmpty || release.downloadUrl.isEmpty) continue;
      final version = _AppVersion.parseTag(release.tagName);
      if (version == null) continue;
      if (latestVersion == null || version.compareTo(latestVersion) > 0) {
        latestRelease = release;
        latestVersion = version;
      }
    }
    return latestRelease;
  }

  Future<void> downloadAndInstall(
    BuildContext context,
    GitHubRelease release, {
    required VoidCallback onInstallComplete,
  }) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (release.downloadUrl.isEmpty) {
      messenger?.showSnackBar(
        const SnackBar(
          content: Text('Aucun APK n’est disponible dans cette release.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    try {
      final apkPath = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _DownloadDialog(
          download: (onProgress, isCancelled) => _downloadApk(
            release.downloadUrl,
            onProgress: onProgress,
            isCancelled: isCancelled,
          ),
        ),
      );
      if (!context.mounted || apkPath == null) return;

      final installed = await FlutterAppInstaller().installApk(
        filePath: apkPath,
      );
      if (!context.mounted) return;
      if (!installed) {
        messenger?.showSnackBar(
          const SnackBar(
            content: Text(
              'Android n’a pas lancé l’installation. Vérifiez l’autorisation « installer des applications inconnues ».',
            ),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }

      messenger?.showSnackBar(
        const SnackBar(
          content: Text('Installation lancée. Confirmez-la dans Android.'),
          backgroundColor: Colors.green,
        ),
      );
      await Future<void>.delayed(const Duration(seconds: 2));
      if (context.mounted) onInstallComplete();
    } catch (error) {
      if (context.mounted) {
        messenger?.showSnackBar(
          SnackBar(
            content: Text('Erreur lors de l’installation : $error'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  /// Renvoie le chemin de l’APK, ou `null` si le téléchargement est annulé.
  /// Toute autre interruption lève une exception.
  Future<String?> _downloadApk(
    String url, {
    required void Function(int received, int total) onProgress,
    required bool Function() isCancelled,
  }) async {
    final requestClient = client ?? http.Client();
    IOSink? sink;
    try {
      final response = await requestClient.send(
        http.Request('GET', Uri.parse(url)),
      );
      if (response.statusCode != 200) {
        throw http.ClientException('HTTP ${response.statusCode}');
      }
      if (isCancelled()) return null;

      final directory = await getApplicationSupportDirectory();
      final file = File('${directory.path}/recette-box-update.apk');
      sink = file.openWrite();
      final total = response.contentLength ?? -1;
      var received = 0;
      await for (final chunk in response.stream) {
        if (isCancelled()) return null;
        sink.add(chunk);
        received += chunk.length;
        onProgress(received, total);
      }
      await sink.flush();
      await sink.close();
      sink = null;
      return file.path;
    } finally {
      await sink?.close();
      if (client == null) requestClient.close();
    }
  }
}

class _AppVersion implements Comparable<_AppVersion> {
  const _AppVersion(this.major, this.minor, this.patch, this.build);

  final int major;
  final int minor;
  final int patch;
  final int build;

  static _AppVersion? parse(String version, String build) {
    final match = RegExp(r'^(\d+)\.(\d+)\.(\d+)$').firstMatch(version.trim());
    if (match == null) return null;
    return _AppVersion(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
      int.tryParse(build.trim()) ?? 0,
    );
  }

  static _AppVersion? parseTag(String tag) {
    final normalized = tag.trim().replaceFirst(RegExp(r'^v'), '');
    final parts = normalized.split('+');
    if (parts.length > 2) return null;
    return parse(parts.first, parts.length == 2 ? parts[1] : '0');
  }

  @override
  int compareTo(_AppVersion other) {
    final versionComparison = _compareInts(major, other.major);
    if (versionComparison != 0) return versionComparison;
    final minorComparison = _compareInts(minor, other.minor);
    if (minorComparison != 0) return minorComparison;
    final patchComparison = _compareInts(patch, other.patch);
    if (patchComparison != 0) return patchComparison;
    return _compareInts(build, other.build);
  }

  static int _compareInts(int first, int second) =>
      first == second ? 0 : (first < second ? -1 : 1);
}

class _DownloadDialog extends StatefulWidget {
  const _DownloadDialog({required this.download});

  final Future<String?> Function(
    void Function(int received, int total) onProgress,
    bool Function() isCancelled,
  )
  download;

  @override
  State<_DownloadDialog> createState() => _DownloadDialogState();
}

class _DownloadDialogState extends State<_DownloadDialog> {
  double? _progress;
  bool _finished = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _download();
  }

  Future<void> _download() async {
    final String? path;
    try {
      path = await widget.download((received, total) {
        if (!mounted) return;
        setState(() {
          _progress = total > 0 ? received / total : null;
        });
      }, () => !mounted);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
      return;
    }
    if (!mounted || path == null) return;
    setState(() => _finished = true);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (mounted) Navigator.of(context).pop(path);
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return AlertDialog(
        title: const Text('Mise à jour disponible'),
        content: const Text(
          'Téléchargement impossible. Vérifiez votre connexion puis réessayez.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fermer'),
          ),
        ],
      );
    }
    return AlertDialog(
      title: const Text('Mise à jour disponible'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Téléchargement de la nouvelle version…'),
          const SizedBox(height: 16),
          LinearProgressIndicator(value: _progress),
          if (_finished) ...[
            const SizedBox(height: 8),
            const Text(
              'Téléchargement terminé.',
              style: TextStyle(color: Colors.green),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _finished ? null : () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
      ],
    );
  }
}
