import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/providers.dart';
import '../../app/services.dart';
import '../../core/widgets/common.dart';
import '../../import/ai/ai_provider.dart';
import '../../import/ai/claude.dart';
import 'settings_widgets.dart';

/// Réglages de l'assistant Claude : clé, activation, budget.
class ClaudeSection extends ConsumerStatefulWidget {
  const ClaudeSection({super.key});
  @override
  ConsumerState<ClaudeSection> createState() => _ClaudeSectionState();
}

class _ClaudeSectionState extends ConsumerState<ClaudeSection> {
  final _key = TextEditingController();
  final _limit = TextEditingController();
  final _priceIn = TextEditingController();
  final _priceOut = TextEditingController();
  bool _hasKey = false;
  bool _loaded = false;
  bool _busy = false;
  String? _result;
  bool _resultOk = false;

  AppServices get _services => ref.read(servicesProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = _services.repo;
    final hasKey = await _services.hasClaudeKey();
    final limit = ClaudeBudget.limitFrom(await repo.getSetting('claude.limit'));
    final pIn = ClaudeBudget.inputPriceFrom(
      await repo.getSetting('claude.priceIn'),
    );
    final pOut = ClaudeBudget.outputPriceFrom(
      await repo.getSetting('claude.priceOut'),
    );
    if (!mounted) return;
    setState(() {
      _hasKey = hasKey;
      _limit.text = _fr(limit);
      _priceIn.text = _fr(pIn);
      _priceOut.text = _fr(pOut);
      _loaded = true;
    });
  }

  @override
  void dispose() {
    for (final c in [_key, _limit, _priceIn, _priceOut]) {
      c.dispose();
    }
    super.dispose();
  }

  static String _fr(double v) =>
      (v == v.roundToDouble() ? '${v.round()}' : '$v').replaceAll('.', ',');
  static double? _number(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '.'));

  Future<void> _saveKey() async {
    final key = _key.text.trim();
    if (key.isEmpty) return;
    try {
      await _services.saveClaudeKey(key);
    } catch (e) {
      if (mounted) {
        showMessage(
          context,
          e is StateError ? e.message : 'La clé n’a pas pu être enregistrée.',
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _key.clear();
      _hasKey = true;
      _result = null;
    });
    showMessage(context, 'Clé enregistrée : Claude est activé.');
  }

  Future<void> _deleteKey() async {
    final ok = await confirm(
      context,
      title: 'Supprimer la clé ?',
      message:
          'Claude sera désactivé sur cet appareil. Pour la rendre '
          'inutilisable partout, révoquez-la aussi dans la Console Anthropic.',
      confirmLabel: 'Supprimer',
      destructive: true,
    );
    if (!ok) return;
    try {
      await _services.saveClaudeKey('');
    } catch (_) {
      if (mounted) showMessage(context, 'La clé n’a pas pu être supprimée.');
      return;
    }
    if (mounted) setState(() => _hasKey = false);
  }

  Future<void> _saveBudget() async {
    final limit = _number(_limit);
    final pIn = _number(_priceIn);
    final pOut = _number(_priceOut);
    if (limit == null || limit < 0 || limit > claudeMaxMonthlyLimit) {
      showMessage(context, 'Indiquez une limite entre 0 et 5 €.');
      return;
    }
    if (pIn == null || pIn <= 0 || pOut == null || pOut <= 0) {
      showMessage(context, 'Indiquez des prix supérieurs à zéro.');
      return;
    }
    final repo = _services.repo;
    await repo.setSetting('claude.limit', '$limit');
    await repo.setSetting('claude.priceIn', '$pIn');
    await repo.setSetting('claude.priceOut', '$pOut');
    if (mounted) showMessage(context, 'Budget enregistré.');
  }

  Future<void> _test() async {
    setState(() {
      _busy = true;
      _result = null;
    });
    String result;
    var ok = false;
    try {
      final claude = await _services.claude();
      if (claude == null) throw AiException('Activez d’abord Claude.');
      await claude.test();
      ok = true;
      result = 'Connexion réussie (${formatEuros(claude.lastCost)}).';
    } on AiException catch (e) {
      result = e.message;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = result;
      _resultOk = ok;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final settings = ref.watch(settingsProvider).value ?? const {};
    final enabled = settings['claude.enabled'] == '1';
    final limit = ClaudeBudget.limitFrom(settings['claude.limit']);
    final spent = ClaudeBudget.spentFrom(
      settings[ClaudeBudget.usageKey(DateTime.now())],
    );
    return SettingsCard(
      title: 'Assistant Claude (facultatif)',
      subtitle:
          'Claude Haiku lit les recettes importées et vos captures d’écran, '
          'cherche une recette similaire si une vidéo ne la donne pas, répond '
          'à vos questions et complète une adaptation Thermomix. '
          'Il n’invente jamais de recette.',
      children: [
        if (!AppServices.secureStorageAvailable)
          const InfoBanner(
            icon: Icons.lock_outline_rounded,
            tone: BannerTone.warning,
            title: 'Coffre sécurisé indisponible',
            message:
                'Sans lui, la clé ne peut pas être enregistrée : Claude ne '
                'peut pas être utilisé sur cet appareil.',
          )
        else if (_hasKey)
          Row(
            children: [
              const Icon(Icons.key_rounded, size: 20),
              const SizedBox(width: 10),
              const Expanded(child: Text('Clé API enregistrée')),
              TextButton(
                onPressed: _deleteKey,
                child: const Text('Supprimer la clé'),
              ),
            ],
          )
        else ...[
          TextField(
            controller: _key,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Votre clé API Anthropic',
              helperMaxLines: 6,
              helperText: kIsWeb
                  ? 'Gardée dans ce navigateur, sur cet appareil seulement : '
                        'ni dans Google Drive, ni sur l’ordinateur. Créez une '
                        'clé réservée au téléphone, avec une limite de '
                        'dépenses : en cas de perte, vous n’aurez qu’elle à '
                        'supprimer dans la Console Anthropic.'
                  : 'Rangée dans le coffre sécurisé du système, jamais dans la '
                        'base, les sauvegardes ou la synchronisation.',
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              onPressed: _key.text.trim().isEmpty ? null : _saveKey,
              child: const Text('Enregistrer la clé'),
            ),
          ),
        ],
        Material(
          type: MaterialType.transparency,
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Utiliser Claude'),
            subtitle: Text(
              _hasKey
                  ? (enabled
                        ? 'Activé sur cet appareil.'
                        : 'Désactivé : aucun texte n’est envoyé.')
                  : 'Enregistrez d’abord une clé.',
            ),
            value: enabled && _hasKey,
            onChanged: _hasKey
                ? (v) =>
                      _services.repo.setSetting('claude.enabled', v ? '1' : '0')
                : null,
          ),
        ),
        Material(
          type: MaterialType.transparency,
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Comparer avec d’autres recettes'),
            subtitle: const Text(
              'À l’import, Claude cherche des recettes similaires sur le Web '
              'pour vérifier la fiche, la compléter, ou la remplir si la vidéo '
              'ne donne pas la recette. Environ 1 à 4 centimes par recette.',
            ),
            value: enabled && _hasKey && settings['claude.compare'] != '0',
            onChanged: enabled && _hasKey
                ? (v) =>
                      _services.repo.setSetting('claude.compare', v ? '1' : '0')
                : null,
          ),
        ),
        const SizedBox(height: 8),
        const InfoBanner(
          icon: Icons.cloud_upload_outlined,
          tone: BannerTone.warning,
          title: 'Ces textes quittent l’appareil vers Anthropic',
          message:
              'Import Instagram ou TikTok, à chaque fois : légende et '
              'transcription (12 000 caractères au plus). '
              '${kIsWeb ? 'Site de cuisine : son adresse, que Claude ouvre pour vous. ' : 'Autre lien : le texte de la page, seulement si vous le demandez. '}'
              'Images : celles que vous choisissez à l’import. Question : la '
              'question et la recette, ou trois recettes au plus. Thermomix : '
              'l’étape et la liste d’ingrédients. Comparaison et recherche : '
              'la recette ou la légende importée, et vos noms de catégories ; '
              'Claude envoie des mots du plat à un moteur de recherche.\n'
              'Jamais envoyés : photos de vos recettes, son des vidéos, notes, '
              'commentaires, planning et courses.',
        ),
        const SizedBox(height: 16),
        Text('Budget de cet appareil', style: t.titleSmall),
        const SizedBox(height: 8),
        LinearProgressIndicator(
          value: limit == 0 ? 1 : (spent / limit).clamp(0, 1),
          minHeight: 6,
          borderRadius: BorderRadius.circular(6),
        ),
        const SizedBox(height: 6),
        Text(
          '${formatEuros(spent)} estimés ce mois-ci sur ${formatEuros(limit)}',
          style: t.bodyMedium,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _amount(_limit, 'Limite par mois', '€, 5 au maximum'),
            _amount(_priceIn, 'Prix en entrée', r'$ par million de tokens'),
            _amount(_priceOut, 'Prix en sortie', r'$ par million de tokens'),
          ],
        ),
        const SizedBox(height: 10),
        const HelpText(
          'Avant chaque demande, l’application refuse l’envoi si son coût '
          'maximal dépasse le reste. C’est une estimation hors taxes, 1 \$ '
          'comptant pour 1 €, avec les prix relevés le $claudePriceDate. '
          'Elle ne garantit pas votre facture : fixez aussi une limite de '
          'dépenses dans la Console Anthropic.',
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FilledButton(
              onPressed: _saveBudget,
              child: const Text('Enregistrer le budget'),
            ),
            if (enabled && _hasKey)
              OutlinedButton(
                onPressed: _busy ? null : _test,
                child: Text(_busy ? 'Test en cours…' : 'Tester (payant)'),
              ),
            TextButton.icon(
              onPressed: () => launchUrl(
                Uri.parse('https://platform.claude.com/'),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const Text('Console Anthropic'),
            ),
          ],
        ),
        if (_result != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              _result!,
              style: t.bodyMedium?.copyWith(
                color: _resultOk ? cs.primary : cs.error,
              ),
            ),
          ),
      ],
    );
  }

  Widget _amount(TextEditingController c, String label, String helper) =>
      SizedBox(
        width: 210,
        child: TextField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: label, helperText: helper),
        ),
      );
}
