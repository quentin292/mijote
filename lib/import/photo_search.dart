/// Recherche d'une photo de plat similaire. Wikimedia Commons et Openverse
/// répondent sans clé ni compte ; Pexels s'ajoute avec la clé gratuite de
/// l'utilisateur. Seuls les mots cherchés leur sont envoyés, et seulement quand
/// l'utilisateur lance la recherche.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:collection/collection.dart' show mergeSort;
import 'package:flutter/foundation.dart' show kIsWeb;

import '../core/utils/text.dart';
import '../data/image_store.dart';
import 'fetcher.dart';
import 'html_meta.dart';
import 'photo_terms.dart';

class FoundPhoto {
  const FoundPhoto({
    required this.url,
    required this.title,
    required this.page,
    String? preview,
    this.author,
    this.license,
    this.source = '',
    this.words = '',
    this.showsDish = false,
  }) : preview = preview ?? url;
  final String url;

  /// Petite version pour la grille.
  final String preview;
  final String title;

  /// Page de la photo, avec sa licence complète.
  final String page;
  final String? author;
  final String? license;

  /// Banque d'origine, à afficher avec la photo.
  final String source;

  /// Titre et mots-clés, pour vérifier qu'il s'agit du bon plat.
  final String words;

  /// Classée parmi les plats, et rien d'autre ne laisse penser le contraire.
  final bool showsDish;

  String get credit => [
    '$creditPrefix$title',
    ?author,
    ?license,
    page,
  ].join(', ');

  static const creditPrefix = 'Photo d\'illustration : ';
}

typedef LinkedPhoto = ({String credit, Uint8List bytes});

class PhotoSearch {
  PhotoSearch({
    Fetcher? fetcher,
    this.pexelsKey,
    this.retryDelay = const Duration(seconds: 3),
  })
    : _fetcher = fetcher ?? Fetcher();
  final Fetcher _fetcher;

  /// Clé Pexels de l'utilisateur ; sans elle, Pexels n'est pas interrogé.
  String? pexelsKey;
  final Duration retryDelay;

  /// Wikimedia demande un nom de client qui identifie l'application. Un
  /// navigateur envoie déjà le sien, et refuserait celui-ci (CORS).
  static const headers = kIsWeb
      ? <String, String>{}
      : {'User-Agent': 'Clairemomix (carnet de recettes)'};

  /// Photos des banques, les meilleures de chacune d'abord. Une banque en panne
  /// n'empêche pas les autres de répondre ; [FetchException] si aucune ne répond.
  Future<List<FoundPhoto>> search(String query) async {
    if (cleanSpaces(query).isEmpty) return const [];
    FetchException? failure;
    Future<List<FoundPhoto>?> attempt(
      Future<List<FoundPhoto>> Function() source,
    ) async {
      try {
        return await source();
      } on FetchException catch (e) {
        failure = e;
      } catch (_) {
        failure = FetchException('Réponse illisible de la banque de photos.');
      }
      return null;
    }

    final words = photoWords(query);
    final french = words.isEmpty ? cleanSpaces(query) : words.join(' ');
    final english = englishName(query);
    final key = pexelsKey;
    final found = await Future.wait([
      if (key != null) attempt(() => _pexels(english, key)),
      attempt(() => _commonsWidening(words, french, english)),
      // Openverse n'accepte que quelques recherches par jour : une seule ici.
      attempt(() => _openverse(english)),
    ]);
    if (found.every((l) => l == null)) throw failure!;
    final lists = found.nonNulls.toList();
    final seen = <String>{};
    return [
      for (var i = 0; i < lists.map((l) => l.length).fold(0, math.max); i++)
        for (final l in lists)
          if (i < l.length && seen.add(l[i].url)) l[i],
    ];
  }

  /// Une vraie photo du plat [title], ou null si aucune n'est assez sûre. Sert
  /// à l'import, sans choix de l'utilisateur : le contrôle est donc strict.
  Future<LinkedPhoto?> findSure(String title) async {
    final words = photoWords(title);
    if (words.isEmpty) return null;
    final english = englishName(title);
    final key = pexelsKey;
    final sources = [
      if (key != null) () => _pexels(english, key),
      () => _commonsWidening(words, words.join(' '), english),
      // En dernier : Openverse n'accepte que quelques recherches par jour.
      () => _openverse(english),
    ];
    for (final source in sources) {
      final List<FoundPhoto> found;
      try {
        found = await source();
      } catch (_) {
        continue;
      }
      // La plus proche d'abord : le moins de mots en plus dans son titre.
      int extra(FoundPhoto p) => significantWords(p.title).length;
      final sure = [
        for (final p in found)
          if (p.showsDish && sameDish(title, p.words)) p,
      ];
      mergeSort(sure, compare: (a, b) => extra(a).compareTo(extra(b)));
      for (final p in sure.take(2)) {
        final bytes = await download(p);
        if (bytes != null) return (credit: p.credit, bytes: bytes);
      }
    }
    return null;
  }

  Future<Uint8List?> download(FoundPhoto photo) async {
    for (final url in {photo.url, photo.preview}) {
      final bytes = await _fetcher.getBytes(url, headers: headers);
      if (bytes != null && ImageStore.looksLikeImage(bytes)) return bytes;
    }
    return null;
  }

  /// Vérifie une clé Pexels avant de l'enregistrer.
  Future<void> checkPexels(String key) => _pexels('cake', key);

  /// Photo désignée par un lien : image, page qui la montre, ou résultat de
  /// Google Images. [FetchException] avec un message clair sinon.
  Future<LinkedPhoto> fromLink(String link) async {
    var text = link.trim();
    // « Copier l'adresse de l'image » donne parfois l'image elle-même.
    if (text.startsWith('data:image/')) {
      final data = Uri.tryParse(text)?.data?.contentAsBytes();
      if (data != null && ImageStore.looksLikeImage(data)) {
        return (credit: '', bytes: data);
      }
      throw FetchException('Cette image n’est pas dans un format reconnu.');
    }
    if (!text.contains('://')) text = 'https://$text';
    var uri = Uri.tryParse(text);
    // Lien d'un résultat de Google Images : l'image d'origine est dedans.
    if (uri != null && uri.host.contains('google.')) {
      uri = Uri.tryParse(uri.queryParameters['imgurl'] ?? '') ?? uri;
    }
    if (uri == null || !{'http', 'https'}.contains(uri.scheme) || !uri.host.contains('.')) {
      throw FetchException('Ce lien n’est pas valide.');
    }
    String credit() => '${FoundPhoto.creditPrefix}${uri!.host}, $uri';
    final bytes = await _fetcher.getBytes('$uri');
    if (bytes == null) {
      throw FetchException(
        'Ce site ne laisse pas l’application prendre la photo. Enregistrez '
        'l’image sur l’appareil, puis utilisez « Choisir une photo ».',
      );
    }
    if (ImageStore.looksLikeImage(bytes)) return (credit: credit(), bytes: bytes);
    final image = extractMeta(
      parseHtml(utf8.decode(bytes, allowMalformed: true)),
      '$uri',
    ).image;
    final photo = image == null ? null : await _fetcher.getBytes(image);
    if (photo == null || !ImageStore.looksLikeImage(photo)) {
      throw FetchException(
        'Aucune photo trouvée à cette adresse. Copiez plutôt l’adresse de '
        'l’image elle-même.',
      );
    }
    return (credit: credit(), bytes: photo);
  }

  // ------------------------------------------------------------- Banques

  static const _enough = 6;

  /// Commons exige tous les mots : la recherche s'élargit tant qu'elle donne
  /// trop peu de photos.
  Future<List<FoundPhoto>> _commonsWidening(
    List<String> words,
    String french,
    String english,
  ) async {
    final queries = {
      french,
      english,
      if (words.length > 2) words.take(2).join(' '),
      if (words.length > 1) words.first,
    };
    final found = <String, FoundPhoto>{};
    for (final q in queries) {
      try {
        for (final p in await _commons(q)) {
          found.putIfAbsent(p.url, () => p);
        }
      } on FetchException {
        if (found.isEmpty) rethrow;
        break;
      }
      if (found.length >= _enough) break;
    }
    return found.values.toList();
  }

  Future<List<FoundPhoto>> _commons(String q) async {
    final uri = Uri.https('commons.wikimedia.org', '/w/api.php', {
      'action': 'query',
      'format': 'json',
      'formatversion': '2',
      // Demandé pour répondre à une page web.
      'origin': '*',
      'generator': 'search',
      'gsrnamespace': '6',
      'gsrsearch': '$q filetype:bitmap',
      'gsrlimit': '40',
      'prop': 'imageinfo|categories',
      'cllimit': '500',
      'clshow': '!hidden',
      'iiprop': 'url|size|extmetadata',
      'iiextmetadatafilter': 'Artist|LicenseShortName',
      'iiurlwidth': '1280',
    });
    // La recherche de Commons répond souvent « occupé », avec un code 200 : un
    // nouvel essai suffit en général, et ce n'est pas « aucune photo ».
    var body = jsonDecode((await _get(uri)).body) as Map;
    for (var i = 0; i < 2 && body['error'] != null; i++) {
      await Future<void>.delayed(retryDelay);
      body = jsonDecode((await _get(uri)).body) as Map;
    }
    if (body['error'] != null) {
      throw FetchException(
        'La banque de photos est occupée. Réessayez dans une minute.',
      );
    }
    final scored = <(double, FoundPhoto)>[];
    for (final p in ((body['query'] as Map?)?['pages'] as List?) ?? const []) {
      final info = (p['imageinfo'] as List?)?.firstOrNull;
      if (info is! Map || info['thumburl'] is! String) continue;
      final title = '${p['title']}'
          .replaceFirst(RegExp('^File:'), '')
          .replaceFirst(RegExp(r'\.\w+$'), '');
      final categories = [
        for (final c in (p['categories'] as List?) ?? const [])
          '${c['title']}'.replaceFirst('Category:', ''),
      ];
      final score = photoScore(
        query: q,
        title: title,
        categories: categories,
        width: (info['width'] as num?)?.toInt(),
        height: (info['height'] as num?)?.toInt(),
        index: (p['index'] as num?)?.toInt() ?? 0,
      );
      if (score == null) continue;
      final url = info['thumburl'] as String;
      scored.add((
        score,
        FoundPhoto(
          url: url,
          preview: url.replaceFirst('/1280px-', '/330px-'),
          title: title,
          page: '${info['descriptionurl']}',
          author: _plain(info['extmetadata']?['Artist']?['value']),
          license: _plain(info['extmetadata']?['LicenseShortName']?['value']),
          source: 'Wikimedia Commons',
          words: '$title ${categories.join(' ')}',
          showsDish: showsDish(title, categories),
        ),
      ));
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final (_, p) in scored) p];
  }

  Future<List<FoundPhoto>> _openverse(String q) async {
    final uri = Uri.https('api.openverse.org', '/v1/images/', {
      'q': q,
      'page_size': '20',
      'category': 'photograph',
    });
    final body = jsonDecode((await _get(uri)).body) as Map;
    final scored = <(double, FoundPhoto)>[];
    for (final (i, r) in ((body['results'] as List?) ?? const []).indexed) {
      if (r is! Map || !'${r['url']}'.startsWith('https://')) continue;
      final title = _plain(r['title']) ?? 'Sans titre';
      final tags = [
        for (final t in (r['tags'] as List?) ?? const []) '${t['name']}',
      ];
      final score = photoScore(
        query: q,
        title: title,
        categories: tags,
        width: (r['width'] as num?)?.toInt(),
        height: (r['height'] as num?)?.toInt(),
        index: i,
      );
      if (score == null) continue;
      scored.add((
        score,
        FoundPhoto(
          url: '${r['url']}',
          preview: r['thumbnail'] as String?,
          title: title,
          page: '${r['foreign_landing_url']}',
          author: _plain(r['creator']),
          license: [
            r['license'],
            r['license_version'],
          ].nonNulls.join(' ').toUpperCase(),
          source: 'Openverse',
          words: '$title ${tags.join(' ')}',
          showsDish: showsDish(title, tags),
        ),
      ));
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final (_, p) in scored) p];
  }

  Future<List<FoundPhoto>> _pexels(String q, String key) async {
    final uri = Uri.https('api.pexels.com', '/v1/search', {
      'query': q,
      'per_page': '30',
    });
    final FetchedPage page;
    try {
      page = await _fetcher.get('$uri', headers: {...headers, 'Authorization': key});
    } on FetchException catch (e) {
      if (e.statusCode == 401 || e.statusCode == 403) {
        throw FetchException('Pexels refuse cette clé.', statusCode: e.statusCode);
      }
      rethrow;
    }
    return [
      for (final p in ((jsonDecode(page.body) as Map)['photos'] as List?) ?? const [])
        if (p is Map && p['src'] is Map)
          FoundPhoto(
            url: '${p['src']['large2x']}',
            preview: '${p['src']['medium']}',
            title: _plain(p['alt']) ?? 'Sans titre',
            page: '${p['url']}',
            author: _plain(p['photographer']),
            license: 'Pexels',
            source: 'Pexels',
            words: _plain(p['alt']) ?? '',
            showsDish: showsDish(_plain(p['alt']) ?? '', const [], trusted: true),
          ),
    ];
  }

  Future<FetchedPage> _get(Uri uri) => _fetcher.get('$uri', headers: headers);
}

final _foodWords = RegExp(
  r'\b(foods?|dish(es)?|cuisine|cooking|desserts?|cakes?|pastr(y|ies)|breads?|soups?|salads?|stews?|meals?|'
  r'waffles?|crepes?|pancakes?|pizzas?|pasta|noodles?|sandwich(es)?|burgers?|hamburgers?|pies?|tart(e?s)?|tarte|gaufres?|gateaux?|soupes?|salades?|cookies|'
  r'cheeses?|sauces?|curr(y|ies)|gratins?|plats?|recettes?|desserts|gastronomy|breakfasts?|lunch|dinner)\b',
);
final _neverFood = RegExp(
  r'\b(gallica|btv1b\w*|charivari|cartoons?|caricatures?|engravings?|postcards?|waffle irons?|fers? a gaufres?|appareils?|'
  r'vendors?|food trucks?|roulottes?|boutiques?|appliances|cafes in|user page images)\b',
);
final _notFood = RegExp(
  r'\b(paintings?|drawings?|prints|posters?|portraits?|'
  r'people|politicians?|maps?|logos?|signs?|buildings?|streets?|shops?|storefronts?|books?|newspapers?|stamps|'
  r'coats of arms|plants|flowers|trees|insects|birds|machines?|appliances?|packag(es|ing)|labels|'
  r'manuscripts?|advertisements?|shoppes?|house|motels?|lighting|making|eating|man|woman|girl|boy|selfie)\b',
);

/// La photo montre-t-elle sûrement un plat ? [trusted] : la banque ne classe pas
/// ses photos, mais ne propose que des photos soignées.
bool showsDish(String title, List<String> categories, {bool trusted = false}) {
  final all = foldText('${categories.join(' ; ')} ; $title');
  return !_neverFood.hasMatch(all) &&
      !_notFood.hasMatch(all) &&
      (trusted || _foodWords.hasMatch(foldText(categories.join(' ; '))));
}

/// Note une photo d'après ses mots ; null si elle ne montre sûrement pas un plat
/// présentable (gravure, carte, image minuscule…).
double? photoScore({
  required String query,
  required String title,
  List<String> categories = const [],
  int? width,
  int? height,
  int index = 0,
}) {
  if (width != null && width < 500) return null;
  final cats = foldText(categories.join(' ; ').replaceAll('Category:', ''));
  final name = foldText(title);
  if (_neverFood.hasMatch('$cats ; $name')) return null;
  final food = _foodWords.hasMatch(cats);
  final odd = _notFood.hasMatch(cats) || _notFood.hasMatch(name);
  if (odd && !food) return null;
  final asked = significantWords(query).map(singularize).toSet();
  final named = significantWords(title).map(singularize).toSet();
  var score = asked.isEmpty ? 0.0 : 3 * asked.intersection(named).length / asked.length;
  if (food) score += 2;
  if (odd) score -= 3;
  if (width != null && height != null && height > 0) {
    if (width < 900) score -= 1;
    // Les fiches et les cartes montrent la photo en largeur.
    final ratio = width / height;
    if (ratio < 0.7 || ratio > 2.2) score -= 1;
  }
  return score - index * 0.05;
}

/// Texte simple d'une valeur parfois fournie en HTML.
String? _plain(Object? value) {
  if (value is! String) return null;
  final text = cleanSpaces(parseHtml(value).body?.text ?? '');
  return text.isEmpty ? null : text;
}
