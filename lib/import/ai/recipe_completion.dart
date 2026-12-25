/// Complète une recette importée avec ce que Claude a trouvé dans des recettes
/// similaires. Ce que dit la source d'origine n'est jamais remplacé, et tout
/// ajout est marqué « estimé ».
library;

import '../../core/utils/text.dart';
import '../../domain/ingredient_parser.dart';
import '../../domain/models.dart';
import '../../domain/search.dart' show pantryStaples;
import 'ai_provider.dart' show numbersIn;

class RecipeCompletion {
  /// Catégories de l'utilisateur qui conviennent au plat.
  List<String> categories = [];

  /// Ingrédients qui définissent le plat (trois au plus).
  List<String> mainIngredients = [];

  /// Points à vérifier par l'utilisateur, ajouts compris.
  List<String> warnings = [];

  /// Lignes à garder dans les notes : estimations et sites consultés.
  List<String> notes = [];

  /// Rien ne dit de quel plat il s'agit : à demander à l'utilisateur.
  bool dishUnknown = false;

  /// Pages proches, pas assez sûres pour être reprises sans l'utilisateur.
  List<SimilarPage> candidates = [];
}

/// Page d'une recette qui ressemble à celle de la publication.
typedef SimilarPage = ({String title, String url});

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

/// Remplit [r], dont la publication ne donne pas la recette, avec celle d'une
/// autre page trouvée par Claude ([j]).
///
/// La page n'est reprise que si elle a vraiment été ouverte ([pages]), si ses
/// ingrédients y figurent, si son titre nomme le même plat, et si elle est du
/// même auteur ou confirmée par une seconde recette similaire. Sinon, les pages
/// proches sont seulement proposées à l'utilisateur. [publication] est le texte
/// connu de la publication, et [userDish] le plat nommé par l'utilisateur.
RecipeCompletion applyFoundRecipe(
  Recipe r,
  Map<String, dynamic> j, {
  required Set<String> seenUrls,
  required Map<String, String> pages,
  required List<String> categories,
  required String publication,
  String? userDish,
}) {
  final out = RecipeCompletion();
  List<String> texts(Object? v) => [
    for (final e in (v as List?) ?? const [])
      if (e is String && e.trim().isNotEmpty) cleanSpaces(e),
  ];
  int? between(String k, int min, int max) {
    final v = (j[k] as num?)?.toInt();
    return v == null || v < min || v > max ? null : v;
  }

  Set<String> words(String s) => significantWords(s).map(singularize).toSet();

  final dish = cleanSpaces(userDish ?? '${j['dish'] ?? ''}');
  // « Mini gaufres protéinées » : « gaufre » dit de quel plat il s'agit.
  final kind = words(dish).where((w) => !_vagueWords.contains(w)).firstOrNull;
  if (kind == null || !words(publication).contains(kind)) {
    out.dishUnknown = true;
    return out;
  }
  if (r.title.trim().isEmpty || userDish != null) r.title = capitalize(dish);

  final opened = {for (final e in pages.entries) _sameUrl(e.key): e.value};
  final close = [
    for (final s in (j['sources'] as List?) ?? const [])
      if (s is Map &&
          s['sameDish'] == true &&
          seenUrls.map(_sameUrl).contains(_sameUrl('${s['url']}')) &&
          words('${s['title']}').contains(kind))
        (
          title: cleanSpaces('${s['title']}'),
          url: '${s['url']}',
          sameAuthor: s['sameAuthor'] == true,
          all: texts(s['ingredients']).length,
          lines: _linesInPage(
            texts(s['ingredients']),
            opened[_sameUrl('${s['url']}')],
          ),
        ),
  ].take(3).toList();

  final known = [
    for (final i in r.ingredients) ingredientKey(i.name),
  ].where((k) => k.isNotEmpty);
  bool confirmed(int index) {
    final base = close[index];
    if (base.lines.length < 2) return false;
    final ingredients = [for (final l in base.lines) parseIngredientLine(l)];
    // Contredit le peu que dit la publication.
    if (!known.every(
      (k) => ingredients.any((i) => _sameIngredient(k, ingredientKey(i.name))),
    )) {
      return false;
    }
    final page = normalizeForMatch(
      '${opened[_sameUrl(base.url)]} ${base.url}',
    ).replaceAll(' ', '');
    final author = normalizeForMatch(r.sourceAuthor ?? '').replaceAll(' ', '');
    if (base.sameAuthor && author.length > 3 && page.contains(author)) {
      return true;
    }
    return close.indexed.any(
      (o) =>
          o.$1 != index &&
          Uri.tryParse(o.$2.url)?.host != Uri.tryParse(base.url)?.host &&
          isSimilarRecipe(ingredients, o.$2.lines),
    );
  }

  // Les étapes et les temps donnés par Claude sont ceux de la première page.
  if (close.isEmpty || !confirmed(0)) {
    out.warnings.add(
      close.isEmpty
          ? 'Aucune recette similaire trouvée sur d\'autres sites.'
          : 'Des recettes proches existent, mais aucune n\'est assez sûre pour '
                'remplir la fiche sans vous.',
    );
    out.candidates = [for (final s in close) (title: s.title, url: s.url)];
    return out;
  }

  final base = close.first;
  final page = opened[_sameUrl(base.url)]!;
  r.ingredients = [
    for (final l in base.lines) parseIngredientLine(l)..uncertain = true,
  ];
  final missing = base.all - base.lines.length;
  if (missing > 0) {
    out.warnings.add(
      '$missing ingrédient${missing > 1 ? 's' : ''} de cette page '
      '${missing > 1 ? 'n\'ont' : 'n\'a'} pas pu être vérifié'
      '${missing > 1 ? 's' : ''} : comparez avec la page.',
    );
  }
  if (r.steps.isEmpty) {
    r.steps = [
      for (final s in texts(j['steps'])) RecipeStep(text: s, uncertain: true),
    ];
    final numbers = _pageNumbers(page);
    for (final (i, s) in r.steps.indexed) {
      if (numbers.containsAll(numbersIn(s.text))) continue;
      out.warnings.add(
        'Étape ${i + 1} : un nombre ne figure pas sur la page d\'origine.',
      );
    }
  }
  r.servings ??= between('servings', 1, 30);
  if (r.totalMinutes == null) {
    r.prepMinutes ??= between('prepMinutes', 1, 1440);
    r.cookMinutes ??= between('cookMinutes', 0, 2880);
  }
  r.difficulty ??= between('difficulty', 1, 3);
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
  final host = (Uri.tryParse(base.url)?.host ?? '').replaceFirst('www.', '');
  out.warnings.insert(
    0,
    'La publication ne donne pas la recette. Celle-ci vient d\'une page '
    '${base.sameAuthor ? 'du même auteur' : 'jugée similaire'} : '
    '« ${base.title} » ($host). À vérifier.',
  );
  out.notes.add('Recette reprise de : ${base.title} – ${base.url}');
  for (final s in close.skip(1)) {
    out.notes.add('Recette comparée : ${s.title} – ${s.url}');
  }
  return out;
}

/// Mots qui ne disent pas de quel plat il s'agit.
const _vagueWords = {
  'mini', 'meilleur', 'meilleure', 'vrai', 'vraie', 'petit', 'petite', //
  'facile', 'rapide', 'maison', 'healthy', 'super', 'ultra', 'delicieux',
  'delicieuse', 'express', 'idee', 'plat', 'dessert',
};

/// Lignes d'ingrédients réellement écrites dans la page : ses nombres et le
/// nom de l'aliment doivent s'y trouver. Vide si trop de lignes manquent.
List<String> _linesInPage(List<String> lines, String? page) {
  if (page == null) return const [];
  final folded = normalizeForMatch(page);
  final numbers = _pageNumbers(page);
  final kept = [
    for (final l in lines)
      if (numbers.containsAll(numbersIn(l)) &&
          significantWords(
            parseIngredientLine(l).name,
          ).take(1).every((w) => folded.contains(singularize(w))))
        l,
  ];
  return kept.length >= lines.length * 0.8 ? kept : const [];
}

/// Nombres de la page, « ½ » valant aussi « 1/2 » et « 0,5 ».
Set<String> _pageNumbers(String page) => {
  ...numbersIn(page),
  if (page.contains('½')) ...{'1', '2', '0.5'},
  if (page.contains('¼')) ...{'1', '4', '0.25'},
  if (page.contains('¾')) ...{'3', '4', '0.75'},
};

/// Adresse sans ce qui change d'un lien à l'autre vers la même page.
String _sameUrl(String url) => url
    .replaceFirst(RegExp(r'^https?://(www\.)?'), '')
    .replaceFirst(RegExp(r'#.*$'), '')
    .replaceFirst(RegExp(r'/$'), '');
