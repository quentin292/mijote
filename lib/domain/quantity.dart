/// Analyse et mise en forme des quantités (entiers, décimales, fractions,
/// fractions unicode, plages « 2-3 » ou « 2 à 3 »).
library;

const Map<String, double> unicodeFractions = {
  '½': 0.5, '⅓': 1 / 3, '⅔': 2 / 3, '¼': 0.25, '¾': 0.75, '⅕': 0.2,
  '⅖': 0.4, '⅗': 0.6, '⅘': 0.8, '⅙': 1 / 6, '⅚': 5 / 6, '⅛': 0.125,
  '⅜': 0.375, '⅝': 0.625, '⅞': 0.875,
};

const Map<String, double> _wordNumbers = {
  'un': 1, 'une': 1, 'deux': 2, 'trois': 3, 'quatre': 4, 'cinq': 5, 'six': 6,
  'sept': 7, 'huit': 8, 'neuf': 9, 'dix': 10, 'douze': 12, 'demi': 0.5,
  'demie': 0.5, 'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5,
  'half': 0.5,
};

/// Résultat d'analyse d'une quantité en tête de chaîne.
class QuantityMatch {
  const QuantityMatch(this.value, this.max, this.length);
  final double value;
  final double? max;

  /// Nombre de caractères consommés.
  final int length;
}

final _numberPattern =
    r'(?:\d+\s+\d+\s*/\s*\d+|\d+\s*/\s*\d+|\d+(?:[.,]\d+)?\s*[½⅓⅔¼¾⅕⅖⅗⅘⅙⅚⅛⅜⅝⅞]?|[½⅓⅔¼¾⅕⅖⅗⅘⅙⅚⅛⅜⅝⅞])';
final RegExp _leadingQuantity = RegExp(
    '^\\s*($_numberPattern)(?:\\s*(?:-|–|à|a|to|ou)\\s*($_numberPattern))?',
    caseSensitive: false);

/// Convertit un nombre écrit (« 1/2 », « 1,5 », « 1 ½ ») en double.
double? parseNumber(String raw) {
  var s = raw.trim().replaceAll(',', '.');
  if (s.isEmpty) return null;
  // Entier + fraction unicode : « 1½ » ou « 1 ½ »
  final uni = RegExp(r'^(\d+)?\s*([½⅓⅔¼¾⅕⅖⅗⅘⅙⅚⅛⅜⅝⅞])$').firstMatch(s);
  if (uni != null) {
    final whole = uni.group(1) == null ? 0 : int.parse(uni.group(1)!);
    return whole + unicodeFractions[uni.group(2)!]!;
  }
  // Nombre mixte : « 1 1/2 »
  final mixed = RegExp(r'^(\d+)\s+(\d+)\s*/\s*(\d+)$').firstMatch(s);
  if (mixed != null) {
    final den = int.parse(mixed.group(3)!);
    if (den == 0) return null;
    return int.parse(mixed.group(1)!) + int.parse(mixed.group(2)!) / den;
  }
  final frac = RegExp(r'^(\d+)\s*/\s*(\d+)$').firstMatch(s);
  if (frac != null) {
    final den = int.parse(frac.group(2)!);
    if (den == 0) return null;
    return int.parse(frac.group(1)!) / den;
  }
  return double.tryParse(s);
}

/// Cherche une quantité au début du texte.
QuantityMatch? matchLeadingQuantity(String text) {
  final m = _leadingQuantity.firstMatch(text);
  if (m != null) {
    final v = parseNumber(m.group(1)!);
    if (v == null) return null;
    final max = m.group(2) == null ? null : parseNumber(m.group(2)!);
    // Évite de prendre « 2 à » sans second nombre
    return QuantityMatch(v, max != null && max > v ? max : null, m.end);
  }
  final w = RegExp(r'^\s*([a-zA-Zéè]+)\b').firstMatch(text);
  if (w != null) {
    final word = w.group(1)!.toLowerCase();
    final v = _wordNumbers[word];
    if (v != null) return QuantityMatch(v, null, w.end);
  }
  return null;
}

final _niceFractions = <double, String>{
  0.125: '⅛', 0.25: '¼', 1 / 3: '⅓', 0.375: '⅜', 0.5: '½', 0.625: '⅝',
  2 / 3: '⅔', 0.75: '¾', 0.875: '⅞',
};

/// Met en forme un nombre pour l'affichage : 0.5 → « ½ », 1.25 → « 1 ¼ »,
/// 2.4 → « 2,4 », 150.0 → « 150 ».
String formatNumber(double value, {bool useFractions = true}) {
  if (value.isNaN || value.isInfinite) return '';
  if (value >= 20 || !useFractions) {
    return _formatDecimal(value, value >= 100 ? 0 : (value >= 20 ? 0 : 2));
  }
  final whole = value.floor();
  final frac = value - whole;
  if (frac < 0.03) return '$whole';
  if (frac > 0.97) return '${whole + 1}';
  for (final entry in _niceFractions.entries) {
    if ((frac - entry.key).abs() < 0.012) {
      return whole == 0 ? entry.value : '$whole ${entry.value}';
    }
  }
  return _formatDecimal(value, 2);
}

String _formatDecimal(double v, int decimals) {
  var s = v.toStringAsFixed(decimals);
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }
  return s.replaceAll('.', ',');
}

/// Arrondi « de cuisine » : évite 333,33 g.
double roundForKitchen(double v) {
  if (v >= 1000) return (v / 10).round() * 10;
  if (v >= 100) return (v / 5).round() * 5;
  if (v >= 20) return v.roundToDouble();
  if (v >= 5) return (v * 2).round() / 2;
  return v;
}
