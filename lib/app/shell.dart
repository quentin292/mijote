import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/app_theme.dart';
import '../core/widgets/common.dart';
import '../data/sync/sync_controller.dart';
import 'providers.dart';

class _Dest {
  const _Dest(this.path, this.label, this.icon, this.selectedIcon);
  final String path;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

const _destinations = [
  _Dest('/', 'Accueil', Icons.home_outlined, Icons.home_rounded),
  _Dest('/recettes', 'Mes recettes', Icons.menu_book_outlined, Icons.menu_book_rounded),
  _Dest('/chercher', 'Que cuisiner ?', Icons.manage_search_outlined, Icons.manage_search_rounded),
  _Dest('/planning', 'Planning', Icons.calendar_month_outlined, Icons.calendar_month_rounded),
  _Dest('/courses', 'Courses', Icons.shopping_basket_outlined, Icons.shopping_basket_rounded),
];

int _indexFor(String location) {
  if (location == '/') return 0;
  for (var i = 1; i < _destinations.length; i++) {
    if (location.startsWith(_destinations[i].path)) return i;
  }
  if (location.startsWith('/collection') || location.startsWith('/recette') || location.startsWith('/historique')) return 1;
  return -1;
}

/// Coquille adaptative : barre latérale (ordinateur), rail (tablette) ou
/// barre de navigation inférieure (téléphone).
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.location, required this.child});
  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    final index = _indexFor(location);
    void go(int i) => context.go(_destinations[i].path);

    if (width >= Breakpoints.expanded) {
      return Scaffold(
        body: Row(children: [
          _Sidebar(index: location.startsWith('/historique') || location.startsWith('/collection/') ? -1 : index, location: location, onSelect: go),
          VerticalDivider(width: 1, color: Theme.of(context).colorScheme.outlineVariant),
          Expanded(child: child),
        ]),
      );
    }
    if (width >= Breakpoints.compact) {
      return Scaffold(
        body: Row(children: [
          NavigationRail(
            selectedIndex: index < 0 ? null : index,
            onDestinationSelected: go,
            labelType: NavigationRailLabelType.all,
            groupAlignment: -0.85,
            leading: Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 18),
              child: Column(children: [
                const _Logo(size: 40),
                const SizedBox(height: 18),
                FloatingActionButton(
                  heroTag: 'rail-import',
                  elevation: 0,
                  tooltip: 'Importer une recette',
                  onPressed: () => context.push('/importer'),
                  child: const Icon(Icons.add_link_rounded),
                ),
              ]),
            ),
            trailing: Expanded(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: IconButton(
                    tooltip: 'Paramètres',
                    icon: const Icon(Icons.settings_outlined),
                    onPressed: () => context.go('/parametres'),
                  ),
                ),
              ),
            ),
            destinations: [
              for (final d in _destinations)
                NavigationRailDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selectedIcon), label: Text(d.label)),
            ],
          ),
          VerticalDivider(width: 1, color: Theme.of(context).colorScheme.outlineVariant),
          Expanded(child: child),
        ]),
      );
    }
    final showBar = index >= 0 || location.startsWith('/parametres');
    return Scaffold(
      body: child,
      bottomNavigationBar: showBar
          ? NavigationBar(
              selectedIndex: index < 0 ? 0 : index,
              onDestinationSelected: go,
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              destinations: [
                for (final d in _destinations)
                  NavigationDestination(
                    icon: Icon(d.icon),
                    selectedIcon: Icon(d.selectedIcon),
                    label: d.label == 'Que cuisiner ?' ? 'Chercher' : (d.label == 'Mes recettes' ? 'Recettes' : d.label),
                  ),
              ],
            )
          : null,
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo({this.size = 36});
  final double size;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(size * 0.32)),
      child: Icon(Icons.soup_kitchen_rounded, color: scheme.onPrimary, size: size * 0.58),
    );
  }
}

class AppLogoTitle extends StatelessWidget {
  const AppLogoTitle({super.key});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        const _Logo(size: 34),
        const SizedBox(width: 10),
        Text('Clairemomix', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontSize: 25)),
      ]);
}

class _Sidebar extends ConsumerWidget {
  const _Sidebar({required this.index, required this.location, required this.onSelect});
  final int index;
  final String location;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final collections = ref.watch(collectionsProvider).value ?? const [];
    final sync = ref.watch(servicesProvider).sync;
    return Container(
      width: 260,
      color: scheme.surface,
      child: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => onSelect(0),
              child: const Align(alignment: Alignment.centerLeft, child: AppLogoTitle()),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: FilledButton.icon(
              onPressed: () => context.push('/importer'),
              icon: const Icon(Icons.add_link_rounded, size: 20),
              label: const Text('Importer une recette'),
            ),
          ),
          const SizedBox(height: 18),
          for (var i = 0; i < _destinations.length; i++)
            _NavTile(
              icon: index == i ? _destinations[i].selectedIcon : _destinations[i].icon,
              label: _destinations[i].label,
              selected: index == i,
              onTap: () => onSelect(i),
            ),
          _NavTile(
            icon: Icons.history_rounded,
            label: 'Historique',
            selected: location.startsWith('/historique'),
            onTap: () => context.go('/historique'),
          ),
          const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.fromLTRB(26, 4, 16, 6),
            child: Row(children: [
              Expanded(child: Text('COLLECTIONS', style: t.labelSmall)),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Gérer les collections',
                icon: const Icon(Icons.add_rounded, size: 18),
                onPressed: () => context.go('/parametres?section=collections'),
              ),
            ]),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.only(bottom: 8), children: [
              for (final c in collections)
                _NavTile(
                  icon: Icons.bookmark_outline_rounded,
                  label: c.name,
                  trailing: '${c.recipeIds.length}',
                  dense: true,
                  selected: location == '/collection/${c.id}',
                  onTap: () => context.go('/collection/${c.id}'),
                ),
              if (collections.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 4),
                  child: Text('Regroupez vos recettes : « À tester », « Du dimanche »…', style: t.bodySmall),
                ),
            ]),
          ),
          Divider(color: scheme.outlineVariant),
          ListenableBuilder(
            listenable: sync,
            builder: (c, _) => _NavTile(
              icon: Icons.settings_outlined,
              label: 'Paramètres',
              selected: location.startsWith('/parametres'),
              onTap: () => context.go('/parametres'),
              badge: sync.phase == SyncPhase.syncing
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  : null,
            ),
          ),
          const SizedBox(height: 10),
        ]),
      ),
    );
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({required this.icon, required this.label, required this.selected, required this.onTap, this.trailing, this.dense = false, this.badge});
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? trailing;
  final bool dense;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 1.5),
      child: Material(
        color: selected ? scheme.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.md),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: dense ? 9 : 12),
            child: Row(children: [
              Icon(icon, size: dense ? 19 : 22, color: selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant),
              const SizedBox(width: 14),
              Expanded(
                child: Text(label,
                    overflow: TextOverflow.ellipsis,
                    style: (dense ? t.bodyMedium : t.bodyLarge)?.copyWith(
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected ? scheme.onPrimaryContainer : scheme.onSurface,
                    )),
              ),
              ?badge,
              if (trailing != null) Text(trailing!, style: t.labelMedium),
            ]),
          ),
        ),
      ),
    );
  }
}
