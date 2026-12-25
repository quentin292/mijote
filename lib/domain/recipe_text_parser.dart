/// Analyseur local (sans IA) d'un texte de recette désorganisé : légende
/// Instagram/TikTok, description YouTube, texte collé, transcription…
///
/// Principe : on ne devine rien. Chaque ligne est classée en ingrédient,
/// étape, titre de section ou métadonnée. Ce qui est ambigu est signalé.
library;

import '../core/utils/text.dart';
import 'ingredient_parser.dart';
import 'models.dart';

class ParsedRecipeText {
  ParsedRecipeText({
    this.title,
    List<Ingredient>? ingredients,
    List<RecipeStep>? steps,
    this.servings,
    this.prepMinutes,
    this.cookMinutes,
    this.totalMinutes,
    List<String>? warnings,
    this.leftover,
  })  : ingredients = ingredients ?? [],
        steps = steps ?? [],
        warnings = warnings ?? [];

  String? title;
  final List<Ingredient> ingredients;
  final List<RecipeStep> steps;
  int? servings;
  int? prepMinutes;
  int? cookMinutes;
  int? totalMinutes;
  final List<String> warnings;

  /// Texte non classé (conservé dans les notes pour ne rien perdre).
  String? leftover;
}

enum _Section { none, ingredients, steps, other }

final _ingredientHeader = RegExp(
    r'^(?:[^\w]*)(ingr[ée]dients?|ingredients?|il (?:vous )?faut|liste des courses|pour la (?:p[âa]te|sauce|garniture|cr[èe]me|farce|marinade|ganache|d[ée]coration|vinaigrette)[^:]*|for the [^:]+)\s*:?\s*$',
    caseSensitive: false);
final _stepsHeader = RegExp(
    r'^(?:[^\w]*)(pr[ée]paration|[ée]tapes?|instructions?|method|directions|recette|d[ée]roul[ée]|r[ée]alisation|steps?|how to( make)?|progression)\s*:?\s*$',
    caseSensitive: false);
final _numberedStep = RegExp(r'^\s*(?:[ée]tape\s*)?(\d{1,2})\s*[.):\-–]\s*(.+)$',
    caseSensitive: false);
final _emojiNumber = RegExp(r'^\s*([1-9]\u{FE0F}?\u{20E3}|🔟)\s*(.+)$', unicode: true);
final _hashtagLine = RegExp(r'^(\s*#[\p{L}\p{N}_]+\s*)+$', unicode: true);

/// Valeurs nutritionnelles (« 7 g de protéines », « Glucides : 14 g »), qui ne
/// sont pas des ingrédients. « 30 g de protéines en poudre » en est un.
final _nutritionLine = RegExp(
    r'^[^\p{L}\d]*(?:'
    r'[~≈]?\s*\d+(?:[.,]\d+)?\s*(?:k?cal(?:ories?)?|g(?:r|rammes?)?\s*(?:de\s+)?(?:prot(?:[ée]ines?)?|glucides?|lipides?|fibres?|carbs?|fat))'
    r'|(?:k?cal(?:ories?)?|prot[ée]ines?|glucides?|lipides?|fibres?)\s*:?\s*\d+(?:[.,]\d+)?\s*(?:g|k?cal)?'
    r')\s*(?:(?:/|par)\s*[\p{L} ]+)?[.!]?$',
    caseSensitive: false,
    unicode: true);

final _servingsRe = RegExp(
    r'(?:pour|serves?|portions?|personnes?\s*:?)\s*:?\s*(\d{1,2})\s*(?:personnes?|pers\.?|parts?|portions?|people|servings?)?',
    caseSensitive: false);
final _servingsRe2 = RegExp(r'(\d{1,2})\s*(?:personnes|pers\.|parts|portions|servings|people)\b',
    caseSensitive: false);

int? _minutesFrom(String s) {
  final h = RegExp(r'(\d+)\s*h(?:eures?|ours?|rs?)?\s*(\d+)?', caseSensitive: false).firstMatch(s);
  if (h != null) {
    return int.parse(h.group(1)!) * 60 + (h.group(2) == null ? 0 : int.parse(h.group(2)!));
  }
  final m = RegExp(r'(\d+)\s*(?:min|mn|minutes?)', caseSensitive: false).firstMatch(s);
  if (m != null) return int.parse(m.group(1)!);
  return null;
}

ParsedRecipeText parseRecipeText(String input, {String? fallbackTitle}) {
  final result = ParsedRecipeText();
  final lines = input
      .replaceAll('\r', '')
      .split('\n')
      .map(cleanSpaces)
      .toList();

  // Les légendes mettent parfois tout sur une ligne : « Ingrédients : 200g farine, 2 œufs… »
  final expanded = <String>[];
  for (final l in lines) {
    final m = RegExp(r'^(ingr[ée]dients?|ingredients?)\s*:\s*(.{20,})$', caseSensitive: false).firstMatch(l);
    if (m != null) {
      expanded.add('Ingrédients :');
      expanded.addAll(m.group(2)!.split(RegExp(r'\s*[,;•]\s*|\s+-\s+')).where((e) => e.trim().isNotEmpty));
      continue;
    }
    final s = RegExp(r'^(pr[ée]paration|[ée]tapes?|instructions?)\s*:\s*(.{20,})$', caseSensitive: false).firstMatch(l);
    if (s != null) {
      expanded.add('Préparation :');
      expanded.addAll(s.group(2)!.split(RegExp(r'(?<=[.!])\s+(?=[A-ZÀ-Ý0-9])')));
      continue;
    }
    expanded.add(l);
  }

  var section = _Section.none;
  String? subSection;
  final leftover = <String>[];
  var sawIngredientHeader = false;
  var sawStepsHeader = false;

  for (var i = 0; i < expanded.length; i++) {
    final line = expanded[i];
    if (line.isEmpty) continue;
    if (_hashtagLine.hasMatch(line) || _nutritionLine.hasMatch(line)) continue;

    // Métadonnées : portions et temps, quelle que soit la section.
    final folded = foldText(line);
    if (result.servings == null && line.length < 60) {
      final sm = _servingsRe.firstMatch(line) ?? _servingsRe2.firstMatch(line);
      if (sm != null && !looksLikeIngredient(line)) {
        result.servings = int.tryParse(sm.group(1)!);
        continue;
      }
    }
    if (line.length < 70 && RegExp(r'(pr[ée]paration|prep)\s*(time)?\s*:?\s*\d', caseSensitive: false).hasMatch(line)) {
      result.prepMinutes ??= _minutesFrom(line);
      if (!RegExp(r'cuisson|cook', caseSensitive: false).hasMatch(line)) continue;
    }
    if (line.length < 70 && RegExp(r'(cuisson|cook(ing)?)\s*(time)?\s*:?\s*\d', caseSensitive: false).hasMatch(line)) {
      final idx = folded.indexOf(RegExp(r'cuisson|cook'));
      result.cookMinutes ??= _minutesFrom(line.substring(idx < 0 ? 0 : idx));
      continue;
    }
    if (line.length < 50 && RegExp(r'(temps total|total time|total)\s*:?\s*\d', caseSensitive: false).hasMatch(line)) {
      result.totalMinutes ??= _minutesFrom(line);
      continue;
    }

    if (_ingredientHeader.hasMatch(line)) {
      section = _Section.ingredients;
      sawIngredientHeader = true;
      final h = _ingredientHeader.firstMatch(line)!.group(1)!;
      final isSub = RegExp(r'^(pour|for)', caseSensitive: false).hasMatch(h);
      subSection = isSub ? capitalize(h.trim()) : null;
      continue;
    }
    if (_stepsHeader.hasMatch(line)) {
      section = _Section.steps;
      sawStepsHeader = true;
      continue;
    }

    // Sous-section libre (« Pâte : », « Sauce : ») dans les ingrédients.
    if (section == _Section.ingredients &&
        RegExp(r'^[^\d:]{2,30}:\s*$').hasMatch(line)) {
      subSection = capitalize(line.replaceAll(':', '').trim());
      continue;
    }

    final numbered = _numberedStep.firstMatch(line) ?? _emojiNumber.firstMatch(line);
    if (numbered != null) {
      final body = numbered.group(2)!.trim();
      // « 1. 200 g de farine » dans la section ingrédients reste un ingrédient.
      if (section == _Section.ingredients && looksLikeIngredient(body)) {
        result.ingredients.add(parseIngredientLine(body, section: subSection));
        continue;
      }
      if (body.length > 12) {
        if (section != _Section.steps) section = _Section.steps;
        result.steps.add(RecipeStep(text: _cleanStep(body)));
        continue;
      }
    }

    switch (section) {
      case _Section.ingredients:
        if (looksLikeIngredient(line) || line.length <= 45) {
          result.ingredients.add(parseIngredientLine(line, section: subSection));
        } else {
          // Longue phrase dans la section ingrédients : probablement une étape.
          section = _Section.steps;
          result.steps.add(RecipeStep(text: _cleanStep(line), uncertain: !sawStepsHeader));
        }
      case _Section.steps:
        if (line.length < 4) continue;
        // Phrase de conclusion promotionnelle : on la garde en reste.
        if (_isPromo(line)) {
          leftover.add(line);
          continue;
        }
        result.steps.add(RecipeStep(text: _cleanStep(line)));
      case _Section.none:
      case _Section.other:
        if (result.title == null && i < 3 && line.length <= 80 && !looksLikeIngredient(line) && !_isPromo(line)) {
          result.title = _cleanTitle(line);
          continue;
        }
        if (looksLikeIngredient(line)) {
          // Ingrédient hors section : on le prend mais on le signale.
          final ing = parseIngredientLine(line);
          ing.uncertain = !sawIngredientHeader;
          result.ingredients.add(ing);
        } else {
          leftover.add(line);
        }
    }
  }

  result.title ??= fallbackTitle;

  // Sans en-tête d'étapes, les longues phrases restantes peuvent être des étapes.
  if (result.steps.isEmpty && leftover.isNotEmpty && result.ingredients.isNotEmpty) {
    final candidates = leftover.where((l) => l.length > 25 && !_isPromo(l)).toList();
    if (candidates.isNotEmpty) {
      for (final c in candidates) {
        result.steps.add(RecipeStep(text: _cleanStep(c), uncertain: true));
      }
      leftover.removeWhere(candidates.contains);
      result.warnings.add('Les étapes ont été déduites du texte : vérifiez-les.');
    }
  }

  if (result.ingredients.any((i) => i.uncertain)) {
    result.warnings.add('Certains ingrédients ont été repérés hors d\'une liste : vérifiez-les.');
  }
  if (result.ingredients.isNotEmpty && result.ingredients.every((i) => i.quantity == null)) {
    result.warnings.add('Aucune quantité n\'a été trouvée dans la source.');
  }
  if (leftover.isNotEmpty) result.leftover = leftover.join('\n');
  return result;
}

bool _isPromo(String line) => RegExp(
        r'(abonne|follow|lien en bio|link in bio|partage|share|enregistre|save this|commente|comment|tag|identifie|like|❤️|👇|dm me|code promo)',
        caseSensitive: false)
    .hasMatch(line) && line.length < 140;

String _cleanStep(String s) {
  var t = stripBullet(s);
  t = t.replaceFirst(RegExp(r'^(?:[ée]tape\s*\d+\s*[:.\-–]?\s*)', caseSensitive: false), '');
  return capitalize(t.trim());
}

String _cleanTitle(String s) {
  var t = s.replaceAll(RegExp(r'#[\p{L}\p{N}_]+', unicode: true), '');
  t = t.replaceAll(RegExp(r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE0F}]', unicode: true), '');
  t = cleanSpaces(t).replaceAll(RegExp(r'[:\-–|]+$'), '').trim();
  return capitalize(t);
}
