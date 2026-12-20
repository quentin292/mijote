/// Extraction des recettes structurées schema.org (JSON-LD et microdonnées),
/// publiées par la grande majorité des sites de cuisine.
library;

import 'package:html/dom.dart';

import '../core/utils/text.dart';
import '../domain/ingredient_parser.dart';
import '../domain/models.dart';
import 'html_meta.dart';

class SchemaRecipe {
  String? name;
  String? description;
  String? image;
  String? author;
  String? video;
  int? servings;
  int? prepMinutes;
  int? cookMinutes;
  int? totalMinutes;
  List<String> ingredientLines = [];
  List<RecipeStep> steps = [];
  List<String> keywords = [];
  String? category;
  String? cuisine;
}

/// Durée ISO 8601 (« PT1H30M », « P0DT0H20M ») → minutes.
int? parseIsoDuration(dynamic v) {
  if (v is! String || v.isEmpty) return null;
  final m = RegExp(r'^P(?:(\d+)D)?(?:T(?:(\d+(?:\.\d+)?)H)?(?:(\d+(?:\.\d+)?)M)?(?:(\d+)S)?)?$', caseSensitive: false)
      .firstMatch(v.trim());
  if (m == null) {
    final n = int.tryParse(v.replaceAll(RegExp(r'\D'), ''));
    return (n != null && n > 0 && n < 2000) ? n : null;
  }
  final d = int.tryParse(m.group(1) ?? '') ?? 0;
  final h = double.tryParse(m.group(2) ?? '') ?? 0;
  final min = double.tryParse(m.group(3) ?? '') ?? 0;
  final total = (d * 1440 + h * 60 + min).round();
  return total > 0 ? total : null;
}

int? parseYield(dynamic v) {
  if (v is num) return v.toInt();
  if (v is List && v.isNotEmpty) {
    for (final e in v) {
      final r = parseYield(e);
      if (r != null) return r;
    }
    return null;
  }
  if (v is String) {
    final m = RegExp(r'(\d+)').firstMatch(v);
    if (m != null) {
      final n = int.parse(m.group(1)!);
      return n > 0 && n < 100 ? n : null;
    }
  }
  return null;
}

String? _string(dynamic v) {
  if (v == null) return null;
  if (v is String) return v.trim().isEmpty ? null : decodeEntities(cleanSpaces(v));
  if (v is List && v.isNotEmpty) return _string(v.first);
  if (v is Map) return _string(v['name'] ?? v['@value'] ?? v['text']);
  return v.toString();
}

String? _image(dynamic v) {
  if (v == null) return null;
  if (v is String) return v;
  if (v is List) {
    // On préfère la plus grande image disponible.
    String? best;
    var bestW = -1;
    for (final e in v) {
      final url = _image(e);
      final w = e is Map ? int.tryParse('${e['width'] ?? ''}') ?? 0 : 0;
      if (url != null && w > bestW) {
        best = url;
        bestW = w;
      }
    }
    return best;
  }
  if (v is Map) return _string(v['url'] ?? v['contentUrl'] ?? v['@id']);
  return null;
}

bool _isRecipeType(dynamic t) {
  if (t is String) return t.toLowerCase() == 'recipe' || t.endsWith('/Recipe');
  if (t is List) return t.any(_isRecipeType);
  return false;
}

Map<String, dynamic>? _findRecipeNode(dynamic node) {
  if (node is Map) {
    final m = Map<String, dynamic>.from(node);
    if (_isRecipeType(m['@type'])) return m;
    for (final key in ['@graph', 'mainEntity', 'mainEntityOfPage', 'itemListElement', 'item']) {
      final r = _findRecipeNode(m[key]);
      if (r != null) return r;
    }
  } else if (node is List) {
    for (final e in node) {
      final r = _findRecipeNode(e);
      if (r != null) return r;
    }
  }
  return null;
}

List<RecipeStep> _parseInstructions(dynamic v, {String? section}) {
  final out = <RecipeStep>[];
  if (v == null) return out;
  if (v is String) {
    var text = decodeEntities(v);
    // Instructions en HTML ou en un seul bloc
    if (text.contains('<')) {
      text = parseHtml(text).body?.text ?? text;
    }
    final parts = text
        .split(RegExp(r'\n+|(?<=\.)\s+(?=\d+[.)]\s)'))
        .map((s) => cleanSpaces(s).replaceFirst(RegExp(r'^\d+[.)]\s*'), ''))
        .where((s) => s.length > 2);
    for (final p in parts) {
      out.add(RecipeStep(text: p, section: section));
    }
    return out;
  }
  if (v is List) {
    for (final e in v) {
      out.addAll(_parseInstructions(e, section: section));
    }
    return out;
  }
  if (v is Map) {
    final type = '${v['@type']}';
    if (type.contains('HowToSection')) {
      final name = _string(v['name']);
      out.addAll(_parseInstructions(v['itemListElement'] ?? v['steps'], section: name));
    } else {
      final text = _string(v['text']) ?? _string(v['name']);
      if (text != null) {
        out.addAll(_parseInstructions(text, section: section));
      } else if (v['itemListElement'] != null) {
        out.addAll(_parseInstructions(v['itemListElement'], section: section));
      }
    }
  }
  return out;
}

SchemaRecipe? extractSchemaRecipe(Document d) {
  Map<String, dynamic>? node;
  for (final block in extractJsonLd(d)) {
    node = _findRecipeNode(block);
    if (node != null) break;
  }
  if (node != null) return _fromJsonLd(node);
  return _fromMicrodata(d);
}

SchemaRecipe _fromJsonLd(Map<String, dynamic> n) {
  final r = SchemaRecipe()
    ..name = _string(n['name']) ?? _string(n['headline'])
    ..description = _string(n['description'])
    ..image = _image(n['image']) ?? _image(n['thumbnailUrl'])
    ..author = _string(n['author'])
    ..servings = parseYield(n['recipeYield'] ?? n['yield'])
    ..prepMinutes = parseIsoDuration(n['prepTime'])
    ..cookMinutes = parseIsoDuration(n['cookTime'])
    ..totalMinutes = parseIsoDuration(n['totalTime'])
    ..category = _string(n['recipeCategory'])
    ..cuisine = _string(n['recipeCuisine']);
  final ing = n['recipeIngredient'] ?? n['ingredients'];
  if (ing is List) {
    r.ingredientLines = ing.map(_string).whereType<String>().toList();
  } else if (ing is String) {
    r.ingredientLines = ing.split(RegExp(r'\n|,(?=\s*\d)')).map(cleanSpaces).where((s) => s.isNotEmpty).toList();
  }
  r.steps = _parseInstructions(n['recipeInstructions']);
  final video = n['video'];
  if (video is Map) {
    r.video = _string(video['embedUrl']) ?? _string(video['contentUrl']);
  } else if (video is List && video.isNotEmpty && video.first is Map) {
    r.video = _string((video.first as Map)['embedUrl']) ?? _string((video.first as Map)['contentUrl']);
  }
  final kw = n['keywords'];
  if (kw is String) {
    r.keywords = kw.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  } else if (kw is List) {
    r.keywords = kw.map((e) => '$e'.trim()).toList();
  }
  return r;
}

SchemaRecipe? _fromMicrodata(Document d) {
  final scope = d.querySelector('[itemtype*="schema.org/Recipe"]');
  if (scope == null) return null;
  String? prop(String name, {String attr = 'content'}) {
    final el = scope.querySelector('[itemprop="$name"]');
    if (el == null) return null;
    return el.attributes[attr] ?? el.attributes['content'] ?? el.attributes['src'] ?? cleanSpaces(el.text);
  }

  final r = SchemaRecipe()
    ..name = prop('name')
    ..description = prop('description')
    ..image = prop('image', attr: 'src')
    ..servings = parseYield(prop('recipeYield'))
    ..prepMinutes = parseIsoDuration(scope.querySelector('[itemprop="prepTime"]')?.attributes['content'] ?? scope.querySelector('[itemprop="prepTime"]')?.attributes['datetime'])
    ..cookMinutes = parseIsoDuration(scope.querySelector('[itemprop="cookTime"]')?.attributes['content'] ?? scope.querySelector('[itemprop="cookTime"]')?.attributes['datetime'])
    ..totalMinutes = parseIsoDuration(scope.querySelector('[itemprop="totalTime"]')?.attributes['content'] ?? scope.querySelector('[itemprop="totalTime"]')?.attributes['datetime']);
  r.ingredientLines = scope
      .querySelectorAll('[itemprop="recipeIngredient"], [itemprop="ingredients"]')
      .map((e) => cleanSpaces(e.text))
      .where((s) => s.isNotEmpty)
      .toList();
  final instr = scope.querySelectorAll('[itemprop="recipeInstructions"]');
  for (final e in instr) {
    final lis = e.querySelectorAll('li');
    if (lis.isNotEmpty) {
      r.steps.addAll(lis.map((l) => RecipeStep(text: cleanSpaces(l.text))).where((s) => s.text.isNotEmpty));
    } else {
      r.steps.addAll(_parseInstructions(e.text));
    }
  }
  if (r.name == null && r.ingredientLines.isEmpty) return null;
  return r;
}

/// Convertit les lignes d'ingrédients en ingrédients structurés.
List<Ingredient> ingredientsFromLines(List<String> lines) {
  final out = <Ingredient>[];
  String? section;
  for (final l in lines) {
    final t = cleanSpaces(l);
    if (t.isEmpty) continue;
    // Certains sites mettent des intitulés de section dans la liste.
    if (RegExp(r'^(pour |for )?.{2,30}:\s*$', caseSensitive: false).hasMatch(t)) {
      section = capitalize(t.replaceAll(':', '').trim());
      continue;
    }
    out.add(parseIngredientLine(t, section: section));
  }
  return out;
}
