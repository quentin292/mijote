/// Regroupe les ingrédients de plusieurs recettes en une liste de courses :
/// mêmes ingrédients fusionnés, quantités compatibles additionnées,
/// quantités incompatibles conservées séparément (jamais perdues).
library;

import '../core/utils/text.dart';
import 'aisles.dart';
import 'ingredient_parser.dart';
import 'models.dart';
import 'quantity.dart';
import 'units.dart';

/// Une recette choisie avec son facteur de portions.
class ShoppingSource {
  const ShoppingSource(this.recipe, {this.factor = 1});
  final Recipe recipe;
  final double factor;
}

class _Bucket {
  _Bucket(this.displayName);
  String displayName;
  double massG = 0;
  bool hasMass = false;
  double volumeMl = 0;
  bool hasVolume = false;
  final Map<String, double> others = {}; // unité → quantité
  double count = 0;
  bool hasCount = false;
  bool hasUnquantified = false;
  final Set<String> recipeIds = {};
}

List<ShoppingItem> aggregateIngredients(List<ShoppingSource> sources) {
  final buckets = <String, _Bucket>{};
  final order = <String>[];
  for (final src in sources) {
    for (final ing in src.recipe.ingredients) {
      final key = ingredientKey(ing.name);
      if (key.isEmpty) continue;
      final b = buckets.putIfAbsent(key, () {
        order.add(key);
        return _Bucket(capitalize(ing.name.trim()));
      });
      b.recipeIds.add(src.recipe.id);
      final q = ing.quantity == null ? null : ing.quantity! * src.factor;
      if (q == null) {
        b.hasUnquantified = true;
        continue;
      }
      final u = ing.unit == null ? null : unitById[ing.unit];
      if (ing.unit == null || ing.unit!.isEmpty) {
        b.count += q;
        b.hasCount = true;
      } else if (u != null && u.dimension == UnitDimension.mass) {
        b.massG += q * u.toBase;
        b.hasMass = true;
      } else if (u != null && u.dimension == UnitDimension.volume &&
          !(u.id == 'cas' || u.id == 'cac' || u.id == 'tasse' || u.id == 'verre')) {
        b.volumeMl += q * u.toBase;
        b.hasVolume = true;
      } else {
        b.others.update(ing.unit!, (v) => v + q, ifAbsent: () => q);
      }
    }
  }

  final items = <ShoppingItem>[];
  var pos = 0;
  for (final key in order) {
    final b = buckets[key]!;
    final parts = <(double, String?)>[];
    if (b.hasMass) {
      final (v, u) = humanize(b.massG, UnitDimension.mass);
      parts.add((v, u));
    }
    if (b.hasVolume) {
      final (v, u) = humanize(b.volumeMl, UnitDimension.volume);
      parts.add((v, u));
    }
    if (b.hasCount) parts.add((b.count, null));
    b.others.forEach((u, v) => parts.add((v, u)));

    double? qty;
    String? unit;
    final extra = <String>[];
    if (parts.isNotEmpty) {
      qty = parts.first.$1;
      unit = parts.first.$2;
      for (final p in parts.skip(1)) {
        extra.add(formatQuantity(Ingredient(name: '', quantity: p.$1, unit: p.$2)));
      }
    }
    if (b.hasUnquantified && parts.isNotEmpty) extra.add('quantité non précisée');
    items.add(ShoppingItem(
      name: b.displayName,
      quantity: qty == null ? null : _round(qty, unit),
      unit: unit,
      aisle: guessAisle(b.displayName),
      sourceRecipeIds: b.recipeIds.toList(),
      detail: extra.isEmpty ? null : '+ ${extra.join(' + ')}',
      position: pos++,
    ));
  }
  return items;
}

double _round(double v, String? unit) {
  if (unit == 'g' || unit == 'ml') return roundForKitchen(v);
  return (v * 100).round() / 100;
}

/// Fusionne de nouveaux articles dans une liste existante (non cochés).
List<ShoppingItem> mergeIntoList(List<ShoppingItem> existing, List<ShoppingItem> incoming) {
  final result = [...existing];
  for (final inc in incoming) {
    final key = ingredientKey(inc.name);
    final match = result.where((e) => !e.checked && !e.deleted && ingredientKey(e.name) == key).firstOrNull;
    if (match == null) {
      inc.position = result.length;
      result.add(inc);
      continue;
    }
    final sameUnit = match.unit == inc.unit;
    final convertible = match.unit != null && inc.unit != null &&
        convert(1, inc.unit!, match.unit!) != null;
    if (match.quantity != null && inc.quantity != null && (sameUnit || convertible)) {
      final add = sameUnit ? inc.quantity! : convert(inc.quantity!, inc.unit!, match.unit!)!;
      match.quantity = _round(match.quantity! + add, match.unit);
    } else if (inc.quantity != null) {
      final txt = formatQuantity(Ingredient(name: '', quantity: inc.quantity, unit: inc.unit));
      match.detail = match.detail == null ? '+ $txt' : '${match.detail} + $txt';
    }
    if (inc.detail != null) {
      match.detail = match.detail == null ? inc.detail : '${match.detail} ${inc.detail}';
    }
    match.sourceRecipeIds = {...match.sourceRecipeIds, ...inc.sourceRecipeIds}.toList();
  }
  return result;
}

String formatShoppingQuantity(ShoppingItem item) {
  if (item.quantity == null) return '';
  return formatQuantity(Ingredient(name: '', quantity: item.quantity, unit: item.unit));
}

/// Utilisé pour formater sans unité.
String formatPlain(double v) => formatNumber(v);
