import 'package:file_picker/file_picker.dart';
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
import '../../import/ai/claude.dart';
import '../../import/fetcher.dart';
import '../../import/import_service.dart';
import '../../import/pending_import.dart';
import '../../import/platform.dart';
import '../editor/recipe_editor.dart';
import 'missing_recipe.dart';

enum _Phase { input, analyzing, missing, review }

enum _Mode { link, text, images }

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
  final List<Uint8List> _images = [];
  late _Mode _mode = widget.textMode ? _Mode.text : _Mode.link;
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
    await _run((importer) => importer.importUrl(url, onProgress: _onProgress));
  }

  void _onProgress(String s) {
    if (mounted) setState(() => _progress = s);
  }

  /// Lance [work], puis montre la fiche, ou les autres moyens de lire la
  /// recette si elle est vide. En cas d'échec, revient à l'écran de départ.
  Future<void> _run(Future<ImportDraft> Function(ImportService importer) work) async {
    final from = _phase;
    setState(() {
      _phase = _Phase.analyzing;
      _progress = 'Préparation…';
    });
    try {
      final draft = await work(await ref.read(servicesProvider).importer());
      if (!mounted) return;
      setState(() {
        _draft = draft;
        _revision++;
        _phase = draft.isEmpty ? _Phase.missing : _Phase.review;
      });
    } on AiException catch (e) {
      _failed(from, e.message);
    } on FetchException catch (e) {
      _failed(from, e.message);
    }
  }

  void _failed(_Phase from, String message) {
    if (!mounted) return;
    setState(() => _phase = from);
    showMessage(context, message);
  }

  /// Confie le lien à l'ordinateur (voir `pending_import.dart`).
  Future<void> _sendToComputer(String url) async {
    final s = ref.read(servicesProvider);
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
    final src = extractUrl(_textSource.text);
    await _run((importer) => importer.importText(_text.text, sourceUrl: src, onProgress: _onProgress));
  }

  Future<void> _pickImages() async {
    // Une liste de formats plutôt que « image » : l'iPhone convertit alors
    // ses photos HEIC, que Claude ne lit pas, en JPEG.
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
      dialogTitle: 'Choisir les captures d\'écran',
    );
    final picked = [for (final f in files) await f.readAsBytes()];
    if (picked.isEmpty || !mounted) return;
    setState(() => _images.addAll(picked.take(ClaudeClient.maxImages - _images.length)));
    if (_images.length == ClaudeClient.maxImages) showMessage(context, '${ClaudeClient.maxImages} images au maximum par recette.');
  }

  Future<void> _analyzeImages() =>
      _run((importer) => importer.importImages(_images, sourceUrl: extractUrl(_textSource.text), onProgress: _onProgress));

  /// Repart du lien vide avec le texte ou les captures de la publication.
  void _completeWith(_Mode mode) => setState(() {
        _textSource.text = _draft?.recipe.sourceUrl ?? '';
        _mode = mode;
        _phase = _Phase.input;
      });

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

  bool get _draftShown => _phase == _Phase.review || _phase == _Phase.missing;

  Widget _missing() {
    final draft = _draft!;
    final url = draft.recipe.sourceUrl;
    return MissingRecipe(
      key: const ValueKey('missing'),
      draft: draft,
      onImages: () => _completeWith(_Mode.images),
      onText: () => _completeWith(_Mode.text),
      onDish: (dish) => _run((i) async {
        await i.findByName(draft, dish, onProgress: _onProgress);
        return draft;
      }),
      onPage: (page) => _run((i) async {
        await i.usePage(draft, page, onProgress: _onProgress);
        return draft;
      }),
      onRetry: url == null ? null : () => _run((i) => i.importUrl(url, onProgress: _onProgress)),
      onComputer: kIsWeb && url != null && ref.read(servicesProvider).drive.connected ? () => _sendToComputer(url) : null,
      onManual: () => setState(() => _phase = _Phase.review),
    );
  }

  void _close() => context.canPop() ? context.pop() : context.go('/');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: _draftShown ? 'Retour' : 'Fermer',
          icon: Icon(_draftShown ? Icons.arrow_back_rounded : Icons.close_rounded),
          onPressed: () => _draftShown ? setState(() => _phase = _Phase.input) : _close(),
        ),
        title: Text(_phase == _Phase.review ? 'Vérifier la recette' : 'Ajouter une recette'),
      ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: switch (_phase) {
          _Phase.input => _input(context),
          _Phase.analyzing => _analyzing(context),
          _Phase.missing => _missing(),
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
          SegmentedButton<_Mode>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: _Mode.link, icon: Icon(Icons.link_rounded), label: Text('Lien')),
              ButtonSegment(value: _Mode.text, icon: Icon(Icons.notes_rounded), label: Text('Texte')),
              ButtonSegment(value: _Mode.images, icon: Icon(Icons.image_outlined), label: Text('Images')),
            ],
            selected: {_mode},
            onSelectionChanged: (v) => setState(() => _mode = v.first),
          ),
          const SizedBox(height: 22),
          if (_mode == _Mode.link) ...[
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
              label: const Text('Analyser la recette'),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
            ),
            const SizedBox(height: 26),
            _HowItWorks(),
          ] else if (_mode == _Mode.images)
            ..._imagesInput(context)
          else ...[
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
            _sourceField(),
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

  Widget _sourceField() => TextField(
        controller: _textSource,
        keyboardType: TextInputType.url,
        decoration: const InputDecoration(labelText: 'Lien d\'origine (facultatif)', prefixIcon: Icon(Icons.link_rounded)),
      );

  List<Widget> _imagesInput(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    if (!ref.watch(claudeEnabledProvider)) return const [ClaudeNeeded(what: 'lire vos captures d\'écran')];
    return [
      Text('Faites une ou plusieurs captures d\'écran de la recette (légende ouverte, page d\'un livre…), puis ajoutez-les ici. '
          'Elles sont envoyées à Claude (Anthropic) pour en lire le texte.',
          style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
      const SizedBox(height: 14),
      if (_images.isNotEmpty) ...[
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final image in _images)
            Stack(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(Radii.md),
                child: Image.memory(image, width: 84, height: 120, fit: BoxFit.cover, cacheWidth: 250,
                    errorBuilder: (_, _, _) => const SizedBox(width: 84, height: 120, child: Icon(Icons.broken_image_outlined))),
              ),
              Positioned(
                top: 2,
                right: 2,
                child: IconButton.filledTonal(
                  tooltip: 'Retirer cette image',
                  visualDensity: VisualDensity.compact,
                  iconSize: 16,
                  onPressed: () => setState(() => _images.remove(image)),
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
            ]),
        ]),
        const SizedBox(height: 14),
      ],
      OutlinedButton.icon(
        onPressed: _images.length >= ClaudeClient.maxImages ? null : _pickImages,
        icon: const Icon(Icons.add_photo_alternate_outlined),
        label: Text(_images.isEmpty ? 'Choisir des images' : 'Ajouter une image'),
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
      ),
      const SizedBox(height: 14),
      _sourceField(),
      const SizedBox(height: 18),
      FilledButton.icon(
        onPressed: _images.isEmpty ? null : _analyzeImages,
        icon: const Icon(Icons.auto_awesome_rounded),
        label: const Text('Lire la recette'),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
      ),
    ];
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
        item(Icons.travel_explore_rounded, 'Lecture des informations publiques', kIsWeb
            ? 'Sites de cuisine et vidéos YouTube : collez le lien. TikTok et Instagram ne se laissent pas lire par un téléphone : '
                'ajoutez une capture d\'écran de la légende, ou donnez le nom du plat.'
            : 'Données structurées des sites de cuisine, légendes et descriptions publiques, sous-titres YouTube, '
                'et si besoin l\'audio de la vidéo transcrit sur cet appareil (à activer dans Paramètres).'),
        item(Icons.fact_check_outlined, 'Rien n\'est inventé',
            'Ce qui vient de la source n\'est jamais remplacé. Les valeurs estimées par Claude et les éléments douteux sont signalés pour vérification.'),
        item(
          aiOn ? Icons.smart_toy_outlined : Icons.lock_outline_rounded,
          aiOn ? 'IA activée' : 'Analyse 100 % locale',
          aiOn
              ? claudeOn
                  ? 'Le texte de la recette importée est envoyé à Claude (Anthropic). Si une vidéo ne donne pas la recette, Claude en cherche une similaire sur d\'autres sites.'
                  : 'Si l\'analyse locale ne suffit pas, le texte public de la recette est envoyé au fournisseur d\'IA configuré dans les paramètres.'
              : 'Aucune IA ni clé API : le texte est analysé sur votre appareil.',
        ),
        if (!kIsWeb) Text('Instagram et Facebook masquent souvent leurs contenus : activez la transcription audio et yt-dlp, ou ajoutez le texte ou des captures d\'écran.',
            style: t.bodySmall?.copyWith(color: MijoteColors.honey)),
      ]),
    );
  }
}
