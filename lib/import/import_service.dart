/// Orchestrateur de l'import d'une recette depuis une URL ou un texte.
///
/// Ordre des méthodes (de la plus fiable à la moins fiable) :
/// 1. Données structurées schema.org (sites de recettes).
/// 2. Contenu public des réseaux (oEmbed, légende, description, sous-titres).
/// 3. Lien vers un site de recette trouvé dans la légende/description.
/// 4. Texte lisible de la page.
/// 5. Analyse locale du texte, puis IA si elle ne suffit pas et si
///    l'utilisateur l'a activée.
/// Claude, s'il est activé, relit chaque import Instagram et TikTok ; pour les
/// autres liens, il n'est appelé qu'à la demande ([ImportService.askClaude]).
/// Le lien original est toujours conservé, même en cas d'échec.
library;

import 'dart:typed_data';

import '../core/utils/text.dart';
import '../domain/models.dart';
import '../domain/recipe_text_parser.dart';
import '../domain/spoken_recipe_parser.dart';
import 'ai/ai_provider.dart';
import 'ai/claude.dart';
import 'media/transcriber.dart';
import 'fetcher.dart';
import 'html_meta.dart';
import 'platform.dart';
import 'schema_org.dart';
import 'social.dart';

class ImportDraft {
  ImportDraft(this.recipe);
  final Recipe recipe;
  final List<String> log = [];
  final List<String> warnings = [];
  Uint8List? imageBytes;
  String? errorMessage;

  /// Texte source non structuré (affiché pour aide à la saisie).
  String? sourceText;

  /// Légende d'une publication, sans la transcription.
  String? caption;

  /// La fiche vient d'une recette structurée ouverte depuis la légende.
  bool fromLinkedSite = false;
  List<String> keywords = [];

  /// Proposés par Claude : catégories de l'utilisateur, et ingrédients
  /// principaux à ajouter comme tags.
  List<String> categories = [];
  List<String> mainIngredients = [];
  String? categoryHint;
  bool usedAi = false;

  /// Transcription de l'audio de la vidéo, si elle a été faite.
  String? transcript;

  ExtractionStatus get status => recipe.extractionStatus;
}

typedef ImportProgress = void Function(String step);

class ImportService {
  ImportService({Fetcher? fetcher, this.ai, this.claude, this.claudeKeyMissing = false, this.comparer, this.categories = const [], this.transcriber}) : fetcher = fetcher ?? Fetcher();
  final Fetcher fetcher;
  final AiProvider? ai;

  /// Claude, si l'utilisateur l'a activé.
  final AiProvider? claude;

  /// Claude est activé, mais sa clé est absente ou illisible.
  final bool claudeKeyMissing;

  /// Compare la recette à d'autres sites, si l'utilisateur l'accepte.
  final ClaudeClient? comparer;

  /// Noms des catégories parmi lesquelles choisir.
  final List<String> categories;

  /// Transcription locale de l'audio (Whisper), si activée par l'utilisateur.
  final Transcriber? transcriber;

  Future<ImportDraft> importUrl(String input, {ImportProgress? onProgress}) async {
    final url = (extractUrl(input) ?? input).trim();
    final platform = detectPlatform(url);
    final recipe = Recipe(sourceUrl: url, sourcePlatform: platform);
    final draft = ImportDraft(recipe);
    onProgress?.call('Analyse du lien ${platform.label}…');
    try {
      switch (platform) {
        case SourcePlatform.website:
        case SourcePlatform.manual:
          await _importWebsite(url, draft, onProgress);
        case SourcePlatform.pinterest:
          await _importPinterest(url, draft, onProgress);
        case SourcePlatform.tiktok:
        case SourcePlatform.instagram:
        case SourcePlatform.facebook:
        case SourcePlatform.youtube:
          await _importSocial(url, platform, draft, onProgress);
          if (_claudeReads(platform) && !draft.fromLinkedSite) await _refineWithClaude(draft, onProgress);
          if (_isClaudePlatform(platform)) await _compare(draft, onProgress);
          if (claudeKeyMissing && _isClaudePlatform(platform)) {
            draft.warnings.add('Claude est activé, mais sa clé est introuvable : enregistrez-la à nouveau dans Paramètres → Import et IA.');
          }
      }
    } on FetchException catch (e) {
      draft.errorMessage = e.message;
      draft.log.add(e.message);
    } catch (e) {
      draft.errorMessage = 'Erreur inattendue pendant l\'analyse : $e';
      draft.log.add(draft.errorMessage!);
    }

    if (recipe.imageUrl != null && draft.imageBytes == null) {
      onProgress?.call('Téléchargement de la photo…');
      draft.imageBytes = await fetcher.getBytes(recipe.imageUrl!);
      if (draft.imageBytes == null) draft.log.add('La photo n\'a pas pu être téléchargée.');
    }
    _finalize(draft);
    return draft;
  }

  /// Import manuel depuis un texte collé (légende copiée, etc.).
  Future<ImportDraft> importText(String text, {String? sourceUrl, ImportProgress? onProgress}) async {
    final platform = sourceUrl == null ? SourcePlatform.manual : detectPlatform(sourceUrl);
    final draft = ImportDraft(Recipe(sourceUrl: sourceUrl, sourcePlatform: platform));
    await _structureText(text, draft, onProgress);
    if (_claudeReads(platform)) await _refineWithClaude(draft, onProgress);
    if (_isClaudePlatform(platform)) await _compare(draft, onProgress);
    _finalize(draft);
    return draft;
  }

  bool _claudeReads(SourcePlatform p) => claude != null && _isClaudePlatform(p);

  bool _isClaudePlatform(SourcePlatform p) => p == SourcePlatform.instagram || p == SourcePlatform.tiktok;

  /// Relecture par Claude demandée par l'utilisateur après un import
  /// incomplet. Lève [AiException] si elle échoue ; la fiche reste alors telle
  /// quelle.
  Future<void> askClaude(ImportDraft draft) async {
    final parsed = await structureWithAi(claude!, _textForClaude(draft));
    if (parsed.ingredients.isEmpty && parsed.steps.isEmpty) {
      throw AiException('Claude n\'a trouvé ni ingrédient ni étape dans ce texte.');
    }
    _applyAi(parsed, draft, 'Claude');
    await _compare(draft, null);
    _finalize(draft);
  }

  /// Recherche de recettes similaires. Un échec laisse la fiche telle quelle.
  Future<void> _compare(ImportDraft draft, ImportProgress? onProgress) async {
    final c = comparer;
    final r = draft.recipe;
    if (c == null || r.ingredients.isEmpty) return;
    onProgress?.call('Comparaison avec des recettes similaires, cela peut prendre une minute…');
    try {
      final found = await c.completeRecipe(r, categories);
      draft.categories = found.categories;
      draft.mainIngredients = found.mainIngredients;
      draft.warnings.addAll(found.warnings);
      for (final line in found.notes) {
        r.notes = _appendNote(r.notes, line);
      }
      final compared = found.notes.where((n) => n.startsWith('Recette comparée')).length;
      draft.log.add(compared == 0
          ? 'Aucune recette assez proche trouvée sur d\'autres sites : aucune quantité reprise.'
          : 'Recette comparée à $compared recette${compared > 1 ? 's' : ''} similaire${compared > 1 ? 's' : ''}.');
      draft.log.add('Coût estimé de la comparaison : ${formatEuros(c.lastCost)}.');
    } on AiException catch (e) {
      draft.log.add('Comparaison impossible : ${e.message}');
      draft.warnings.add('La recette n\'a pas été comparée à d\'autres sites : ${e.message}');
    }
  }

  Future<void> _refineWithClaude(ImportDraft draft, ImportProgress? onProgress) async {
    if (_textForClaude(draft).trim().isEmpty) {
      draft.warnings.add('Claude n\'a pas été appelé : il n\'y avait aucun texte à lire.');
      return;
    }
    onProgress?.call('Relecture par Claude, cela peut prendre une minute…');
    try {
      _applyAi(await structureWithAi(claude!, _textForClaude(draft)), draft, 'Claude', replaceTitle: true);
      final r = draft.recipe;
      if (r.ingredients.isEmpty && r.steps.isEmpty) {
        draft.warnings.add(draft.transcript != null
            ? 'Claude a lu la légende et la transcription, mais elles ne contiennent pas la recette.'
            : 'Claude a lu la légende, mais elle ne contient pas la recette. Si elle est dite dans la vidéo, '
                'activez la transcription dans Paramètres → Import et IA, puis relancez l\'import.');
      }
    } on AiException catch (e) {
      draft.log.add('Claude non utilisé : ${e.message}');
      draft.warnings.add('Claude n\'a pas pu relire la recette : ${e.message}');
    }
  }

  String _textForClaude(ImportDraft d) => d.transcript == null
      ? d.sourceText ?? ''
      : [d.caption, 'Transcription de la vidéo :\n${d.transcript}'].whereType<String>().join('\n\n');

  void _applyAi(ParsedRecipeText parsed, ImportDraft draft, String name, {bool replaceTitle = false}) {
    if (parsed.ingredients.isEmpty && parsed.steps.isEmpty) {
      draft.log.add('$name n\'a rien trouvé de plus dans le texte.');
      return;
    }
    // Les remarques de l'analyse locale portent sur une fiche remplacée.
    draft.warnings.clear();
    final r = draft.recipe;
    if (parsed.ingredients.isNotEmpty) r.ingredients = parsed.ingredients;
    if (parsed.steps.isNotEmpty) r.steps = parsed.steps;
    // Sur un réseau, le titre local est une phrase d'accroche : l'IA donne le
    // nom du plat, à condition qu'il reprenne des mots de la source.
    final title = parsed.title?.trim() ?? '';
    final source = normalizeForMatch('${draft.caption ?? ''} ${draft.sourceText ?? ''} ${draft.transcript ?? ''}');
    if (r.title.isEmpty || (replaceTitle && significantWords(title).any((w) => source.contains(singularize(w))))) {
      r.title = title;
    }
    r.servings ??= parsed.servings;
    r.prepMinutes ??= parsed.prepMinutes;
    r.cookMinutes ??= parsed.cookMinutes;
    draft.warnings.addAll(parsed.warnings);
    draft.usedAi = true;
    draft.errorMessage = null;
    draft.log.add('Texte structuré par $name.');
  }

  Future<void> _importWebsite(String url, ImportDraft draft, ImportProgress? onProgress) async {
    onProgress?.call('Lecture de la page…');
    final page = await fetcher.get(url);
    final doc = parseHtml(page.body);
    final meta = extractMeta(doc, page.finalUrl);
    final r = draft.recipe;
    r.imageUrl ??= meta.image;
    r.sourceAuthor ??= meta.siteName ?? meta.author;
    onProgress?.call('Recherche d\'une recette structurée…');
    final schema = extractSchemaRecipe(doc);
    if (schema != null && (schema.ingredientLines.isNotEmpty || schema.steps.isNotEmpty)) {
      draft.log.add('Recette structurée (schema.org) trouvée sur la page.');
      _applySchema(schema, draft, page.finalUrl);
      if (r.title.isEmpty) r.title = meta.title ?? '';
      return;
    }
    draft.log.add('Pas de recette structurée : analyse du texte de la page.');
    r.title = _cleanSiteTitle(meta.title ?? '');
    r.description = meta.description;
    final text = extractReadableText(doc);
    await _structureText(text, draft, onProgress, keepTitle: true);
  }

  Future<void> _importPinterest(String url, ImportDraft draft, ImportProgress? onProgress) async {
    final social = SocialExtractor(fetcher);
    onProgress?.call('Lecture de l\'épingle Pinterest…');
    final c = await social.pinterest(url);
    draft.log.addAll(c.log);
    final r = draft.recipe;
    r.imageUrl = c.image;
    if (c.sourceLink != null) {
      onProgress?.call('Ouverture du site d\'origine…');
      try {
        final sub = ImportDraft(Recipe(sourceUrl: c.sourceLink));
        await _importWebsite(c.sourceLink!, sub, onProgress);
        _copyContent(sub.recipe, r);
        draft.log.addAll(sub.log);
        draft.warnings.addAll(sub.warnings);
        draft.keywords = sub.keywords;
        draft.categoryHint = sub.categoryHint;
        r.notes = _appendNote(r.notes, 'Recette d\'origine : ${c.sourceLink}');
        if (r.ingredients.isNotEmpty) return;
      } catch (e) {
        draft.log.add('Site d\'origine inaccessible : $e');
      }
    }
    r.title = r.title.isEmpty ? _cleanSiteTitle(c.title ?? '') : r.title;
    if (c.text != null) await _structureText(c.text!, draft, onProgress, keepTitle: r.title.isNotEmpty);
  }

  Future<void> _importSocial(String url, SourcePlatform p, ImportDraft draft, ImportProgress? onProgress) async {
    final social = SocialExtractor(fetcher);
    onProgress?.call('Récupération du contenu public ${p.label}…');
    final c = switch (p) {
      SourcePlatform.tiktok => await social.tiktok(url),
      SourcePlatform.instagram => await social.instagram(url),
      SourcePlatform.facebook => await social.facebook(url),
      _ => await social.youtube(url),
    };
    draft.log.addAll(c.log);
    final r = draft.recipe;
    r.imageUrl = c.image;
    r.sourceAuthor = c.author;
    r.videoUrl = c.video;
    if (c.title != null) r.title = _cleanSiteTitle(c.title!);
    draft.caption = c.text;

    // Sous-titres TikTok : du texte dit à l'oral, traité comme la
    // transcription locale, qu'ils remplacent.
    final spoken = p == SourcePlatform.tiktok ? c.transcript : null;
    final text = [c.text, if (c.transcript != null && spoken == null) 'Transcription :\n${c.transcript}']
        .whereType<String>()
        .join('\n\n');
    if (text.trim().isEmpty) {
      if (spoken != null) {
        if (await _useTranscript(spoken, c.text, draft, onProgress)) return;
      } else if (await _transcribe(c.video ?? url, p, c.text, draft, onProgress)) {
        return;
      }
      // Claude lira la transcription.
      if (draft.transcript != null && _claudeReads(p)) return;
      draft.errorMessage = '${p.label} ne rend pas le texte de cette publication accessible. '
          'Copiez la légende et utilisez « Coller le texte », ou complétez la fiche à la main.';
      return;
    }
    await _structureText(text, draft, onProgress, keepTitle: r.title.isNotEmpty);

    // La légende renvoie souvent vers la recette complète sur un site.
    if (r.ingredients.length < 2 && c.text != null) {
      final links = RegExp(r'https?://[^\s<>"]+').allMatches(c.text!).map((m) => m.group(0)!).where((l) {
        final pl = detectPlatform(l);
        return pl == SourcePlatform.website;
      }).toList();
      for (final link in links.take(2)) {
        onProgress?.call('Lien de recette trouvé dans la description, ouverture…');
        try {
          final sub = ImportDraft(Recipe(sourceUrl: link));
          await _importWebsite(link, sub, onProgress);
          if (sub.recipe.ingredients.length >= 2) {
            final keepTitle = r.title;
            _copyContent(sub.recipe, r);
            if (keepTitle.isNotEmpty) r.title = keepTitle;
            r.notes = _appendNote(r.notes, 'Recette complète : $link');
            draft.log.add('Recette complétée depuis le lien de la description.');
            draft.log.addAll(sub.log);
            draft.fromLinkedSite = true;
            break;
          }
        } catch (_) {
          draft.log.add('Le lien $link n\'a pas pu être lu.');
        }
      }
    }

    // La légende ne contient pas la recette : on écoute la vidéo. Claude reçoit
    // toujours les sous-titres : l'analyse locale peut prendre un ingrédient
    // pour une étape et croire la légende complète.
    if (r.ingredients.length < 2 || r.steps.isEmpty || (spoken != null && _claudeReads(p) && !draft.fromLinkedSite)) {
      if (spoken != null) {
        await _useTranscript(spoken, c.text, draft, onProgress);
      } else {
        await _transcribe(c.video ?? url, p, c.text, draft, onProgress);
      }
    }
  }

  /// Transcrit l'audio de la vidéo et en tire la recette. Renvoie vrai si
  /// la transcription a apporté des ingrédients ou des étapes.
  Future<bool> _transcribe(String url, SourcePlatform p, String? caption, ImportDraft draft, ImportProgress? onProgress) async {
    final t = transcriber;
    if (t == null) {
      draft.log.add('Transcription audio désactivée : activez-la dans Paramètres → Import et IA pour écouter les vidéos.');
      return false;
    }
    final String transcript;
    try {
      transcript = await t.transcribeUrl(url, p, onProgress: onProgress, log: draft.log.add);
    } catch (e) {
      draft.log.add('Transcription audio impossible : $e');
      return false;
    }
    draft.log.add('Audio de la vidéo transcrit sur cet appareil (${transcript.split(RegExp(r'\s+')).length} mots).');
    return _useTranscript(transcript, caption, draft, onProgress);
  }

  /// Tire ingrédients et étapes de [transcript] (audio transcrit ou
  /// sous-titres), sans remplacer ce que la légende a déjà donné.
  Future<bool> _useTranscript(String transcript, String? caption, ImportDraft draft, ImportProgress? onProgress) async {
    draft.transcript = transcript;
    final r = draft.recipe;
    final before = (r.ingredients.length, r.steps.length);
    final keepIngredients = r.ingredients;
    final keepSteps = r.steps;

    onProgress?.call('Analyse de la transcription…');
    final spoken = parseSpokenRecipe(transcript);
    if (r.ingredients.length < 2 && spoken.ingredients.length > r.ingredients.length) r.ingredients = spoken.ingredients;
    if (r.steps.isEmpty && spoken.steps.isNotEmpty) r.steps = spoken.steps;
    r.servings ??= spoken.servings;
    draft.warnings.addAll(spoken.warnings);
    // L'IA configurée ne lit légende + transcription que s'il manque encore
    // quelque chose.
    final combined = [if (caption != null && caption.trim().isNotEmpty) caption, 'Transcription de la vidéo :\n$transcript'].join('\n\n');
    await _completeWithAi(combined, draft, onProgress);
    // Ne jamais perdre ce que la légende avait donné.
    if (r.ingredients.isEmpty && keepIngredients.isNotEmpty) r.ingredients = keepIngredients;
    if (r.steps.isEmpty && keepSteps.isNotEmpty) r.steps = keepSteps;
    r.notes = _appendNote(r.notes, 'Transcription audio de la vidéo :\n$transcript');
    draft.sourceText = [draft.sourceText, 'Transcription audio :\n$transcript'].whereType<String>().join('\n\n');
    return r.ingredients.length > before.$1 || r.steps.length > before.$2;
  }

  Future<void> _structureText(String text, ImportDraft draft, ImportProgress? onProgress, {bool keepTitle = false}) async {
    draft.sourceText = text;
    final r = draft.recipe;
    onProgress?.call('Analyse locale du texte…');
    final parsed = parseRecipeText(text);
    draft.log.add('Analyse locale du texte effectuée.');
    if (!keepTitle || r.title.isEmpty) {
      if (parsed.title != null && parsed.title!.isNotEmpty) r.title = parsed.title!;
    }
    r.ingredients = parsed.ingredients;
    r.steps = parsed.steps;
    r.servings ??= parsed.servings;
    r.prepMinutes ??= parsed.prepMinutes;
    r.cookMinutes ??= parsed.cookMinutes;
    r.totalMinutes ??= parsed.totalMinutes;
    draft.warnings.addAll(parsed.warnings);
    await _completeWithAi(text, draft, onProgress);
  }

  /// Fait appel à l'IA configurée seulement si l'analyse locale n'a pas trouvé
  /// au moins deux ingrédients et une étape.
  Future<void> _completeWithAi(String text, ImportDraft draft, ImportProgress? onProgress) async {
    final r = draft.recipe;
    if (ai == null || _claudeReads(r.sourcePlatform) || (r.ingredients.length >= 2 && r.steps.isNotEmpty)) return;
    onProgress?.call('Structuration de la recette par l\'IA…');
    try {
      _applyAi(await structureWithAi(ai!, text), draft, 'l\'IA configurée');
    } on AiException catch (e) {
      draft.log.add('IA indisponible (${e.message}) : analyse locale conservée.');
    }
  }

  void _applySchema(SchemaRecipe s, ImportDraft draft, String pageUrl) {
    final r = draft.recipe;
    r.title = _cleanSiteTitle(s.name ?? r.title);
    r.description = s.description;
    if (s.image != null) r.imageUrl = Uri.parse(pageUrl).resolve(s.image!).toString();
    if (s.author != null) r.sourceAuthor = s.author;
    r.servings = s.servings;
    r.prepMinutes = s.prepMinutes;
    r.cookMinutes = s.cookMinutes;
    r.totalMinutes = s.totalMinutes;
    r.ingredients = ingredientsFromLines(s.ingredientLines);
    r.steps = s.steps;
    r.videoUrl ??= s.video;
    draft.keywords = s.keywords;
    draft.categoryHint = s.category;
    if (s.ingredientLines.isEmpty) draft.warnings.add('La page ne liste pas d\'ingrédients structurés.');
    if (s.steps.isEmpty) draft.warnings.add('La page ne liste pas d\'étapes structurées.');
  }

  void _copyContent(Recipe from, Recipe to) {
    if (from.title.isNotEmpty) to.title = from.title;
    to.description ??= from.description;
    to.imageUrl ??= from.imageUrl;
    to.servings ??= from.servings;
    to.prepMinutes ??= from.prepMinutes;
    to.cookMinutes ??= from.cookMinutes;
    to.totalMinutes ??= from.totalMinutes;
    to.ingredients = from.ingredients;
    to.steps = from.steps;
    to.sourceAuthor ??= from.sourceAuthor;
  }

  void _finalize(ImportDraft d) {
    final r = d.recipe;
    r.title = cleanSpaces(r.title);
    final hasTitle = r.title.isNotEmpty;
    final ings = r.ingredients.length;
    final steps = r.steps.length;
    final uncertain = r.ingredients.any((i) => i.uncertain) || r.steps.any((s) => s.uncertain);
    if (hasTitle && ings >= 2 && steps >= 1 && !uncertain && d.warnings.isEmpty) {
      r.extractionStatus = ExtractionStatus.complete;
    } else if (ings > 0 || steps > 0) {
      r.extractionStatus = ExtractionStatus.partial;
    } else {
      r.extractionStatus = ExtractionStatus.incomplete;
    }
    if (!hasTitle) d.warnings.add('Titre introuvable : à saisir.');
    if (ings == 0) d.warnings.add('Aucun ingrédient trouvé : à compléter.');
    if (steps == 0) d.warnings.add('Aucune étape trouvée : à compléter.');
    if (r.servings == null && ings > 0) d.warnings.add('Nombre de portions non indiqué par la source.');
    r.extractionWarnings = d.warnings.toSet().toList();
  }

  String _cleanSiteTitle(String t) {
    var s = cleanSpaces(decodeEntities(t));
    // « Recette de X - Marmiton » → « X »
    s = s.replaceFirst(RegExp(r'\s+[|–—-]\s+[^|–—-]{2,40}$'), '');
    s = s.replaceFirst(RegExp(r'^(la )?recette (de |du |des |d’|d\x27)?', caseSensitive: false), '');
    s = s.replaceAll(RegExp(r'#[\p{L}\p{N}_]+', unicode: true), '').trim();
    s = s.replaceAll(RegExp(r'\s+on (TikTok|Instagram)$', caseSensitive: false), '');
    if (s.length > 120) s = '${s.substring(0, 117)}…';
    return capitalize(s);
  }

  String _appendNote(String? notes, String line) =>
      (notes == null || notes.isEmpty) ? line : '$notes\n$line';
}
