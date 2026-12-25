/// Récupération des contenus publics des réseaux sociaux.
///
/// Ces plateformes limitent l'accès automatique : on n'utilise que ce
/// qu'elles exposent publiquement (oEmbed, métadonnées, description,
/// sous-titres publics). Aucun contournement de connexion : une publication
/// privée reste illisible.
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

/// Lecture d'une publication par yt-dlp (voir `YtDlpManager.describe`).
typedef PostReader = Future<Map<String, dynamic>> Function(String url);

class SocialExtractor {
  SocialExtractor(this.fetcher, {this.readPost});
  final Fetcher fetcher;

  /// Null sur téléphone, ou si yt-dlp n'est pas installé.
  final PostReader? readPost;

  /// La page publique contient la légende, l'auteur, l'image et les
  /// sous-titres. oEmbed n'est qu'un secours : il répond souvent sans légende.
  Future<SocialContent> tiktok(String url) async {
    final c = SocialContent();
    var post = tiktokPostUrl(url);
    FetchedPage? page;
    try {
      page = await fetcher.get(post ?? url);
      // Lien court du bouton « Partager » : la redirection donne l'adresse.
      post ??= tiktokPostUrl(page.finalUrl);
    } catch (e) {
      c.log.add('Page TikTok : $e');
    }
    if (post == null) c.log.add('Adresse complète de la publication TikTok introuvable.');
    if (post == null || !post.contains('/photo/')) c.video = post ?? url;

    final item = page == null || post == null ? null : _tiktokItem(page.body, post.split('/').last);
    if (item != null) await _fillFromTiktokItem(c, item);
    if ((c.text ?? '').trim().isEmpty) {
      try {
        // oEmbed refuse /photo/ mais accepte le même identifiant sous /video/.
        final target = (post ?? url).replaceFirst('/photo/', '/video/');
        final res = await fetcher.get('https://www.tiktok.com/oembed?url=${Uri.encodeComponent(target)}');
        final j = jsonDecode(res.body) as Map<String, dynamic>;
        final title = j['title'] as String?;
        c.text = title == null || title.trim().isEmpty ? null : title;
        c.image ??= j['thumbnail_url'] as String?;
        c.author ??= j['author_name'] as String?;
        c.log.add(c.text == null
            ? 'oEmbed TikTok : réponse sans légende.'
            : 'Légende publique récupérée via oEmbed TikTok.');
      } catch (e) {
        c.log.add('oEmbed TikTok indisponible : $e');
      }
    }
    return c;
  }

  Future<void> _fillFromTiktokItem(SocialContent c, Map<dynamic, dynamic> item) async {
    final caption = _tiktokCaption(item);
    if (caption != null) {
      c.text = caption;
      c.log.add('Légende lue dans la page TikTok.');
    } else {
      c.log.add('La publication TikTok n\'a pas de légende.');
    }
    if (item['author'] case {'nickname': final String name}) c.author = name;
    final video = item['video'];
    if (video is! Map) return;
    if (video['cover'] case final String cover when cover.startsWith('http')) c.image = cover;
    final tracks = [
      for (final t in (video['subtitleInfos'] as List?) ?? const [])
        if (t is Map && '${t['Url']}'.startsWith('http')) t,
    ];
    if (tracks.isEmpty) {
      c.log.add('Aucun sous-titre public pour cette vidéo.');
      return;
    }
    // Sans piste française, la reconnaissance vocale d'origine (ASR) vaut
    // mieux qu'une traduction automatique.
    final track = tracks.where((t) => '${t['LanguageCodeName']}'.startsWith('fr')).firstOrNull ??
        tracks.where((t) => t['Source'] == 'ASR').firstOrNull ??
        tracks.first;
    try {
      final vtt = await fetcher.get('${track['Url']}', headers: {'Referer': 'https://www.tiktok.com/'});
      final text = webVttText(vtt.body);
      if (text.length > 50) {
        c.transcript = text;
        c.log.add('Sous-titres publics récupérés (${track['LanguageCodeName']}).');
      } else {
        c.log.add('Sous-titres publics vides ou illisibles.');
      }
    } catch (e) {
      c.log.add('Sous-titres publics non téléchargeables : $e');
    }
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
    if (c.text == null) await _fillFromPost(c, url);
    // Sans légende, le titre de la page est « Instagram ».
    if (c.title?.trim() == 'Instagram') c.title = null;
    if (c.text == null) {
      c.log.add('Instagram n\'a pas exposé la légende publiquement (connexion souvent exigée).');
    }
    return c;
  }

  Future<SocialContent> facebook(String url) async {
    final c = SocialContent(video: url);
    await _fillFromMeta(c, url);
    if (c.text == null) await _fillFromPost(c, url);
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

  /// La page n'a pas donné la légende : essai avec yt-dlp.
  Future<void> _fillFromPost(SocialContent c, String url) async {
    final read = readPost;
    if (read == null) return;
    try {
      final j = await read(url);
      // Un carrousel de photos est décrit comme une liste.
      final text = '${j['description'] ?? ''}'.trim();
      if (text.isNotEmpty) {
        c.text = text;
        c.log.add('Légende lue avec yt-dlp.');
      }
      if (j['uploader'] ?? j['channel'] case final String name when name.isNotEmpty) c.author ??= name;
      if (j['thumbnail'] case final String image when image.startsWith('http')) c.image ??= image;
    } catch (e) {
      c.log.add('yt-dlp : $e');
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

/// Publication [id] décrite dans les données JSON de la page TikTok, ou null
/// si la page montre autre chose (accueil, connexion, vidéo supprimée).
Map<dynamic, dynamic>? _tiktokItem(String body, String id) {
  final m = RegExp(r'<script[^>]+id="__UNIVERSAL_DATA_FOR_REHYDRATION__"[^>]*>([\s\S]*?)</script>').firstMatch(body);
  if (m == null) return null;
  try {
    final scope = (jsonDecode(m.group(1)!) as Map)['__DEFAULT_SCOPE__'] as Map;
    final item = ((scope['webapp.video-detail'] as Map)['itemInfo'] as Map)['itemStruct'] as Map;
    return '${item['id']}' == id ? item : null;
  } catch (_) {
    return null;
  }
}

/// Légende de la publication. `desc` la donne sur une seule ligne ; `contents`
/// garde les retours à la ligne, utiles pour reconnaître les ingrédients.
String? _tiktokCaption(Map<dynamic, dynamic> item) {
  final desc = '${item['desc'] ?? ''}'.trim();
  final lines = [
    for (final e in (item['contents'] as List?) ?? const [])
      if (e is Map) '${e['desc'] ?? ''}'.trim(),
  ].join('\n').trim();
  String compact(String s) => s.replaceAll(RegExp(r'\s+'), '');
  final text = compact(lines).length >= compact(desc).length ? lines : desc;
  return text.isEmpty ? null : text;
}

/// Texte d'un fichier de sous-titres WebVTT, sans horaires ni répétitions.
String webVttText(String vtt) {
  final lines = <String>[];
  for (final block in vtt.replaceAll('\r', '').split(RegExp(r'\n\s*\n'))) {
    final all = block.split('\n');
    final time = all.indexWhere((l) => l.contains('-->'));
    if (time < 0) continue;
    for (final l in all.skip(time + 1)) {
      final t = cleanSpaces(decodeEntities(l.replaceAll(RegExp(r'<[^>]*>'), '')));
      if (t.isNotEmpty && (lines.isEmpty || lines.last != t)) lines.add(t);
    }
  }
  // Sans ponctuation, chaque sous-titre reste une phrase pour l'analyse locale.
  return lines.join(lines.any((l) => RegExp(r'[.!?…]').hasMatch(l)) ? ' ' : '\n');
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
