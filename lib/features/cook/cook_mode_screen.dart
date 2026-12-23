import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../app/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../domain/ingredient_parser.dart';
import '../../domain/models.dart';
import '../recipe/recipe_actions.dart';

/// Mode cuisine : une étape à la fois, gros texte, écran maintenu allumé.
class CookModeScreen extends ConsumerStatefulWidget {
  const CookModeScreen({super.key, required this.id, this.factor = 1});
  final String id;
  final double factor;
  @override
  ConsumerState<CookModeScreen> createState() => _CookModeScreenState();
}

class _CookModeScreenState extends ConsumerState<CookModeScreen> with WidgetsBindingObserver {
  final _pages = PageController();
  final _focus = FocusNode();
  int _index = 0;
  final Set<int> _done = {};
  final Set<String> _gathered = {};
  double _textScale = 1;
  bool _wakeOk = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _keepAwake();
  }

  /// Garde l'écran allumé tant que le mode cuisine est affiché.
  Future<void> _keepAwake() async {
    var ok = true;
    try {
      await WakelockPlus.enable();
    } catch (_) {
      ok = false;
    }
    if (!mounted) {
      // L'écran a été quitté pendant l'activation : ne pas laisser le verrou.
      WakelockPlus.disable().catchError((_) {});
      return;
    }
    if (ok != _wakeOk) setState(() => _wakeOk = ok);
  }

  /// Le système peut lever le verrou en arrière-plan : on le repose au retour.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _keepAwake();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    WakelockPlus.disable().catchError((_) {});
    _pages.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _go(int i, int total) {
    if (i < 0 || i > total) return;
    _pages.animateToPage(i, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(recipeProvider(widget.id));
    return Scaffold(
      body: AsyncView(
        value: async,
        builder: (r) {
          if (r == null) return const EmptyState(icon: Icons.no_meals_rounded, title: 'Recette introuvable', message: '');
          return _body(context, r);
        },
      ),
    );
  }

  Widget _body(BuildContext context, Recipe r) {
    final total = r.steps.length;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    final isEnd = _index >= total;

    final stepsView = PageView.builder(
      controller: _pages,
      itemCount: total + 1,
      onPageChanged: (i) => setState(() => _index = i),
      itemBuilder: (c, i) {
        if (i == total) return _finish(context, r);
        final s = r.steps[i];
        final done = _done.contains(i);
        return Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: wide ? 64 : 24, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 880),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (s.section != null)
                  Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(s.section!.toUpperCase(), style: t.labelSmall?.copyWith(color: scheme.primary))),
                Text('Étape ${i + 1} sur $total', style: t.titleMedium?.copyWith(color: scheme.primary)),
                const SizedBox(height: 18),
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 200),
                  opacity: done ? 0.5 : 1,
                  child: Text(
                    s.text,
                    style: t.headlineMedium?.copyWith(
                      fontFamily: 'Inter',
                      fontSize: (wide ? 34 : 26) * _textScale,
                      height: 1.45,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                FilterChip(
                  selected: done,
                  onSelected: (v) => setState(() {
                    v ? _done.add(i) : _done.remove(i);
                    if (v && i < total) _go(i + 1, total);
                  }),
                  avatar: Icon(done ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 22),
                  label: Text(done ? 'Étape terminée' : 'Marquer comme terminée', style: t.titleSmall),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
              ]),
            ),
          ),
        );
      },
    );

    return KeyboardListener(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: (e) {
        if (e is! KeyDownEvent) return;
        if (e.logicalKey == LogicalKeyboardKey.arrowRight || e.logicalKey == LogicalKeyboardKey.space) _go(_index + 1, total);
        if (e.logicalKey == LogicalKeyboardKey.arrowLeft) _go(_index - 1, total);
        if (e.logicalKey == LogicalKeyboardKey.escape) context.canPop() ? context.pop() : context.go('/recette/${r.id}');
      },
      child: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Row(children: [
              IconButton(
                tooltip: 'Quitter le mode cuisine',
                icon: const Icon(Icons.close_rounded),
                onPressed: () => context.canPop() ? context.pop() : context.go('/recette/${r.id}'),
              ),
              const SizedBox(width: 6),
              Expanded(child: Text(r.title, style: t.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis)),
              IconButton(tooltip: 'Texte plus petit', icon: const Icon(Icons.text_decrease_rounded), onPressed: () => setState(() => _textScale = (_textScale - 0.1).clamp(0.7, 1.6))),
              IconButton(tooltip: 'Texte plus grand', icon: const Icon(Icons.text_increase_rounded), onPressed: () => setState(() => _textScale = (_textScale + 0.1).clamp(0.7, 1.6))),
              if (!wide)
                TextButton.icon(
                  onPressed: () => _showIngredients(context, r),
                  icon: const Icon(Icons.format_list_bulleted_rounded),
                  label: const Text('Ingrédients'),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: total == 0 ? 1 : (_index.clamp(0, total)) / total),
                duration: const Duration(milliseconds: 300),
                builder: (c, v, _) => LinearProgressIndicator(value: v, minHeight: 6),
              ),
            ),
          ),
          if (!_wakeOk)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text('L\'écran ne peut pas être maintenu allumé sur cet appareil.', style: t.bodySmall),
            ),
          Expanded(
            child: wide
                ? Row(children: [
                    SizedBox(width: 360, child: _IngredientsList(recipe: r, factor: widget.factor, gathered: _gathered, onToggle: _toggle)),
                    VerticalDivider(width: 1, color: scheme.outlineVariant),
                    Expanded(child: stepsView),
                  ])
                : stepsView,
          ),
          Container(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 16),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: scheme.outlineVariant))),
            child: Row(children: [
              OutlinedButton.icon(
                onPressed: _index > 0 ? () => _go(_index - 1, total) : null,
                icon: const Icon(Icons.arrow_back_rounded),
                label: const Text('Précédente'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(140, 60)),
              ),
              const Spacer(),
              Text(isEnd ? 'Terminé' : '${_index + 1} / $total', style: t.titleMedium),
              const Spacer(),
              FilledButton.icon(
                onPressed: !isEnd ? () => _go(_index + 1, total) : null,
                icon: const Icon(Icons.arrow_forward_rounded),
                label: Text(_index == total - 1 ? 'Terminer' : 'Suivante'),
                style: FilledButton.styleFrom(minimumSize: const Size(140, 60)),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  void _toggle(String id) => setState(() => _gathered.contains(id) ? _gathered.remove(id) : _gathered.add(id));

  void _showIngredients(BuildContext context, Recipe r) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, setSheet) => SizedBox(
          height: MediaQuery.sizeOf(c).height * 0.7,
          child: _IngredientsList(
            recipe: r,
            factor: widget.factor,
            gathered: _gathered,
            onToggle: (id) {
              _toggle(id);
              setSheet(() {});
            },
          ),
        ),
      ),
    );
  }

  Widget _finish(BuildContext context, Recipe r) {
    final t = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.celebration_rounded, size: 64, color: MijoteColors.honey),
          const SizedBox(height: 18),
          Text('Bon appétit !', style: t.displaySmall),
          const SizedBox(height: 10),
          Text('Notez la recette pour la retrouver dans votre historique.', style: t.bodyLarge, textAlign: TextAlign.center),
          const SizedBox(height: 24),
          Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.center, children: [
            FilledButton.icon(
              onPressed: () async {
                await cookedDialog(context, ref, r);
                if (context.mounted) context.canPop() ? context.pop() : context.go('/recette/${r.id}');
              },
              icon: const Icon(Icons.check_circle_outline_rounded),
              label: const Text('J\'ai cuisiné cette recette'),
            ),
            OutlinedButton(onPressed: () => context.canPop() ? context.pop() : context.go('/recette/${r.id}'), child: const Text('Quitter')),
          ]),
        ]),
      ),
    );
  }
}

class _IngredientsList extends StatelessWidget {
  const _IngredientsList({required this.recipe, required this.factor, required this.gathered, required this.onToggle});
  final Recipe recipe;
  final double factor;
  final Set<String> gathered;
  final ValueChanged<String> onToggle;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 24), children: [
      Text('Ingrédients', style: t.headlineSmall),
      if (recipe.servings != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('Pour ${(recipe.servings! * factor).round()} personne${recipe.servings! * factor > 1 ? 's' : ''}', style: t.bodySmall),
        ),
      const SizedBox(height: 10),
      for (final i in recipe.ingredients)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: gathered.contains(i.id),
          onChanged: (_) => onToggle(i.id),
          title: Text(
            formatIngredient(i, factor: factor),
            style: t.bodyLarge?.copyWith(
              fontSize: 18,
              decoration: gathered.contains(i.id) ? TextDecoration.lineThrough : null,
              color: gathered.contains(i.id) ? scheme.onSurfaceVariant : null,
            ),
          ),
          subtitle: i.note == null ? null : Text(i.note!),
        ),
    ]);
  }
}
