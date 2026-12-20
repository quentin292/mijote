/// Détection de doublons : URL, titre, ingrédients, source.
library;

import '../core/utils/text.dart';
import 'models.dart';

class DuplicateCandidate {
  const DuplicateCandidate(this.recipe, this.score, this.reasons);
  final Recipe recipe;
  final double score;
  final List<String> reasons;
}

/// Normalise une URL : sans protocole, « www », paramètres de suivi, ni « / » final.
String normalizeUrl(String url) {
  var u = url.trim();
  final parsed = Uri.tryParse(u);
  if (parsed == null || parsed.host.isEmpty) return u.toLowerCase();
  var host = parsed.host.toLowerCase().replaceFirst(RegExp(r'^(www\.|m\.|mobile\.)'), '');
  if (host == 'youtu.be') {
    return 'youtube.com/watch?v=${parsed.pathSegments.firstOrNull ?? ''}';
  }
  final keep = <String, String>{};
  parsed.queryParameters.forEach((k, v) {
    if (host.contains('youtube') && k == 'v') keep[k] = v;
  });
  var path = parsed.path.replaceAll(RegExp(r'/+$'), '');
  if (host.contains('youtube') && path.startsWith('/shorts/')) {
    return 'youtube.com/watch?v=${path.substring(8)}';
  }
  final q = keep.isEmpty ? '' : '?${keep.entries.map((e) => '${e.key}=${e.value}').join('&')}';
  return '$host$path$q';
}

List<DuplicateCandidate> findDuplicates(Recipe candidate, Iterable<Recipe> library) {
  final out = <DuplicateCandidate>[];
  final url = candidate.sourceUrl == null ? null : normalizeUrl(candidate.sourceUrl!);
  final ingKeys = candidate.ingredients.map((i) => ingredientKey(i.name)).where((k) => k.isNotEmpty).toSet();
  for (final r in library) {
    if (r.id == candidate.id || r.deleted) continue;
    final reasons = <String>[];
    var score = 0.0;
    if (url != null && r.sourceUrl != null && normalizeUrl(r.sourceUrl!) == url) {
      score += 1;
      reasons.add('Même lien d\'origine');
    }
    final ts = titleSimilarity(candidate.title, r.title);
    if (ts > 0.55) {
      score += ts * 0.6;
      reasons.add('Titre très proche');
    }
    if (ingKeys.length >= 3) {
      final other = r.ingredients.map((i) => ingredientKey(i.name)).where((k) => k.isNotEmpty).toSet();
      final js = jaccard(ingKeys, other);
      if (js > 0.6) {
        score += js * 0.5;
        reasons.add('Ingrédients similaires (${(js * 100).round()} %)');
      }
    }
    if (score >= 0.6) out.add(DuplicateCandidate(r, score, reasons));
  }
  out.sort((a, b) => b.score.compareTo(a.score));
  return out;
}

/// Fusion : conserve l'existant et complète avec ce qui manque dans le nouvel import.
Recipe mergeRecipes(Recipe existing, Recipe incoming) {
  final m = existing.copy();
  if (m.title.trim().isEmpty) m.title = incoming.title;
  m.description ??= incoming.description;
  m.sourceUrl ??= incoming.sourceUrl;
  m.imageFile ??= incoming.imageFile;
  m.imageUrl ??= incoming.imageUrl;
  m.videoUrl ??= incoming.videoUrl;
  m.servings ??= incoming.servings;
  m.prepMinutes ??= incoming.prepMinutes;
  m.cookMinutes ??= incoming.cookMinutes;
  m.totalMinutes ??= incoming.totalMinutes;
  m.difficulty ??= incoming.difficulty;
  if (m.ingredients.isEmpty) {
    m.ingredients = incoming.ingredients;
  } else {
    final keys = m.ingredients.map((i) => ingredientKey(i.name)).toSet();
    for (final i in incoming.ingredients) {
      if (!keys.contains(ingredientKey(i.name))) m.ingredients.add(i);
    }
  }
  if (m.steps.isEmpty) m.steps = incoming.steps;
  m.categoryIds = {...m.categoryIds, ...incoming.categoryIds};
  m.tagIds = {...m.tagIds, ...incoming.tagIds};
  if (incoming.notes != null && incoming.notes!.isNotEmpty && incoming.notes != m.notes) {
    m.notes = [m.notes, incoming.notes].whereType<String>().where((s) => s.isNotEmpty).join('\n\n');
  }
  return m;
}
