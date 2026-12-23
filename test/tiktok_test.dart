import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mijote/import/ai/ai_provider.dart';
import 'package:mijote/import/fetcher.dart';
import 'package:mijote/import/import_service.dart';
import 'package:mijote/import/platform.dart';
import 'package:mijote/import/social.dart';

const _caption =
    'Soupe\nIngrédients :\n- 500 g de carottes\n- 1 oignon\n'
    'Préparation :\n1. Cuire 20 min.';
const _video = 'https://www.tiktok.com/@a/video/12';

class _Response extends http.StreamedResponse
    implements http.BaseResponseWithUrl {
  _Response(String body, int status, this.url)
    : super(Stream.value(utf8.encode(body)), status);
  @override
  final Uri url;
}

/// TikTok simulé : [redirects] suit les liens courts, comme le vrai client.
class _TikTok extends http.BaseClient {
  _TikTok({
    this.redirects = const {},
    this.oembed = const {'type': 'video'},
    this.page = '',
    this.vtt,
  });
  final Map<String, String> redirects;
  final Map<String, Object?> oembed;
  final String page;
  final String? vtt;
  final asked = <Uri>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final url = request.url;
    asked.add(url);
    if (url.path == '/oembed') return _Response(jsonEncode(oembed), 200, url);
    if (url.path == '/fr.vtt') {
      return _Response(vtt ?? '', vtt == null ? 403 : 200, url);
    }
    return _Response(page, 200, Uri.parse(redirects['$url'] ?? '$url'));
  }

  String? get embedded => asked
      .where((u) => u.path == '/oembed')
      .map((u) => u.queryParameters['url'])
      .firstOrNull;
}

/// Même structure que la vraie page : aucune balise og:, tout est en JSON.
String _page(
  String caption, {
  String id = '12',
  List<String>? lines,
  bool subtitles = false,
}) {
  final data = {
    '__DEFAULT_SCOPE__': {
      'seo.abtest': {'desc': 'Sans rapport'},
      'webapp.video-detail': {
        'itemInfo': {
          'itemStruct': {
            'id': id,
            'desc': caption,
            'author': {'nickname': 'Alice'},
            'contents': [
              for (final l in lines ?? const <String>[]) {'desc': l},
            ],
            'video': {
              'cover': 'https://cdn.test/a.jpg',
              'subtitleInfos': [
                if (subtitles) ...[
                  {
                    'LanguageCodeName': 'eng-US',
                    'Source': 'MT',
                    'Url': 'https://cdn.test/en.vtt',
                  },
                  {
                    'LanguageCodeName': 'fra-FR',
                    'Source': 'ASR',
                    'Url': 'https://cdn.test/fr.vtt',
                  },
                ],
              ],
            },
          },
        },
      },
    },
  };
  return '<html><head><title>TikTok - Make Your Day</title></head><body>'
      '<script id="__UNIVERSAL_DATA_FOR_REHYDRATION__" '
      'type="application/json">${jsonEncode(data)}</script></body></html>';
}

const _vtt = '''WEBVTT

00:00:00.100 --> 00:00:02.000
Coupe le poulet en morceaux.

00:00:02.000 --> 00:00:05.000
Fais-le cuire dix minutes dans la poêle.
''';

class _FakeClaude implements AiProvider {
  _FakeClaude(this.answer);
  final Map<String, Object?> answer;
  final sent = <String>[];

  @override
  Future<String> complete(String system, String user) async {
    sent.add(user);
    return jsonEncode(answer);
  }
}

void main() {
  test('adresse complète, sans paramètres de suivi', () {
    expect(tiktokPostUrl('$_video?_r=1&_t=abc'), _video);
    expect(
      tiktokPostUrl('https://m.tiktok.com/@a.b/photo/3'),
      'https://www.tiktok.com/@a.b/photo/3',
    );
    for (final short in [
      'https://vm.tiktok.com/ZMabc/',
      'https://vt.tiktok.com/ZSabc/',
      'https://www.tiktok.com/t/ZTabc/',
      'https://exemple.fr/@a/video/12',
    ]) {
      expect(tiktokPostUrl(short), isNull);
    }
  });

  test('page : légende de la vidéo, lignes et auteur', () async {
    final web = _TikTok(
      page: _page(
        'Pâtes : •Pennes •Crème',
        lines: ['Pâtes :', '•Pennes', '•Crème'],
      ),
    );
    final c = await SocialExtractor(Fetcher(client: web))
        .tiktok('$_video?lang=fr&q=recette%20de%20pate&t=1');
    expect(c.text, 'Pâtes :\n•Pennes\n•Crème');
    expect(c.author, 'Alice');
    expect(c.image, 'https://cdn.test/a.jpg');
    expect(c.title, isNull);
    expect(web.embedded, isNull);
  });

  test('lien court : la redirection donne la publication', () async {
    const short = 'https://vm.tiktok.com/ZMabc/';
    final web = _TikTok(
      redirects: {short: '$_video?_r=1'},
      page: _page(_caption),
    );
    final c = await SocialExtractor(Fetcher(client: web)).tiktok(short);
    expect(c.text, _caption);
    expect(c.video, _video);
  });

  test('autre vidéo dans la page : jamais prise pour la bonne', () async {
    final web = _TikTok(page: _page(_caption, id: '99'));
    final c = await SocialExtractor(Fetcher(client: web)).tiktok(_video);
    expect(c.text, isNull);
    expect(c.log, contains('oEmbed TikTok : réponse sans légende.'));
  });

  test('page illisible : secours oEmbed, photo sous /video/', () async {
    final web = _TikTok(oembed: {'title': _caption});
    final c = await SocialExtractor(Fetcher(client: web))
        .tiktok('https://www.tiktok.com/@a/photo/12');
    expect(web.embedded, _video);
    expect(c.text, _caption);
    expect(c.video, isNull);
  });

  test('sous-titres : horaires et répétitions retirés', () {
    expect(
      webVttText(_vtt),
      'Coupe le poulet en morceaux. Fais-le cuire dix minutes dans la poêle.',
    );
    expect(webVttText('<html></html>'), isEmpty);
  });

  group('Claude', () {
    const short = 'https://vm.tiktok.com/ZMabc/';
    const nothing = {'ingredients': <String>[], 'steps': <String>[]};

    test('lien court : la légende lui parvient', () async {
      final ai = _FakeClaude({
        'ingredients': ['500 g de carottes', '1 oignon'],
        'steps': ['Cuire 20 min.'],
      });
      final web = _TikTok(redirects: {short: _video}, page: _page(_caption));
      final d = await ImportService(
        fetcher: Fetcher(client: web),
        claude: ai,
      ).importUrl('Regarde $short');
      expect(ai.sent.single, contains('500 g de carottes'));
      expect(d.usedAi, isTrue);
      expect(d.recipe.sourceUrl, short);
      expect(d.recipe.videoUrl, _video);
    });

    test('étapes absentes : légende et sous-titres envoyés ensemble', () async {
      final ai = _FakeClaude({
        'ingredients': ['Poulet'],
        'steps': ['Coupe le poulet en morceaux.'],
      });
      final web = _TikTok(
        page: _page('Mon plat : poulet et crème', subtitles: true),
        vtt: _vtt,
      );
      final d = await ImportService(
        fetcher: Fetcher(client: web),
        claude: ai,
      ).importUrl(_video);
      expect(ai.sent.single, contains('poulet et crème'));
      expect(ai.sent.single, contains('dix minutes dans la poêle'));
      expect(d.recipe.steps, hasLength(1));
      expect(d.recipe.notes, contains('dix minutes'));
    });

    test('titre : le nom du plat, sauf s’il ne vient pas du texte', () async {
      Future<String> titled(String title) async => (await ImportService(
        fetcher: Fetcher(
          client: _TikTok(page: _page('Tu vas te régaler ! Pennes au poulet')),
        ),
        claude: _FakeClaude({
          'title': title,
          'ingredients': ['Pennes', 'Poulet'],
          'steps': <String>[],
        }),
      ).importUrl(_video)).recipe.title;
      expect(await titled('Pennes au poulet'), 'Pennes au poulet');
      expect(await titled('Tarte aux fraises'), startsWith('Tu vas te'));
    });

    test('étapes mal reconnues : les sous-titres partent aussi', () async {
      final ai = _FakeClaude({
        'ingredients': ['500 g de carottes'],
        'steps': ['Cuire 20 min.'],
      });
      final web = _TikTok(page: _page(_caption, subtitles: true), vtt: _vtt);
      await ImportService(
        fetcher: Fetcher(client: web),
        claude: ai,
      ).importUrl(_video);
      expect(ai.sent.single, contains('dix minutes dans la poêle'));
    });

    test('sous-titres refusés : la fiche reste et le journal le dit', () async {
      final web = _TikTok(page: _page(_caption, subtitles: true));
      final d = await ImportService(fetcher: Fetcher(client: web))
          .importUrl(_video);
      expect(d.recipe.ingredients, hasLength(2));
      expect(d.log, contains(contains('non téléchargeables')));
    });

    test('légende sans recette : dit pourquoi, sans rien inventer', () async {
      final web = _TikTok(oembed: {'title': 'Trop bon #recette'});
      final d = await ImportService(
        fetcher: Fetcher(client: web),
        claude: _FakeClaude(nothing),
      ).importUrl(_video);
      expect(d.recipe.ingredients, isEmpty);
      expect(d.warnings, contains(contains('activez la transcription')));
    });

    test('aucun texte : signalé, Claude pas appelé', () async {
      final ai = _FakeClaude(nothing);
      final d = await ImportService(
        fetcher: Fetcher(client: _TikTok()),
        claude: ai,
      ).importUrl(_video);
      expect(ai.sent, isEmpty);
      expect(d.warnings, contains(contains('pas été appelé')));
    });

    test('clé introuvable : signalé', () async {
      final web = _TikTok(oembed: {'title': _caption});
      final d = await ImportService(
        fetcher: Fetcher(client: web),
        claudeKeyMissing: true,
      ).importUrl(_video);
      expect(d.warnings, contains(contains('sa clé est introuvable')));
      expect(d.recipe.ingredients, hasLength(2));
    });
  });
}
