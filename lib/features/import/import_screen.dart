import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/icons.dart';
import '../../domain/models.dart';
import '../../import/ai/ai_provider.dart';
import '../../import/import_service.dart';
import '../../import/pending_import.dart';
import '../../import/platform.dart';
import '../editor/recipe_editor.dart';

enum _Phase { input, analyzing, review }

class ImportScreen extends ConsumerStatefulWidget {
  const ImportScreen({super.key, this.initialUrl, this.autoStart = false, this.textMode = false});
  final String? initialUrl;
  final bool autoStart;
  final bool textMode;
  @override
  ConsumerState<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends ConsumerState<ImportScreen> {
  late final _url = TextEditingController(text: widget.initialUrl ?? '');
  final _text = TextEditingController();
  final _textSource = TextEditingController();
  late bool _textMode = widget.textMode;
  _Phase _phase = _Phase.input;
  String _progress = '';
  ImportDraft? _draft;
  String? _clipboardUrl;
  bool _askingClaude = false;

  /// Change quand la fiche est remplacée, pour recréer le formulaire.
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    _url.addListener(() => setState(() {}));
    if (widget.autoStart && (widget.initialUrl ?? '').isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _analyze());
    } else {
      _checkClipboard();
    }
  }

  Future<void> _checkClipboard() async {
    try {
      if (!await Clipboard.hasStrings()) return;
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final u = extractUrl(data?.text ?? '');
      if (u != null && mounted && _url.text.isEmpty) setState(() => _clipboardUrl = u);
    } catch (_) {}
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final txt = data?.text ?? '';
    _url.text = extractUrl(txt) ?? txt.trim();
  }

  Future<void> _analyze() async {
    final input = _url.text.trim();
    final url = extractUrl(input);
    if (url == null) {
      showMessage(context, 'Collez un lien commençant par https://');
      return;
    }
    if (kIsWeb) return _sendToComputer(url);
    setState(() {
      _phase = _Phase.analyzing;
      _progress = 'Préparation…';
    });
    final importer = await ref.read(servicesProvider).importer();
    final draft = await importer.importUrl(url, onProgress: (s) {
      if (mounted) setState(() => _progress = s);
    });
    if (!mounted) return;
    setState(() {
      _draft = draft;
      _phase = _Phase.review;
    });
  }

  /// Page web : l'ordinateur fera l'import (voir `pending_import.dart`).
  Future<void> _sendToComputer(String url) async {
    final s = ref.read(servicesProvider);
    if (!s.drive.connected) {
      showMessage(context, 'Reliez d\'abord cet appareil dans Paramètres → Synchronisation.');
      return;
    }
    final r = await requestImport(s.repo, url);
    if (!mounted) return;
    showMessage(context, isPendingImport(r) ? 'Lien envoyé à votre ordinateur.' : 'Cette recette est déjà dans votre carnet.');
    context.pushReplacement('/recette/${r.id}');
  }

  Future<void> _analyzeText() async {
    if (_text.text.trim().isEmpty) {
      showMessage(context, 'Collez d\'abord le texte de la recette.');
      return;
    }
    setState(() {
      _phase = _Phase.analyzing;
      _progress = 'Analyse du texte…';
    });
    final importer = await ref.read(servicesProvider).importer();
    final src = extractUrl(_textSource.text);
    final draft = await importer.importText(_text.text, sourceUrl: src, onProgress: (s) {
      if (mounted) setState(() => _progress = s);
    });
    if (!mounted) return;
    setState(() {
      _draft = draft;
      _phase = _Phase.review;
    });
  }

  /// Import incomplet : relecture par Claude, à la demande seulement.
  Future<void> _askClaude() async {
    final draft = _draft!;
    setState(() => _askingClaude = true);
    String? error;
    try {
      final importer = await ref.read(servicesProvider).importer();
      if (importer.claude == null) throw AiException('Claude est désactivé dans les paramètres.');
      await importer.askClaude(draft);
    } on AiException catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    setState(() {
      _askingClaude = false;
      if (error == null) _revision++;
    });
    if (error != null) showMessage(context, error);
  }

  Widget _review(BuildContext context) {
    final draft = _draft!;
    final offer = ref.watch(claudeEnabledProvider) &&
        !draft.usedAi &&
        draft.status != ExtractionStatus.complete &&
        (draft.sourceText ?? '').trim().isNotEmpty;
    return Column(key: const ValueKey('review'), children: [
      if (offer)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          child: InfoBanner(
            icon: Icons.question_answer_outlined,
            title: 'Recette incomplète',
            message: _askingClaude
                ? 'Claude lit le texte, cela peut prendre une minute…'
                : 'Claude peut relire le texte trouvé. Ce texte sera envoyé à Anthropic et la fiche ci-dessous, avec vos corrections, sera remplacée.',
            trailing: _askingClaude
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                : TextButton(onPressed: _askClaude, child: const Text('Demander à Claude')),
          ),
        ),
      Expanded(
        child: AbsorbPointer(
          absorbing: _askingClaude,
          child: RecipeEditor(
            key: ValueKey((draft, _revision)),
            initial: draft.recipe,
            draft: draft,
            onSaved: (r) {
              showMessage(context, 'Recette enregistrée dans votre carnet.');
              context.go('/recette/${r.id}');
            },
            onCancel: () => setState(() => _phase = _Phase.input),
          ),
        ),
      ),
    ]);
  }

  void _close() => context.canPop() ? context.pop() : context.go('/');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: _phase == _Phase.review ? 'Retour' : 'Fermer',
          icon: Icon(_phase == _Phase.review ? Icons.arrow_back_rounded : Icons.close_rounded),
          onPressed: () => _phase == _Phase.review ? setState(() => _phase = _Phase.input) : _close(),
        ),
        title: Text(_phase == _Phase.review ? 'Vérifier la recette' : 'Ajouter une recette'),
      ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: switch (_phase) {
          _Phase.input => _input(context),
          _Phase.analyzing => _analyzing(context),
          _Phase.review => _review(context),
        },
      ),
    );
  }

  Widget _input(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final detected = extractUrl(_url.text) == null ? null : detectPlatform(extractUrl(_url.text)!);
    final pad = Breakpoints.pagePadding(context);
    return SingleChildScrollView(
      key: const ValueKey('input'),
      padding: EdgeInsets.fromLTRB(pad, 8, pad, 40),
      child: PageWidth(
        max: 760,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Importer une recette', style: t.headlineLarge),
          const SizedBox(height: 6),
          Text('Collez le lien d\'une recette vue sur Internet ou les réseaux sociaux. '
              'Clairemomix récupère les informations publiques et prépare une fiche que vous pourrez vérifier.',
              style: t.bodyLarge?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 22),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, icon: Icon(Icons.link_rounded), label: Text('Depuis un lien')),
              ButtonSegment(value: true, icon: Icon(Icons.notes_rounded), label: Text('Coller le texte')),
            ],
            selected: {_textMode},
            onSelectionChanged: (v) => setState(() => _textMode = v.first),
          ),
          const SizedBox(height: 22),
          if (!_textMode) ...[
            if (_clipboardUrl != null && _url.text.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: InfoBanner(
                  icon: Icons.content_paste_go_rounded,
                  title: 'Lien copié détecté',
                  message: _clipboardUrl,
                  trailing: TextButton(
                    onPressed: () {
                      _url.text = _clipboardUrl!;
                      _analyze();
                    },
                    child: const Text('Importer'),
                  ),
                ),
              ),
            TextField(
              controller: _url,
              autofocus: _clipboardUrl == null,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.go,
              onSubmitted: (_) => _analyze(),
              style: t.bodyLarge,
              decoration: InputDecoration(
                hintText: 'https://www.instagram.com/p/…',
                prefixIcon: Icon(detected == null ? Icons.link_rounded : platformIcon(detected)),
                suffixIcon: Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: TextButton.icon(onPressed: _paste, icon: const Icon(Icons.content_paste_rounded, size: 18), label: const Text('Coller')),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
              ),
            ),
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final p in [SourcePlatform.instagram, SourcePlatform.tiktok, SourcePlatform.youtube, SourcePlatform.pinterest, SourcePlatform.facebook, SourcePlatform.website])
                Chip(
                  avatar: Icon(platformIcon(p), size: 16, color: detected == p ? scheme.onPrimaryContainer : scheme.onSurfaceVariant),
                  label: Text(p.label),
                  backgroundColor: detected == p ? scheme.primaryContainer : null,
                ),
            ]),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: extractUrl(_url.text) == null ? null : _analyze,
              icon: const Icon(Icons.auto_awesome_rounded),
              label: const Text(kIsWeb ? 'Envoyer à mon ordinateur' : 'Analyser la recette'),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
            ),
            const SizedBox(height: 26),
            if (kIsWeb)
              const InfoBanner(
                icon: Icons.computer_rounded,
                title: 'Votre ordinateur fait l\'import',
                message: 'Une page web n\'a pas le droit de lire TikTok ou Instagram. La recette sera complétée quand '
                    'Clairemomix sera ouvert sur l\'ordinateur relié. « Coller le texte » marche tout de suite.',
              )
            else
              _HowItWorks(),
          ] else ...[
            Text('Copiez la légende d\'une publication (Instagram, TikTok…) ou le texte d\'une recette, puis collez-le ici.',
                style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
            const SizedBox(height: 14),
            TextField(
              controller: _text,
              minLines: 10,
              maxLines: 22,
              decoration: const InputDecoration(hintText: 'Pâtes crémeuses au poulet\nPour 4 personnes\n\nIngrédients :\n- 300 g de pâtes\n…'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _textSource,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(labelText: 'Lien d\'origine (facultatif)', prefixIcon: Icon(Icons.link_rounded)),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: _analyzeText,
              icon: const Icon(Icons.auto_awesome_rounded),
              label: const Text('Structurer la recette'),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
            ),
          ],
          const SizedBox(height: 18),
          Center(
            child: TextButton.icon(
              onPressed: () => context.pushReplacement('/nouvelle'),
              icon: const Icon(Icons.edit_note_rounded),
              label: const Text('Ou écrire une recette à la main'),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _analyzing(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Center(
      key: const ValueKey('analyzing'),
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            width: 84,
            height: 84,
            child: Stack(alignment: Alignment.center, children: [
              const SizedBox(width: 84, height: 84, child: CircularProgressIndicator(strokeWidth: 3)),
              Icon(Icons.soup_kitchen_rounded, size: 34, color: scheme.primary),
            ]),
          ),
          const SizedBox(height: 26),
          Text('On prépare votre fiche…', style: t.headlineSmall),
          const SizedBox(height: 10),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Text(_progress, key: ValueKey(_progress), style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant), textAlign: TextAlign.center),
          ),
        ]),
      ),
    );
  }
}

class _HowItWorks extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final settings = ref.watch(settingsProvider).value ?? const {};
    final claudeOn = ref.watch(claudeEnabledProvider);
    final aiOn = claudeOn || (settings['ai.kind'] ?? 'none') != 'none' && (settings['ai.model'] ?? '').isNotEmpty;
    Widget item(IconData i, String title, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(i, size: 22, color: scheme.primary),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: t.titleSmall),
                Text(text, style: t.bodySmall),
              ]),
            ),
          ]),
        );
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: scheme.surfaceContainer, borderRadius: BorderRadius.circular(Radii.lg)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Comment ça marche', style: t.titleMedium),
        const SizedBox(height: 14),
        item(Icons.travel_explore_rounded, 'Lecture des informations publiques',
            'Données structurées des sites de cuisine, légendes et descriptions publiques, sous-titres YouTube, '
                'et si besoin l\'audio de la vidéo transcrit sur cet appareil (à activer dans Paramètres).'),
        item(Icons.fact_check_outlined, 'Rien n\'est inventé',
            'Ce qui vient de la source n\'est jamais remplacé. Les valeurs estimées par Claude et les éléments douteux sont signalés pour vérification.'),
        item(
          aiOn ? Icons.smart_toy_outlined : Icons.lock_outline_rounded,
          aiOn ? 'IA activée' : 'Analyse 100 % locale',
          aiOn
              ? claudeOn
                  ? 'Instagram et TikTok : la légende et la transcription sont envoyées à Claude (Anthropic). Autres liens : seulement si vous le demandez.'
                  : 'Si l\'analyse locale ne suffit pas, le texte public de la recette est envoyé au fournisseur d\'IA configuré dans les paramètres.'
              : 'Aucune IA ni clé API : le texte est analysé sur votre appareil.',
        ),
        Text('Instagram et Facebook masquent souvent leurs contenus : activez la transcription audio et yt-dlp, ou utilisez « Coller le texte ».',
            style: t.bodySmall?.copyWith(color: MijoteColors.honey)),
      ]),
    );
  }
}
