/// Fournisseurs d'IA optionnels pour structurer un texte de recette.
///
/// Par défaut AUCUNE IA n'est utilisée : l'analyse est locale.
/// Si l'utilisateur active un fournisseur, seul le texte public de la
/// recette importée (légende, description, page) lui est envoyé —
/// jamais la bibliothèque, ni les notes personnelles.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/utils/text.dart';
import '../../domain/ingredient_parser.dart';
import '../../domain/models.dart';
import '../../domain/recipe_text_parser.dart';

enum AiKind {
  none('Aucune (analyse locale uniquement)'),
  ollama('Ollama (modèle local sur cet ordinateur ou le réseau)'),
  openAiCompatible('Service compatible OpenAI (LM Studio, OpenAI, Mistral…)');

  const AiKind(this.label);
  final String label;
  static AiKind fromName(String? s) =>
      AiKind.values.firstWhere((e) => e.name == s, orElse: () => AiKind.none);
}

class AiConfig {
  const AiConfig({this.kind = AiKind.none, this.baseUrl = '', this.model = '', this.apiKey});
  final AiKind kind;
  final String baseUrl;
  final String model;
  final String? apiKey;

  bool get enabled => kind != AiKind.none && model.isNotEmpty;

  /// Le fournisseur tourne-t-il sur la machine ou le réseau local ?
  bool get isLocal {
    final host = Uri.tryParse(baseUrl)?.host ?? '';
    return host == 'localhost' || host == '127.0.0.1' || host.startsWith('192.168.') ||
        host.startsWith('10.') || host.endsWith('.local');
  }

  String get defaultBaseUrl => kind == AiKind.ollama ? 'http://localhost:11434' : 'http://localhost:1234/v1';
}

class AiException implements Exception {
  AiException(this.message);
  final String message;
  @override
  String toString() => message;
}

abstract class AiProvider {
  Future<String> complete(String system, String user);

  static AiProvider? fromConfig(AiConfig c, {http.Client? client}) {
    if (!c.enabled) return null;
    final base = (c.baseUrl.isEmpty ? c.defaultBaseUrl : c.baseUrl).replaceAll(RegExp(r'/+$'), '');
    return switch (c.kind) {
      AiKind.ollama => OllamaProvider(base, c.model, client: client),
      AiKind.openAiCompatible => OpenAiCompatibleProvider(base, c.model, c.apiKey, client: client),
      AiKind.none => null,
    };
  }
}

class OllamaProvider implements AiProvider {
  OllamaProvider(this.baseUrl, this.model, {http.Client? client}) : _client = client ?? http.Client();
  final String baseUrl;
  final String model;
  final http.Client _client;

  @override
  Future<String> complete(String system, String user) async {
    try {
      final res = await _client
          .post(Uri.parse('$baseUrl/api/chat'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'model': model,
                'stream': false,
                'format': 'json',
                'options': {'temperature': 0},
                'messages': [
                  {'role': 'system', 'content': system},
                  {'role': 'user', 'content': user},
                ],
              }))
          .timeout(const Duration(minutes: 3));
      if (res.statusCode != 200) {
        throw AiException('Ollama a répondu ${res.statusCode} : ${res.body.length > 200 ? res.body.substring(0, 200) : res.body}');
      }
      final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      return ((j['message'] as Map?)?['content'] as String?) ?? '';
    } on TimeoutException {
      throw AiException('Le modèle local met trop de temps à répondre.');
    } on AiException {
      rethrow;
    } catch (e) {
      throw AiException('Impossible de joindre Ollama à $baseUrl. Est-il démarré ?');
    }
  }
}

class OpenAiCompatibleProvider implements AiProvider {
  OpenAiCompatibleProvider(this.baseUrl, this.model, this.apiKey, {http.Client? client}) : _client = client ?? http.Client();
  final String baseUrl;
  final String model;
  final String? apiKey;
  final http.Client _client;

  @override
  Future<String> complete(String system, String user) async {
    try {
      final res = await _client
          .post(Uri.parse('$baseUrl/chat/completions'),
              headers: {
                'Content-Type': 'application/json',
                if (apiKey != null && apiKey!.isNotEmpty) 'Authorization': 'Bearer $apiKey',
              },
              body: jsonEncode({
                'model': model,
                'temperature': 0,
                'response_format': {'type': 'json_object'},
                'messages': [
                  {'role': 'system', 'content': system},
                  {'role': 'user', 'content': user},
                ],
              }))
          .timeout(const Duration(minutes: 2));
      if (res.statusCode == 401) throw AiException('Clé API refusée par le service.');
      if (res.statusCode != 200) {
        throw AiException('Le service IA a répondu ${res.statusCode}.');
      }
      final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      final choices = j['choices'] as List?;
      return (((choices?.first as Map?)?['message'] as Map?)?['content'] as String?) ?? '';
    } on TimeoutException {
      throw AiException('Le service IA met trop de temps à répondre.');
    } on AiException {
      rethrow;
    } catch (e) {
      throw AiException('Impossible de joindre le service IA à $baseUrl.');
    }
  }
}

const recipeExtractionSystemPrompt = '''
Tu es un assistant qui structure des recettes de cuisine à partir d'un texte brut.
Règles impératives :
- N'invente JAMAIS d'ingrédient, de quantité, d'étape, de temps ou de nombre de portions.
- Si une information est absente du texte, mets null.
- Si une information est déduite ou ambiguë, mets "uncertain": true sur l'élément.
- Garde la langue d'origine du texte.
- Une transcription automatique contient des mots mal entendus : écris le bon mot de cuisine quand la légende
  ou le contexte le donne sans doute possible (« pénés » devient « pennes »). Sinon, mets "uncertain": true.
- « 1 fois », « 1 poêle » ou « 1 belle sauce » ne sont pas des quantités d'ingrédient.
Titre : le nom du plat, court et appétissant (« Penne crémeuses au poulet »), formé avec les mots du texte.
Pas de phrase d'accroche, d'émoji, de mot-dièse ni de nom d'auteur.
Ingrédients : une ligne par ingrédient, sans doublon, avec sa quantité chiffrée si elle est donnée, puis son nom simple.
- Retire les adjectifs d'ambiance, les formules parlées et les quantités vagues :
  « un beau filet de poulet » devient « 1 filet de poulet », « un petit peu de persil » devient « Persil »,
  « un filet d'huile d'olive » devient « Huile d'olive ».
- Garde ce qui change le produit à acheter : « ail en poudre », « crème liquide entière », « persil plat ».
- Pas d'émoji, de commentaire ni de préparation (« émincé », « à température ambiante ») : cela va dans les étapes.
Étapes : phrases courtes et claires, à l'impératif, dans l'ordre, une action principale par étape, sans bavardage.
Garde tous les temps, températures et quantités donnés.
Réponds uniquement avec un objet JSON de la forme :
{"title": string|null, "servings": int|null, "prepMinutes": int|null, "cookMinutes": int|null,
 "ingredients": [{"line": "texte complet de l'ingrédient avec quantité et unité", "uncertain": bool}],
 "steps": [{"text": string, "uncertain": bool}]}
''';

/// Nombres écrits en chiffres dans [text].
Set<String> numbersIn(String text) => {
      for (final m in RegExp(r'\d+(?:[.,]\d+)?').allMatches(text)) m.group(0)!.replaceAll(',', '.'),
    };

/// Demande à l'IA de structurer le texte, puis vérifie la réponse.
Future<ParsedRecipeText> structureWithAi(AiProvider ai, String sourceText) async {
  final text = sourceText.length > 12000 ? sourceText.substring(0, 12000) : sourceText;
  final raw = await ai.complete(recipeExtractionSystemPrompt, text);
  final start = raw.indexOf('{');
  final end = raw.lastIndexOf('}');
  if (start < 0 || end <= start) throw AiException('Réponse de l\'IA illisible.');
  final Map<String, dynamic> j;
  try {
    j = jsonDecode(raw.substring(start, end + 1)) as Map<String, dynamic>;
  } catch (_) {
    throw AiException('Réponse de l\'IA illisible.');
  }
  final result = ParsedRecipeText(
    title: j['title'] as String?,
    servings: (j['servings'] as num?)?.toInt(),
    prepMinutes: (j['prepMinutes'] as num?)?.toInt(),
    cookMinutes: (j['cookMinutes'] as num?)?.toInt(),
  );
  final folded = normalizeForMatch(sourceText);
  final numbers = numbersIn(sourceText);
  for (final e in (j['ingredients'] as List?) ?? const []) {
    final m = e is Map ? e : {'line': '$e'};
    final line = '${m['line'] ?? m['name'] ?? ''}'.trim();
    if (line.isEmpty) continue;
    final ing = parseIngredientLine(line);
    simplifyIngredient(ing);
    // Garde-fou anti-invention : l'ingrédient doit apparaître dans la source.
    final key = significantWords(ing.name).firstOrNull;
    final present = key == null || folded.contains(key) || folded.contains(singularize(key));
    // … et ses quantités aussi.
    ing.uncertain = (m['uncertain'] == true) || !present || !numbers.containsAll(numbersIn(line));
    result.ingredients.add(ing);
  }
  for (final e in (j['steps'] as List?) ?? const []) {
    final m = e is Map ? e : {'text': '$e'};
    final t = '${m['text'] ?? ''}'.trim();
    if (t.isEmpty) continue;
    result.steps.add(RecipeStep(text: t, uncertain: m['uncertain'] == true || !numbers.containsAll(numbersIn(t))));
  }
  if (sourceText.length > text.length) {
    result.warnings.add('Texte trop long : l\'IA n\'a lu que les 12 000 premiers caractères.');
  }
  if (result.servings != null && !numbers.contains('${result.servings}')) {
    result.warnings.add('Nombre de portions déduit par l\'IA : à vérifier.');
  }
  if (result.ingredients.any((i) => i.uncertain) || result.steps.any((s) => s.uncertain)) {
    result.warnings.add('L\'IA a signalé des éléments incertains : vérifiez les lignes marquées.');
  }
  return result;
}
