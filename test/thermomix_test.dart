import 'package:flutter_test/flutter_test.dart';
import 'package:mijote/domain/ingredient_parser.dart';
import 'package:mijote/domain/models.dart';
import 'package:mijote/domain/thermomix.dart';

List<ThermomixStep> _convert(
  String step, [
  List<String> ingredients = const [],
]) => convertToThermomix(
  Recipe(
    title: 'Test',
    ingredients: ingredients.map(parseIngredientLine).toList(),
    steps: [RecipeStep(text: step)],
  ),
);

ThermomixStep _one(String step, [List<String> ingredients = const []]) =>
    _convert(step, ingredients).single;

void main() {
  test('les valeurs écrites sont reprises, sans étiquette suggestion', () {
    final s = _one('Cuire 5 min à 100 °C, sens inverse, vitesse 1.');
    expect(s.status, TmStatus.ready);
    expect(s.settingsLine, '5 min / 100 °C / sens inverse / vitesse 1');
    expect(s.toRecipeStep().uncertain, isFalse);
  });

  test('mijoter : durée de la recette, 100 °C suggérés, vitesse vide', () {
    final s = _one('Laisser mijoter 20 minutes.');
    expect(s.time!.origin, TmOrigin.recipe);
    expect(s.heat!.origin, TmOrigin.suggestion);
    expect(s.speed, isNull);
    expect(s.status, TmStatus.toComplete);
    expect(
      s.settingsLine,
      '20 min / 100 °C (suggestion) / à compléter : vitesse',
    );
    expect(s.toRecipeStep().uncertain, isTrue);
  });

  test('hacher : le poids choisit la durée', () {
    final s = _one("Hacher l'oignon.", ['150 g d\'oignon']);
    expect('${s.time!.value}', '4 s');
    expect('${s.speed!.value}', 'vitesse 5');
  });

  test('hacher : sans poids, la durée reste vide avec des repères', () {
    final s = _one("Hacher l'oignon.", ['1 oignon']);
    expect(s.time, isNull);
    expect('${s.speed!.value}', 'vitesse 5');
    expect(s.hints.single, contains('30 à 70 g : 3–4 s'));
  });

  test('hacher : poids hors des repères, durée vide', () {
    expect(_one('Râper les carottes.', ['2 kg de carottes']).time, isNull);
  });

  test('hacher : aliments aux réglages différents', () {
    final s = _one("Hacher l'oignon et l'ail.", [
      '1 oignon',
      '1 gousse d\'ail',
    ]);
    expect(s.speed, isNull);
    expect(s.hints.single, contains('séparément'));
  });

  test('hacher : aliment inconnu, rien n’est inventé', () {
    final s = _one('Hacher le fenouil.', ['200 g de fenouil']);
    expect(s.hasSettings, isFalse);
    expect(s.missing, ['durée', 'vitesse']);
  });

  test('pomme et pomme de terre ne sont pas confondues', () {
    final ing = ['200 g de pommes de terre', '200 g de pommes'];
    expect(_one('Râper les pommes de terre.', ing).speed!.value.level, 5);
    expect(_one('Râper les pommes.', ing).speed!.value.level, 4.5);
  });

  test('participes : « fromage râpé » n’est pas une action', () {
    final s = _one('Ajouter le fromage râpé et le bœuf haché.');
    expect(s.status, TmStatus.plain);
    expect(s.settingsLine, isNull);
  });

  test('four, poêle et repos restent hors Thermomix, texte intact', () {
    for (final (text, reason) in [
      ('Enfourner 25 min à 180 °C.', 'au four'),
      ('Faire dorer 5 min à la poêle.', 'à la poêle'),
      ('Laisser reposer 30 min.', 'temps d’attente'),
    ]) {
      final s = _one(text);
      expect(s.status, TmStatus.offMachine);
      expect(s.text, text);
      expect(s.toRecipeStep().text, '$text\n→ Hors Thermomix : $reason');
    }
  });

  test('température trop haute : non réglable', () {
    final s = _one('Cuire le sucre à 160 °C.');
    expect(s.status, TmStatus.offMachine);
    expect(s.reason, contains('160 °C'));
  });

  test('action inconnue avec une durée : signalée', () {
    final s = _one('Travailler la préparation 5 min.');
    expect(s.status, TmStatus.notConverted);
    expect(s.toRecipeStep().uncertain, isTrue);
  });

  test('deux durées : à choisir', () {
    final s = _one('Cuire 10 min à couvert, puis 5 min à découvert.');
    expect(s.time, isNull);
    expect(s.hints, contains(contains('Plusieurs durées')));
  });

  test('une étape longue est découpée en actions', () {
    final steps = _convert(
      'Faire revenir les légumes 5 min. Ajouter le bouillon et laisser '
      'mijoter 20 min, puis mixer. Servir chaud.',
    );
    expect(steps.map((s) => s.text), [
      'Faire revenir les légumes 5 min.',
      'Ajouter le bouillon. Laisser mijoter 20 min',
      'Mixer.',
      'Servir chaud.',
    ]);
    expect(steps.map((s) => s.heat?.value.celsius), [120, 100, null, null]);
    expect('${steps[2].speed!.value}', 'vitesse 7–10');
    expect(steps[3].status, TmStatus.plain);
  });

  test('« c. à soupe » ne coupe pas une phrase', () {
    expect(splitActions("Ajouter 2 c. à soupe d'huile."), hasLength(1));
  });

  test('fractions d’heure lues sans contresens', () {
    expect('${findDurations('Cuire 1 h et demie').single}', '1 h 30 min');
    expect('${findDurations('Cuire 1 h ½').single}', '1 h 30 min');
    expect(findDurations('Cuire 1/2 h'), isEmpty);
    expect(findDurations('Cuire 1,5 h'), isEmpty);
  });

  test('négations et noms ne déclenchent pas de réglage', () {
    expect(
      _one('Chauffer le lait sans faire bouillir.').heat!.value.celsius,
      80,
    );
    for (final text in [
      "Verser l'eau bouillante.",
      'Servir avec la mayonnaise.',
      'Réduire le feu.',
      'Couvrir sans remuer.',
      'Vérifier la cuisson.',
      'Ajouter le mélange d’épices.',
    ]) {
      expect(_one(text).status, TmStatus.plain, reason: text);
    }
  });

  test('hacher la moitié : le poids total ne sert pas', () {
    final ing = ['200 g de carottes'];
    expect(_one('Râper les carottes.', ing).time, isNotNull);
    expect(_one('Râper la moitié des carottes.', ing).time, isNull);
  });

  test('« mélanger » reste au Thermomix quand la suite va au four', () {
    final steps = _convert(
      'Mélanger le tout, verser dans un plat et mettre au four 30 min.',
    );
    expect(steps.map((s) => s.status), [
      TmStatus.toComplete,
      TmStatus.offMachine,
    ]);
    expect(steps.last.text, 'Verser dans un plat. Mettre au four 30 min.');
  });

  test('vapeur, pétrissage, mélange délicat', () {
    expect(
      _one('Cuire à la vapeur 15 min.').settingsLine,
      '15 min / Varoma (suggestion) / vitesse 1 (suggestion)',
    );
    expect('${_one('Pétrir 3 min.').speed!.value}', 'mode pétrissage');
    expect(
      _one('Incorporer délicatement les blancs.').reverse!.origin,
      TmOrigin.suggestion,
    );
  });

  test('réglages impossibles détectés', () {
    final s = _one('Cuire 5 min.')
      ..heat = const TmValue(TmHeat(150), TmOrigin.user)
      ..speed = const TmValue(TmSpeed(5), TmOrigin.user)
      ..reverse = const TmValue(true, TmOrigin.user);
    expect(s.problems, hasLength(2));
  });

  test('saisie des réglages', () {
    expect('${TmDuration.parse('1 h 30')}', '1 h 30 min');
    expect('${TmDuration.parse('3-4 s')}', '3–4 s');
    expect('${TmDuration.parse('90 s')}', '1 min 30 s');
    expect(TmDuration.parse('un peu'), isNull);
    expect(TmDuration.parse('5 min environ'), isNull);
    expect('${TmHeat.parse('100')}', '100 °C');
    expect(TmHeat.parse('varoma')!.varoma, isTrue);
    expect('${TmSpeed.parse('4,5')}', 'vitesse 4,5');
    expect('${TmSpeed.parse('Pétrissage')}', 'mode pétrissage');
    expect(TmSpeed.parse('vite'), isNull);
  });

  test('version séparée : ingrédients identiques, original intact', () {
    final original = Recipe(
      title: 'Soupe',
      rating: 5,
      isFavorite: true,
      notes: 'De mamie',
      ingredients: [parseIngredientLine('150 g d\'oignon')],
      steps: [RecipeStep(text: "Hacher l'oignon.")],
    );
    final before = original.toJson().toString();
    final copy = buildThermomixRecipe(original, convertToThermomix(original));
    expect(original.toJson().toString(), before);
    expect(copy.id, isNot(original.id));
    expect(copy.ingredients.single.id, isNot(original.ingredients.single.id));
    expect(copy.ingredients.single.raw, original.ingredients.single.raw);
    expect(isThermomixVersion(copy), isTrue);
    expect(copy.rating, isNull);
    expect(copy.isFavorite, isFalse);
    expect(copy.notes, allOf(contains('non certifiée'), contains('De mamie')));
  });
}
