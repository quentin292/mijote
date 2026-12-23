import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mijote/domain/ingredient_parser.dart';
import 'package:mijote/domain/models.dart';
import 'package:mijote/domain/thermomix.dart';
import 'package:mijote/import/ai/ai_provider.dart';
import 'package:mijote/import/ai/claude.dart';
import 'package:mijote/import/fetcher.dart';
import 'package:mijote/import/import_service.dart';

const _key = 'cle-de-test';
const _json = {'content-type': 'application/json; charset=utf-8'};

http.Response _reply(
  Object content, {
  String stop = 'end_turn',
  int input = 1000,
  int output = 200,
}) => http.Response(
  jsonEncode({
    'content': [
      {'type': 'thinking', 'thinking': '', 'signature': 'x'},
      {'type': 'text', 'text': jsonEncode(content)},
    ],
    'stop_reason': stop,
    'usage': {'input_tokens': input, 'output_tokens': output},
  }),
  200,
  headers: _json,
);

const _recipe = {
  'title': 'Soupe',
  'servings': null,
  'prepMinutes': null,
  'cookMinutes': null,
  'ingredients': [
    {'line': '500 g de carottes', 'uncertain': false},
    {'line': '1 oignon', 'uncertain': false},
  ],
  'steps': [
    {'text': 'Cuire 20 min.', 'uncertain': false},
  ],
};

void main() {
  late Map<String, String> store;
  late List<http.Request> sent;
  final now = DateTime(2026, 12, 23);
  final month = ClaudeBudget.usageKey(now);

  ClaudeClient client(FutureOr<http.Response> Function() reply) => ClaudeClient(
    apiKey: _key,
    budget: ClaudeBudget(
      read: (k) async => store[k],
      write: (k, v) async => store[k] = v,
      now: () => now,
    ),
    client: MockClient((r) async {
      sent.add(r);
      return reply();
    }),
  );

  setUp(() {
    store = {};
    sent = [];
  });

  test('requête : modèle, format JSON, aucun réglage refusé', () async {
    await client(() => _reply(_recipe)).complete('consigne', 'texte');
    final r = sent.single;
    final body = jsonDecode(r.body) as Map<String, dynamic>;
    expect(r.url.host, 'api.anthropic.com');
    expect(r.headers['x-api-key'], _key);
    expect(body['model'], 'claude-haiku-5-5');
    expect(body['output_config']['format']['type'], 'json_schema');
    expect(
      body.keys,
      isNot(anyOf(contains('temperature'), contains('fallbacks'))),
    );
    expect(r.body, isNot(contains(_key)));
  });

  test('budget : la dépense réelle remplace la réservation', () async {
    final c = client(() => _reply({'ok': true}));
    await c.test();
    // 1000 × 0,10 + 200 × 0,50 = 200 millionièmes.
    expect(store[month], '200');
    expect(c.lastCost, closeTo(0.0002, 1e-9));
  });

  test('budget atteint : rien n’est envoyé', () async {
    store = {'claude.limit': '1', month: '999990'};
    await expectLater(
      client(() => _reply({'ok': true})).test(),
      throwsA(
        isA<AiException>().having(
          (e) => e.message,
          'message',
          contains('Budget Claude du mois atteint'),
        ),
      ),
    );
    expect(sent, isEmpty);
    expect(store[month], '999990');
  });

  test('budget : jamais plus de 5 €, même réglage falsifié', () {
    expect(ClaudeBudget.limitFrom('50'), 5);
    expect(ClaudeBudget.limitFrom('-1'), 0);
    expect(ClaudeBudget.inputPriceFrom('0'), claudeDefaultInputPrice);
  });

  test('budget : deux appels simultanés ne passent pas ensemble', () async {
    final b = ClaudeBudget(
      read: (k) async => store[k],
      write: (k, v) async => store[k] = v,
      now: () => now,
    );
    store['claude.limit'] = '1';
    final results = await Future.wait([
      for (var i = 0; i < 2; i++)
        b.reserve(600000).then((_) => true, onError: (_) => false),
    ]);
    expect(results, [true, false]);
    expect(store[month], '600000');
  });

  test('budget : le mois suivant repart de zéro', () {
    expect(ClaudeBudget.usageKey(DateTime(2027)), isNot(month));
  });

  test('réponse perdue : le coût maximal reste compté', () async {
    final c = client(() => throw http.ClientException('coupure $_key'));
    await expectLater(
      c.test(),
      throwsA(
        isA<AiException>().having(
          (e) => e.message,
          'message',
          isNot(contains(_key)),
        ),
      ),
    );
    expect(int.parse(store[month]!), greaterThan(0));
  });

  test('erreurs de l’API : non comptées, expliquées, sans la clé', () async {
    for (final (status, details, expected) in [
      (401, null, 'Clé API'),
      (400, null, 'Console'),
      (429, null, 'Réessayez'),
      (429, 'enforced_spend_limit_reached', 'Plafond mensuel'),
      (529, null, 'indisponible'),
    ]) {
      final c = client(
        () => http.Response(
          jsonEncode({
            'error': {
              'message': 'détail $_key',
              if (details != null) 'details': {'error_code': details},
            },
          }),
          status,
          headers: _json,
        ),
      );
      await expectLater(
        c.test(),
        throwsA(
          isA<AiException>().having(
            (e) => e.message,
            'message',
            allOf(contains(expected), isNot(contains(_key))),
          ),
        ),
      );
      expect(store[month], '0');
    }
  });

  test('refus et réponse coupée : comptés mais jamais utilisés', () async {
    for (final stop in ['refusal', 'max_tokens']) {
      store = {};
      await expectLater(
        client(() => _reply({'ok': true}, stop: stop)).test(),
        throwsA(isA<AiException>()),
      );
      expect(store[month], '200');
    }
  });

  group('import', () {
    const complete =
        'Soupe\nIngrédients :\n- 500 g de carottes\n- 1 oignon\n'
        'Préparation :\n1. Cuire 20 min.';

    test('Instagram et TikTok : Claude relit à chaque import', () async {
      final s = ImportService(claude: client(() => _reply(_recipe)));
      final d = await s.importText(
        complete,
        sourceUrl: 'https://www.tiktok.com/@a/video/1',
      );
      expect(sent, hasLength(1));
      expect(d.usedAi, isTrue);
    });

    test('autre lien : seulement à la demande', () async {
      final s = ImportService(claude: client(() => _reply(_recipe)));
      final d = await s.importText(
        'Des carottes 500 g, 1 oignon, 20 min.',
        sourceUrl: 'https://exemple.fr/soupe',
      );
      expect(sent, isEmpty);
      await s.askClaude(d);
      expect(sent, hasLength(1));
      expect(d.recipe.ingredients, hasLength(2));
    });

    test('Claude en panne : l’analyse locale est conservée', () async {
      final s = ImportService(claude: client(() => http.Response('', 500)));
      final d = await s.importText(
        complete,
        sourceUrl: 'https://www.instagram.com/p/abc/',
      );
      expect(d.recipe.ingredients, hasLength(2));
      expect(d.usedAi, isFalse);
      expect(d.warnings, contains(contains('Claude')));
    });

    test('autre IA : appelée seulement si le local ne suffit pas', () async {
      final ai = client(() => _reply(_recipe));
      final s = ImportService(ai: ai);
      await s.importText(complete);
      expect(sent, isEmpty);
      await s.importText('Une soupe avec 500 g de carottes et 1 oignon.');
      expect(sent, hasLength(1));
    });

    test('site de recettes : page lue, Claude jamais appelé seul', () async {
      final s = ImportService(
        fetcher: Fetcher(
          client: MockClient(
            (_) async => http.Response(
              '<html><title>Soupe</title><body><p>Une bonne soupe.</p>',
              200,
              headers: {'content-type': 'text/html'},
            ),
          ),
        ),
        claude: client(() => _reply(_recipe)),
      );
      final d = await s.importUrl('https://exemple.fr/soupe');
      expect(sent, isEmpty);
      expect(d.status, isNot(ExtractionStatus.complete));
    });

    test('quantité ou ingrédient absents du texte : à vérifier', () async {
      final p = await structureWithAi(
        client(
          () => _reply({
            ..._recipe,
            'ingredients': [
              {'line': '800 g de carottes', 'uncertain': false},
              {'line': '1 safran', 'uncertain': false},
              {'line': '1 oignon', 'uncertain': false},
            ],
          }),
        ),
        '500 g de carottes, 1 oignon. Cuire 20 min.',
      );
      expect(p.ingredients.map((i) => i.uncertain), [true, true, false]);
      expect(p.steps.single.uncertain, isFalse);
    });
  });

  test('ingrédients : formules parlées retirées, produits conservés', () {
    String simple(String line) {
      final i = parseIngredientLine(line);
      simplifyIngredient(i);
      return formatIngredient(i);
    }

    expect({
      for (final l in [
        'Beau filet de poulet',
        '2 beaux filets de poulet',
        'Un petit peu de persil',
        "Filet d'huile d'olive",
        "1 filet d'huile d'olive",
        "Un peu d'ail en poudre",
        '200 g de petits pois',
        'Filet de poulet',
        'Bouillon de volaille',
      ])
        simple(l),
    }, {
      'Filet de poulet',
      '2 filets de poulet',
      'Persil',
      "Huile d'olive",
      'Ail en poudre',
      '200 g de petits pois',
      'Bouillon de volaille',
    });
  });

  group('questions', () {
    final soup = Recipe(
      title: 'Soupe de carottes',
      notes: 'SECRET',
      personalComment: 'SECRET',
      imageFile: 'SECRET.jpg',
      sourceUrl: 'https://SECRET.fr',
      ingredients: [parseIngredientLine('500 g de carottes')],
      steps: [RecipeStep(text: 'Laisser mijoter 20 min.')],
    );

    test('notes, commentaire, photo et lien ne sont pas envoyés', () async {
      await client(
        () => _reply({'found': false, 'answer': '', 'quotes': <String>[]}),
      ).answer('Combien ?', [soup]);
      expect(sent.single.body, isNot(contains('SECRET')));
      expect(sent.single.body, contains('mijoter'));
    });

    test('sans extrait retrouvé, la réponse est écartée', () {
      final source = recipesAsText([soup]);
      ClaudeAnswer check(String answer, List<String> quotes) => checkAnswer({
        'found': true,
        'answer': answer,
        'quotes': quotes,
      }, source);
      expect(check('20 min.', ['mijoter 20 min']).text, '20 min.');
      expect(check('20 min.', ['mijoter 20 min']).unverified, isFalse);
      expect(check('20 min.', ['four à 180']).text, isNull);
      expect(check('20 min.', []).text, isNull);
      expect(check('40 min.', ['mijoter 20 min']).unverified, isTrue);
    });

    test('bibliothèque : trois recettes au plus, choisies ici', () {
      final all = [
        for (var i = 0; i < 6; i++)
          Recipe(
            title: 'Gratin $i',
            ingredients: [parseIngredientLine('2 carottes')],
          ),
        soup,
        Recipe(title: 'Tarte aux pommes'),
      ];
      final picked = pickRecipesForQuestion(
        'Combien de carottes dans la soupe ?',
        all,
      );
      expect(picked, hasLength(3));
      expect(picked.first, soup);
      expect(pickRecipesForQuestion('Une idée de sushi ?', all), isEmpty);
    });
  });

  group('Thermomix', () {
    ThermomixStep step() => convertToThermomix(
      Recipe(steps: [RecipeStep(text: 'Réchauffer 20 min à 90 °C.')]),
    ).single;

    test('ne complète que le vide, étiqueté « suggestion IA »', () {
      final s = step();
      final ok = applyThermomixSuggestion(s, {
        'convertible': true,
        'duration': '45 min',
        'temperature': '60 °C',
        'speed': '1',
        'reverse': false,
      });
      expect(ok, isTrue);
      expect(s.settingsLine, '20 min / 90 °C / vitesse 1 (suggestion IA)');
      expect(s.text, 'Réchauffer 20 min à 90 °C.');
      expect(s.toRecipeStep().uncertain, isTrue);
    });

    test('réglage impossible ou étape non convertible : rien ne change', () {
      for (final j in [
        {'convertible': true, 'speed': '15', 'reverse': false},
        {'convertible': true, 'speed': 'vite', 'reverse': false},
        {'convertible': false, 'speed': '1', 'reverse': false},
      ]) {
        final s = step();
        expect(applyThermomixSuggestion(s, j), isFalse);
        expect(s.speed, isNull);
      }
    });
  });
}
