/// Moteur de recherche local : texte, filtres, recherche par ingrédients
/// et interprétation de requêtes en langage naturel (sans IA, sans réseau).
library;

import '../core/utils/text.dart';
import 'models.dart';

enum SortMode { relevance, recent, alphabetical, rating, quickest }

class SearchFilters {
  SearchFilters({
    this.text = '',
    Set<String>? categoryIds,
    Set<String>? tagIds,
    this.collectionId,
    this.maxTotalMinutes,
    this.difficulty,
    this.minRating,
    this.favoritesOnly = false,
    this.cookedOnly = false,
    this.addedWithinDays,
    List<String>? ingredients,
    this.sort = SortMode.relevance,
  })  : categoryIds = categoryIds ?? {},
        tagIds = tagIds ?? {},
        ingredients = ingredients ?? [];

  String text;
  Set<String> categoryIds;
  Set<String> tagIds;
  String? collectionId;
  int? maxTotalMinutes;
  int? difficulty;
  int? minRating;
  bool favoritesOnly;
  bool cookedOnly;
  int? addedWithinDays;
  List<String> ingredients;
  SortMode sort;

  bool get isEmpty =>
      text.trim().isEmpty && categoryIds.isEmpty && tagIds.isEmpty &&
      collectionId == null && maxTotalMinutes == null && difficulty == null &&
      minRating == null && !favoritesOnly && !cookedOnly &&
      addedWithinDays == null && ingredients.isEmpty;

  int get activeCount =>
      categoryIds.length + tagIds.length + (collectionId != null ? 1 : 0) +
      (maxTotalMinutes != null ? 1 : 0) + (difficulty != null ? 1 : 0) +
      (minRating != null ? 1 : 0) + (favoritesOnly ? 1 : 0) +
      (cookedOnly ? 1 : 0) + (addedWithinDays != null ? 1 : 0);

  SearchFilters copy() => SearchFilters(
        text: text, categoryIds: {...categoryIds}, tagIds: {...tagIds},
        collectionId: collectionId, maxTotalMinutes: maxTotalMinutes,
        difficulty: difficulty, minRating: minRating,
        favoritesOnly: favoritesOnly, cookedOnly: cookedOnly,
        addedWithinDays: addedWithinDays, ingredients: [...ingredients],
        sort: sort,
      );
}

/// Contexte nécessaire au filtrage (noms des catégories/tags, collections…).
class SearchContext {
  const SearchContext({
    this.categoryNames = const {},
    this.tagNames = const {},
    this.collections = const [],
    this.cookCounts = const {},
  });
  final Map<String, String> categoryNames;
  final Map<String, String> tagNames;
  final List<RecipeCollection> collections;
  final Map<String, int> cookCounts;
}

class IngredientMatch {
  const IngredientMatch(this.matched, this.missing, this.total);
  final List<String> matched;
  final List<String> missing;
  final int total;
  double get coverage => total == 0 ? 0 : matched.length / total;
}

class SearchResult {
  const SearchResult(this.recipe, this.score, {this.ingredientMatch, this.highlights = const []});
  final Recipe recipe;
  final double score;
  final IngredientMatch? ingredientMatch;
  final List<String> highlights;
}

/// Ingrédients de base qu'on ne compte pas comme « manquants ».
const pantryStaples = {
  'sel', 'poivre', 'eau', 'huile', 'huile d olive', 'sucre', 'beurre',
  'farine', 'huile vegetale', 'poivre noir', 'sel fin', 'gros sel',
};

bool _ingredientMatches(String have, String ingredientName) {
  final h = ingredientKey(have);
  final n = ingredientKey(ingredientName);
  if (h.isEmpty || n.isEmpty) return false;
  if (n == h) return true;
  final hw = h.split(' ').toSet();
  final nw = n.split(' ').toSet();
  // « poulet » correspond à « blancs de poulet », « oeuf » à « jaunes d'oeufs »
  return hw.every(nw.contains);
}

IngredientMatch matchIngredients(Recipe r, List<String> have) {
  final matched = <String>[];
  final missing = <String>[];
  final relevant = r.ingredients.where((i) => !pantryStaples.contains(ingredientKey(i.name))).toList();
  for (final ing in relevant) {
    if (have.any((h) => _ingredientMatches(h, ing.name))) {
      matched.add(ing.name);
    } else {
      missing.add(ing.name);
    }
  }
  return IngredientMatch(matched, missing, relevant.length);
}

List<SearchResult> searchRecipes(List<Recipe> all, SearchFilters f, SearchContext ctx) {
  final words = significantWords(f.text);
  final now = DateTime.now();
  final collection = f.collectionId == null
      ? null
      : ctx.collections.where((c) => c.id == f.collectionId).firstOrNull;
  final results = <SearchResult>[];

  for (final r in all) {
    if (r.deleted) continue;
    if (f.favoritesOnly && !r.isFavorite) continue;
    if (f.cookedOnly && (ctx.cookCounts[r.id] ?? 0) == 0) continue;
    if (f.categoryIds.isNotEmpty && !r.categoryIds.any(f.categoryIds.contains)) continue;
    if (f.tagIds.isNotEmpty && !f.tagIds.every(r.tagIds.contains)) continue;
    if (collection != null && !collection.recipeIds.contains(r.id)) continue;
    if (f.maxTotalMinutes != null) {
      final t = r.effectiveTotalMinutes;
      if (t == null || t > f.maxTotalMinutes!) continue;
    }
    if (f.difficulty != null && r.difficulty != f.difficulty) continue;
    if (f.minRating != null && (r.rating ?? 0) < f.minRating!) continue;
    if (f.addedWithinDays != null &&
        now.difference(r.createdAt).inDays > f.addedWithinDays!) {
      continue;
    }

    var score = 0.0;
    final highlights = <String>[];
    if (words.isNotEmpty) {
      final title = normalizeForMatch(r.title);
      final ingText = r.ingredients.map((i) => normalizeForMatch(i.name)).join(' | ');
      final meta = normalizeForMatch([
        ...r.categoryIds.map((c) => ctx.categoryNames[c] ?? ''),
        ...r.tagIds.map((t) => ctx.tagNames[t] ?? ''),
        r.sourceAuthor ?? '',
        r.description ?? '',
        r.notes ?? '',
      ].join(' '));
      var allFound = true;
      for (final w in words) {
        final ws = singularize(w);
        var found = false;
        if (title.contains(ws)) {
          score += title.split(' ').any((t) => t.startsWith(ws)) ? 10 : 6;
          found = true;
        }
        if (ingText.contains(ws)) {
          score += 4;
          found = true;
          highlights.add(w);
        }
        if (meta.contains(ws)) {
          score += 2;
          found = true;
        }
        if (!found) allFound = false;
      }
      if (!allFound) continue;
    }

    IngredientMatch? im;
    if (f.ingredients.isNotEmpty) {
      im = matchIngredients(r, f.ingredients);
      if (im.matched.isEmpty) continue;
      // Pertinence : ingrédients possédés utilisés, puis peu de manquants.
      final usedHave = f.ingredients.where((h) => r.ingredients.any((i) => _ingredientMatches(h, i.name))).length;
      score += usedHave * 20 + im.coverage * 30 - im.missing.length * 2;
    }

    score += (r.rating ?? 0) * 0.5 + (r.isFavorite ? 1 : 0);
    results.add(SearchResult(r, score, ingredientMatch: im, highlights: highlights));
  }

  switch (f.sort) {
    case SortMode.relevance:
      results.sort((a, b) {
        final c = b.score.compareTo(a.score);
        return c != 0 ? c : b.recipe.createdAt.compareTo(a.recipe.createdAt);
      });
    case SortMode.recent:
      results.sort((a, b) => b.recipe.createdAt.compareTo(a.recipe.createdAt));
    case SortMode.alphabetical:
      results.sort((a, b) => foldText(a.recipe.title).compareTo(foldText(b.recipe.title)));
    case SortMode.rating:
      results.sort((a, b) => (b.recipe.rating ?? 0).compareTo(a.recipe.rating ?? 0));
    case SortMode.quickest:
      results.sort((a, b) => (a.recipe.effectiveTotalMinutes ?? 9999)
          .compareTo(b.recipe.effectiveTotalMinutes ?? 9999));
  }
  return results;
}

/// Interprétation d'une phrase : « Je cherche une recette rapide avec du
/// poulet et de la crème » → ingrédients [poulet, crème], ≤ 30 min.
class NaturalQuery {
  NaturalQuery(this.filters, this.understood);
  final SearchFilters filters;

  /// Explications lisibles de ce qui a été compris (affichées en puces).
  final List<String> understood;
}

NaturalQuery parseNaturalQuery(
  String input, {
  required Iterable<String> knownIngredients,
  required Map<String, String> categoryNames,
  required Map<String, String> tagNames,
}) {
  final f = SearchFilters();
  final understood = <String>[];
  var text = ' ${normalizeForMatch(input)} ';

  // Temps
  final minutes = RegExp(r'(?:moins de|en|max(?:imum)?|sous)\s+(\d{1,3})\s*(?:min|minutes|mn)').firstMatch(text);
  final hours = RegExp(r'(?:moins d|en)\s*(?:une|1)\s*heure').firstMatch(text);
  if (minutes != null) {
    f.maxTotalMinutes = int.parse(minutes.group(1)!);
    text = text.replaceFirst(minutes.group(0)!, ' ');
  } else if (hours != null) {
    f.maxTotalMinutes = 60;
    text = text.replaceFirst(hours.group(0)!, ' ');
  } else if (RegExp(r' (rapide|rapides|vite|express|quick|minute) ').hasMatch(text)) {
    f.maxTotalMinutes = 30;
  }
  if (f.maxTotalMinutes != null) understood.add('≤ ${f.maxTotalMinutes} min');

  if (RegExp(r' (facile|faciles|simple|simples|easy) ').hasMatch(text)) {
    f.difficulty = 1;
    understood.add('Facile');
  }
  if (RegExp(r' (favori|favoris|favorite|favorites|prefere|preferees) ').hasMatch(text)) {
    f.favoritesOnly = true;
    understood.add('Favoris');
  }
  if (RegExp(r' (deja (faite|faites|testee|testees|cuisinee|cuisinees)|testee|testees) ').hasMatch(text)) {
    f.cookedOnly = true;
    understood.add('Déjà cuisinées');
  }
  if (RegExp(r' (bien notee|bien notees|meilleure|meilleures|top) ').hasMatch(text)) {
    f.minRating = 4;
    understood.add('Note ≥ 4');
  }

  // Catégories et tags par nom
  categoryNames.forEach((id, name) {
    final n = normalizeForMatch(name);
    if (n.isNotEmpty && (text.contains(' $n ') || text.contains(' ${singularize(n)} '))) {
      f.categoryIds.add(id);
      understood.add(name);
    }
  });
  tagNames.forEach((id, name) {
    final n = normalizeForMatch(name);
    if (n.isEmpty) return;
    if (text.contains(' $n ') || text.contains(' ${singularize(n)} ')) {
      // Les tags d'ingrédients (« Poulet ») sont traités comme ingrédients.
      if (!knownIngredients.any((k) => ingredientKey(k) == ingredientKey(name))) {
        f.tagIds.add(id);
        understood.add('#$name');
      }
    }
  });

  // Ingrédients connus de la bibliothèque : noms complets et mots
  // significatifs (« blancs de poulet » → « poulet »), le plus long d'abord.
  const generic = {
    'blanc', 'jaune', 'cuisse', 'filet', 'feuille', 'gousse', 'morceau',
    'tranche', 'frais', 'fraiche', 'fraich', 'liquide', 'entier', 'entiere', 'petit',
    'gros', 'grosse', 'rouge', 'vert', 'verte', 'noir', 'noire', 'sec', 'seche',
    'moulu', 'poudre', 'huile', 'jus', 'zeste', 'pincee', 'bouquet', 'brin',
  };
  final keys = <String>{};
  for (final k in knownIngredients) {
    final key = ingredientKey(k);
    if (key.length > 2) keys.add(key);
    for (final w in key.split(' ')) {
      if (w.length > 2 && !generic.contains(w)) keys.add(w);
    }
  }
  final sortedKeys = keys.toList()..sort((a, b) => b.length.compareTo(a.length));
  var singularText = ' ${text.trim().split(' ').map(singularize).join(' ')} ';
  for (final key in sortedKeys) {
    if (singularText.contains(' $key ')) {
      f.ingredients.add(key);
      singularText = singularText.replaceAll(' $key ', ' ');
    }
  }
  for (final i in f.ingredients) {
    understood.add('Avec $i');
  }

  // Sans ingrédient reconnu ni filtre : recherche textuelle sur les mots restants.
  if (f.ingredients.isEmpty) {
    const filler = {
      'je', 'cherche', 'recherche', 'veux', 'voudrais', 'une', 'recette', 'recettes',
      'quelque', 'chose', 'avec', 'pour', 'qui', 'est', 'soit', 'plat', 'idee',
      'rapide', 'rapides', 'facile', 'faciles', 'simple', 'simples', 'du', 'de', 'la',
      'des', 'le', 'les', 'un', 'et', 'moi', 'ce', 'soir', 'aujourd', 'hui', 'faire',
      'cuisiner', 'manger', 'envie', 'j', 'ai', 'bon', 'bonne', 'peu', 'temps',
      'favori', 'favoris', 'minutes', 'min', 'moins',
    };
    final remaining = text.trim().split(' ').where((w) => w.length > 2 && !filler.contains(w)).toList();
    final catWords = categoryNames.values.map(normalizeForMatch).toSet();
    remaining.removeWhere((w) => catWords.any((c) => c.contains(w)));
    if (remaining.isNotEmpty) {
      f.text = remaining.join(' ');
      understood.add('« ${f.text} »');
    }
  }
  return NaturalQuery(f, understood);
}
