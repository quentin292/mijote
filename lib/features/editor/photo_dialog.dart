import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/dish_drawing_view.dart';
import '../../data/photo_key.dart';
import '../../domain/dish_drawing.dart';
import '../../domain/models.dart';
import '../../import/fetcher.dart';
import '../../import/photo_search.dart';

/// Image choisie, avec la mention à garder dans les notes (vide pour un dessin).
typedef PickedPhoto = ({String credit, Uint8List bytes});

/// Propose des photos libres, une photo d'Internet ou un dessin pour [recipe].
/// Renvoie l'image choisie, ou null si l'utilisateur garde la sienne.
Future<PickedPhoto?> findPhotoDialog(
  BuildContext context, {
  required Recipe recipe,
  PhotoSearch? search,
  PhotoKey photoKey = const PhotoKey(),
}) => showDialog<PickedPhoto>(
  context: context,
  builder: (_) => _PhotoDialog(
    recipe: recipe,
    search: search ?? PhotoSearch(),
    photoKey: photoKey,
  ),
);

enum _Tab { photos, web, drawing }

class _PhotoDialog extends StatefulWidget {
  const _PhotoDialog({
    required this.recipe,
    required this.search,
    required this.photoKey,
  });
  final Recipe recipe;
  final PhotoSearch search;
  final PhotoKey photoKey;
  @override
  State<_PhotoDialog> createState() => _PhotoDialogState();
}

class _PhotoDialogState extends State<_PhotoDialog> {
  static const _page = 12;

  late final _query = TextEditingController(text: widget.recipe.title.trim());
  final _link = TextEditingController();
  final _key = TextEditingController();
  final _drawingKey = GlobalKey();
  late DishDrawing _drawing = drawingFor(widget.recipe);

  _Tab _tab = _Tab.photos;
  bool _busy = false;
  bool _askKey = false;
  String? _error;
  List<FoundPhoto>? _photos;
  int _shown = _page;

  bool get _hasKey => widget.search.pexelsKey != null;

  @override
  void initState() {
    super.initState();
    widget.photoKey.read().then((k) {
      if (mounted && k != null) setState(() => widget.search.pexelsKey = k);
    });
  }

  @override
  void dispose() {
    _query.dispose();
    _link.dispose();
    _key.dispose();
    super.dispose();
  }

  /// Exécute [task] en montrant l'attente, puis l'erreur éventuelle.
  Future<void> _run(Future<void> Function() task) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      await task();
    } on FetchException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Une erreur est survenue. Réessayez.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  void _close(PickedPhoto picked) {
    if (mounted) Navigator.pop(context, picked);
  }

  Future<void> _search() async {
    if (_query.text.trim().isEmpty) return;
    await _run(() async {
      setState(() => _photos = null);
      final photos = await widget.search.search(_query.text);
      if (!mounted) return;
      setState(() {
        _photos = photos;
        _shown = _page;
      });
    });
  }

  Future<void> _choose(FoundPhoto photo) => _run(() async {
    final bytes = await widget.search.download(photo);
    if (bytes == null) {
      throw FetchException(
        'Cette photo n’a pas pu être téléchargée. Essayez-en une autre.',
      );
    }
    _close((credit: photo.credit, bytes: bytes));
  });

  Future<void> _useLink() async {
    if (_link.text.trim().isEmpty) return;
    await _run(() async => _close(await widget.search.fromLink(_link.text)));
  }

  Future<void> _saveKey() => _run(() async {
    final key = _key.text.trim();
    if (key.isNotEmpty) await widget.search.checkPexels(key);
    await widget.photoKey.save(key);
    if (!mounted) return;
    setState(() {
      widget.search.pexelsKey = key.isEmpty ? null : key;
      _key.clear();
      _askKey = false;
      _photos = null;
    });
  });

  Future<void> _useDrawing() => _run(() async {
    final box =
        _drawingKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await box.toImage(pixelRatio: 1200 / box.size.width);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    _close((credit: '', bytes: data!.buffer.asUint8List()));
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Trouver une image'),
      scrollable: true,
      content: SizedBox(
        width: 580,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<_Tab>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
              segments: const [
                ButtonSegment(value: _Tab.photos, label: Text('Photos')),
                ButtonSegment(value: _Tab.web, label: Text('Internet')),
                ButtonSegment(value: _Tab.drawing, label: Text('Dessin')),
              ],
              selected: {_tab},
              onSelectionChanged: _busy
                  ? null
                  : (s) => setState(() {
                      _tab = s.first;
                      _error = null;
                    }),
            ),
            const SizedBox(height: 16),
            ...switch (_tab) {
              _Tab.photos => _photosTab(context),
              _Tab.web => _webTab(context),
              _Tab.drawing => _drawingTab(context),
            },
            if (_busy) ...[
              const SizedBox(height: 14),
              const LinearProgressIndicator(),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Text(_error!, style: TextStyle(color: scheme.error)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
      ],
    );
  }

  // -------------------------------------------------------------- Photos

  List<Widget> _photosTab(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final photos = _photos;
    return [
      TextField(
        controller: _query,
        enabled: !_busy,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => _search(),
        decoration: InputDecoration(
          labelText: 'Nom du plat',
          suffixIcon: IconButton(
            tooltip: 'Chercher',
            icon: const Icon(Icons.search_rounded),
            onPressed: _busy ? null : _search,
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        'Ces mots sont envoyés à ${_hasKey ? 'Pexels, ' : ''}Wikimedia Commons '
        'et Openverse, des banques de photos libres. Rien n’est envoyé avant '
        'votre recherche.',
        style: t.bodySmall,
      ),
      if (widget.photoKey.available) ..._pexels(),
      if (photos != null && photos.isEmpty)
        const Padding(
          padding: EdgeInsets.only(top: 14),
          child: Text(
            'Aucune photo trouvée. Essayez un nom plus court, comme « pâtes '
            'poulet », ou l’onglet Dessin.',
          ),
        ),
      if (photos != null && photos.isNotEmpty) ...[
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [for (final p in photos.take(_shown)) _tile(p)],
        ),
        if (photos.length > _shown)
          TextButton.icon(
            onPressed: () => setState(() => _shown += _page),
            icon: const Icon(Icons.expand_more_rounded),
            label: const Text('Voir plus de photos'),
          ),
      ],
    ];
  }

  List<Widget> _pexels() => [
    Align(
      alignment: Alignment.centerLeft,
      child: Wrap(
        children: [
          // Pexels demande un lien visible vers son site.
          if (_hasKey)
            TextButton(
              onPressed: () => launchUrl(Uri.parse('https://www.pexels.com')),
              child: const Text('Photos fournies par Pexels'),
            ),
          TextButton(
            onPressed: _busy ? null : () => setState(() => _askKey = !_askKey),
            child: Text(
              _hasKey ? 'Changer la clé' : 'Ajouter les photos de Pexels',
            ),
          ),
        ],
      ),
    ),
    if (_askKey) ...[
      Text(
        'Créez un compte gratuit sur Pexels, demandez une clé, puis collez-la '
        'ici. Elle reste dans le coffre sécurisé de cet ordinateur.'
        '${_hasKey ? ' Laissez vide pour la retirer.' : ''}',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => launchUrl(Uri.parse('https://www.pexels.com/api/')),
          icon: const Icon(Icons.open_in_new_rounded, size: 18),
          label: const Text('Obtenir la clé'),
        ),
      ),
      TextField(
        controller: _key,
        enabled: !_busy,
        obscureText: true,
        onSubmitted: (_) => _saveKey(),
        decoration: InputDecoration(
          labelText: 'Clé Pexels',
          suffixIcon: IconButton(
            tooltip: 'Enregistrer la clé',
            icon: const Icon(Icons.check_rounded),
            onPressed: _busy ? null : _saveKey,
          ),
        ),
      ),
    ],
  ];

  Widget _tile(FoundPhoto p) => Tooltip(
    message: [p.title, ?p.author, ?p.license, p.source].join('\n'),
    child: Semantics(
      button: true,
      label: 'Choisir la photo ${p.title}',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.md),
        child: SizedBox(
          width: 136,
          height: 102,
          child: InkWell(
            onTap: () => _choose(p),
            child: Image.network(
              p.preview,
              headers: PhotoSearch.headers,
              fit: BoxFit.cover,
              cacheWidth: 408,
              excludeFromSemantics: true,
              errorBuilder: (context, _, _) => ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainer,
                child: const Icon(Icons.broken_image_outlined),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  // ------------------------------------------------------------ Internet

  List<Widget> _webTab(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return [
      Text(
        kIsWeb
            ? '1. Ouvrez la recherche d’images et choisissez une photo.\n'
                  '2. Gardez le doigt dessus, puis « Enregistrer dans Photos ».\n'
                  '3. Revenez ici et utilisez « Choisir une photo ».'
            : '1. Ouvrez la recherche d’images et choisissez une photo.\n'
                  '2. Clic droit dessus, puis « Copier l’adresse de l’image ».\n'
                  '3. Collez l’adresse ci-dessous.',
        style: t.bodyMedium?.copyWith(height: 1.6),
      ),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: () => launchUrl(
          Uri.https('www.google.com', '/search', {
            'udm': '2',
            'hl': 'fr',
            'q': _query.text.trim().isEmpty ? 'recette' : _query.text.trim(),
          }),
          mode: LaunchMode.externalApplication,
        ),
        icon: const Icon(Icons.travel_explore_rounded, size: 19),
        label: const Text('Chercher dans Google Images'),
      ),
      // Un navigateur ne laisse pas une page web lire les images d'autres sites.
      if (!kIsWeb) ...[
        const SizedBox(height: 14),
        TextField(
          controller: _link,
          enabled: !_busy,
          keyboardType: TextInputType.url,
          onSubmitted: (_) => _useLink(),
          decoration: InputDecoration(
            labelText: 'Adresse de l’image ou de la page',
            suffixIcon: IconButton(
              tooltip: 'Prendre cette photo',
              icon: const Icon(Icons.download_rounded),
              onPressed: _busy ? null : _useLink,
            ),
          ),
        ),
      ],
      const SizedBox(height: 10),
      Text(
        'Ces photos appartiennent à leurs auteurs : gardez-les pour votre '
        'carnet personnel.',
        style: t.bodySmall,
      ),
    ];
  }

  // -------------------------------------------------------------- Dessin

  List<Widget> _drawingTab(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return [
      Center(
        // Taille fixe : la fenêtre mesure son contenu, ce que le dessin, qui
        // s'adapte à sa place, ne permet pas.
        child: SizedBox(
          width: 240,
          height: 180,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Radii.md),
            child: RepaintBoundary(
              key: _drawingKey,
              child: DishDrawingView(drawing: _drawing, seed: widget.recipe.id),
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      Center(
        child: FilledButton(
          onPressed: _busy ? null : _useDrawing,
          child: const Text('Utiliser ce dessin'),
        ),
      ),
      const SizedBox(height: 16),
      Text(
        'Ou choisissez un autre plat :',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final name in allDrawings)
            Material(
              color: name == _drawing.main
                  ? scheme.primaryContainer
                  : scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(Radii.sm),
              child: InkWell(
                key: ValueKey('dessin-$name'),
                borderRadius: BorderRadius.circular(Radii.sm),
                onTap: () => setState(
                  () => _drawing = DishDrawing(
                    name,
                    drawingFor(widget.recipe).sides.where((s) => s != name).toList(),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: SizedBox.square(
                    dimension: 36,
                    child: DrawingImage(name),
                  ),
                ),
              ),
            ),
        ],
      ),
    ];
  }
}
