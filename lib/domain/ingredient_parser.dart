/// Analyse d'une ligne d'ingrédient en texte libre :
/// « 300 g de pâtes » → quantité 300, unité g, nom « pâtes ».
library;

import '../core/utils/text.dart';
import 'models.dart';
import 'quantity.dart';
import 'units.dart';

final _bullet = RegExp(r'^\s*(?:[-–—•*·▪►✓✔☐□○●🔸🔹▫️]+|\d+[.)]\s+(?=\D))\s*');
final _emojiLead = RegExp(
    r'^[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE0F}\u{200D}\s]+',
    unicode: true);

/// Nettoie les puces et emojis d'une ligne.
String stripBullet(String line) {
  var s = line.replaceFirst(_emojiLead, '');
  s = s.replaceFirst(_bullet, '');
  return cleanSpaces(s);
}

Ingredient parseIngredientLine(String rawLine, {String? section}) {
  final raw = cleanSpaces(rawLine);
  var text = stripBullet(raw);
  double? qty;
  double? qtyMax;
  String? unit;

  final q = matchLeadingQuantity(text);
  if (q != null) {
    qty = q.value;
    qtyMax = q.max;
    text = text.substring(q.length).trimLeft();
    // « 2 x 100 g » → on garde la première forme simple
    final u = matchLeadingUnit(text);
    if (u != null) {
      unit = u.unitId;
      text = text.substring(u.length).trimLeft();
    }
  } else {
    // Format « Farine : 200 g » ou « Farine - 200g »
    final m = RegExp(r'^(.+?)\s*[:–-]\s*(.+)$').firstMatch(text);
    if (m != null) {
      final tail = m.group(2)!;
      final q2 = matchLeadingQuantity(tail);
      if (q2 != null) {
        final rest = tail.substring(q2.length).trimLeft();
        final u2 = matchLeadingUnit(rest);
        final after = u2 == null ? rest : rest.substring(u2.length).trim();
        if (after.isEmpty || after.length < 15) {
          qty = q2.value;
          qtyMax = q2.max;
          unit = u2?.unitId;
          text = m.group(1)!.trim() + (after.isEmpty ? '' : ' $after');
        }
      }
    }
    // Format « Sel, poivre » → pas de quantité.
  }

  // Retire « de », « d' » après l'unité.
  text = text.replaceFirst(RegExp(r"^(?:de\s+|d['’]\s*|of\s+)", caseSensitive: false), '');

  // Note entre parenthèses ou après une virgule (« oignon, émincé »).
  String? note;
  final paren = RegExp(r'\(([^)]*)\)').firstMatch(text);
  if (paren != null) {
    note = paren.group(1)!.trim();
    text = (text.substring(0, paren.start) + text.substring(paren.end)).trim();
  }
  final comma = text.indexOf(',');
  if (comma > 2) {
    final tail = text.substring(comma + 1).trim();
    if (tail.isNotEmpty) note = note == null ? tail : '$note, $tail';
    text = text.substring(0, comma).trim();
  }

  final name = cleanSpaces(text).replaceAll(RegExp(r'[.;]+$'), '');
  return Ingredient(
    quantity: qty,
    quantityMax: qtyMax,
    unit: unit,
    name: name.isEmpty ? raw : capitalizeFirstIfLower(name),
    note: note == null || note.isEmpty ? null : note,
    section: section,
    raw: raw,
  );
}

/// Retire du nom les formules parlées (« un petit peu de persil », « beau filet
/// de poulet », « filet d'huile »). « Filet de poulet » et « petits pois », qui
/// nomment un produit, sont conservés. [Ingredient.raw] garde le texte reçu.
void simplifyIngredient(Ingredient ing) {
  var name = ing.name.replaceFirst(
    RegExp(r"^(?:(?:une?|des|du|de\s+la|les?|la)\s+)?(?:(?:beaux?|belles?|bons?|bonnes?)\s+)+", caseSensitive: false),
    '',
  );
  final vague = RegExp(
    r"^(?:une?\s+)?(?:(?:tout\s+)?(?:petit\s+)?peu\s+(?:de\s+|d['’]\s*)|(?:petit\s+|bon\s+)?filet\s+d['’]\s*(?=huile)|(?:petit\s+|bon\s+)?filet\s+de\s+(?=vinaigre|citron|jus))",
    caseSensitive: false,
  ).firstMatch(name);
  if (vague != null) {
    name = name.substring(vague.end);
    // « 1 filet d'huile » : le 1 comptait le filet, pas l'huile.
    if (ing.unit == null && ing.quantity == 1) ing.quantity = null;
  }
  final drizzle = ing.unit == 'filet' && (ing.quantity ?? 1) == 1;
  if (drizzle && RegExp(r'^(?:huile|vinaigre|citron|jus)', caseSensitive: false).hasMatch(name)) {
    ing.quantity = null;
    ing.unit = null;
  }
  name = name.trim();
  if (name.isEmpty) return;
  ing.name = ing.quantity == null && ing.unit == null ? '${name[0].toUpperCase()}${name.substring(1)}' : name;
}

String capitalizeFirstIfLower(String s) => s; // conserve la casse d'origine

/// Indique si une ligne ressemble à un ingrédient (quantité, unité, puce…).
bool looksLikeIngredient(String line) {
  final s = stripBullet(line);
  if (s.isEmpty || s.length > 90) return false;
  if (matchLeadingQuantity(s) != null) {
    final rest = s.substring(matchLeadingQuantity(s)!.length).trimLeft();
    // « 3 minutes » ou « 180°C » ne sont pas des ingrédients
    if (RegExp(r'^(min|minutes?|h\b|heures?|°|degr|secondes?|personnes?|parts?|portions?|pers)',
            caseSensitive: false)
        .hasMatch(rest)) {
      return false;
    }
    return true;
  }
  if (RegExp(r'^[^:]{2,40}\s*:\s*\d').hasMatch(s)) return true;
  return false;
}

/// Mise en forme lisible d'un ingrédient, avec facteur d'échelle optionnel.
String formatIngredient(Ingredient ing, {double factor = 1}) {
  final qtyText = formatQuantity(ing, factor: factor);
  final parts = <String>[];
  if (qtyText.isNotEmpty) parts.add(qtyText);
  final unitDef = ing.unit == null ? null : unitById[ing.unit];
  var name = ing.name;
  if (qtyText.isNotEmpty && unitDef != null && unitDef.dimension != UnitDimension.count ||
      (unitDef != null && unitDef.dimension == UnitDimension.count)) {
    // « 300 g de pâtes », « 2 gousses d'ail »
    final startsWithVowel = RegExp(r'^[aeiouyhâàéèêîôûœ]', caseSensitive: false)
        .hasMatch(foldText(name));
    name = startsWithVowel ? "d'$name" : 'de $name';
  }
  parts.add(name);
  return parts.join(' ');
}

/// Quantité + unité mises à l'échelle (« 1 ½ c. à soupe »).
String formatQuantity(Ingredient ing, {double factor = 1}) {
  if (ing.quantity == null) {
    final u = ing.unit == null ? null : unitById[ing.unit];
    return u?.singular ?? (ing.unit ?? '');
  }
  var q = ing.quantity! * factor;
  double? qMax = ing.quantityMax == null ? null : ing.quantityMax! * factor;
  final unitDef = ing.unit == null ? null : unitById[ing.unit];
  if (factor != 1 && unitDef != null &&
      (unitDef.dimension == UnitDimension.mass || unitDef.dimension == UnitDimension.volume) &&
      (unitDef.id == 'g' || unitDef.id == 'ml')) {
    q = roundForKitchen(q);
    if (qMax != null) qMax = roundForKitchen(qMax);
  }
  final number = qMax != null
      ? '${formatNumber(q)}–${formatNumber(qMax)}'
      : formatNumber(q);
  if (ing.unit == null || ing.unit!.isEmpty) return number;
  final label = unitDef?.label(qMax ?? q) ?? ing.unit!;
  return '$number $label';
}

/// Texte éditable d'un ingrédient (« 300 g pâtes, cuites »).
String ingredientToText(Ingredient i) {
  // « 250 g de farine » : relu sans perte par parseIngredientLine.
  final parts = formatIngredient(i);
  return i.note == null ? parts : '$parts, ${i.note}';
}
