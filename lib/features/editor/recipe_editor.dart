
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/icons.dart';
import '../../core/widgets/recipe_image.dart';
import '../../data/image_store.dart';
import '../../data/photo_key.dart';
import '../../domain/duplicates.dart';
import '../../domain/ingredient_parser.dart';
import '../../domain/models.dart';
import '../../import/import_service.dart';
import '../../import/pending_import.dart';
import '../../import/photo_search.dart';
import 'photo_dialog.dart';

class _IngRow {
  _IngRow({String text = '', this.isSection = false, this.uncertain = false, this.id}) : ctrl = TextEditingController(text: text);
  final TextEditingController ctrl;
  bool isSection;
  bool uncertain;
  final String? id;
  final key = UniqueKey();
}

class _StepRow {
  _StepRow({String text = '', this.uncertain = false, this.section, this.id}) : ctrl = TextEditingController(text: text);
  final TextEditingController ctrl;
  bool uncertain;
  String? section;
  final String? id;
  final key = UniqueKey();
}

enum DuplicateChoice { cancel, replace, merge, keepBoth }

/// Formulaire complet de recette : création, modification et validation
/// d'un import (aperçu modifiable avant enregistrement).
class RecipeEditor extends ConsumerStatefulWidget {
  const RecipeEditor({super.key, required this.initial, this.draft, required this.onSaved, this.onCancel, this.isNew = true});
  final Recipe initial;
  final ImportDraft? draft;
  final bool isNew;
  final void Function(Recipe saved) onSaved;
  final VoidCallback? onCancel;

  @override
  ConsumerState<RecipeEditor> createState() => _RecipeEditorState();
}

class _RecipeEditorState extends ConsumerState<RecipeEditor> {
  late final Recipe r = widget.initial.copy();
  late final _title = TextEditingController(text: r.title);
  late final _desc = TextEditingController(text: r.description);
  late final _servings = TextEditingController(text: r.servings?.toString() ?? '');
  late final _prep = TextEditingController(text: r.prepMinutes?.toString() ?? '');
  late final _cook = TextEditingController(text: r.cookMinutes?.toString() ?? '');
  late final _total = TextEditingController(text: r.totalMinutes?.toString() ?? '');
  late final _notes = TextEditingController(text: r.notes);
  late final _comment = TextEditingController(text: r.personalComment);
  late final _source = TextEditingController(text: r.sourceUrl);
  final _tagInput = TextEditingController();
  late final List<_IngRow> _ings = _initialIngredients();
  late final List<_StepRow> _steps = r.steps.map((s) => _StepRow(text: s.text, uncertain: s.uncertain, section: s.section, id: s.id)).toList();
  late final Set<String> _tagNames = {};
  Uint8List? _newImage;
  bool _removeImage = false;

  /// Recherche d'une vraie photo pendant que l'utilisateur relit l'import.
  Future<void>? _photoSearch;
  bool _photoFound = false;
  bool _saving = false;
  bool _dirty = false;

  List<_IngRow> _initialIngredients() {
    final out = <_IngRow>[];
    String? section;
    for (final i in r.ingredients) {
      if (i.section != null && i.section != section) {
        out.add(_IngRow(text: i.section!, isSection: true));
        section = i.section;
      }
      out.add(_IngRow(text: ingredientToText(i), uncertain: i.uncertain, id: i.id));
    }
    return out;
  }

  @override
  void initState() {
    super.initState();
    _newImage = widget.draft?.imageBytes;
    final tags = ref.read(tagsProvider).value ?? const [];
    _tagNames.addAll(tags.where((t) => r.tagIds.contains(t.id)).map((t) => t.name));
    // Suggestions issues de l'import : mots-clés correspondant à des tags existants.
    final kws = widget.draft?.keywords ?? const [];
    for (final k in kws) {
      final match = tags.where((t) => t.name.toLowerCase() == k.toLowerCase()).firstOrNull;
      if (match != null) _tagNames.add(match.name);
    }
    _tagNames.addAll(widget.draft?.mainIngredients ?? const []);
    final draft = widget.draft;
    if (draft != null && r.categoryIds.isEmpty) {
      r.categoryIds.addAll(categoriesFor(draft, ref.read(categoriesProvider).value ?? const []));
    }
    if (_ings.isEmpty) _ings.add(_IngRow());
    if (_steps.isEmpty) _steps.add(_StepRow());
    final photo = _newImage;
    if (photo != null && !ImageStore.looksLikeImage(photo)) _newImage = null;
    if (draft != null && _newImage == null && r.imageFile == null && r.title.trim().isNotEmpty) {
      _photoSearch = _findSurePhoto(r.title);
    }
  }

  /// Une vraie photo est préférée au dessin quand l'import n'en donne pas. Un
  /// choix fait entre-temps par l'utilisateur, dessin compris, passe avant.
  Future<void> _findSurePhoto(String title) async {
    LinkedPhoto? found;
    try {
      found = await (await ref.read(photoSearchProvider)()).findSure(title);
    } catch (_) {
      // Sans réseau, le dessin reste.
    }
    if (!mounted) return;
    if (found != null && _newImage == null && !_removeImage) {
      _setImage(found.bytes, credit: found.credit);
      _photoFound = true;
    }
    setState(() => _photoSearch = null);
  }

  /// Change l'image et sa mention dans les notes. Les licences libres demandent
  /// de citer l'auteur ; l'ancienne mention part avec l'ancienne photo.
  void _setImage(Uint8List? bytes, {String credit = ''}) => setState(() {
    _newImage = bytes;
    _removeImage = bytes == null;
    _photoFound = false;
    _dirty = true;
    final kept = _notes.text.split('\n').where((l) => !l.startsWith(FoundPhoto.creditPrefix));
    _notes.text = [...kept, if (credit.isNotEmpty) credit].join('\n').trim();
  });

  void _markDirty() {
    if (!_dirty) setState(() => _dirty = true);
  }

  int? _int(TextEditingController c) {
    final v = int.tryParse(c.text.trim());
    return v == null || v <= 0 ? null : v;
  }

  Recipe _build() {
    final out = r.copy();
    out.title = _title.text.trim();
    out.description = _desc.text.trim().isEmpty ? null : _desc.text.trim();
    out.servings = _int(_servings);
    out.prepMinutes = _int(_prep);
    out.cookMinutes = _int(_cook);
    out.totalMinutes = _int(_total);
    out.notes = _notes.text.trim().isEmpty ? null : _notes.text.trim();
    out.personalComment = _comment.text.trim().isEmpty ? null : _comment.text.trim();
    final src = _source.text.trim();
    out.sourceUrl = src.isEmpty ? null : src;
    out.categoryIds = {...r.categoryIds};
    out.difficulty = r.difficulty;
    String? section;
    out.ingredients = [];
    for (final row in _ings) {
      final text = row.ctrl.text.trim();
      if (text.isEmpty) continue;
      if (row.isSection) {
        section = text;
        continue;
      }
      final parsed = parseIngredientLine(text, section: section);
      out.ingredients.add(Ingredient(
        id: row.id,
        quantity: parsed.quantity,
        quantityMax: parsed.quantityMax,
        unit: parsed.unit,
        name: parsed.name,
        note: parsed.note,
        section: section,
        uncertain: row.uncertain,
        raw: text,
      ));
    }
    out.steps = [
      for (final s in _steps)
        if (s.ctrl.text.trim().isNotEmpty) RecipeStep(id: s.id, text: s.ctrl.text.trim(), section: s.section, uncertain: s.uncertain),
    ];
    // Statut : une recette vérifiée par l'utilisateur n'est plus « à compléter ».
    final hasUncertain = out.ingredients.any((i) => i.uncertain) || out.steps.any((s) => s.uncertain);
    if (out.extractionStatus != ExtractionStatus.manual) {
      if (out.title.isNotEmpty && out.ingredients.isNotEmpty && out.steps.isNotEmpty && !hasUncertain) {
        out.extractionStatus = ExtractionStatus.complete;
        out.extractionWarnings = [];
      } else if (out.ingredients.isNotEmpty || out.steps.isNotEmpty) {
        out.extractionStatus = ExtractionStatus.partial;
      }
    }
    return out;
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) {
      showMessage(context, 'Donnez un titre à la recette.');
      return;
    }
    setState(() => _saving = true);
    final services = ref.read(servicesProvider);
    final repo = services.repo;
    try {
      // Laisse une chance à la photo en cours de recherche, sans bloquer.
      await _photoSearch?.timeout(const Duration(seconds: 8), onTimeout: () {});
      if (!mounted) return;
      var out = _build();
      // Photo
      if (_removeImage) out.imageFile = null;
      if (_newImage != null) {
        final name = await services.images.save(_newImage!);
        if (name != null) {
          out.imageFile = name;
        } else if (mounted) {
          showMessage(context, 'Cette image n\'est pas dans un format reconnu (JPEG, PNG, WebP, GIF).');
        }
      }
      // Tags
      out.tagIds = {};
      for (final n in _tagNames) {
        out.tagIds.add((await repo.ensureTag(n)).id);
      }
      // Doublons (nouvelles recettes uniquement)
      if (widget.isNew) {
        final library = ref.read(recipesProvider).value ?? await repo.loadRecipes();
        final dups = findDuplicates(out, library);
        if (dups.isNotEmpty && mounted) {
          final choice = await _askDuplicate(dups.first);
          switch (choice) {
            case DuplicateChoice.cancel:
            case null:
              setState(() => _saving = false);
              return;
            case DuplicateChoice.replace:
              final existing = dups.first.recipe;
              final replaced = Recipe.fromJson({
                ...out.toJson(),
                'id': existing.id,
                'createdAt': existing.createdAt.toUtc().toIso8601String(),
                'isFavorite': existing.isFavorite,
                'rating': existing.rating ?? out.rating,
                'personalComment': existing.personalComment ?? out.personalComment,
              });
              out = replaced;
            case DuplicateChoice.merge:
              out = mergeRecipes(dups.first.recipe, out);
            case DuplicateChoice.keepBoth:
              break;
          }
        }
      }
      await repo.saveRecipe(out);
      _dirty = false;
      widget.onSaved(out);
    } catch (e) {
      if (mounted) showMessage(context, 'Enregistrement impossible : $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<DuplicateChoice?> _askDuplicate(DuplicateCandidate d) => showDialog<DuplicateChoice>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Recette similaire déjà enregistrée'),
          content: SizedBox(
            width: 460,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Card(
                child: ListTile(
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(width: 56, height: 56, child: RecipeImage(recipe: d.recipe, cacheWidth: 160)),
                  ),
                  title: Text(d.recipe.title),
                  subtitle: Text(d.reasons.join(' · ')),
                ),
              ),
              const SizedBox(height: 14),
              const Text('Que souhaitez-vous faire ? La recette existante n\'est jamais supprimée sans votre accord.'),
            ]),
          ),
          actionsOverflowDirection: VerticalDirection.down,
          actionsOverflowButtonSpacing: 6,
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, DuplicateChoice.cancel), child: const Text('Ignorer l\'import')),
            OutlinedButton(onPressed: () => Navigator.pop(c, DuplicateChoice.merge), child: const Text('Fusionner')),
            OutlinedButton(onPressed: () => Navigator.pop(c, DuplicateChoice.replace), child: const Text('Remplacer')),
            FilledButton(onPressed: () => Navigator.pop(c, DuplicateChoice.keepBoth), child: const Text('Enregistrer quand même')),
          ],
        ),
      );

  Future<void> _pickImage() async {
    final f = await FilePicker.pickFile(type: FileType.image, dialogTitle: 'Choisir une photo');
    if (f == null) return;
    final bytes = await f.readAsBytes();
    if (mounted) _setImage(bytes);
  }

  Future<void> _findPhoto() async {
    final found = await findPhotoDialog(context, recipe: _build());
    if (found == null || !mounted) return;
    _setImage(found.bytes, credit: found.credit);
  }

  Future<void> _bulkAdd({required bool ingredients}) async {
    final ctrl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(ingredients ? 'Coller une liste d\'ingrédients' : 'Coller des étapes'),
        content: SizedBox(
          width: 520,
          child: TextField(
            controller: ctrl,
            autofocus: true,
            minLines: 8,
            maxLines: 16,
            decoration: InputDecoration(
              hintText: ingredients ? '300 g de pâtes\n2 tomates\n20 cl de crème' : '1. Faire bouillir l\'eau…\n2. Ajouter les pâtes…',
              helperText: 'Une ligne par ${ingredients ? 'ingrédient' : 'étape'}.',
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: const Text('Ajouter')),
        ],
      ),
    );
    if (text == null || text.trim().isEmpty) return;
    final lines = text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty);
    setState(() {
      if (ingredients) {
        _ings.removeWhere((r) => r.ctrl.text.trim().isEmpty);
        for (final l in lines) {
          final isSection = RegExp(r'^[^\d]{2,30}:\s*$').hasMatch(l);
          _ings.add(_IngRow(text: isSection ? l.replaceAll(':', '').trim() : stripBullet(l), isSection: isSection));
        }
      } else {
        _steps.removeWhere((r) => r.ctrl.text.trim().isEmpty);
        for (final l in lines) {
          _steps.add(_StepRow(text: l.replaceFirst(RegExp(r'^(?:[ée]tape\s*)?\d+\s*[.)\-:]\s*', caseSensitive: false), '')));
        }
      }
      _dirty = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final wide = MediaQuery.sizeOf(context).width >= 980;
    final pad = Breakpoints.pagePadding(context);
    final main = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (widget.draft != null) ...[_ImportStatus(draft: widget.draft!), const SizedBox(height: 22)],
      _section('Informations', [
        TextField(
          controller: _title,
          onChanged: (_) => _markDirty(),
          style: t.titleLarge,
          decoration: const InputDecoration(labelText: 'Titre de la recette *'),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _desc,
          onChanged: (_) => _markDirty(),
          minLines: 1,
          maxLines: 4,
          decoration: const InputDecoration(labelText: 'Description (facultatif)'),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(builder: (context, box) {
          // 4 colonnes si la place le permet, sinon 2.
          final cols = box.maxWidth >= 760 ? 4 : 2;
          final w = (box.maxWidth - 12 * (cols - 1)) / cols;
          return Wrap(spacing: 12, runSpacing: 12, children: [
            _numField(_servings, 'Personnes', Icons.people_alt_outlined, width: w),
            _numField(_prep, 'Préparation (min)', Icons.timer_outlined, width: w),
            _numField(_cook, 'Cuisson (min)', Icons.local_fire_department_outlined, width: w),
            _numField(_total, 'Total (min)', Icons.schedule_rounded, helper: 'Vide = prép. + cuisson', width: w),
          ]);
        }),
        const SizedBox(height: 16),
        Text('Difficulté', style: t.titleSmall),
        const SizedBox(height: 8),
        SegmentedButton<int>(
          // Sans coche et avec peu de marge : « Moyenne » tient sur un iPhone.
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
          segments: [
            const ButtonSegment(value: 0, label: Text('—')),
            for (final d in Difficulty.values) ButtonSegment(value: d.value, label: Text(d.label)),
          ],
          selected: {r.difficulty ?? 0},
          onSelectionChanged: (v) => setState(() {
            r.difficulty = v.first == 0 ? null : v.first;
            _dirty = true;
          }),
        ),
      ]),
      _section('Ingrédients', [
        Text('Écrivez naturellement : « 300 g de pâtes », « 2 c. à soupe d\'huile ». Quantités et unités sont reconnues automatiquement.',
            style: t.bodySmall),
        const SizedBox(height: 12),
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: _ings.length,
          onReorderItem: (a, b) => setState(() {
            _ings.insert(b, _ings.removeAt(a));
            _dirty = true;
          }),
          itemBuilder: (c, i) => _ingredientRow(i),
        ),
        Wrap(spacing: 8, runSpacing: 4, children: [
          TextButton.icon(onPressed: () => setState(() => _ings.add(_IngRow())), icon: const Icon(Icons.add_rounded), label: const Text('Ingrédient')),
          TextButton.icon(
            onPressed: () => setState(() => _ings.add(_IngRow(isSection: true))),
            icon: const Icon(Icons.title_rounded),
            label: const Text('Intertitre'),
          ),
          TextButton.icon(onPressed: () => _bulkAdd(ingredients: true), icon: const Icon(Icons.content_paste_rounded), label: const Text('Coller une liste')),
        ]),
      ]),
      _section('Étapes de préparation', [
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: _steps.length,
          onReorderItem: (a, b) => setState(() {
            _steps.insert(b, _steps.removeAt(a));
            _dirty = true;
          }),
          itemBuilder: (c, i) => _stepRow(i),
        ),
        Wrap(spacing: 8, children: [
          TextButton.icon(onPressed: () => setState(() => _steps.add(_StepRow())), icon: const Icon(Icons.add_rounded), label: const Text('Étape')),
          TextButton.icon(onPressed: () => _bulkAdd(ingredients: false), icon: const Icon(Icons.content_paste_rounded), label: const Text('Coller des étapes')),
        ]),
      ]),
      _section('Notes personnelles', [
        TextField(
          controller: _comment,
          onChanged: (_) => _markDirty(),
          minLines: 2,
          maxLines: 5,
          decoration: const InputDecoration(labelText: 'Mon avis / commentaire', hintText: 'Ce que j\'en ai pensé, ce que je changerais…'),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _notes,
          onChanged: (_) => _markDirty(),
          minLines: 2,
          maxLines: 8,
          decoration: const InputDecoration(labelText: 'Notes', hintText: 'Astuces, variantes, accompagnements…'),
        ),
      ]),
    ]);

    final side = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _section('Photo', [_photo()]),
      _section('Catégories', [_categories()]),
      _section('Tags', [_tags()]),
      _section('Lien d\'origine', [
        TextField(
          controller: _source,
          onChanged: (_) => _markDirty(),
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(hintText: 'https://…', prefixIcon: Icon(Icons.link_rounded)),
        ),
        if (widget.draft != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Le lien original est toujours conservé avec la recette.', style: t.bodySmall),
          ),
      ]),
    ]);

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await confirm(context,
            title: 'Quitter sans enregistrer ?', message: 'Vos modifications seront perdues.', confirmLabel: 'Quitter', destructive: true);
        if (leave && context.mounted) {
          setState(() => _dirty = false);
          widget.onCancel?.call();
          if (widget.onCancel == null) Navigator.of(context).maybePop();
        }
      },
      child: Column(children: [
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(pad, 8, pad, 32),
            child: PageWidth(
              max: 1200,
              child: wide
                  ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(flex: 7, child: main),
                      const SizedBox(width: 28),
                      Expanded(flex: 4, child: side),
                    ])
                  : Column(children: [main, side]),
            ),
          ),
        ),
        _SaveBar(saving: _saving, onSave: _save, onCancel: widget.onCancel, isImport: widget.draft != null),
      ]),
    );
  }

  Widget _section(String title, List<Widget> children) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: scheme.surface, borderRadius: BorderRadius.circular(Radii.lg), border: Border.all(color: scheme.outlineVariant)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 14),
        ...children,
      ]),
    );
  }

  Widget _numField(TextEditingController c, String label, IconData icon, {String? helper, double width = 168}) => SizedBox(
        width: width,
        child: TextField(
          controller: c,
          onChanged: (_) => _markDirty(),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
          decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon, size: 20), helperText: helper),
        ),
      );

  Widget _ingredientRow(int i) {
    final row = _ings[i];
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Padding(
      key: row.key,
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ReorderableDragStartListener(
          index: i,
          child: Padding(
            padding: const EdgeInsets.only(top: 14, right: 6),
            child: MouseRegion(cursor: SystemMouseCursors.grab, child: Icon(Icons.drag_indicator_rounded, color: scheme.outline)),
          ),
        ),
        Expanded(
          child: ValueListenableBuilder(
            valueListenable: row.ctrl,
            builder: (c, v, _) {
              final parsed = row.isSection || v.text.trim().isEmpty ? null : parseIngredientLine(v.text);
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                TextField(
                  controller: row.ctrl,
                  onChanged: (_) => _markDirty(),
                  style: row.isSection ? t.titleSmall?.copyWith(color: scheme.primary) : null,
                  decoration: InputDecoration(
                    hintText: row.isSection ? 'Intertitre (ex. Pour la sauce)' : 'ex. 200 g de farine',
                    isDense: true,
                    fillColor: row.uncertain ? scheme.tertiaryContainer : null,
                    prefixIcon: row.isSection ? const Icon(Icons.title_rounded, size: 18) : null,
                  ),
                ),
                if (parsed != null && (parsed.quantity != null || parsed.unit != null))
                  Padding(
                    padding: const EdgeInsets.only(left: 4, top: 4),
                    child: Text(
                      [
                        if (parsed.quantity != null) 'Qté : ${formatQuantity(Ingredient(name: '', quantity: parsed.quantity, quantityMax: parsed.quantityMax))}',
                        if (parsed.unit != null) 'Unité : ${formatQuantity(Ingredient(name: '', unit: parsed.unit)).trim()}',
                        'Ingrédient : ${parsed.name}',
                      ].join('  ·  '),
                      style: t.bodySmall,
                    ),
                  ),
              ]);
            },
          ),
        ),
        if (!row.isSection)
          IconButton(
            tooltip: row.uncertain ? 'Marqué incertain (cliquer pour valider)' : 'Marquer comme incertain',
            icon: Icon(row.uncertain ? Icons.help_rounded : Icons.help_outline_rounded, color: row.uncertain ? MijoteColors.honey : scheme.outline),
            onPressed: () => setState(() {
              row.uncertain = !row.uncertain;
              _dirty = true;
            }),
          ),
        IconButton(
          tooltip: 'Supprimer',
          icon: Icon(Icons.close_rounded, color: scheme.outline),
          onPressed: () => setState(() {
            _ings.removeAt(i);
            _dirty = true;
          }),
        ),
      ]),
    );
  }

  Widget _stepRow(int i) {
    final row = _steps[i];
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      key: row.key,
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ReorderableDragStartListener(
          index: i,
          child: Container(
            margin: const EdgeInsets.only(top: 8, right: 10),
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: scheme.primaryContainer, shape: BoxShape.circle),
            child: MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: Text('${i + 1}', style: TextStyle(color: scheme.onPrimaryContainer, fontWeight: FontWeight.w600)),
            ),
          ),
        ),
        Expanded(
          child: TextField(
            controller: row.ctrl,
            onChanged: (_) => _markDirty(),
            minLines: 2,
            maxLines: 8,
            decoration: InputDecoration(
              hintText: 'Décrivez l\'étape…',
              fillColor: row.uncertain ? scheme.tertiaryContainer : null,
            ),
          ),
        ),
        Column(children: [
          IconButton(
            tooltip: row.uncertain ? 'Marquée incertaine (cliquer pour valider)' : 'Marquer comme incertaine',
            icon: Icon(row.uncertain ? Icons.help_rounded : Icons.help_outline_rounded, color: row.uncertain ? MijoteColors.honey : scheme.outline),
            onPressed: () => setState(() {
              row.uncertain = !row.uncertain;
              _dirty = true;
            }),
          ),
          IconButton(
            tooltip: 'Supprimer',
            icon: Icon(Icons.close_rounded, color: scheme.outline),
            onPressed: () => setState(() {
              _steps.removeAt(i);
              _dirty = true;
            }),
          ),
        ]),
      ]),
    );
  }

  Widget _photo() {
    Widget preview;
    if (_newImage != null) {
      preview = Image.memory(_newImage!, fit: BoxFit.cover, errorBuilder: (_, _, _) => RecipePlaceholder(recipe: r));
    } else if (!_removeImage && r.imageFile != null) {
      preview = RecipeImage(recipe: r);
    } else {
      // Ce que la recette montrera tant qu'elle n'a pas de photo.
      preview = RecipePlaceholder(recipe: _build());
    }
    final hasImage = _newImage != null || (!_removeImage && r.imageFile != null);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(Radii.md),
        child: AspectRatio(aspectRatio: 4 / 3, child: InkWell(onTap: _pickImage, child: preview)),
      ),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _pickImage,
            icon: const Icon(Icons.photo_library_outlined, size: 19),
            label: Text(hasImage ? 'Changer' : 'Choisir une photo'),
          ),
        ),
        if (hasImage) ...[
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Retirer la photo',
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: () => _setImage(null),
          ),
        ],
      ]),
      if (_photoSearch != null)
        const Padding(
          padding: EdgeInsets.only(top: 10),
          child: Text('Recherche d\'une vraie photo du plat…', textAlign: TextAlign.center),
        )
      else if (_photoFound)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
            'Photo trouvée automatiquement. Changez-la si elle ne ressemble pas à votre plat.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      const SizedBox(height: 4),
      TextButton.icon(
        onPressed: _findPhoto,
        icon: const Icon(Icons.image_search_rounded, size: 19),
        label: const Text('Photo ou dessin du plat'),
      ),
    ]);
  }

  Widget _categories() {
    final cats = ref.watch(categoriesProvider).value ?? const [];
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final c in cats)
        FilterChip(
          avatar: Icon(iconFor(c.icon), size: 16),
          label: Text(c.name),
          selected: r.categoryIds.contains(c.id),
          onSelected: (s) => setState(() {
            s ? r.categoryIds.add(c.id) : r.categoryIds.remove(c.id);
            _dirty = true;
          }),
        ),
    ]);
  }

  Widget _tags() {
    final all = ref.watch(tagsProvider).value ?? const [];
    final suggestions = all.map((t) => t.name).where((n) => !_tagNames.contains(n)).toList();
    void add(String v) {
      final name = v.trim();
      if (name.isEmpty) return;
      setState(() {
        _tagNames.add(name[0].toUpperCase() + name.substring(1));
        _tagInput.clear();
        _dirty = true;
      });
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (_tagNames.isNotEmpty)
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final n in _tagNames)
            InputChip(
              label: Text(n),
              onDeleted: () => setState(() {
                _tagNames.remove(n);
                _dirty = true;
              }),
            ),
        ]),
      const SizedBox(height: 10),
      TextField(
        controller: _tagInput,
        onSubmitted: add,
        decoration: InputDecoration(
          hintText: 'Ajouter un tag…',
          isDense: true,
          suffixIcon: IconButton(icon: const Icon(Icons.add_rounded), tooltip: 'Ajouter', onPressed: () => add(_tagInput.text)),
        ),
      ),
      if (suggestions.isNotEmpty) ...[
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final s in suggestions.take(14))
            ActionChip(label: Text('+ $s'), visualDensity: VisualDensity.compact, onPressed: () => add(s)),
        ]),
      ],
    ]);
  }
}

class _SaveBar extends StatelessWidget {
  const _SaveBar({required this.saving, required this.onSave, this.onCancel, required this.isImport});
  final bool saving;
  final VoidCallback onSave;
  final VoidCallback? onCancel;
  final bool isImport;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(color: scheme.surface, border: Border(top: BorderSide(color: scheme.outlineVariant))),
      padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + MediaQuery.paddingOf(context).bottom),
      child: Row(children: [
        if (onCancel != null) TextButton(onPressed: saving ? null : onCancel, child: Text(isImport ? 'Abandonner' : 'Annuler')),
        const Spacer(),
        FilledButton.icon(
          onPressed: saving ? null : onSave,
          icon: saving
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.check_rounded),
          label: const Text('Enregistrer la recette'),
        ),
      ]),
    );
  }
}

class _ImportStatus extends StatelessWidget {
  const _ImportStatus({required this.draft});
  final ImportDraft draft;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final (tone, icon) = switch (draft.status) {
      ExtractionStatus.complete => (BannerTone.success, Icons.check_circle_rounded),
      ExtractionStatus.partial => (BannerTone.warning, Icons.rule_rounded),
      _ => (BannerTone.error, Icons.edit_note_rounded),
    };
    final msg = [
      if (draft.errorMessage != null) draft.errorMessage!,
      ...draft.warnings,
      if (draft.status == ExtractionStatus.complete) 'Vérifiez la fiche puis enregistrez.',
    ].join('\n');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InfoBanner(icon: icon, tone: tone, title: draft.status.label, message: msg.isEmpty ? null : msg),
      const SizedBox(height: 8),
      Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 4),
          title: Text('Détails de l\'analyse${draft.usedAi ? ' (IA utilisée)' : ' (analyse locale, sans IA)'}', style: t.bodyMedium),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                child: Text(draft.log.map((l) => '• $l').join('\n'), style: t.bodySmall),
              ),
            ),
            if (draft.sourceText != null && draft.sourceText!.trim().isNotEmpty)
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 260),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(Radii.md),
                ),
                child: SingleChildScrollView(
                  child: SelectableText('Texte d\'origine :\n\n${draft.sourceText!.trim()}', style: t.bodySmall),
                ),
              ),
          ],
        ),
      ),
    ]);
  }
}
