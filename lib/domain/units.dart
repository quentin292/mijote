/// Unités culinaires : reconnaissance, normalisation, conversion.
library;

import '../core/utils/text.dart';

enum UnitDimension { mass, volume, count, other }

class UnitDef {
  const UnitDef(this.id, this.singular, this.plural, this.dimension,
      [this.toBase = 1]);

  /// Identifiant stable stocké en base (ex. « g », « cl », « cas »).
  final String id;
  final String singular;
  final String plural;
  final UnitDimension dimension;

  /// Facteur vers l'unité de base de la dimension (g ou ml).
  final double toBase;

  String label(double? quantity) =>
      (quantity != null && quantity > 1.0001) ? plural : singular;
}

const units = <UnitDef>[
  UnitDef('mg', 'mg', 'mg', UnitDimension.mass, 0.001),
  UnitDef('g', 'g', 'g', UnitDimension.mass, 1),
  UnitDef('kg', 'kg', 'kg', UnitDimension.mass, 1000),
  UnitDef('ml', 'ml', 'ml', UnitDimension.volume, 1),
  UnitDef('cl', 'cl', 'cl', UnitDimension.volume, 10),
  UnitDef('dl', 'dl', 'dl', UnitDimension.volume, 100),
  UnitDef('l', 'l', 'l', UnitDimension.volume, 1000),
  UnitDef('cas', 'c. à soupe', 'c. à soupe', UnitDimension.volume, 15),
  UnitDef('cac', 'c. à café', 'c. à café', UnitDimension.volume, 5),
  UnitDef('tasse', 'tasse', 'tasses', UnitDimension.volume, 240),
  UnitDef('verre', 'verre', 'verres', UnitDimension.volume, 200),
  UnitDef('oz', 'oz', 'oz', UnitDimension.mass, 28.35),
  UnitDef('lb', 'lb', 'lb', UnitDimension.mass, 453.6),
  UnitDef('pincee', 'pincée', 'pincées', UnitDimension.other),
  UnitDef('sachet', 'sachet', 'sachets', UnitDimension.count),
  UnitDef('boite', 'boîte', 'boîtes', UnitDimension.count),
  UnitDef('botte', 'botte', 'bottes', UnitDimension.count),
  UnitDef('brin', 'brin', 'brins', UnitDimension.count),
  UnitDef('branche', 'branche', 'branches', UnitDimension.count),
  UnitDef('feuille', 'feuille', 'feuilles', UnitDimension.count),
  UnitDef('gousse', 'gousse', 'gousses', UnitDimension.count),
  UnitDef('tranche', 'tranche', 'tranches', UnitDimension.count),
  UnitDef('pot', 'pot', 'pots', UnitDimension.count),
  UnitDef('paquet', 'paquet', 'paquets', UnitDimension.count),
  UnitDef('poignee', 'poignée', 'poignées', UnitDimension.other),
  UnitDef('noix', 'noix', 'noix', UnitDimension.other),
  UnitDef('filet', 'filet', 'filets', UnitDimension.other),
  UnitDef('cube', 'cube', 'cubes', UnitDimension.count),
  UnitDef('rouleau', 'rouleau', 'rouleaux', UnitDimension.count),
  UnitDef('pavé', 'pavé', 'pavés', UnitDimension.count),
  UnitDef('zeste', 'zeste', 'zestes', UnitDimension.count),
];

final Map<String, UnitDef> unitById = {for (final u in units) u.id: u};

/// Synonymes (forme repliée sans accents) → identifiant d'unité.
const Map<String, String> _aliases = {
  'mg': 'mg', 'milligramme': 'mg', 'milligrammes': 'mg',
  'g': 'g', 'gr': 'g', 'grs': 'g', 'gramme': 'g', 'grammes': 'g',
  'gram': 'g', 'grams': 'g',
  'kg': 'kg', 'kilo': 'kg', 'kilos': 'kg', 'kilogramme': 'kg',
  'kilogrammes': 'kg',
  'ml': 'ml', 'millilitre': 'ml', 'millilitres': 'ml', 'milliliter': 'ml',
  'cl': 'cl', 'centilitre': 'cl', 'centilitres': 'cl',
  'dl': 'dl', 'decilitre': 'dl', 'decilitres': 'dl',
  'l': 'l', 'litre': 'l', 'litres': 'l', 'liter': 'l', 'liters': 'l',
  'cas': 'cas', 'c a s': 'cas', 'cs': 'cas', 'c s': 'cas', 'cuillere a soupe': 'cas',
  'cuilleres a soupe': 'cas', 'cuil a soupe': 'cas', 'c a soupe': 'cas',
  'cuillere soupe': 'cas', 'tbsp': 'cas', 'tablespoon': 'cas', 'tablespoons': 'cas',
  'cac': 'cac', 'c a c': 'cac', 'cc': 'cac', 'c c': 'cac', 'cuillere a cafe': 'cac',
  'cuilleres a cafe': 'cac', 'cuil a cafe': 'cac', 'c a cafe': 'cac',
  'cuillere a the': 'cac', 'tsp': 'cac', 'teaspoon': 'cac', 'teaspoons': 'cac',
  'tasse': 'tasse', 'tasses': 'tasse', 'cup': 'tasse', 'cups': 'tasse',
  'verre': 'verre', 'verres': 'verre',
  'oz': 'oz', 'ounce': 'oz', 'ounces': 'oz', 'lb': 'lb', 'lbs': 'lb',
  'pound': 'lb', 'pounds': 'lb',
  'pincee': 'pincee', 'pincees': 'pincee', 'pinch': 'pincee',
  'sachet': 'sachet', 'sachets': 'sachet',
  'boite': 'boite', 'boites': 'boite', 'can': 'boite', 'cans': 'boite',
  'botte': 'botte', 'bottes': 'botte', 'bouquet': 'botte',
  'brin': 'brin', 'brins': 'brin', 'branche': 'branche', 'branches': 'branche',
  'feuille': 'feuille', 'feuilles': 'feuille',
  'gousse': 'gousse', 'gousses': 'gousse', 'clove': 'gousse', 'cloves': 'gousse',
  'tranche': 'tranche', 'tranches': 'tranche', 'slice': 'tranche', 'slices': 'tranche',
  'pot': 'pot', 'pots': 'pot', 'paquet': 'paquet', 'paquets': 'paquet',
  'poignee': 'poignee', 'poignees': 'poignee', 'handful': 'poignee',
  'noix': 'noix', 'filet': 'filet', 'cube': 'cube', 'cubes': 'cube',
  'rouleau': 'rouleau', 'rouleaux': 'rouleau', 'pave': 'pavé', 'paves': 'pavé',
  'zeste': 'zeste', 'zestes': 'zeste',
};

/// Résultat de reconnaissance d'unité en tête de texte.
class UnitMatch {
  const UnitMatch(this.unitId, this.length);
  final String unitId;
  final int length;
}

/// Reconnaît une unité au début de [text] (après la quantité).
UnitMatch? matchLeadingUnit(String text) {
  // Essaie les alias les plus longs en premier, sur des mots entiers.
  final folded = foldText(text);
  final normalized = folded.replaceAll('.', ' ').replaceAll("'", ' ');
  // Correspondance mot à mot entre texte normalisé et original : on garde
  // l'alignement car seuls '.' et "'" sont remplacés (même longueur).
  final sorted = _aliases.keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  final lead = normalized.trimLeft();
  final offset = normalized.length - lead.length;
  final collapsed = StringBuffer();
  final map = <int>[]; // index collapsed → index lead
  var prevSpace = false;
  for (var i = 0; i < lead.length; i++) {
    final c = lead[i];
    if (c == ' ') {
      if (prevSpace) continue;
      prevSpace = true;
    } else {
      prevSpace = false;
    }
    collapsed.write(c);
    map.add(i);
  }
  final cs = collapsed.toString();
  for (final alias in sorted) {
    if (cs.startsWith(alias)) {
      final end = alias.length;
      if (end < cs.length && RegExp(r'[a-z0-9]').hasMatch(cs[end])) continue;
      final consumedLead = end == 0 ? 0 : map[end - 1] + 1;
      var consumed = offset + consumedLead;
      // consomme un point final (« c. à s. »)
      if (consumed < text.length && text[consumed] == '.') consumed++;
      return UnitMatch(_aliases[alias]!, consumed);
    }
  }
  return null;
}

/// Convertit vers une autre unité de même dimension (mass/volume).
double? convert(double qty, String from, String to) {
  final a = unitById[from];
  final b = unitById[to];
  if (a == null || b == null) return null;
  if (a.dimension != b.dimension) return null;
  if (a.dimension != UnitDimension.mass && a.dimension != UnitDimension.volume) {
    return from == to ? qty : null;
  }
  return qty * a.toBase / b.toBase;
}

/// Choisit l'unité la plus lisible pour une quantité exprimée en base.
(double, String) humanize(double baseQty, UnitDimension dim) {
  if (dim == UnitDimension.mass) {
    if (baseQty >= 1000) return (baseQty / 1000, 'kg');
    return (baseQty, 'g');
  }
  if (dim == UnitDimension.volume) {
    if (baseQty >= 1000) return (baseQty / 1000, 'l');
    if (baseQty >= 100 && baseQty % 10 == 0) return (baseQty / 10, 'cl');
    return (baseQty, 'ml');
  }
  return (baseQty, '');
}
