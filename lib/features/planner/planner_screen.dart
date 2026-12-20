import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/recipe_image.dart';
import '../../core/widgets/recipe_picker.dart';
import '../../domain/models.dart';
import '../../domain/shopping_aggregator.dart';
import '../recipe/recipe_actions.dart';

class PlannerScreen extends ConsumerStatefulWidget {
  const PlannerScreen({super.key});
  @override
  ConsumerState<PlannerScreen> createState() => _PlannerScreenState();
}

class _PlannerScreenState extends ConsumerState<PlannerScreen> {
  DateTime _weekStart = startOfWeek(DateTime.now());
  bool _month = false;
  DateTime _monthAnchor = DateTime(DateTime.now().year, DateTime.now().month);

  (String, String) get _range => _month
      ? (dayKey(startOfWeek(_monthAnchor)), dayKey(startOfWeek(DateTime(_monthAnchor.year, _monthAnchor.month + 1, 0)).add(const Duration(days: 6))))
      : (dayKey(_weekStart), dayKey(_weekStart.add(const Duration(days: 6))));

  Future<void> _add(DateTime day, MealSlot slot) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.menu_book_outlined), title: const Text('Choisir une recette'), onTap: () => Navigator.pop(c, 'recipe')),
          ListTile(leading: const Icon(Icons.edit_note_rounded), title: const Text('Note libre (restaurant, restes…)'), onTap: () => Navigator.pop(c, 'note')),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (!mounted || choice == null) return;
    final repo = ref.read(servicesProvider).repo;
    if (choice == 'recipe') {
      final picked = await pickRecipes(context, multiple: false, title: '${slot.label} · ${formatDay(day)}');
      if (picked == null || picked.isEmpty) return;
      await repo.savePlanEntry(MealPlanEntry(day: dayKey(day), slot: slot, recipeId: picked.keys.first, servings: picked.values.first));
    } else {
      final label = await promptText(context, title: 'Note libre', label: 'Texte', hint: 'Restaurant, restes, pique-nique…');
      if (label == null) return;
      await repo.savePlanEntry(MealPlanEntry(day: dayKey(day), slot: slot, label: label));
    }
  }

  Future<void> _move(MealPlanEntry e, DateTime day, MealSlot slot) async {
    e
      ..day = dayKey(day)
      ..slot = slot;
    await ref.read(servicesProvider).repo.savePlanEntry(e);
  }

  Future<void> _entryMenu(MealPlanEntry e, Recipe? r) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (r != null) ListTile(leading: const Icon(Icons.open_in_new_rounded), title: const Text('Ouvrir la recette'), onTap: () => Navigator.pop(c, 'open')),
          ListTile(leading: const Icon(Icons.swap_horiz_rounded), title: const Text('Changer de recette'), onTap: () => Navigator.pop(c, 'change')),
          ListTile(leading: const Icon(Icons.event_repeat_rounded), title: const Text('Déplacer'), onTap: () => Navigator.pop(c, 'move')),
          ListTile(leading: const Icon(Icons.delete_outline_rounded), title: const Text('Retirer du planning'), onTap: () => Navigator.pop(c, 'delete')),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (!mounted || action == null) return;
    final repo = ref.read(servicesProvider).repo;
    switch (action) {
      case 'open':
        context.push('/recette/${r!.id}');
      case 'change':
        final picked = await pickRecipes(context, multiple: false, title: 'Remplacer par…');
        if (picked == null || picked.isEmpty) return;
        e
          ..recipeId = picked.keys.first
          ..servings = picked.values.first
          ..label = null;
        await repo.savePlanEntry(e);
      case 'move':
        var day = parseDayKey(e.day);
        var slot = e.slot;
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => StatefulBuilder(
            builder: (c, setState) => AlertDialog(
              title: const Text('Déplacer'),
              content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.event_rounded),
                  label: Text(formatDay(day)),
                  onPressed: () async {
                    final d = await showDatePicker(context: c, initialDate: day, firstDate: DateTime(2020), lastDate: DateTime(2100));
                    if (d != null) setState(() => day = d);
                  },
                ),
                const SizedBox(height: 12),
                SegmentedButton<MealSlot>(
                  segments: [for (final s in MealSlot.values) ButtonSegment(value: s, label: Text(s.label))],
                  selected: {slot},
                  onSelectionChanged: (v) => setState(() => slot = v.first),
                ),
              ]),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
                FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Déplacer')),
              ],
            ),
          ),
        );
        if (ok == true) await _move(e, day, slot);
      case 'delete':
        await repo.deletePlanEntry(e);
    }
  }

  Future<void> _toShopping(List<MealPlanEntry> entries) async {
    final byId = ref.read(recipeMapProvider);
    final sources = <ShoppingSource>[];
    for (final e in entries) {
      final r = e.recipeId == null ? null : byId[e.recipeId];
      if (r == null) continue;
      final f = (r.servings != null && e.servings != null && r.servings! > 0) ? e.servings! / r.servings! : 1.0;
      sources.add(ShoppingSource(r, factor: f));
    }
    if (sources.isEmpty) {
      showMessage(context, 'Aucune recette planifiée sur cette période.');
      return;
    }
    await addRecipesToShopping(context, ref, sources);
  }

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(planProvider(_range)).value ?? const <MealPlanEntry>[];
    final byId = ref.watch(recipeMapProvider);
    final t = Theme.of(context).textTheme;
    final pad = Breakpoints.pagePadding(context);
    final wide = MediaQuery.sizeOf(context).width >= 1180;
    final weekEnd = _weekStart.add(const Duration(days: 6));
    final title = _month ? formatMonth(_monthAnchor) : 'Du ${formatShortDay(_weekStart).toLowerCase()} au ${formatShortDay(weekEnd).toLowerCase()} ${formatMonth(weekEnd).toLowerCase()}';

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(slivers: [
          SliverToBoxAdapter(
            child: PageWidth(
              child: Padding(
                padding: EdgeInsets.fromLTRB(pad, 22, pad, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text('Planning des repas', style: t.headlineLarge)),
                    SegmentedButton<bool>(
                      showSelectedIcon: false,
                      segments: const [ButtonSegment(value: false, label: Text('Semaine')), ButtonSegment(value: true, label: Text('Mois'))],
                      selected: {_month},
                      onSelectionChanged: (v) => setState(() {
                        _month = v.first;
                        _monthAnchor = DateTime(_weekStart.year, _weekStart.month);
                      }),
                    ),
                  ]),
                  const SizedBox(height: 14),
                  Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    IconButton.outlined(
                      tooltip: 'Précédent',
                      icon: const Icon(Icons.chevron_left_rounded),
                      onPressed: () => setState(() => _month
                          ? _monthAnchor = DateTime(_monthAnchor.year, _monthAnchor.month - 1)
                          : _weekStart = _weekStart.subtract(const Duration(days: 7))),
                    ),
                    IconButton.outlined(
                      tooltip: 'Suivant',
                      icon: const Icon(Icons.chevron_right_rounded),
                      onPressed: () => setState(() => _month
                          ? _monthAnchor = DateTime(_monthAnchor.year, _monthAnchor.month + 1)
                          : _weekStart = _weekStart.add(const Duration(days: 7))),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        _weekStart = startOfWeek(DateTime.now());
                        _monthAnchor = DateTime(DateTime.now().year, DateTime.now().month);
                      }),
                      child: const Text('Aujourd\'hui'),
                    ),
                    const SizedBox(width: 6),
                    Text(title, style: t.titleMedium),
                    const SizedBox(width: 12),
                    if (!_month)
                      FilledButton.tonalIcon(
                        onPressed: () => _toShopping(entries),
                        icon: const Icon(Icons.add_shopping_cart_rounded, size: 19),
                        label: const Text('Liste de courses de la semaine'),
                      ),
                  ]),
                  if (!_month && !wide)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text('Astuce : appui long sur un repas pour le glisser vers un autre jour.', style: t.bodySmall),
                    ),
                ]),
              ),
            ),
          ),
          if (_month)
            CenteredSliver(sliver: SliverToBoxAdapter(child: _MonthGrid(anchor: _monthAnchor, entries: entries, byId: byId, onDay: (d) => setState(() {
                  _weekStart = startOfWeek(d);
                  _month = false;
                }))))
          else if (wide)
            CenteredSliver(sliver: SliverToBoxAdapter(child: _WeekGrid(state: this, entries: entries, byId: byId)))
          else
            CenteredSliver(
              sliver: SliverList.builder(
                itemCount: 7,
                itemBuilder: (c, i) => _DayCard(state: this, day: _weekStart.add(Duration(days: i)), entries: entries, byId: byId),
              ),
            ),
        ]),
      ),
    );
  }
}

class _WeekGrid extends StatelessWidget {
  const _WeekGrid({required this.state, required this.entries, required this.byId});
  final _PlannerScreenState state;
  final List<MealPlanEntry> entries;
  final Map<String, Recipe> byId;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final today = dayKey(DateTime.now());
    return Column(children: [
      Row(children: [
        const SizedBox(width: 110),
        for (var i = 0; i < 7; i++)
          Expanded(
            child: Builder(builder: (_) {
              final d = state._weekStart.add(Duration(days: i));
              final isToday = dayKey(d) == today;
              return Container(
                margin: const EdgeInsets.symmetric(horizontal: 4),
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(color: isToday ? scheme.primaryContainer : null, borderRadius: BorderRadius.circular(Radii.md)),
                child: Column(children: [
                  Text(formatShortDay(d).split(' ').first, style: t.labelMedium),
                  Text('${d.day}', style: t.titleLarge?.copyWith(color: isToday ? scheme.onPrimaryContainer : null)),
                ]),
              );
            }),
          ),
      ]),
      const SizedBox(height: 8),
      for (final slot in MealSlot.values)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(width: 110, child: Padding(padding: const EdgeInsets.only(top: 14), child: Text(slot.label, style: t.titleSmall))),
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: _SlotCell(
                    state: state,
                    day: state._weekStart.add(Duration(days: i)),
                    slot: slot,
                    entries: entries,
                    byId: byId,
                  ),
                ),
            ]),
          ),
        ),
    ]);
  }
}

class _SlotCell extends StatelessWidget {
  const _SlotCell({required this.state, required this.day, required this.slot, required this.entries, required this.byId, this.horizontal = false});
  final _PlannerScreenState state;
  final DateTime day;
  final MealSlot slot;
  final List<MealPlanEntry> entries;
  final Map<String, Recipe> byId;
  final bool horizontal;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final here = entries.where((e) => e.day == dayKey(day) && e.slot == slot).toList();
    return DragTarget<MealPlanEntry>(
      onWillAcceptWithDetails: (d) => !(d.data.day == dayKey(day) && d.data.slot == slot),
      onAcceptWithDetails: (d) => state._move(d.data, day, slot),
      builder: (c, candidate, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.all(6),
        constraints: BoxConstraints(minHeight: horizontal ? 64 : 110),
        decoration: BoxDecoration(
          color: candidate.isNotEmpty ? scheme.primaryContainer : scheme.surface,
          borderRadius: BorderRadius.circular(Radii.md),
          border: Border.all(color: candidate.isNotEmpty ? scheme.primary : scheme.outlineVariant),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          for (final e in here) Padding(padding: const EdgeInsets.only(bottom: 6), child: _EntryChip(state: state, entry: e, recipe: e.recipeId == null ? null : byId[e.recipeId])),
          Align(
            alignment: Alignment.center,
            child: IconButton(
              tooltip: 'Ajouter (${slot.label.toLowerCase()})',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.add_rounded, color: scheme.onSurfaceVariant),
              onPressed: () => state._add(day, slot),
            ),
          ),
        ]),
      ),
    );
  }
}

class _EntryChip extends StatelessWidget {
  const _EntryChip({required this.state, required this.entry, required this.recipe});
  final _PlannerScreenState state;
  final MealPlanEntry entry;
  final Recipe? recipe;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final missing = entry.recipeId != null && recipe == null;
    final tile = Material(
      color: scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(Radii.sm),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.sm),
        onTap: () => state._entryMenu(entry, recipe),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Row(children: [
            if (recipe != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(width: 34, height: 34, child: RecipeImage(recipe: recipe!, iconSize: 14, cacheWidth: 100)),
              )
            else
              Icon(missing ? Icons.no_meals_rounded : Icons.sticky_note_2_outlined, size: 20, color: scheme.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                recipe?.title ?? (missing ? 'Recette supprimée' : entry.label ?? ''),
                style: t.bodySmall?.copyWith(color: scheme.onSurface, fontWeight: FontWeight.w500),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ]),
        ),
      ),
    );
    final feedback = Material(
      color: Colors.transparent,
      child: SizedBox(width: 180, child: Opacity(opacity: 0.9, child: tile)),
    );
    return LongPressDraggable<MealPlanEntry>(
      data: entry,
      delay: const Duration(milliseconds: 250),
      feedback: feedback,
      childWhenDragging: Opacity(opacity: 0.3, child: tile),
      child: Draggable<MealPlanEntry>(
        data: entry,
        feedback: feedback,
        childWhenDragging: Opacity(opacity: 0.3, child: tile),
        // Sur écran tactile, le glisser se fait par appui long.
        affinity: Axis.vertical,
        maxSimultaneousDrags: MediaQuery.of(context).navigationMode == NavigationMode.directional ? 0 : 1,
        child: tile,
      ),
    );
  }
}

class _DayCard extends StatelessWidget {
  const _DayCard({required this.state, required this.day, required this.entries, required this.byId});
  final _PlannerScreenState state;
  final DateTime day;
  final List<MealPlanEntry> entries;
  final Map<String, Recipe> byId;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final isToday = dayKey(day) == dayKey(DateTime.now());
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isToday ? scheme.primaryContainer.withValues(alpha: 0.5) : scheme.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: isToday ? scheme.primary : scheme.outlineVariant),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(isToday ? 'Aujourd\'hui · ${formatDay(day)}' : formatDay(day), style: t.titleMedium),
        const SizedBox(height: 10),
        for (final slot in MealSlot.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 96, child: Padding(padding: const EdgeInsets.only(top: 12), child: Text(slot.label, style: t.bodySmall))),
              Expanded(child: _SlotCell(state: state, day: day, slot: slot, entries: entries, byId: byId, horizontal: true)),
            ]),
          ),
      ]),
    );
  }
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({required this.anchor, required this.entries, required this.byId, required this.onDay});
  final DateTime anchor;
  final List<MealPlanEntry> entries;
  final Map<String, Recipe> byId;
  final ValueChanged<DateTime> onDay;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final first = startOfWeek(anchor);
    final lastDay = DateTime(anchor.year, anchor.month + 1, 0);
    final weeks = ((lastDay.difference(first).inDays + 1) / 7).ceil();
    const names = ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam', 'Dim'];
    final compact = Breakpoints.isCompact(context);
    return Column(children: [
      Row(children: [for (final n in names) Expanded(child: Center(child: Padding(padding: const EdgeInsets.all(6), child: Text(n, style: t.labelMedium))))]),
      for (var w = 0; w < weeks; w++)
        Row(children: [
          for (var d = 0; d < 7; d++)
            Expanded(
              child: Builder(builder: (_) {
                final day = first.add(Duration(days: w * 7 + d));
                final inMonth = day.month == anchor.month;
                final list = entries.where((e) => e.day == dayKey(day)).toList();
                final isToday = dayKey(day) == dayKey(DateTime.now());
                final withImg = list.map((e) => e.recipeId == null ? null : byId[e.recipeId]).whereType<Recipe>().toList();
                return Padding(
                  padding: const EdgeInsets.all(3),
                  child: Material(
                    color: inMonth ? scheme.surface : scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(Radii.sm),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(Radii.sm),
                      onTap: () => onDay(day),
                      child: Container(
                        height: compact ? 64 : 104,
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(Radii.sm),
                          border: Border.all(color: isToday ? scheme.primary : scheme.outlineVariant, width: isToday ? 1.6 : 1),
                        ),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${day.day}', style: t.labelLarge?.copyWith(color: inMonth ? null : scheme.onSurfaceVariant)),
                          const Spacer(),
                          if (!compact && withImg.isNotEmpty)
                            Row(children: [
                              for (final r in withImg.take(3))
                                Padding(
                                  padding: const EdgeInsets.only(right: 3),
                                  child: ClipRRect(borderRadius: BorderRadius.circular(5), child: SizedBox(width: 26, height: 26, child: RecipeImage(recipe: r, iconSize: 10, cacheWidth: 80))),
                                ),
                            ])
                          else if (list.isNotEmpty)
                            Row(children: [for (var i = 0; i < list.length.clamp(0, 3); i++) Container(margin: const EdgeInsets.only(right: 3), width: 7, height: 7, decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle))]),
                        ]),
                      ),
                    ),
                  ),
                );
              }),
            ),
        ]),
    ]);
  }
}
