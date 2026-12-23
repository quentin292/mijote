import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/widgets/common.dart';
import '../../domain/models.dart';
import '../../domain/thermomix.dart';
import '../../import/ai/ai_provider.dart';
import '../../import/ai/claude.dart';

/// Relecture de l'adaptation Thermomix avant enregistrement.
///
/// Rien n'est écrit tant que l'utilisateur n'enregistre pas ; la recette
/// d'origine n'est jamais modifiée.
class ThermomixScreen extends ConsumerWidget {
  const ThermomixScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(
      title: const Text('Adapter pour Thermomix TM7'),
      leading: IconButton(
        tooltip: 'Fermer',
        icon: const Icon(Icons.close_rounded),
        onPressed: () => Navigator.of(context).maybePop(),
      ),
    ),
    body: AsyncView(
      value: ref.watch(recipeProvider(id)),
      builder: (recipe) => recipe == null || recipe.steps.isEmpty
          ? const EmptyState(
              icon: Icons.no_meals_rounded,
              title: 'Rien à adapter',
              message: 'Cette recette est introuvable ou n’a aucune étape.',
            )
          : _Review(key: ValueKey(recipe.id), recipe: recipe),
    ),
  );
}

/// Champs de saisie d'une étape.
class _Row {
  _Row(this.step)
    : text = TextEditingController(text: step.text),
      time = TextEditingController(text: step.time?.value.toString()),
      heat = TextEditingController(text: step.heat?.value.toString()),
      speed = TextEditingController(text: step.speed?.value.short);

  final ThermomixStep step;
  final TextEditingController text;
  final TextEditingController time;
  final TextEditingController heat;
  final TextEditingController speed;

  static bool _bad(TextEditingController c, Object? parsed) =>
      c.text.trim().isNotEmpty && parsed == null;

  bool get badTime => _bad(time, TmDuration.parse(time.text));
  bool get badHeat => _bad(heat, TmHeat.parse(heat.text));
  bool get badSpeed => _bad(speed, TmSpeed.parse(speed.text));

  bool get blocked =>
      step.usesMachine &&
      (badTime || badHeat || badSpeed || step.problems.isNotEmpty);

  bool get hasSuggestion => [
    step.time?.origin,
    step.heat?.origin,
    step.speed?.origin,
    step.reverse?.origin,
  ].any((o) => o?.isSuggestion ?? false);

  /// Réaffiche les réglages après une proposition de Claude.
  void refresh() {
    time.text = step.time?.value.toString() ?? '';
    heat.text = step.heat?.value.toString() ?? '';
    speed.text = step.speed?.value.short ?? '';
  }

  void acceptSuggestions() {
    TmValue<T>? ok<T>(TmValue<T>? v) => v == null || !v.origin.isSuggestion
        ? v
        : TmValue(v.value, TmOrigin.user);
    step
      ..time = ok(step.time)
      ..heat = ok(step.heat)
      ..speed = ok(step.speed)
      ..reverse = ok(step.reverse);
  }

  void dispose() {
    for (final c in [text, time, heat, speed]) {
      c.dispose();
    }
  }
}

class _Review extends ConsumerStatefulWidget {
  const _Review({super.key, required this.recipe});
  final Recipe recipe;

  @override
  ConsumerState<_Review> createState() => _ReviewState();
}

class _ReviewState extends ConsumerState<_Review> {
  // Photo de la recette à l'ouverture : une synchronisation pendant la
  // relecture ne doit pas mélanger deux versions.
  late final Recipe _original = widget.recipe.copy();
  late final List<_Row> _rows = [
    for (final s in convertToThermomix(_original)) _Row(s),
  ];
  bool _dirty = false;
  bool _saving = false;
  _Row? _asking;

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  void _edit(VoidCallback change) => setState(() {
    change();
    _dirty = true;
  });

  /// Demande à Claude les réglages manquants d'une étape.
  Future<void> _askClaude(_Row row) async {
    setState(() => _asking = row);
    String message;
    var changed = false;
    try {
      final claude = await ref.read(servicesProvider).claude();
      if (claude == null) {
        throw AiException('Claude est désactivé dans les paramètres.');
      }
      changed = await claude.completeThermomixStep(
        row.step,
        _original.ingredients,
      );
      final cost = 'Coût estimé : ${formatEuros(claude.lastCost)}.';
      message = changed
          ? 'Réglages proposés par Claude, à vérifier. $cost'
          : 'Claude ne propose aucun réglage fiable. $cost';
    } on AiException catch (e) {
      message = e.message;
    }
    if (!mounted) return;
    setState(() {
      _asking = null;
      if (changed) {
        row.refresh();
        _dirty = true;
      }
    });
    showMessage(context, message);
  }

  void _close() => context.canPop()
      ? context.pop()
      : context.go('/recette/${widget.recipe.id}');

  Future<void> _save() async {
    if (_rows.any((r) => r.blocked)) {
      showMessage(context, 'Corrigez les réglages signalés en rouge.');
      return;
    }
    setState(() => _saving = true);
    try {
      final repo = ref.read(servicesProvider).repo;
      final copy = buildThermomixRecipe(_original, [
        for (final r in _rows) r.step,
      ]);
      copy.tagIds = {...copy.tagIds, (await repo.ensureTag(thermomixTag)).id};
      await repo.saveRecipe(copy);
      if (!mounted) return;
      setState(() => _dirty = false);
      showMessage(context, 'Version Thermomix enregistrée à part.');
      context.pushReplacement('/recette/${copy.id}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, 'Enregistrement impossible : $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final claude = ref.watch(claudeEnabledProvider);
    int count(TmStatus s) => _rows.where((r) => r.step.status == s).length;
    final todo = count(TmStatus.toComplete);
    final failed = count(TmStatus.notConverted);
    final off = count(TmStatus.offMachine);
    String steps(int n) => '$n étape${n > 1 ? 's' : ''}';
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await confirm(
          context,
          title: 'Quitter sans enregistrer ?',
          message:
              'Cette adaptation sera perdue. La recette d’origine '
              'reste intacte.',
          confirmLabel: 'Quitter',
          destructive: true,
        );
        if (!leave || !mounted) return;
        setState(() => _dirty = false);
        _close();
      },
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: PageWidth(
                max: 860,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_original.title, style: t.headlineSmall),
                    const SizedBox(height: 14),
                    const InfoBanner(
                      icon: Icons.fact_check_outlined,
                      title: 'À vérifier avant de cuisiner',
                      message:
                          'Les valeurs « recette » sont écrites dans votre '
                          'recette. Les « suggestions » combinent les repères '
                          'Vorwerk de 2021 et 2023 et les limites du manuel '
                          'TM7 de 2025 : contrôlez-les. Le reste est laissé '
                          'vide. '
                          'Adaptation non officielle, sans lien avec Vorwerk '
                          'et non certifiée.',
                    ),
                    if (todo + failed + off > 0) ...[
                      const SizedBox(height: 10),
                      InfoBanner(
                        icon: Icons.checklist_rounded,
                        tone: BannerTone.warning,
                        title: [
                          if (todo > 0) '${steps(todo)} à compléter',
                          if (failed > 0)
                            '${steps(failed)} non convertie'
                                '${failed > 1 ? 's' : ''}',
                          if (off > 0) '${steps(off)} hors Thermomix',
                        ].join(' · '),
                        message:
                            'Vous pouvez enregistrer quand même : ces étapes '
                            'resteront signalées.',
                      ),
                    ],
                    const SizedBox(height: 18),
                    for (final (i, r) in _rows.indexed)
                      _StepCard(
                        number: i + 1,
                        row: r,
                        onEdit: _edit,
                        asking: _asking == r,
                        onAskClaude: claude && _asking == null && !r.blocked
                            ? () => _askClaude(r)
                            : null,
                      ),
                    ExpansionTile(
                      title: const Text('Étapes d’origine'),
                      childrenPadding: const EdgeInsets.all(16),
                      expandedCrossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (i, s) in _original.steps.indexed)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: SelectableText('${i + 1}. ${s.text}'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: PageWidth(
                max: 860,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => Navigator.of(context).maybePop(),
                      child: const Text('Annuler'),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: FilledButton.icon(
                        onPressed: _saving ? null : _save,
                        icon: const Icon(Icons.save_outlined),
                        label: const Text('Enregistrer une copie'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StepCard extends StatelessWidget {
  const _StepCard({
    required this.number,
    required this.row,
    required this.onEdit,
    required this.asking,
    this.onAskClaude,
  });
  final int number;
  final _Row row;
  final void Function(VoidCallback change) onEdit;
  final bool asking;

  /// Nul si Claude est désactivé ou occupé.
  final VoidCallback? onAskClaude;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final s = row.step;
    final (bg, fg) = switch (s.status) {
      TmStatus.ready => (scheme.primaryContainer, scheme.onPrimaryContainer),
      TmStatus.toComplete || TmStatus.notConverted => (
        scheme.tertiaryContainer,
        scheme.onTertiaryContainer,
      ),
      _ => (scheme.surfaceContainerHighest, scheme.onSurfaceVariant),
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Étape $number', style: t.titleMedium),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    s.status.label,
                    style: t.labelMedium?.copyWith(color: fg),
                  ),
                ),
                if (s.section != null)
                  Text(
                    s.section!,
                    style: t.bodySmall?.copyWith(color: scheme.primary),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: row.text,
              minLines: 1,
              maxLines: null,
              decoration: InputDecoration(
                labelText: 'Texte de l’étape $number',
              ),
              onChanged: (v) => onEdit(() => s.text = v),
            ),
            if (!s.usesMachine && s.reason != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Étape conservée telle quelle : ${s.reason}.',
                  style: t.bodySmall,
                ),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Se fait dans le Thermomix'),
              value: s.usesMachine,
              onChanged: (v) => onEdit(() {
                s.usesMachine = v;
                if (!v && s.hasSettings) s.reason ??= 'à faire à part';
              }),
            ),
            if (s.usesMachine) ..._settings(context),
            if (asking)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: LinearProgressIndicator(),
              )
            else if (onAskClaude != null &&
                (s.status == TmStatus.toComplete ||
                    s.status == TmStatus.notConverted))
              Tooltip(
                message:
                    'Envoie cette étape et la liste d’ingrédients à Anthropic',
                child: TextButton.icon(
                  onPressed: onAskClaude,
                  icon: const Icon(Icons.question_answer_outlined),
                  label: const Text('Demander les réglages à Claude'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _settings(BuildContext context) {
    final s = row.step;
    final scheme = Theme.of(context).colorScheme;
    final small = Theme.of(context).textTheme.bodySmall;
    return [
      const SizedBox(height: 4),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          _field(
            'Durée',
            'ex. 5 min',
            row.time,
            s.time?.origin,
            row.badTime,
            (v) => s.time = _user(TmDuration.parse(v)),
          ),
          _field(
            'Température',
            'ex. 100 °C',
            row.heat,
            s.heat?.origin,
            row.badHeat,
            (v) => s.heat = _user(TmHeat.parse(v)),
            optional: !s.needsHeat,
          ),
          _field(
            'Vitesse',
            'ex. 1 ou pétrissage',
            row.speed,
            s.speed?.origin,
            row.badSpeed,
            (v) => s.speed = _user(TmSpeed.parse(v)),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          FilterChip(
            label: Text(
              s.reverse?.origin.isSuggestion ?? false
                  ? 'Sens inverse (${s.reverse!.origin.label})'
                  : 'Sens inverse',
            ),
            selected: s.reverse != null,
            onSelected: (v) => onEdit(() => s.reverse = _user(v ? true : null)),
          ),
          if (row.hasSuggestion)
            TextButton.icon(
              onPressed: () => onEdit(row.acceptSuggestions),
              icon: const Icon(Icons.check_rounded),
              label: const Text('J’ai vérifié les suggestions'),
            ),
        ],
      ),
      for (final h in s.hints)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(h, style: small),
        ),
      for (final p in s.problems)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(p, style: small?.copyWith(color: scheme.error)),
        ),
    ];
  }

  static TmValue<T>? _user<T>(T? v) =>
      v == null ? null : TmValue(v, TmOrigin.user);

  Widget _field(
    String label,
    String hint,
    TextEditingController controller,
    TmOrigin? origin,
    bool bad,
    void Function(String) onChanged, {
    bool optional = false,
  }) => SizedBox(
    width: 230,
    child: TextField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        helperText: origin?.label ?? (optional ? 'facultatif' : 'à compléter'),
        errorText: bad ? 'Non compris, $hint' : null,
      ),
      onChanged: (v) => onEdit(() => onChanged(v)),
    ),
  );
}
