/// Recherche d'une photo de plat similaire dans deux banques libres, sans clé
/// ni compte : Wikimedia Commons et Openverse. Seuls les mots cherchés leur
/// sont envoyés, et seulement quand l'utilisateur lance la recherche.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../core/utils/text.dart';
import 'fetcher.dart';
import 'html_meta.dart';

class FoundPhoto {
  const FoundPhoto({
    required this.url,
    required this.title,
    required this.page,
    this.author,
    this.license,
  });
  final String url;
  final String title;

  /// Page de la photo, avec sa licence complète.
  final String page;
  final String? author;
  final String? license;

  String get credit =>
      ['Photo d\'illustration : $title', ?author, ?license, page].join(', ');
}

class PhotoSearch {
  PhotoSearch({Fetcher? fetcher}) : _fetcher = fetcher ?? Fetcher();
  final Fetcher _fetcher;

  /// Wikimedia demande un nom de client qui identifie l'application.
  static const headers = {'User-Agent': 'Clairemomix (carnet de recettes)'};

  /// Photos des deux banques, alternées. Une banque en panne n'empêche pas
  /// l'autre de répondre ; [FetchException] si aucune ne répond.
  /// Un nom trop précis pour donner un résultat est réduit à ses deux premiers
  /// mots importants.
  Future<List<FoundPhoto>> search(String query) async {
    final q = cleanSpaces(query);
    if (q.isEmpty) return const [];
    final found = await _searchAll(q);
    final words = significantWords(q);
    return found.isEmpty && words.length > 2
        ? _searchAll(words.take(2).join(' '))
        : found;
  }

  Future<List<FoundPhoto>> _searchAll(String q) async {
    FetchException? failure;
    Future<List<FoundPhoto>?> attempt(
      Future<List<FoundPhoto>> Function(String) source,
    ) async {
      try {
        return await source(q);
      } on FetchException catch (e) {
        failure = e;
      } catch (_) {
        failure = FetchException('Réponse illisible de la banque de photos.');
      }
      return null;
    }

    final found = await Future.wait([attempt(_commons), attempt(_openverse)]);
    if (found.every((l) => l == null)) throw failure!;
    final lists = found.nonNulls.toList();
    final seen = <String>{};
    return [
      for (var i = 0; i < _perSource; i++)
        for (final l in lists)
          if (i < l.length && seen.add(l[i].url)) l[i],
    ];
  }

  Future<Uint8List?> download(FoundPhoto photo) =>
      _fetcher.getBytes(photo.url, headers: headers);

  static const _perSource = 8;

  Future<List<FoundPhoto>> _commons(String q) async {
    final uri = Uri.https('commons.wikimedia.org', '/w/api.php', {
      'action': 'query',
      'format': 'json',
      'formatversion': '2',
      'generator': 'search',
      'gsrnamespace': '6',
      'gsrsearch': '$q filetype:bitmap',
      'gsrlimit': '$_perSource',
      'prop': 'imageinfo',
      'iiprop': 'url|extmetadata',
      'iiextmetadatafilter': 'Artist|LicenseShortName',
      'iiurlwidth': '960',
    });
    final body = jsonDecode((await _get(uri)).body) as Map;
    final pages = [...((body['query'] as Map?)?['pages'] as List?) ?? const []]
      ..sort((a, b) => (a['index'] as int).compareTo(b['index'] as int));
    return [
      for (final p in pages)
        if ((p['imageinfo'] as List?)?.firstOrNull case final Map info)
          if (info['thumburl'] case final String url)
            FoundPhoto(
              url: url,
              title: '${p['title']}'
                  .replaceFirst(RegExp('^File:'), '')
                  .replaceFirst(RegExp(r'\.\w+$'), ''),
              page: '${info['descriptionurl']}',
              author: _plain(info['extmetadata']?['Artist']?['value']),
              license: _plain(
                info['extmetadata']?['LicenseShortName']?['value'],
              ),
            ),
    ];
  }

  Future<List<FoundPhoto>> _openverse(String q) async {
    final uri = Uri.https('api.openverse.org', '/v1/images/', {
      'q': q,
      'page_size': '$_perSource',
      'category': 'photograph',
    });
    final body = jsonDecode((await _get(uri)).body) as Map;
    return [
      for (final r in (body['results'] as List?) ?? const [])
        if (r is Map && '${r['url']}'.startsWith('https://'))
          FoundPhoto(
            url: '${r['url']}',
            title: _plain(r['title']) ?? 'Sans titre',
            page: '${r['foreign_landing_url']}',
            author: _plain(r['creator']),
            license: [
              r['license'],
              r['license_version'],
            ].nonNulls.join(' ').toUpperCase(),
          ),
    ];
  }

  Future<FetchedPage> _get(Uri uri) => _fetcher.get('$uri', headers: headers);
}

/// Texte simple d'une valeur parfois fournie en HTML.
String? _plain(Object? value) {
  if (value is! String) return null;
  final text = cleanSpaces(parseHtml(value).body?.text ?? '');
  return text.isEmpty ? null : text;
}
