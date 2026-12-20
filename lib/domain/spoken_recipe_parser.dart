/// Analyse d'une recette **dite à voix haute** (transcription d'une vidéo).
///
/// Une transcription n'a ni liste ni numéros : on repère les mentions
/// « quantité (+ unité) + ingrédient » et les phrases d'action. Tout ce qui
/// en sort est marqué « à vérifier » : rien n'est inventé, mais l'oral est
/// moins fiable qu'un texte écrit.
library;

import '../core/utils/text.dart';
import 'ingredient_parser.dart';
import 'models.dart';
import 'recipe_text_parser.dart';
import 'units.dart';

const spokenWarning = 'Ingrédients et étapes déduits de l\'audio de la vidéo : vérifiez chaque quantité.';

final _quantityStart = RegExp(
  r"(?<![\p{L}\d])(\d+(?:[.,]\d+)?|½|¼|¾|une?|deux|trois|quatre|cinq|six|sept|huit|neuf|dix|douze|quinze|vingt|trente|quarante|cinquante|soixante|cent|deux cents|trois cents|demi|une demi)(?![\p{L}\d])",
  caseSensitive: false,
  unicode: true,
);

final _clauseSplit = RegExp(r'[,;:]|\s(?:et|puis|ensuite|apr[eè]s|avec|pendant|jusqu)\s', caseSensitive: false);
final _nameStop = RegExp(
  r"\s(?:dans|avec|sur|sous|au|aux|à|pour|que|qu'|qui|on|tu|je|vous|il|elle|c'est|bien|tout|ici|là|comme|en|jusqu|petit|doucement|délicatement|progressivement)(?=[\s']|$).*$",
  caseSensitive: false,
);
const _timeOrTemp = {'minute', 'minutes', 'min', 'heure', 'heures', 'h', 'seconde', 'secondes', 'degre', 'degres', 'fois', 'jour', 'jours', 'ans', 'personne', 'personnes', 'part', 'parts', 'etape', 'facon', 'fois-ci'};
const _utensils = {
  'saladier', 'poele', 'casserole', 'plat', 'moule', 'bol', 'four', 'couteau', 'fouet', 'plaque', 'assiette',
  'cocotte', 'mixeur', 'robot', 'spatule', 'feuille', 'papier', 'film', 'boite', 'recette', 'video', 'abonne',
  'chose', 'petit', 'petite', 'peu', 'coup', 'fois', 'seul', 'seule', 'autre', 'moment', 'bout', 'cote',
};
final _actionVerb = RegExp(
  r"\b(ajout|m[ée]lang|vers|coup|[ée]minc|hach|cuir|cuis|enfourn|pr[ée]chauff|mets|mettez|mettre|met |laiss|fouett|incorpor|assaisonn|sal[eé]|poivr|r[ée]serv|[ée]goutt|revenir|chauff|d[ée]pos|[ée]tal|roul|serv|dress|mix|p[ée]tri|bat|battre|faites|fais|faire|plong|rajout|pos|form|d[ée]coup|r[aâ]p|press|arros|retir|sort|couvr|remu|tourn)",
  caseSensitive: false,
);

ParsedRecipeText parseSpokenRecipe(String transcript) {
  final out = ParsedRecipeText();
  final text = transcript.replaceAll(RegExp(r'\[[^\]]*\]|\([^)]*\)|♪'), ' ');
  final sentences = text
      .split(RegExp(r'(?<=[.!?…])\s+|\n+'))
      .map(cleanSpaces)
      .where((s) => s.length > 2)
      .toList();

  final seen = <String>{};
  for (final s in sentences) {
    for (final clause in s.split(_clauseSplit)) {
      for (final m in _quantityStart.allMatches(clause)) {
        // « pour 4 personnes », « pendant 10 minutes » : pas un ingrédient.
        final before = foldText(clause.substring(0, m.start)).trimRight();
        if (RegExp(r'(?:^|\s)(?:pour|pendant|a|environ|dans|a peu pres)$').hasMatch(before)) continue;
        final ing = _ingredientAt(clause.substring(m.start));
        if (ing == null) continue;
        final key = ingredientKey(ing.name);
        if (key.isEmpty || !seen.add(key)) continue;
        out.ingredients.add(ing);
      }
    }
    final folded = foldText(s);
    if (_actionVerb.hasMatch(folded) && s.split(' ').length >= 4) {
      out.steps.add(RecipeStep(text: _sentence(s), uncertain: true));
    }
    final serv = RegExp(r'pour\s+(\d{1,2}|deux|trois|quatre|cinq|six|huit|dix)\s+(?:personnes|parts|portions)', caseSensitive: false)
        .firstMatch(s);
    if (serv != null && out.servings == null) {
      const words = {'deux': 2, 'trois': 3, 'quatre': 4, 'cinq': 5, 'six': 6, 'huit': 8, 'dix': 10};
      out.servings = int.tryParse(serv.group(1)!) ?? words[serv.group(1)!.toLowerCase()];
    }
  }
  if (out.ingredients.isNotEmpty || out.steps.isNotEmpty) out.warnings.add(spokenWarning);
  return out;
}

Ingredient? _ingredientAt(String fragment) {
  var frag = fragment.replaceFirst(_nameStop, '').trim();
  if (frag.isEmpty) return null;
  final ing = parseIngredientLine(frag);
  if (ing.quantity == null) return null;
  var name = cleanSpaces(ing.name.replaceFirst(RegExp(r"^(?:de |d'|du |des |de la |de l')", caseSensitive: false), ''));
  name = name.replaceAll(RegExp(r'[.!?…]+$'), '').trim();
  final words = name.split(' ').where((w) => w.isNotEmpty).toList();
  if (words.isEmpty || words.length > 4) return null;
  final first = foldText(words.first);
  if (_timeOrTemp.contains(first) || _utensils.contains(first)) return null;
  if (first.length < 3 && words.length == 1) return null;
  if (RegExp(r'^\d').hasMatch(first)) return null;
  // « un/une » seul (sans unité) désigne presque toujours un ustensile ou un geste.
  final rawLead = foldText(frag.split(' ').first);
  if ((rawLead == 'un' || rawLead == 'une') && ing.unit == null) return null;
  if (ing.unit != null) {
    final u = unitById[ing.unit];
    if (u == null) return null;
  }
  return Ingredient(
    quantity: ing.quantity,
    quantityMax: ing.quantityMax,
    unit: ing.unit,
    name: name,
    uncertain: true,
    raw: frag,
  );
}

String _sentence(String s) {
  var t = s.trim();
  t = t.replaceFirst(RegExp(r"^(?:alors|donc|ensuite|et|puis|après|maintenant|voilà|ok|bon)[ ,]+", caseSensitive: false), '');
  t = capitalize(t);
  if (!RegExp(r'[.!?…]$').hasMatch(t)) t = '$t.';
  return t;
}
