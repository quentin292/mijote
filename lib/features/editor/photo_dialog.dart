import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../import/fetcher.dart';
import '../../import/photo_search.dart';

typedef PickedPhoto = ({FoundPhoto photo, Uint8List bytes});

/// Propose des photos de plats similaires à [query]. Renvoie la photo choisie,
/// ou null si l'utilisateur garde la sienne.
Future<PickedPhoto?> findPhotoDialog(
  BuildContext context, {
  required String query,
  PhotoSearch? search,
}) => showDialog<PickedPhoto>(
  context: context,
  builder: (_) => _PhotoDialog(query: query, search: search ?? PhotoSearch()),
);

class _PhotoDialog extends StatefulWidget {
  const _PhotoDialog({required this.query, required this.search});
  final String query;
  final PhotoSearch search;
  @override
  State<_PhotoDialog> createState() => _PhotoDialogState();
}

class _PhotoDialogState extends State<_PhotoDialog> {
  late final _query = TextEditingController(text: widget.query);
  bool _busy = false;
  String? _error;
  List<FoundPhoto>? _photos;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    if (_busy || _query.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
      _photos = null;
    });
    List<FoundPhoto>? photos;
    String? error;
    try {
      photos = await widget.search.search(_query.text);
    } on FetchException catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _photos = photos;
      _error = error;
    });
  }

  Future<void> _choose(FoundPhoto photo) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final bytes = await widget.search.download(photo);
    if (!mounted) return;
    if (bytes != null) {
      return Navigator.pop(context, (photo: photo, bytes: bytes));
    }
    setState(() {
      _busy = false;
      _error = 'Cette photo n’a pas pu être téléchargée. Essayez-en une autre.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final photos = _photos;
    return AlertDialog(
      title: const Text('Trouver une photo similaire'),
      scrollable: true,
      content: SizedBox(
        width: 560,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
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
              'Ces mots sont envoyés à Wikimedia Commons et à Openverse, deux '
              'banques de photos libres. Rien n’est envoyé avant votre '
              'recherche.',
              style: t.bodySmall,
            ),
            if (_busy) ...[
              const SizedBox(height: 14),
              const LinearProgressIndicator(),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Text(_error!, style: TextStyle(color: scheme.error)),
              ),
            if (photos != null && photos.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 14),
                child: Text(
                  'Aucune photo trouvée. Essayez un nom plus court, comme '
                  '« pâtes poulet », ou en anglais.',
                ),
              ),
            if (photos != null && photos.isNotEmpty) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [for (final p in photos) _tile(p, scheme)],
              ),
            ],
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

  Widget _tile(FoundPhoto p, ColorScheme scheme) => Tooltip(
    message: [p.title, ?p.author, ?p.license].join('\n'),
    child: Semantics(
      button: true,
      label: 'Choisir la photo ${p.title}',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.md),
        child: SizedBox(
          width: 128,
          height: 96,
          child: InkWell(
            onTap: () => _choose(p),
            child: Image.network(
              p.url,
              headers: PhotoSearch.headers,
              fit: BoxFit.cover,
              cacheWidth: 384,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => ColoredBox(
                color: scheme.surfaceContainer,
                child: const Icon(Icons.broken_image_outlined),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
