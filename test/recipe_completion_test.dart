import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mijote/domain/ingredient_parser.dart';
import 'package:mijote/domain/models.dart';
import 'package:mijote/import/ai/ai_provider.dart';
import 'package:mijote/import/ai/claude.dart';
import 'package:mijote/import/ai/recipe_completion.dart';
import 'package:mijote/import/import_service.dart';

const _url = 'https://cuisine.test/porc-caramel';
const _tips = 'https://cuisine.test/reussir-un-caramel';
const _categories = ['Plats', 'Desserts'];

Recipe _pork() => Recipe(
  title: 'Porc au caramel',
  ingredients: [
    for (final l in [
      'Poitrine de porc',
      '20 cl de lait de coco',
      'Sucre',
      'Oignon',
    ])
      parseIngredientLine(l),
  ],
  steps: [
    RecipeStep(text: 'Faire un caramel.'),
    RecipeStep(text: 'Cuire le porc.'),
  ],
);

Map<String, dynamic> _answer({
  List<String> theirs = const ['porc', 'lait de coco', 'sucre', 'oignons'],
  bool sameDish = true,
  String url = _url,
}) => {
  'categories': ['Plats', 'Inconnue'],
  'mainIngredients': ['Porc', 'Crevette'],
  'sources': [
    {
      'title': 'Porc caramel',
      'url': url,
      'ingredients': theirs,
      'sameDish': sameDish,
    },
  ],
  'servings': 4,
  'prepMinutes': 15,
  'cookMinutes': 45,
  'difficulty': 2,
  'quantities': [
    {'ingredient': 1, 'line': '800 g de porc'},
    {'ingredient': 2, 'line': '1 l de lait de coco'},
    {'ingredient': 4, 'line': '2 carottes'},
    {'ingredient': 9, 'line': '3 oignons'},
  ],
  'steps': ['Étape inventée.'],
  'stepDetails': [
    {'step': 1, 'detail': 'Jusqu’à une couleur ambrée.', 'url': _tips},
    {'step': 2, 'detail': 'À 300 °C.', 'url': 'https://invente.test'},
  ],
  'differences': ['Les autres recettes ajoutent du nuoc-mâm.'],
};

RecipeCompletion _apply(Recipe r, Map<String, dynamic> j) =>
    applyCompletion(r, j, seenUrls: {_url, _tips}, categories: _categories);

void main() {
  test('recette similaire : complète sans remplacer la source', () {
    final r = _pork();
    final out = _apply(r, _answer());
    expect(out.categories, ['Plats']);
    expect(out.mainIngredients, ['Porc']);
    expect(
      (r.servings, r.prepMinutes, r.cookMinutes, r.difficulty),
      (4, 15, 45, 2),
    );
    // Quantité absente : remplie et marquée. Quantité donnée : intacte.
    expect(ingredientToText(r.ingredients[0]), contains('estimé'));
    expect(
      (r.ingredients[0].quantity, r.ingredients[0].uncertain),
      (800, true),
    );
    expect(
      (r.ingredients[1].quantity, r.ingredients[1].uncertain),
      (20, false),
    );
    // Autre aliment que celui de la ligne : ignoré.
    expect(r.ingredients[3].quantity, isNull);
    expect(r.steps, hasLength(2));
    expect(
      r.steps[0].text,
      'Faire un caramel. Précision : Jusqu’à une couleur ambrée.',
    );
    // Adresse absente des résultats de recherche : ignorée.
    expect(r.steps[1].text, 'Cuire le porc.');
    expect(
      out.notes.join('\n'),
      allOf(contains(_url), contains(_tips), contains('Estimé par Claude')),
    );
    expect(out.warnings, contains(contains('nuoc-mâm')));
  });

  test('plat différent : aucune quantité, mais une étape précisée', () {
    for (final j in [
      _answer(theirs: ['bœuf', 'carottes', 'oignon']),
      _answer(sameDish: false),
      _answer(url: 'https://invente.test'),
    ]) {
      final r = _pork();
      final out = _apply(r, j);
      expect(r.ingredients[0].quantity, isNull);
      expect(out.notes.join('\n'), isNot(contains('Recette comparée')));
      expect(out.warnings, isNot(contains(contains('nuoc-mâm'))));
      expect(r.steps[0].text, contains('Précision'));
    }
  });

  test('valeurs de la vidéo gardées, valeurs absurdes refusées', () {
    final r = _pork()
      ..servings = 2
      ..totalMinutes = 30;
    _apply(r, {..._answer(), 'difficulty': 9});
    expect((r.servings, r.totalMinutes), (2, 30));
    expect((r.prepMinutes, r.cookMinutes, r.difficulty), (null, null, null));
  });

  test('étapes absentes : reprises seulement d’une recette similaire', () {
    final r = _pork()..steps = [];
    _apply(r, _answer(sameDish: false));
    expect(r.steps, isEmpty);
    _apply(r, _answer());
    expect(r.steps.single.uncertain, isTrue);
  });

  group('appel', () {
    late Map<String, String> store;
    late List<Map<String, dynamic>> sent;

    Map<String, Object?> reply(String stop, List<Object?> content) => {
      'content': content,
      'stop_reason': stop,
      'usage': {
        'input_tokens': 20000,
        'output_tokens': 1000,
        'server_tool_use': {'web_search_requests': 1},
      },
    };
    final search = {
      'type': 'web_search_tool_result',
      'tool_use_id': 's1',
      'content': [
        {'type': 'web_search_result', 'url': _url, 'title': 'Porc caramel'},
        {'type': 'web_search_result', 'url': _tips, 'title': 'Caramel'},
      ],
    };
    Map<String, Object?> text(Object v) => {
      'type': 'text',
      'text': jsonEncode(v),
    };

    ClaudeClient client(List<(int, Object?)> replies) => ClaudeClient(
      apiKey: 'cle',
      budget: ClaudeBudget(
        read: (k) async => store[k],
        write: (k, v) async => store[k] = v,
        now: () => DateTime(2026, 12, 24),
      ),
      client: MockClient((r) async {
        sent.add(jsonDecode(r.body) as Map<String, dynamic>);
        final (status, body) = replies[sent.length - 1];
        return http.Response(
          jsonEncode(body),
          status,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    setUp(() {
      store = {};
      sent = [];
    });

    test('recherche limitée, pause reprise, recherches comptées', () async {
      final c = client([
        (200, reply('pause_turn', [search])),
        (200, reply('end_turn', [text(_answer())])),
      ]);
      final r = _pork();
      final out = await c.completeRecipe(r, _categories);
      expect(sent.first['tools'], [containsPair('max_uses', 2)]);
      expect((sent.last['messages'] as List).last, {
        'role': 'assistant',
        'content': [search],
      });
      // L'adresse vue avant la pause reste valable après.
      expect(out.notes.join(), contains(_url));
      // 2 × (20 000 × 0,10 + 1 000 × 0,50 + une recherche à 10 000).
      expect(store['claude.usage.2026-12'], '25000');
      expect(c.lastCost, 0.025);
    });

    test('budget insuffisant : aucune recherche lancée', () async {
      store['claude.limit'] = '0.01';
      await expectLater(
        client([]).completeRecipe(_pork(), _categories),
        throwsA(isA<AiException>()),
      );
      expect(sent, isEmpty);
    });

    test('import : comparaison en panne, la fiche reste', () async {
      final d =
          await ImportService(
            comparer: client([(500, {})]),
            categories: _categories,
          ).importText(
            'Soupe\nIngrédients :\n- 500 g de carottes\n- 1 oignon\n'
            'Préparation :\n1. Cuire 20 min.',
            sourceUrl: 'https://www.tiktok.com/@a/video/1',
          );
      expect(d.recipe.ingredients, hasLength(2));
      expect(d.warnings, contains(contains('pas été comparée')));
      expect(store['claude.usage.2026-12'], '0');
    });

    test('import : catégorie et ingrédients principaux proposés', () async {
      final d =
          await ImportService(
            comparer: client([
              (200, reply('end_turn', [search, text(_answer())])),
            ]),
            categories: _categories,
          ).importText(
            'Porc au caramel\nIngrédients :\n- 500 g de porc\n- 20 cl de lait de '
            'coco\n- 1 oignon\nPréparation :\n1. Cuire le porc.',
            sourceUrl: 'https://www.tiktok.com/@a/video/1',
          );
      expect(d.categories, ['Plats']);
      expect(d.mainIngredients, ['Porc']);
      expect(d.recipe.servings, 4);
      expect(d.recipe.notes, contains(_url));
      expect(d.recipe.ingredients.first.quantity, 500);
    });
  });
}
