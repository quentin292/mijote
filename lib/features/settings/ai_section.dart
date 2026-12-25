import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/widgets/common.dart';
import '../../import/ai/ai_provider.dart';
import 'claude_section.dart';
import 'settings_widgets.dart';
import 'transcription_section.dart';

/// Réglages d'import : analyse locale (par défaut) ou IA optionnelle.
class AiSection extends ConsumerStatefulWidget {
  const AiSection({super.key});
  @override
  ConsumerState<AiSection> createState() => _AiSectionState();
}

class _AiSectionState extends ConsumerState<AiSection> {
  AiKind _kind = AiKind.none;
  final _url = TextEditingController();
  final _model = TextEditingController();
  final _key = TextEditingController();
  bool _loaded = false;
  bool _testing = false;
  bool _obscure = true;
  String? _testResult;
  bool _testOk = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = await ref.read(servicesProvider).loadAiConfig();
    if (!mounted) return;
    setState(() {
      _kind = c.kind;
      _url.text = c.baseUrl;
      _model.text = c.model;
      _key.text = c.apiKey ?? '';
      _loaded = true;
    });
  }

  @override
  void dispose() {
    _url.dispose();
    _model.dispose();
    _key.dispose();
    super.dispose();
  }

  AiConfig get _config => AiConfig(
        kind: _kind,
        baseUrl: _url.text.trim().isEmpty ? AiConfig(kind: _kind).defaultBaseUrl : _url.text.trim(),
        model: _model.text.trim(),
        apiKey: _kind == AiKind.openAiCompatible && _key.text.trim().isNotEmpty ? _key.text.trim() : null,
      );

  Future<void> _save() async {
    if (_kind != AiKind.none && _model.text.trim().isEmpty) {
      showMessage(context, 'Indiquez le nom du modèle à utiliser.');
      return;
    }
    try {
      await ref.read(servicesProvider).saveAiConfig(_kind == AiKind.none ? const AiConfig() : _config);
    } catch (e) {
      if (mounted) showMessage(context, e is StateError ? e.message : 'Enregistrement impossible : $e');
      return;
    }
    if (mounted) {
      showMessage(context, _kind == AiKind.none ? 'Analyse locale uniquement : aucune IA ne sera utilisée.' : 'Réglages IA enregistrés.');
    }
  }

  Future<void> _test() async {
    final provider = AiProvider.fromConfig(_config);
    if (provider == null) {
      setState(() {
        _testOk = false;
        _testResult = 'Choisissez un fournisseur et un modèle.';
      });
      return;
    }
    setState(() {
      _testing = true;
      _testResult = null;
    });
    try {
      final r = await provider.complete('Réponds uniquement par le mot OK.', 'Test de connexion');
      setState(() {
        _testOk = true;
        _testResult = 'Connexion réussie. Réponse du modèle : « ${r.trim().length > 60 ? '${r.trim().substring(0, 60)}…' : r.trim()} »';
      });
    } catch (e) {
      setState(() {
        _testOk = false;
        _testResult = 'Échec : $e';
      });
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator()));
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final cfg = _config;
    final remote = _kind != AiKind.none && !cfg.isLocal;

    // Un navigateur ne peut ni écouter une vidéo, ni joindre une IA locale.
    if (kIsWeb) {
      return const Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SettingsCard(
          title: 'Importer depuis ce téléphone',
          children: [
            HelpText('Avec Claude, le téléphone importe seul : sites de cuisine, captures d\'écran, ou recette '
                'similaire trouvée d\'après le nom du plat. Sans Claude, « Texte » marche toujours.'),
            HelpText('TikTok et Instagram ne laissent pas une page web lire leurs vidéos : ajoutez une capture '
                'd\'écran de la légende.'),
          ],
        ),
        ClaudeSection(),
      ]);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SettingsCard(
        title: 'Comment Clairemomix lit une recette',
        children: const [
          HelpText('Par défaut, tout est analysé sur cet appareil : données structurées des sites de recettes, '
              'légendes et descriptions publiques des vidéos, sous-titres YouTube, puis un analyseur de texte local. '
              'Aucune clé API n\'est nécessaire.', icon: Icons.lock_outline_rounded),
          HelpText('Clairemomix n\'invente jamais d\'ingrédient ni de quantité : ce qui est incertain est signalé '
              'pour que vous le vérifiiez avant d\'enregistrer.'),
          HelpText('Si la légende ne contient pas la recette, la transcription audio (ci-dessous) peut écouter la vidéo. '
              'Instagram et Facebook limitent l\'accès aux publications : installez yt-dlp, ou ajoutez le texte ou des captures d\'écran.'),
        ],
      ),
      const TranscriptionSection(),
      const ClaudeSection(),
      SettingsCard(
        title: 'Autre IA (facultatif)',
        subtitle: 'Une IA peut aider à structurer un texte de recette désordonné. Elle n\'est utilisée que si vous l\'activez ici.',
        children: [
          RadioGroup<AiKind>(
            groupValue: _kind,
            onChanged: (v) => setState(() {
              _kind = v ?? AiKind.none;
              _testResult = null;
              if (_kind != AiKind.none && _url.text.trim().isEmpty) _url.text = AiConfig(kind: _kind).defaultBaseUrl;
            }),
            child: Column(children: [
              for (final k in AiKind.values)
                RadioListTile<AiKind>(value: k, title: Text(k.label), contentPadding: EdgeInsets.zero),
            ]),
          ),
          if (_kind != AiKind.none) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _url,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Adresse du service',
                hintText: AiConfig(kind: _kind).defaultBaseUrl,
                helperText: _kind == AiKind.ollama
                    ? 'Ollama écoute par défaut sur http://localhost:11434'
                    : 'ex. http://localhost:1234/v1 (LM Studio), https://api.openai.com/v1, https://api.mistral.ai/v1',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _model,
              decoration: InputDecoration(
                labelText: 'Modèle',
                hintText: _kind == AiKind.ollama ? 'ex. llama3.1:8b, mistral, qwen2.5' : 'ex. gpt-4o-mini, mistral-small-latest',
              ),
            ),
            if (_kind == AiKind.openAiCompatible) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _key,
                obscureText: _obscure,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'Clé API (si le service en demande une)',
                  helperText: 'Stockée dans le coffre sécurisé du système, jamais dans les sauvegardes ni la synchronisation.',
                  suffixIcon: IconButton(
                    tooltip: _obscure ? 'Afficher' : 'Masquer',
                    icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: remote ? cs.tertiaryContainer.withValues(alpha: 0.5) : cs.primaryContainer.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(remote ? 'Données envoyées à un service externe' : 'Données traitées sur votre réseau', style: t.titleSmall),
                const SizedBox(height: 6),
                Text(
                  'Lors d\'un import, et seulement si l\'analyse locale ne suffit pas, Clairemomix envoie à '
                  '${remote ? 'ce service (${Uri.tryParse(cfg.baseUrl)?.host ?? cfg.baseUrl})' : 'ce modèle'} : '
                  'le texte public de la recette importée (légende, description, sous-titres ou texte de la page, '
                  'limité à 12 000 caractères) et une consigne demandant de le structurer.\n'
                  'Ne sont jamais envoyés : votre bibliothèque, vos notes, vos photos, votre planning, '
                  'votre liste de courses ni aucune information sur vous ou vos appareils.'
                  '${remote ? '\nLe service peut appliquer sa propre politique de conservation : consultez-la.' : ''}',
                  style: t.bodySmall?.copyWith(height: 1.45),
                ),
              ]),
            ),
          ],
          const SizedBox(height: 16),
          Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
            FilledButton(onPressed: _save, child: const Text('Enregistrer')),
            if (_kind != AiKind.none)
              OutlinedButton.icon(
                onPressed: _testing ? null : _test,
                icon: _testing
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.network_check_rounded, size: 18),
                label: const Text('Tester la connexion'),
              ),
          ]),
          if (_testResult != null) ...[
            const SizedBox(height: 10),
            Text(_testResult!, style: t.bodyMedium?.copyWith(color: _testOk ? cs.primary : cs.error)),
          ],
        ],
      ),
    ]);
  }
}
