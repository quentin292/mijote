/// Récupère la piste audio d'une vidéo publique pour la transcrire.
///
/// 1. YouTube : flux audio officiel (youtube_explode_dart, sans clé).
/// 2. TikTok : adresse de la vidéo publiée dans la page publique.
/// 3. Sinon, sur ordinateur : yt-dlp s'il est installé.
/// Les fichiers sont temporaires et supprimés après la transcription.
library;

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yte;

import '../../domain/models.dart';
import '../platform.dart';
import 'ytdlp.dart';

class AudioFetchException implements Exception {
  AudioFetchException(this.message);
  final String message;
  @override
  String toString() => message;
}

class AudioFetcher {
  AudioFetcher({this.ytdlp, http.Client? client}) : _client = client ?? http.Client();
  final YtDlpManager? ytdlp;
  final http.Client _client;

  static const _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36';
  static const _maxBytes = 200 * 1024 * 1024;

  /// Télécharge l'audio de [url] dans [outDir]. [log] reçoit le détail.
  Future<File> fetch(String url, SourcePlatform platform, Directory outDir, {void Function(String)? log}) async {
    await outDir.create(recursive: true);
    final errors = <String>[];
    if (platform == SourcePlatform.youtube) {
      try {
        return await _youtube(url, outDir);
      } catch (e) {
        errors.add('YouTube : $e');
      }
    }
    if (platform == SourcePlatform.tiktok) {
      try {
        return await _tiktok(url, outDir);
      } catch (e) {
        errors.add('TikTok : $e');
      }
    }
    final y = ytdlp;
    if (y != null && y.isInstalled) {
      try {
        log?.call('Récupération de l\'audio avec yt-dlp…');
        return await y.downloadAudio(url, outDir);
      } catch (e) {
        errors.add('yt-dlp : $e');
      }
    } else if (YtDlpManager.supported) {
      errors.add('yt-dlp n\'est pas installé (Paramètres → Import et IA).');
    }
    for (final e in errors) {
      log?.call(e);
    }
    throw AudioFetchException(errors.isEmpty
        ? 'L\'audio de cette vidéo n\'est pas accessible.'
        : 'L\'audio de cette vidéo n\'a pas pu être récupéré.');
  }

  Future<File> _youtube(String url, Directory outDir) async {
    final id = youtubeId(url);
    if (id == null) throw AudioFetchException('identifiant de vidéo introuvable');
    final yt = yte.YoutubeExplode();
    try {
      final manifest = await yt.videos.streams.getManifest(id).timeout(const Duration(seconds: 40));
      final audio = manifest.audioOnly.sortByBitrate();
      if (audio.isEmpty) throw AudioFetchException('aucune piste audio');
      final info = audio.last; // la plus légère suffit pour la parole
      if (info.size.totalBytes > _maxBytes) throw AudioFetchException('vidéo trop longue');
      final f = File(p.join(outDir.path, 'youtube.${info.container.name}'));
      final sink = f.openWrite();
      try {
        await sink.addStream(yt.videos.streams.get(info));
      } finally {
        await sink.close();
      }
      return f;
    } finally {
      yt.close();
    }
  }

  Future<File> _tiktok(String url, Directory outDir) async {
    // La page publique contient l'adresse de lecture de la vidéo ; le
    // téléchargement exige les cookies et le référent de cette même page.
    final pageRes = await _client.get(Uri.parse(url), headers: {
      'User-Agent': _ua,
      'Accept-Language': 'fr-FR,fr;q=0.9',
    }).timeout(const Duration(seconds: 25));
    if (pageRes.statusCode != 200) throw AudioFetchException('page inaccessible (${pageRes.statusCode})');
    final cookies = _cookies(pageRes.headers['set-cookie']);
    final m = RegExp(r'<script[^>]+id="__UNIVERSAL_DATA_FOR_REHYDRATION__"[^>]*>([\s\S]*?)</script>').firstMatch(pageRes.body);
    if (m == null) throw AudioFetchException('données de la vidéo absentes de la page');
    final data = jsonDecode(m.group(1)!) as Map<String, dynamic>;
    final video = (((data['__DEFAULT_SCOPE__'] as Map?)?['webapp.video-detail'] as Map?)?['itemInfo'] as Map?)?['itemStruct']?['video'] as Map?;
    if (video == null) throw AudioFetchException('vidéo privée ou supprimée');
    final candidates = <String>[
      if (video['playAddr'] is String) video['playAddr'] as String,
      if (video['downloadAddr'] is String) video['downloadAddr'] as String,
      for (final b in (video['bitrateInfo'] as List?) ?? const [])
        for (final u in ((b as Map)['PlayAddr']?['UrlList'] as List?) ?? const []) u as String,
    ].where((u) => u.startsWith('http')).toList();
    if (candidates.isEmpty) throw AudioFetchException('adresse de lecture introuvable');
    for (final c in candidates) {
      final req = http.Request('GET', Uri.parse(c))
        ..headers.addAll({
          'User-Agent': _ua,
          'Referer': 'https://www.tiktok.com/',
          if (cookies.isNotEmpty) 'Cookie': cookies,
        });
      try {
        final res = await _client.send(req).timeout(const Duration(seconds: 30));
        if (res.statusCode != 200 && res.statusCode != 206) {
          await res.stream.drain<void>();
          continue;
        }
        final f = File(p.join(outDir.path, 'tiktok.mp4'));
        final sink = f.openWrite();
        var n = 0;
        try {
          await for (final chunk in res.stream) {
            n += chunk.length;
            if (n > _maxBytes) throw AudioFetchException('vidéo trop volumineuse');
            sink.add(chunk);
          }
        } finally {
          await sink.close();
        }
        if (n > 10 * 1024) return f;
      } on AudioFetchException {
        rethrow;
      } catch (_) {
        continue;
      }
    }
    throw AudioFetchException('TikTok a refusé le téléchargement de la vidéo');
  }

  String _cookies(String? setCookie) {
    if (setCookie == null || setCookie.isEmpty) return '';
    // http fusionne les en-têtes Set-Cookie par des virgules.
    return RegExp(r'(?:^|,\s*)([A-Za-z0-9_\-]+)=([^;,]*)')
        .allMatches(setCookie)
        .where((m) => !const {'expires', 'path', 'domain', 'max-age'}.contains(m.group(1)!.toLowerCase()))
        .map((m) => '${m.group(1)}=${m.group(2)}')
        .join('; ');
  }
}
