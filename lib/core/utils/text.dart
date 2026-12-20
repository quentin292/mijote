/// Utilitaires de normalisation de texte (recherche insensible aux accents,
/// comparaison d'ingrédients, détection de doublons).
library;

const _accents = {
  'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'æ': 'ae',
  'ç': 'c', 'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ì': 'i', 'í': 'i',
  'î': 'i', 'ï': 'i', 'ñ': 'n', 'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o',
  'ö': 'o', 'ø': 'o', 'œ': 'oe', 'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u',
  'ý': 'y', 'ÿ': 'y', 'ß': 'ss',
};

/// Minuscule + suppression des accents.
String foldText(String input) {
  final lower = input.toLowerCase();
  final b = StringBuffer();
  for (final rune in lower.runes) {
    final c = String.fromCharCode(rune);
    b.write(_accents[c] ?? c);
  }
  return b.toString();
}

/// Normalise pour comparaison : minuscules, sans accents, ponctuation → espaces.
String normalizeForMatch(String input) {
  return foldText(input)
      .replaceAll(RegExp(r"[^a-z0-9]+"), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

const _stopWords = {
  'de', 'du', 'des', 'la', 'le', 'les', 'l', 'd', 'un', 'une', 'et', 'a',
  'au', 'aux', 'en', 'pour', 'avec', 'sans', 'ou', 'sur', 'the', 'of', 'and',
  'with', 'an', 'my', 'ma', 'mon', 'mes', 'recette', 'recipe', 'facon',
};

/// Mots significatifs d'un texte (sans mots vides).
List<String> significantWords(String input) => normalizeForMatch(input)
    .split(' ')
    .where((w) => w.length > 1 && !_stopWords.contains(w))
    .toList();

/// Forme « singulier » approximative d'un mot français/anglais.
String singularize(String word) {
  if (word.length <= 3) return word;
  if (word.endsWith('eaux')) return word.substring(0, word.length - 1);
  if (word.endsWith('aux') && word.length > 4) {
    return '${word.substring(0, word.length - 3)}al';
  }
  if (word.endsWith('s') || word.endsWith('x')) {
    if (word.endsWith('ss')) return word;
    return word.substring(0, word.length - 1);
  }
  return word;
}

/// Clé canonique d'un nom d'ingrédient (pour regrouper « Tomates » et « tomate »).
String ingredientKey(String name) {
  final words = significantWords(name).map(singularize).toList();
  return words.join(' ');
}

/// Similarité de Jaccard entre deux ensembles.
double jaccard<T>(Set<T> a, Set<T> b) {
  if (a.isEmpty && b.isEmpty) return 0;
  final inter = a.intersection(b).length;
  final union = a.union(b).length;
  return union == 0 ? 0 : inter / union;
}

/// Trigrammes d'un texte normalisé (similarité de titres).
Set<String> trigrams(String input) {
  final s = '  ${normalizeForMatch(input)} ';
  final out = <String>{};
  for (var i = 0; i + 3 <= s.length; i++) {
    out.add(s.substring(i, i + 3));
  }
  return out;
}

double titleSimilarity(String a, String b) => jaccard(trigrams(a), trigrams(b));

/// Majuscule initiale.
String capitalize(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Nettoie les espaces multiples et les espaces insécables.
String cleanSpaces(String s) => s
    .replaceAll('\u00a0', ' ')
    .replaceAll('\u202f', ' ')
    .replaceAll(RegExp(r'[ \t]+'), ' ')
    .trim();
