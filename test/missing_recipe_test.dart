import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mijote/app/providers.dart';
import 'package:mijote/app/services.dart';
import 'package:mijote/core/theme/app_theme.dart';
import 'package:mijote/domain/ingredient_parser.dart';
import 'package:mijote/domain/models.dart';
import 'package:mijote/domain/recipe_text_parser.dart';
import 'package:mijote/features/import/missing_recipe.dart';
import 'package:mijote/import/ai/ai_provider.dart';
import 'package:mijote/import/ai/claude.dart';
import 'package:mijote/import/ai/recipe_completion.dart';
import 'package:mijote/import/fetcher.dart';
import 'package:mijote/import/import_service.dart';
import 'package:mijote/import/media/ytdlp.dart';

const _reel = 'https://www.instagram.com/reel/abc/';
const _caption =
    'Les gaufres en 2 temps 🧇\n\n📊 les macros par gaufre :\n✨120 kcal\n✨7 g de protéines\n'
    '✨ 14 g de glucides\n✨ 4 g de lipides\n\nElles sont parfaites pour un petit-déjeuner ou un goûter !';

const _a = 'https://www.cuisine-a.test/gaufres';
const _b = 'https://cuisine-b.test/gaufres-legeres/';
const _pageA = 'Gaufres légères. Ingrédients : 200 g de farine, 2 œufs, 25 cl de lait, ½ sachet de levure. Cuire 5 min.';
const _pageB = 'Gaufres : 180 g de farine, 3 oeufs, 30 cl de lait, levure.';
const _linesA = ['200 g de farine', '2 œufs', '25 cl de lait', '1/2 sachet de levure'];

Map<String, dynamic> _found({
  Object? dish = 'Gaufres légères',
  List<String> a = _linesA,
  List<String> b = const ['180 g de farine', '3 oeufs', '30 cl de lait', 'levure'],
  String titleA = 'Gaufres légères',
  bool sameDish = true,
  bool sameAuthor = false,
}) => {
  'dish': dish,
  'sources': [
    {'title': titleA, 'url': _a, 'ingredients': a, 'sameDish': sameDish, 'sameAuthor': sameAuthor},
    {'title': 'Gaufres', 'url': _b, 'ingredients': b, 'sameDish': true, 'sameAuthor': false},
  ],
  'steps': ['Mélanger.', 'Cuire 5 min.', 'Laisser reposer 45 min.'],
  'servings': 8,
  'prepMinutes': 10,
  'cookMinutes': 5,
  'difficulty': 1,
  'categories': ['Desserts', 'Inconnue'],
  'mainIngredients': ['Farine', 'Banane'],
};

RecipeCompletion _apply(Recipe r, Map<String, dynamic> j, {Map<String, String>? pages, String? userDish}) => applyFoundRecipe(
  r,
  j,
  seenUrls: {_a, _b},
  pages: pages ?? {'https://cuisine-a.test/gaufres/#recette': _pageA, _b: _pageB},
  categories: const ['Desserts', 'Plats'],
  publication: '${userDish ?? ''} $_caption',
  userDish: userDish,
);

Map<String, Object?> _fetched(String url, String text) => {
  'type': 'web_fetch_tool_result',
  'tool_use_id': 'f',
  'content': {
    'type': 'web_fetch_result',
    'url': url,
    'content': {
      'type': 'document',
      'source': {'type': 'text', 'media_type': 'text/plain', 'data': text},
    },
  },
};

void main() {
  test('valeurs nutritionnelles : ni ingrédients, ni étapes déduites', () {
    final p = parseRecipeText(_caption);
    expect(p.ingredients, isEmpty);
    expect(p.steps, isEmpty);
    for (final line in ['30 g de protéines en poudre', '20 g de fibres de blé', '100 g de sucre']) {
      expect(parseRecipeText('Ingrédients\n$line').ingredients, hasLength(1), reason: line);
    }
    for (final line in ['Protéines : 7 g', '120 kcal par gaufre', 'Calories 250', '4,5 g lipides']) {
      expect(parseRecipeText('Ingrédients\n$line').ingredients, isEmpty, reason: line);
    }
  });

  group('recette d’un autre site', () {
    test('confirmée par une seconde page : reprise, marquée et citée', () {
      final r = Recipe(title: 'Les gaufres en 2 temps');
      final out = _apply(r, _found());
      expect(r.title, 'Les gaufres en 2 temps');
      expect(r.ingredients.map((i) => i.name), hasLength(4));
      expect(r.ingredients.every((i) => i.uncertain) && r.steps.every((s) => s.uncertain), isTrue);
      expect((r.servings, r.prepMinutes, r.cookMinutes, r.difficulty), (8, 10, 5, 1));
      expect(out.categories, ['Desserts']);
      expect(out.mainIngredients, ['Farine']);
      expect(out.warnings.join('\n'), allOf(contains('jugée similaire'), contains('cuisine-a.test'), contains('Étape 3')));
      expect(out.notes, [contains('reprise de : Gaufres légères – $_a'), contains(_b)]);
    });

    test('pas assez sûre : fiche intacte, pages proposées', () {
      for (final (why, j, pages) in [
        ('ingrédients différents', _found(b: ['200 g de chocolat', '3 poires']), null),
        ('page jamais ouverte', _found(), {_b: _pageB}),
        ('ingrédients absents de la page', _found(a: ['300 g de sarrasin', '5 bananes', '1 kg de noix']), null),
      ]) {
        final r = Recipe(title: 'Gaufres');
        final out = _apply(r, j, pages: pages);
        expect(r.ingredients, isEmpty, reason: why);
        expect(r.steps, isEmpty, reason: why);
        expect(out.candidates, isNotEmpty, reason: why);
        expect(out.warnings.single, contains('assez sûre'), reason: why);
      }
    });

    test('autre plat, ou ingrédient connu contredit : jamais reprise', () {
      for (final j in [_found(sameDish: false), _found(titleA: 'Pancakes légers')]) {
        final r = Recipe(title: 'Gaufres');
        final out = _apply(r, j);
        expect(r.ingredients, isEmpty);
        expect(out.candidates.map((c) => c.url), [_b]);
      }
      final r = Recipe(title: 'Gaufres', ingredients: [parseIngredientLine('1 banane')]);
      _apply(r, _found());
      expect(r.ingredients.single.name.toLowerCase(), 'banane');
    });

    test('même auteur : le nom doit figurer sur la page', () {
      final alone = _found(b: const [], sameAuthor: true);
      final r = Recipe(title: 'Gaufres', sourceAuthor: 'CaroNola');
      _apply(r, alone);
      expect(r.ingredients, isEmpty);
      final out = _apply(r, alone, pages: {_a: 'Par Caro Nola. $_pageA'});
      expect(r.ingredients, hasLength(4));
      expect(out.warnings.first, contains('même auteur'));
    });

    test('plat inconnu : rien n’est deviné ; le nom donné par l’utilisateur suffit', () {
      for (final dish in [null, '', 'Tarte aux pommes']) {
        final r = Recipe(title: '');
        expect(_apply(r, _found(dish: dish)).dishUnknown, isTrue);
        expect((r.title, r.ingredients.length), ('', 0));
      }
      final r = Recipe(title: '');
      expect(_apply(r, _found(dish: null), userDish: 'mini gaufres').dishUnknown, isFalse);
      expect((r.title, r.ingredients.length), ('Mini gaufres', 4));
    });
  });

  group('import', () {
    late List<Map<String, dynamic>> sent;
    late Map<String, String> store;

    ClaudeClient claude(List<List<Object?>> replies) => ClaudeClient(
      apiKey: 'cle',
      budget: ClaudeBudget(read: (k) async => store[k], write: (k, v) async => store[k] = v),
      client: MockClient((r) async {
        sent.add(jsonDecode(r.body) as Map<String, dynamic>);
        final content = replies[sent.length - 1];
        return http.Response(
          jsonEncode({
            'content': [
              for (final c in content)
                if (c is Map && c.containsKey('type')) c else {'type': 'text', 'text': jsonEncode(c)},
            ],
            'stop_reason': 'end_turn',
            'usage': {'input_tokens': 1000, 'output_tokens': 100},
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    /// Instagram répond sans légende ; tout autre site est refusé, comme dans
    /// un navigateur.
    final offline = Fetcher(client: MockClient((r) async {
      if (r.url.host.contains('instagram')) return http.Response('<title>Instagram</title>', 200);
      throw http.ClientException('CORS');
    }));
    const nothing = {'title': null, 'servings': null, 'prepMinutes': null, 'cookMinutes': null, 'ingredients': [], 'steps': []};
    final search = {
      'type': 'web_search_tool_result',
      'content': [
        {'type': 'web_search_result', 'url': _a},
        {'type': 'web_search_result', 'url': _b},
      ],
    };

    setUp(() {
      sent = [];
      store = {};
    });

    test('Instagram : légende lue par yt-dlp, recette cherchée ailleurs', () async {
      final c = claude([
        [nothing],
        [search, _fetched(_a, _pageA), _fetched(_b, _pageB), _found()],
      ]);
      final d = await ImportService(
        fetcher: offline,
        claude: c,
        comparer: c,
        categories: const ['Desserts'],
        readPost: (url) async => {'description': _caption, 'uploader': 'CaroNola', 'title': 'Video by caro'},
      ).importUrl(_reel);
      expect(d.recipe.title, 'Les gaufres en 2 temps');
      expect(d.recipe.sourceAuthor, 'CaroNola');
      expect(d.recipe.ingredients, hasLength(4));
      expect(d.recipe.notes, contains(_a));
      expect(d.errorMessage, isNull);
      expect(d.categories, ['Desserts']);
      expect(sent.last['tools'], [containsPair('name', 'web_search'), containsPair('name', 'web_fetch')]);
      expect(jsonEncode(sent.last['messages']), contains('120 kcal'));
    });

    test('Instagram illisible : aucun appel, le plat est demandé', () async {
      final c = claude([]);
      final d = await ImportService(fetcher: offline, claude: c, comparer: c).importUrl(_reel);
      expect(sent, isEmpty);
      expect((d.isEmpty, d.dishUnknown, d.recipe.title), (true, true, ''));
      expect(d.recipe.sourceUrl, _reel);
    });

    test('nom donné ensuite : fiche remplie, anciens messages effacés', () async {
      final c = claude([
        [search, _fetched(_a, _pageA), _fetched(_b, _pageB), _found(dish: null)],
      ]);
      final service = ImportService(fetcher: offline, claude: c, comparer: c);
      final d = await service.importUrl(_reel);
      await service.findByName(d, 'gaufres');
      expect(d.recipe.title, 'Gaufres');
      expect(d.recipe.ingredients, hasLength(4));
      expect(d.recipe.sourceUrl, _reel);
      expect(d.warnings.join(), isNot(contains('Claude n\'a pas été appelé')));
      expect(d.status, ExtractionStatus.partial);
    });

    test('page choisie : lue par Claude si le navigateur ne peut pas', () async {
      final c = claude([
        [_fetched(_a, 'Gaufres\nIngrédients\n200 g de farine\n2 œufs\nPréparation\n1. Mélanger longuement.'), {'ok': true}],
        [nothing],
      ]);
      final service = ImportService(fetcher: offline, claude: c, comparer: c, pageReader: c);
      final d = await service.importUrl(_reel);
      await service.usePage(d, (title: 'Gaufres', url: _a));
      expect(d.recipe.ingredients, hasLength(2));
      expect(d.recipe.ingredients.every((i) => i.uncertain), isTrue);
      expect(d.recipe.sourceUrl, _reel);
      expect(d.recipe.notes, contains(_a));
    });

    test('site de cuisine sur téléphone : ouvert par Claude ; sans lui, refus expliqué', () async {
      final c = claude([
        [_fetched(_a, 'Gaufres\nIngrédients\n200 g de farine\n2 œufs\nPréparation\n1. Mélanger longuement.'), {'ok': true}],
        [
          {
            ...nothing,
            'title': 'Gaufres',
            'ingredients': [
              {'line': '200 g de farine', 'uncertain': false},
              {'line': '2 œufs', 'uncertain': false},
            ],
            'steps': [
              {'text': 'Mélanger longuement.', 'uncertain': false},
            ],
          },
        ],
      ]);
      final d = await ImportService(fetcher: offline, claude: c, pageReader: c).importUrl(_a);
      expect((sent.first['tools'] as List).single, allOf(containsPair('name', 'web_fetch'), containsPair('max_uses', 1)));
      expect((d.recipe.title, d.recipe.ingredients.length, d.recipe.steps.length), ('Gaufres', 2, 1));
      final without = await ImportService(fetcher: offline).importUrl(_a);
      expect(without.isEmpty, isTrue);
      expect(without.errorMessage, isNotNull);
    });

    test('page refusée à Claude : message clair, pas de fiche inventée', () async {
      final c = claude([
        [
          {
            'type': 'web_fetch_tool_result',
            'content': {'type': 'web_fetch_tool_result_error', 'error_code': 'url_not_allowed'},
          },
          {'ok': false},
        ],
      ]);
      final d = await ImportService(fetcher: offline, claude: c, pageReader: c).importUrl(_a);
      expect(d.isEmpty, isTrue);
      expect(d.errorMessage, contains('ne se laisse pas lire'));
    });

    test('captures : envoyées en image, lues, sans fausser le budget', () async {
      final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, ...List.filled(3000000, 1)]);
      store['claude.limit'] = '0.05';
      final c = claude([
        [
          {'text': 'Gaufres\nIngrédients\n200 g de farine\n2 œufs\nPréparation\n1. Mélanger longuement.'},
        ],
        [nothing],
      ]);
      final d = await ImportService(claude: c).importImages([png, png], sourceUrl: _reel);
      final blocks = (sent.first['messages'] as List).single['content'] as List;
      expect(blocks.map((b) => (b as Map)['type']), ['image', 'image', 'text']);
      expect(blocks.first['source'], containsPair('media_type', 'image/png'));
      // Une liste explicite d'ingrédients n'est pas effacée par une réponse vide.
      expect((d.recipe.title, d.recipe.ingredients.length, d.recipe.sourceUrl), ('Gaufres', 2, _reel));
    });

    test('captures refusées avant l’envoi : format, nombre, aucun texte', () async {
      final heic = Uint8List.fromList([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70]);
      final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0]);
      await expectLater(claude([]).readImages([heic]), throwsA(isA<AiException>()));
      await expectLater(claude([]).readImages(List.filled(7, jpeg)), throwsA(isA<AiException>()));
      expect(sent, isEmpty);
      final empty = ImportService(
        claude: claude([
          [
            {'text': ''},
          ],
        ]),
      );
      await expectLater(empty.importImages([jpeg]), throwsA(isA<AiException>()));
      await expectLater(ImportService().importImages([jpeg]), throwsA(isA<AiException>()));
    });
  });

  test('yt-dlp : description d’une publication, ou son message d’erreur', () async {
    final dir = await Directory.systemTemp.createTemp('ytdlp-test-');
    addTearDown(() => dir.delete(recursive: true));
    final y = YtDlpManager(dir);
    await y.binary.writeAsString(
      '#!/bin/sh\ncase "\$*" in\n*prive*) echo "ERROR: [Instagram] login required" >&2; exit 1;;\n'
      '*) echo \'{"description": "Gaufres \\u00e0 la farine"}\';;\nesac\n',
    );
    await Process.run('chmod', ['755', y.binary.path]);
    expect((await y.describe(_reel))['description'], 'Gaufres à la farine');
    await expectLater(
      y.describe('https://www.instagram.com/reel/prive/'),
      throwsA(isA<YtDlpException>().having((e) => e.message, 'message', '[Instagram] login required')),
    );
  }, skip: !Platform.isLinux && !Platform.isMacOS);

  testWidgets('écran « il manque la recette » : choix, nom du plat, pages proches', (tester) async {
    tester.view.physicalSize = const Size(390, 1900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final calls = <String>[];
    final draft = ImportDraft(Recipe(sourceUrl: _reel, sourcePlatform: SourcePlatform.instagram))
      ..dishUnknown = true
      ..candidates = [(title: 'Gaufres légères', url: _a)];
    Future<void> show({required bool claude}) async {
      await tester.pumpWidget(ProviderScope(
        key: ValueKey(claude),
        overrides: [
          servicesProvider.overrideWithValue(_Services()),
          settingsProvider.overrideWith((ref) => Stream.value({'claude.enabled': claude ? '1' : '0'})),
        ],
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: MissingRecipe(
              draft: draft,
              onImages: () => calls.add('images'),
              onText: () => calls.add('texte'),
              onDish: (d) => calls.add('plat $d'),
              onPage: (p) => calls.add('page ${p.url}'),
              onManual: () => calls.add('main'),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    await show(claude: true);
    expect(tester.takeException(), isNull);
    expect(find.text('Quel est ce plat ?'), findsOneWidget);
    expect(find.text('Laisser mon ordinateur essayer'), findsNothing);
    for (final label in ['Gaufres légères', 'Ajouter des captures d\'écran', 'Coller le texte', 'Compléter à la main']) {
      await tester.tap(find.text(label));
    }
    await tester.enterText(find.byType(TextField), ' gaufres ');
    await tester.pump();
    await tester.tap(find.text('Chercher la recette'));
    expect(calls, ['page $_a', 'images', 'texte', 'main', 'plat gaufres']);

    await show(claude: false);
    expect(find.text('Activez Claude sur cet appareil'), findsOneWidget);
    expect(find.text('Chercher la recette'), findsNothing);
    expect(find.text('Coller le texte'), findsOneWidget);
  });
}

class _Services implements AppServices {
  @override
  final ytdlp = YtDlpManager(Directory('/inexistant'));
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
