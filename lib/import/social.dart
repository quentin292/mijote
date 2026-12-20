/// Récupération des contenus publics des réseaux sociaux.
///
/// Ces plateformes limitent l'accès automatique : on n'utilise que ce
/// qu'elles exposent publiquement (oEmbed, métadonnées, description,
/// sous-titres publics). Aucun contournement de connexion.
library;

import 'dart:convert';

import '../core/utils/text.dart';
import 'fetcher.dart';
import 'html_meta.dart';
import 'platform.dart';

class SocialContent {
  SocialContent({this.title, this.text, this.image, this.author, this.video, this.transcript, this.sourceLink});
  String? title;

  /// Légende / description publique.
  String? text;
  String? image;
  String? author;
  String? video;

  /// Sous-titres ou transcription publique, si disponibles.
  String? transcript;

  /// Lien vers le site d'origine (Pinterest).
  String? sourceLink;
  final List<String> log = [];
}

class SocialExtractor {
  SocialExtractor(this.fetcher);
  final Fetcher fetcher;

  Future<SocialContent> tiktok(String url) async {
    final c = SocialContent();
    try {
      final res = await fetcher.get('https://www.tiktok.com/oembed?url=${Uri.encodeComponent(url)}');
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      c.text = j['title'] as String?;
      c.image = j['thumbnail_url'] as String?;
      c.author = j['author_name'] as String?;
      c.video = url;
      c.log.add('Légende publique récupérée via oEmbed TikTok.');
    } catch (e) {
      c.log.add('oEmbed TikTok indisponible : $e');
    }
    if (c.text == null || c.text!.length < 40) {
      await _fillFromMeta(c, url);
    }
    return c;
  }

  Future<SocialContent> instagram(String url) async {
    final c = SocialContent(video: url);
    await _fillFromMeta(c, url);
    // og:description : « 1 234 likes, 56 comments - auteur le 1 janvier 2025 : "légende" »
    final d = c.text;
    if (d != null) {
      final m = RegExp(r'^[\d\s.,kKmM]+ (?:likes?|J’aime|J\x27aime|mentions J’aime)[^:]*?:\s*["“](.*)["”]\.?\s*$', dotAll: true).firstMatch(d);
      if (m != null) {
        c.text = m.group(1);
      } else {
        final q = RegExp(r':\s*["“](.*)["”]\.?\s*$', dotAll: true).firstMatch(d);
        if (q != null) c.text = q.group(1);
      }
      final a = RegExp(r'-\s*([\w.]+)\s+(?:on|le)\s').firstMatch(d);
      if (a != null) c.author ??= a.group(1);
    }
    if (c.text == null) {
      c.log.add('Instagram n\'a pas exposé la légende publiquement (connexion souvent exigée).');
    }
    return c;
  }

  Future<SocialContent> facebook(String url) async {
    final c = SocialContent(video: url);
    await _fillFromMeta(c, url);
    if (c.text == null) {
      c.log.add('Facebook n\'a pas exposé le texte publiquement (connexion souvent exigée).');
    }
    return c;
  }

  Future<SocialContent> pinterest(String url) async {
    final c = SocialContent();
    try {
      final page = await fetcher.get(url);
      final doc = parseHtml(page.body);
      final meta = extractMeta(doc, page.finalUrl);
      c.title = meta.title;
      c.text = meta.description;
      c.image = meta.image;
      // Lien vers la recette d'origine
      final link = RegExp(r'"link"\s*:\s*"(https?:[^"]+)"').firstMatch(page.body)?.group(1);
      if (link != null && !link.contains('pinterest.')) {
        c.sourceLink = link.replaceAll(r'\/', '/').replaceAll(r'\u002F', '/');
        c.log.add('Lien vers le site d\'origine trouvé sur l\'épingle.');
      }
      final rich = RegExp(r'"rich_summary"[^}]*?"url"\s*:\s*"(https?:[^"]+)"').firstMatch(page.body)?.group(1);
      if (c.sourceLink == null && rich != null) c.sourceLink = rich.replaceAll(r'\/', '/');
      c.log.add('Métadonnées publiques de l\'épingle récupérées.');
    } catch (e) {
      c.log.add('Pinterest : $e');
    }
    return c;
  }

  Future<SocialContent> youtube(String url) async {
    final c = SocialContent(video: url);
    final id = youtubeId(url);
    try {
      final o = await fetcher.get('https://www.youtube.com/oembed?format=json&url=${Uri.encodeComponent(url)}');
      final j = jsonDecode(o.body) as Map<String, dynamic>;
      c.title = j['title'] as String?;
      c.author = j['author_name'] as String?;
      c.image = id != null ? 'https://i.ytimg.com/vi/$id/hqdefault.jpg' : j['thumbnail_url'] as String?;
      c.log.add('Titre et miniature récupérés via oEmbed YouTube.');
    } catch (e) {
      c.log.add('oEmbed YouTube : $e');
    }
    if (id == null) return c;
    try {
      final page = await fetcher.get('https://www.youtube.com/watch?v=$id&hl=fr', headers: {'Cookie': 'CONSENT=YES+1'});
      final player = _extractJsonAfter(page.body, 'ytInitialPlayerResponse');
      if (player != null) {
        final details = player['videoDetails'] as Map<String, dynamic>?;
        final desc = details?['shortDescription'] as String?;
        if (desc != null && desc.trim().isNotEmpty) {
          c.text = desc;
          c.log.add('Description de la vidéo récupérée.');
        }
        c.title ??= details?['title'] as String?;
        c.author ??= details?['author'] as String?;
        final tracks = (((player['captions'] as Map?)?['playerCaptionsTracklistRenderer'] as Map?)?['captionTracks'] as List?) ?? const [];
        if (tracks.isNotEmpty) {
          final preferred = tracks.cast<Map>().firstWhere(
                (t) => '${t['languageCode']}'.startsWith('fr'),
                orElse: () => tracks.first as Map,
              );
          final base = preferred['baseUrl'] as String?;
          if (base != null) {
            final transcript = await _fetchTranscript(base);
            if (transcript != null && transcript.length > 50) {
              c.transcript = transcript;
              c.log.add('Sous-titres publics récupérés (${preferred['languageCode']}).');
            } else {
              c.log.add('Sous-titres listés mais non téléchargeables.');
            }
          }
        } else {
          c.log.add('Aucun sous-titre public pour cette vidéo.');
        }
      }
    } catch (e) {
      c.log.add('Page YouTube : $e');
    }
    return c;
  }

  Future<String?> _fetchTranscript(String baseUrl) async {
    try {
      final res = await fetcher.get('$baseUrl&fmt=json3');
      if (res.body.trim().isEmpty) return null;
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      final events = (j['events'] as List?) ?? const [];
      final buf = StringBuffer();
      for (final e in events) {
        final segs = (e as Map)['segs'] as List?;
        if (segs == null) continue;
        for (final s in segs) {
          buf.write((s as Map)['utf8'] ?? '');
        }
        buf.write(' ');
      }
      return cleanSpaces(buf.toString().replaceAll('\n', ' '));
    } catch (_) {
      return null;
    }
  }

  Future<void> _fillFromMeta(SocialContent c, String url) async {
    try {
      final page = await fetcher.get(url);
      final meta = extractMeta(parseHtml(page.body), page.finalUrl);
      c.title ??= meta.title;
      c.text ??= meta.description;
      c.image ??= meta.image;
      c.author ??= meta.author;
      c.log.add('Métadonnées publiques de la page récupérées.');
    } on FetchException catch (e) {
      c.log.add(e.message);
    } catch (e) {
      c.log.add('Lecture de la page impossible : $e');
    }
  }
}

/// Extrait l'objet JSON qui suit « name = { … } » dans un script.
Map<String, dynamic>? _extractJsonAfter(String body, String name) {
  final idx = body.indexOf(name);
  if (idx < 0) return null;
  final start = body.indexOf('{', idx);
  if (start < 0) return null;
  var depth = 0;
  var inString = false;
  var escape = false;
  for (var i = start; i < body.length; i++) {
    final ch = body.codeUnitAt(i);
    if (inString) {
      if (escape) {
        escape = false;
      } else if (ch == 0x5C) {
        escape = true;
      } else if (ch == 0x22) {
        inString = false;
      }
      continue;
    }
    if (ch == 0x22) {
      inString = true;
    } else if (ch == 0x7B) {
      depth++;
    } else if (ch == 0x7D) {
      depth--;
      if (depth == 0) {
        try {
          return jsonDecode(body.substring(start, i + 1)) as Map<String, dynamic>;
        } catch (_) {
          return null;
        }
      }
    }
  }
  return null;
}
