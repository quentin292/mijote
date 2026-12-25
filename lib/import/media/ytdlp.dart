/// Gestion de yt-dlp (ordinateurs uniquement) : téléchargement depuis les
/// versions officielles GitHub, mise à jour automatique, exécution.
///
/// yt-dlp sert à récupérer la légende ou l'audio d'une publication publique
/// quand la plateforme ne les rend pas accessibles autrement (Instagram,
/// Facebook, certains TikTok). Aucun compte n'est utilisé.
library;

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../../core/utils/host.dart';

class YtDlpException implements Exception {
  YtDlpException(this.message);
  final String message;
  @override
  String toString() => message;
}

class YtDlpManager {
  YtDlpManager(this.binDir, {http.Client? client}) : _client = client ?? http.Client();

  final Directory binDir;
  final http.Client _client;

  static const _repo = 'yt-dlp/yt-dlp';

  /// yt-dlp ne fonctionne que sur ordinateur (iOS interdit les exécutables).
  static bool get supported => onDesktop;

  String get _assetName {
    if (Platform.isWindows) return 'yt-dlp.exe';
    if (Platform.isMacOS) return 'yt-dlp_macos';
    return 'yt-dlp_linux';
  }

  File get binary => File(p.join(binDir.path, Platform.isWindows ? 'yt-dlp.exe' : 'yt-dlp'));

  bool get isInstalled => supported && binary.existsSync();

  /// Version installée (ex. « 2026.12.01 »), ou null.
  Future<String?> installedVersion() async {
    if (!isInstalled) return null;
    try {
      final r = await Process.run(binary.path, ['--version']).timeout(const Duration(seconds: 30));
      if (r.exitCode != 0) return null;
      return (r.stdout as String).trim();
    } catch (_) {
      return null;
    }
  }

  /// Dernière version publiée sur GitHub.
  Future<String> latestVersion() async {
    final res = await _client
        .get(Uri.parse('https://api.github.com/repos/$_repo/releases/latest'),
            headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'Clairemomix'})
        .timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw YtDlpException('GitHub ne répond pas (${res.statusCode}).');
    return (jsonDecode(res.body) as Map)['tag_name'] as String;
  }

  /// Installe (ou remplace par) la dernière version officielle.
  Future<String> install({void Function(double progress)? onProgress}) async {
    if (!supported) throw YtDlpException('yt-dlp n\'est disponible que sur ordinateur.');
    final version = await latestVersion();
    final url = Uri.parse('https://github.com/$_repo/releases/download/$version/$_assetName');
    await binDir.create(recursive: true);
    final tmp = File('${binary.path}.download');
    final req = http.Request('GET', url)..headers['User-Agent'] = 'Clairemomix';
    final res = await _client.send(req).timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) throw YtDlpException('Téléchargement de yt-dlp impossible (${res.statusCode}).');
    final total = res.contentLength ?? 0;
    var received = 0;
    final sink = tmp.openWrite();
    try {
      await for (final chunk in res.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) onProgress?.call(received / total);
      }
    } finally {
      await sink.close();
    }
    if (received < 1024 * 1024) {
      await tmp.delete();
      throw YtDlpException('Fichier yt-dlp incomplet.');
    }
    if (binary.existsSync()) await binary.delete();
    await tmp.rename(binary.path);
    if (!Platform.isWindows) {
      await Process.run('chmod', ['755', binary.path]);
    }
    if (Platform.isMacOS) {
      // Un fichier téléchargé par une app isolée est mis en quarantaine.
      try {
        await Process.run('/usr/bin/xattr', ['-d', 'com.apple.quarantine', binary.path]);
      } catch (_) {}
    }
    return version;
  }

  /// Met à jour si une version plus récente existe. Renvoie la nouvelle
  /// version, ou null si rien n'a changé.
  Future<String?> updateIfNeeded() async {
    if (!isInstalled) return null;
    final current = await installedVersion();
    final latest = await latestVersion();
    if (current == latest) return null;
    return install();
  }

  /// Légende, auteur et miniature d'une publication, sans la télécharger.
  Future<Map<String, dynamic>> describe(String url) async {
    if (!isInstalled) throw YtDlpException('yt-dlp n\'est pas installé.');
    final r = await Process.run(
      binary.path,
      // Une publication sans vidéo (photos) a aussi une légende.
      ['--no-playlist', '--no-warnings', '--ignore-no-formats-error', '--skip-download', '--dump-single-json', url],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    ).timeout(const Duration(minutes: 1));
    if (r.exitCode != 0) throw YtDlpException(_error(r.stderr as String, 'yt-dlp n\'a pas pu lire cette publication.'));
    return jsonDecode(r.stdout as String) as Map<String, dynamic>;
  }

  static String _error(String stderr, String fallback) {
    final line = stderr.split('\n').where((l) => l.contains('ERROR')).firstOrNull;
    return line == null ? fallback : line.trim().replaceFirst('ERROR: ', '');
  }

  /// Télécharge la meilleure piste audio (ou la vidéo) dans [outDir].
  Future<File> downloadAudio(String url, Directory outDir) async {
    if (!isInstalled) throw YtDlpException('yt-dlp n\'est pas installé.');
    await outDir.create(recursive: true);
    final r = await Process.run(
      binary.path,
      [
        '--no-playlist',
        '--no-progress',
        '--no-warnings',
        '-f', 'ba/b',
        '--max-filesize', '300M',
        '-o', p.join(outDir.path, 'media.%(ext)s'),
        '--print', 'after_move:filepath',
        url,
      ],
    ).timeout(const Duration(minutes: 5));
    final out = (r.stdout as String).trim().split('\n').where((l) => l.trim().isNotEmpty).toList();
    if (r.exitCode != 0 || out.isEmpty) {
      throw YtDlpException(_error(r.stderr as String, 'yt-dlp n\'a pas pu récupérer cette vidéo.'));
    }
    final f = File(out.last.trim());
    if (!f.existsSync()) throw YtDlpException('Fichier audio introuvable après téléchargement.');
    return f;
  }
}
