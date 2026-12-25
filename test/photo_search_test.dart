import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mijote/core/theme/app_theme.dart';
import 'package:mijote/features/editor/photo_dialog.dart';
import 'package:mijote/import/fetcher.dart';
import 'package:mijote/data/photo_key.dart';
import 'package:mijote/domain/dish_drawing.dart';
import 'package:mijote/domain/models.dart';
import 'package:mijote/import/photo_search.dart';
import 'package:mijote/import/photo_terms.dart';

const _json = {'content-type': 'application/json; charset=utf-8'};

final _commons = {
  'query': {
    'pages': [
      for (final i in [2, 1])
        {
          'index': i,
          'title': 'File:Penne $i.jpg',
          'imageinfo': [
            {
              'thumburl': 'https://upload.test/$i.jpg',
              'descriptionurl': 'https://commons.test/$i',
              'extmetadata': {
                'Artist': {'value': '<a href="x">Alice</a>'},
                'LicenseShortName': {'value': 'CC BY-SA 4.0'},
              },
            },
          ],
        },
    ],
  },
};
final _openverse = {
  'results': [
    {
      'url': 'https://flickr.test/a.jpg',
      'title': 'Chicken penne',
      'creator': 'Bob',
      'license': 'by',
      'license_version': '2.0',
      'foreign_landing_url': 'https://flickr.test/a',
    },
  ],
};

/// Répond sans réseau : la lecture HTTP réelle ne finit pas sous l'horloge
/// simulée des tests de widgets.
class _FakeSearch implements PhotoSearch {
  @override
  String? pexelsKey;
  @override
  Duration get retryDelay => Duration.zero;
  final queries = <String>[];
  @override
  Future<List<FoundPhoto>> search(String query) async {
    queries.add(query);
    return const [
      FoundPhoto(url: 'https://a.test/1.jpg', title: 'Penne 1', page: 'p1'),
      FoundPhoto(url: 'https://a.test/2.jpg', title: 'Penne 2', page: 'p2'),
    ];
  }

  @override
  Future<Uint8List?> download(FoundPhoto photo) async => Uint8List(3);
  @override
  Future<LinkedPhoto?> findSure(String title) async => null;
  @override
  Future<void> checkPexels(String key) async {}
  @override
  Future<LinkedPhoto> fromLink(String link) async =>
      (credit: 'lien', bytes: Uint8List(4));
}

class _NoKey extends PhotoKey {
  const _NoKey();
  @override
  bool get available => true;
  @override
  Future<String?> read() async => null;
}

void main() {
  late List<http.Request> sent;
  setUp(() => sent = []);

  PhotoSearch photos({bool commons = true, bool openverse = true}) =>
      PhotoSearch(
        fetcher: Fetcher(
          client: MockClient((r) async {
            sent.add(r);
            return switch (r.url.host) {
              'commons.wikimedia.org' when commons => http.Response(
                jsonEncode(_commons),
                200,
                headers: _json,
              ),
              'api.openverse.org' when openverse => http.Response(
                jsonEncode(_openverse),
                200,
                headers: _json,
              ),
              'api.pexels.com' => http.Response(
                jsonEncode({
                  'photos': [
                    {
                      'url': 'https://pexels.test/1',
                      'alt': 'Penne',
                      'photographer': 'Chloé',
                      'src': {'large2x': 'https://pexels.test/1.jpg', 'medium': 'https://pexels.test/1s.jpg'},
                    },
                  ],
                }),
                200,
                headers: _json,
              ),
              _ => http.Response('', 429),
            };
          }),
        ),
      );

  test(
    'deux banques alternées, dans l’ordre, avec auteur et licence',
    () async {
      final found = await photos().search(' penne  poulet ');
      expect(found.map((p) => p.title), [
        'Penne 1',
        'Chicken penne',
        'Penne 2',
      ]);
      expect(
        found.first.credit,
        'Photo d\'illustration : Penne 1, Alice, CC BY-SA 4.0, '
        'https://commons.test/1',
      );
      expect(found[1].license, 'BY 2.0');
      expect(
        sent.first.url.queryParameters['gsrsearch'],
        startsWith('penne poulet '),
      );
    },
  );

  test('Commons élargit la recherche, Openverse n’est interrogé qu’une fois', () async {
    final commons = <String>[], openverse = <String>[];
    final search = PhotoSearch(
      fetcher: Fetcher(
        client: MockClient((r) async {
          final q = r.url.queryParameters;
          q.containsKey('gsrsearch') ? commons.add(q['gsrsearch']!.split(' filetype').first) : openverse.add(q['q']!);
          return http.Response('{}', 200, headers: _json);
        }),
      ),
    );
    expect(await search.search('Penne crémeuse au poulet fermier'), isEmpty);
    expect(commons, ['penne cremeuse poulet', 'penne creamy chicken', 'penne cremeuse', 'penne']);
    expect(openverse, ['penne creamy chicken']);
  });

  test('Commons occupé : nouvel essai, puis message clair', () async {
    var calls = 0;
    PhotoSearch search({required int busy}) => PhotoSearch(
      retryDelay: Duration.zero,
      fetcher: Fetcher(
        client: MockClient((r) async {
          if (r.url.host != 'commons.wikimedia.org') return http.Response('', 429);
          return http.Response(jsonEncode(calls++ < busy ? {'error': {'code': 'too-busy'}} : _commons), 200, headers: _json);
        }),
      ),
    );
    expect(await search(busy: 1).search('penne'), hasLength(2));
    calls = 0;
    await expectLater(
      search(busy: 99).search('penne'),
      throwsA(isA<FetchException>()),
    );
  });

  test('noms de plats préparés pour les banques', () {
    expect(photoWords('🔥 Gaufres ultra faciles en 10 min !!'), ['gaufres']);
    expect(englishName('Gratin de pommes de terre au fromage'), 'potato gratin cheese');
    expect(englishName('Blanquette de veau'), 'blanquette veal');
  });

  test('Commons : plats d’abord, gravures écartées', () {
    double? score(String title, List<String> cats) =>
        photoScore(query: 'gaufres', title: title, categories: cats, width: 1600, height: 1200);
    expect(score('Boutique d’un marchand de gaufres', ['Category:Images from Gallica']), isNull);
    expect(score('Fers à gaufres', ['Category:Waffle irons']), isNull);
    expect(
      score('Gaufre à la crème', ['Category:Liège waffles'])!,
      greaterThan(score('Gaufrès, Jules', ['Category:Jules Gaufrès']) ?? 0),
    );
    expect(photoScore(query: 'x', title: 'x', width: 220, height: 90), isNull);
  });

  test('Pexels : interrogé avec la clé seulement, en tête des résultats', () async {
    final search = photos()..pexelsKey = 'cle';
    final found = await search.search('penne');
    expect(found.first.source, 'Pexels');
    expect(found.first.credit, contains('Chloé'));
    final asked = sent.where((r) => r.url.host == 'api.pexels.com').single;
    expect(asked.headers['Authorization'], 'cle');
    expect(sent.where((r) => r.url.host != 'api.pexels.com').any((r) => r.headers.containsKey('Authorization')), isFalse);
    sent.clear();
    await photos().search('penne');
    expect(sent.any((r) => r.url.host == 'api.pexels.com'), isFalse);
  });

  test('photo prise depuis un lien : image, page, Google Images, refus', () async {
    final jpg = Uint8List.fromList([0xFF, 0xD8, ...List.filled(20, 0)]);
    final search = PhotoSearch(
      fetcher: Fetcher(
        client: MockClient(
          (r) async => switch (r.url.path) {
            '/plat.jpg' => http.Response.bytes(jpg, 200),
            '/recette' => http.Response('<meta property="og:image" content="/plat.jpg">', 200),
            '/vide' => http.Response('<p>rien</p>', 200),
            _ => http.Response('', 403),
          },
        ),
      ),
    );
    expect((await search.fromLink('https://site.test/plat.jpg')).bytes, jpg);
    final page = await search.fromLink(' site.test/recette ');
    expect(page.bytes, jpg);
    expect(page.credit, "Photo d'illustration : site.test, https://site.test/recette");
    final google = await search.fromLink(
      'https://www.google.com/imgres?imgurl=https%3A%2F%2Fsite.test%2Fplat.jpg&q=x',
    );
    expect(google.credit, contains('https://site.test/plat.jpg'));
    expect((await search.fromLink('data:image/jpeg;base64,${base64Encode(jpg)}')).bytes, jpg);
    for (final bad in ['https://site.test/vide', 'https://site.test/non', 'pas un lien', 'file:///etc/passwd']) {
      await expectLater(search.fromLink(bad), throwsA(isA<FetchException>()), reason: bad);
    }
  });

  test('même plat : tous les mots du titre, en français ou en anglais', () {
    for (final (title, photo) in [
      ('Gaufres ultra faciles', 'Gaufre molle Waffles'),
      ('Penne crémeuses au poulet', 'Chicken penne on a plate'),
      ('Gratin de pommes de terre', 'Potato gratin'),
      ('Gratin de pommes de terre', 'Gratin de pommes de terre'),
      ('Fondant au chocolat', 'Chocolate fondant'),
    ]) {
      expect(sameDish(title, photo), isTrue, reason: '$title / $photo');
    }
    for (final (title, photo) in [
      ('Penne au poulet', 'Penne with tomato sauce'),
      ('Tarte aux pommes', 'Tarte au citron'),
      ('Gâteau de Mamie Jeanne', 'Chocolate cake'),
      ('Fondant au chocolat', 'Chocolate bar'),
      ('Recette facile', 'Waffles'),
    ]) {
      expect(sameDish(title, photo), isFalse, reason: '$title / $photo');
    }
  });

  test('résultats réels de Commons : plats reconnus, le reste écarté', () {
    bool sure(String title, String photo, String categories) =>
        showsDish(photo, categories.split(';')) && sameDish(title, '$photo $categories');
    expect(sure('Tarte aux pommes facile', 'Tarte aux pommes 25', 'Tartes aux pommes françaises'), isTrue);
    expect(sure('Penne crémeuses au poulet', 'Chicken penne alfredo', 'Chicken Alfredo;Pasta dishes of the United States'), isTrue);
    expect(sure('Blanquette de veau', 'Blanquette de veau, Julien, Paris', 'Cuisine of France;Veal dishes of France'), isTrue);
    expect(sure('Gaufres', 'Gaufrès, Jules', 'Jules Gaufrès'), isFalse);
    expect(sure('Gaufres', 'Fers à gaufres-Musée historique', 'Waffle irons'), isFalse);
    expect(sure('Penne au poulet', 'Sedani', 'Pasta dishes of Turkey'), isFalse);
  });

  test('photo sûre à l’import : le bon plat ou rien', () async {
    final jpg = Uint8List.fromList([0xFF, 0xD8, ...List.filled(20, 0)]);
    final asked = <String>[];
    PhotoSearch search(String title, String category) => PhotoSearch(
      retryDelay: Duration.zero,
      fetcher: Fetcher(
        client: MockClient((r) async {
          asked.add(r.url.host);
          return switch (r.url.host) {
            'commons.wikimedia.org' => http.Response(
              jsonEncode({
                'query': {
                  'pages': [
                    {
                      'index': 1,
                      'title': 'File:$title.jpg',
                      'categories': [
                        {'title': 'Category:$category'},
                      ],
                      'imageinfo': [
                        {'thumburl': 'https://upload.test/1.jpg', 'descriptionurl': 'https://commons.test/1'},
                      ],
                    },
                  ],
                },
              }),
              200,
              headers: _json,
            ),
            'upload.test' => http.Response.bytes(jpg, 200),
            _ => http.Response('', 429),
          };
        }),
      ),
    );
    final found = await search('Gaufre molle', 'Waffles').findSure('Gaufres');
    expect(found?.bytes, jpg);
    expect(found?.credit, startsWith(FoundPhoto.creditPrefix));
    expect(asked, isNot(contains('api.openverse.org')), reason: 'Openverse est gardé pour la fin');
    expect(await search('Gaufres Martinez', 'Waffle vendors in France').findSure('Gaufres'), isNull);
    expect(await search('Tarte au citron', 'Tarts').findSure('Tarte aux pommes'), isNull);
    expect(await search('x', 'y').findSure('🔥🔥'), isNull);
  });

  test('dessin choisi d’après le titre, les ingrédients puis la catégorie', () {
    DishDrawing d(String title, [List<String> ing = const [], Set<String> cats = const {}]) => drawingFor(
      Recipe(title: title, ingredients: [for (final i in ing) Ingredient(name: i)], categoryIds: cats),
    );
    const expected = {
      'Gaufres liégeoises': 'waffle',
      'Tarte aux pommes': 'pie',
      'Penne crémeuses au poulet': 'spaghetti',
      'Pâte à pizza': 'pizza',
      'Pâtes sauce tomate': 'spaghetti',
      'Sauce au poivre': 'honey-pot',
      'Salade de pâtes': 'green-salad',
      'Blanquette de veau': 'pot-of-food',
      'Riz au lait de coco': 'cooked-rice',
      'Poulet au citron': 'poultry-leg',
      'Pommes de terre sautées': 'shallow-pan-of-food',
      'Chou farci': 'leafy-green',
      'Gâteau au chocolat': 'shortcake',
      'The best cookies': 'cookie',
    };
    for (final MapEntry(:key, :value) in expected.entries) {
      expect(d(key).main, value, reason: key);
    }
    expect(d('Truc de mamie', [], {'cat-drink'}).main, 'tropical-drink');
    expect(d('Truc de mamie').main, defaultDrawing);
    expect(d('Penne au poulet', ['Sel', 'Ail', 'Lait de coco', 'Blanc de poulet', 'Oignons']).sides, [
      'poultry-leg',
      'garlic',
      'coconut',
    ]);
  });

  test('chaque dessin a son fichier', () {
    for (final name in allDrawings) {
      expect(File('assets/dessins/$name.webp').existsSync(), isTrue, reason: name);
    }
  });

  test('une banque en panne : l’autre suffit ; les deux : erreur', () async {
    expect(await photos(commons: false).search('penne'), hasLength(1));
    await expectLater(
      photos(commons: false, openverse: false).search('penne'),
      throwsA(isA<FetchException>()),
    );
  });

  testWidgets('rien n’est envoyé avant la recherche, puis photo choisie', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    PickedPhoto? picked;
    final search = _FakeSearch();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => picked = await findPhotoDialog(
              context,
              recipe: Recipe(title: 'Penne au poulet'),
              search: search,
              photoKey: const _NoKey(),
            ),
            child: const Text('ouvrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    expect(search.queries, isEmpty);
    await tester.tap(find.byTooltip('Chercher'));
    await tester.pumpAndSettle();
    expect(search.queries, ['Penne au poulet']);
    expect(find.byType(Image), findsNWidgets(2));
    expect(tester.takeException(), isNull);
    await tester.tap(find.byType(Image).first);
    await tester.pumpAndSettle();
    expect(picked?.credit, contains('Penne 1'));
    expect(picked?.bytes, hasLength(3));
  });

  testWidgets('dessin choisi : une image PNG, sans mention d’auteur', (tester) async {
    PickedPhoto? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => picked = await findPhotoDialog(
              context,
              recipe: Recipe(title: 'Gaufres'),
              search: _FakeSearch(),
              photoKey: const _NoKey(),
            ),
            child: const Text('ouvrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dessin'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dessin-pizza')));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Utiliser ce dessin'));
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    await tester.pumpAndSettle();
    expect(picked?.credit, isEmpty);
    expect(picked?.bytes.sublist(1, 4), 'PNG'.codeUnits);
  });
}
