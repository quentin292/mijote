/// Complète une recette importée avec ce que Claude a trouvé dans des recettes
/// similaires. Ce que dit la source d'origine n'est jamais remplacé, et tout
/// ajout est marqué « estimé ».
library;

import '../../core/utils/text.dart';
import '../../domain/ingredient_parser.dart';
import '../../domain/models.dart';
import '../../domain/search.dart' show pantryStaples;

class RecipeCompletion {
  /// Catégories de l'utilisateur qui conviennent au plat.
  List<String> categories = [];

  /// Ingrédients qui définissent le plat (trois au plus).
  List<String> mainIngredients = [];

  /// Points à vérifier par l'utilisateur, ajouts compris.
  List<String> warnings = [];

  /// Lignes à garder dans les notes : estimations et sites consultés.
  List<String> notes = [];
}

/// Une autre recette est jugée similaire si elle contient le premier
/// ingrédient principal et au moins 60 % de nos ingrédients (deux au minimum),
/// sans compter le sel, l'huile et autres produits de base.
bool isSimilarRecipe(
  List<Ingredient> ours,
  List<String> theirs, {
  String? main,
}) {
  final keys = {
    for (final i in ours)
      if (!pantryStaples.contains(ingredientKey(i.name))) ingredientKey(i.name),
  }..remove('');
  final other = [
    for (final t in theirs) ingredientKey(parseIngredientLine(t).name),
  ];
  bool has(String key) => other.any((o) => _sameIngredient(key, o));
  final shared = keys.where(has).length;
  final mainKey = main == null ? '' : ingredientKey(main);
  return shared >= 2 &&
      shared >= keys.length * 0.6 &&
      (mainKey.isEmpty || has(mainKey));
}

/// « poulet » et « filet poulet » désignent le même ingrédient.
bool _sameIngredient(String a, String b) {
  final x = a.split(' ').toSet()..remove('');
  final y = b.split(' ').toSet()..remove('');
  return x.isNotEmpty && y.isNotEmpty && (x.containsAll(y) || y.containsAll(x));
}

/// Contrôle la réponse [j] de Claude et l'applique à [r]. [seenUrls] contient
/// les adresses réellement renvoyées par la recherche web : toute autre
/// adresse est ignorée.
RecipeCompletion applyCompletion(
  Recipe r,
  Map<String, dynamic> j, {
  required Set<String> seenUrls,
  required List<String> categories,
}) {
  final out = RecipeCompletion();
  List<Map<dynamic, dynamic>> objects(String k) => [
    for (final e in (j[k] as List?) ?? const [])
      if (e is Map) e,
  ];
  List<String> texts(Object? v) => [
    for (final e in (v as List?) ?? const [])
      if (e is String && e.trim().isNotEmpty) cleanSpaces(e),
  ];
  int? between(String k, int min, int max) {
    final v = (j[k] as num?)?.toInt();
    return v == null || v < min || v > max ? null : v;
  }

  out.categories = texts(j['categories'])
      .where(categories.contains)
      .toSet()
      .take(2)
      .toList();
  out.mainIngredients = texts(j['mainIngredients'])
      .where(
        (m) => r.ingredients.any(
          (i) => _sameIngredient(ingredientKey(m), ingredientKey(i.name)),
        ),
      )
      .toSet()
      .take(3)
      .toList();

  final similar = [
    for (final s in objects('sources'))
      if (s['sameDish'] == true &&
          seenUrls.contains(s['url']) &&
          isSimilarRecipe(
            r.ingredients,
            texts(s['ingredients']),
            main: out.mainIngredients.firstOrNull,
          ))
        s,
  ].take(3).toList();

  final estimated = <String>[];
  void estimate(int? current, int? value, String label, void Function() set) {
    if (current != null || value == null) return;
    set();
    estimated.add(label);
  }

  final servings = between('servings', 1, 30);
  final prep = between('prepMinutes', 1, 1440);
  final cook = between('cookMinutes', 0, 2880);
  final difficulty = between('difficulty', 1, 3);
  estimate(r.servings, servings, 'pour $servings', () => r.servings = servings);
  // Un total donné par la source prime : ne pas l'accompagner de durées qui
  // le contrediraient.
  if (r.totalMinutes == null) {
    estimate(
      r.prepMinutes,
      prep,
      'préparation $prep min',
      () => r.prepMinutes = prep,
    );
    estimate(
      r.cookMinutes,
      cook,
      'cuisson $cook min',
      () => r.cookMinutes = cook,
    );
  }
  estimate(
    r.difficulty,
    difficulty,
    'difficulté ${Difficulty.fromValue(difficulty)?.label.toLowerCase()}',
    () => r.difficulty = difficulty,
  );

  if (similar.isNotEmpty) {
    var filled = 0;
    for (final q in objects('quantities')) {
      final index = (q['ingredient'] as num?)?.toInt() ?? 0;
      if (index < 1 || index > r.ingredients.length) continue;
      final ing = r.ingredients[index - 1];
      final guess = parseIngredientLine('${q['line']}');
      if (ing.quantity != null ||
          ing.unit != null ||
          guess.quantity == null ||
          !_sameIngredient(
            ingredientKey(ing.name),
            ingredientKey(guess.name),
          )) {
        continue;
      }
      ing
        ..quantity = guess.quantity
        ..quantityMax = guess.quantityMax
        ..unit = guess.unit
        ..note = [?ing.note, 'estimé'].join(', ')
        ..uncertain = true;
      filled++;
    }
    if (filled > 0) estimated.add('$filled quantité${filled > 1 ? 's' : ''}');
    if (r.steps.isEmpty) {
      r.steps = [
        for (final s in texts(j['steps'])) RecipeStep(text: s, uncertain: true),
      ];
      if (r.steps.isNotEmpty) {
        estimated.add('étapes, tirées de recettes similaires');
      }
    }
    out.warnings.addAll(
      texts(j['differences']).take(3).map((d) => 'À vérifier : $d'),
    );
  }

  // Une précision peut venir d'une page qui explique le geste, même si sa
  // recette est différente.
  final help = <String>{};
  final total = r.steps.length;
  for (final d in objects('stepDetails')) {
    final index = (d['step'] as num?)?.toInt() ?? 0;
    final detail = cleanSpaces('${d['detail'] ?? ''}');
    final url = d['url'];
    if (index < 1 || index > total || detail.isEmpty) continue;
    if (!seenUrls.contains(url)) continue;
    final step = r.steps[index - 1];
    if (step.uncertain && step.text.contains(' Précision : ')) continue;
    step
      ..text = '${step.text} Précision : $detail'
      ..uncertain = true;
    help.add('$url');
  }

  if (estimated.isNotEmpty) {
    final line = 'Estimé par Claude : ${estimated.join(', ')}.';
    out.notes.add(line);
    out.warnings.add('$line À vérifier.');
  }
  if (help.isNotEmpty) {
    out.warnings.add(
      '${help.length > 1 ? 'Des étapes ont' : 'Une étape a'} été précisée'
      '${help.length > 1 ? 's' : ''} d\'après un autre site : à vérifier.',
    );
  }
  for (final s in similar) {
    out.notes.add(
      'Recette comparée : ${cleanSpaces('${s['title']}')} – ${s['url']}',
    );
  }
  final compared = {for (final s in similar) '${s['url']}'};
  for (final url in help.difference(compared)) {
    out.notes.add('Précision d\'étape : $url');
  }
  return out;
}
