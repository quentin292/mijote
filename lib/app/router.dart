import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/cook/cook_mode_screen.dart';
import '../features/editor/recipe_editor_screen.dart';
import '../features/history/history_screen.dart';
import '../features/home/home_screen.dart';
import '../features/import/import_screen.dart';
import '../features/library/collection_screen.dart';
import '../features/library/library_screen.dart';
import '../features/planner/planner_screen.dart';
import '../features/recipe/recipe_detail_screen.dart';
import '../features/search/search_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/shopping/shopping_screen.dart';
import '../features/thermomix/thermomix_screen.dart';
import 'shell.dart';

CustomTransitionPage<void> _fade(GoRouterState s, Widget child) => CustomTransitionPage(
      key: s.pageKey,
      child: child,
      transitionDuration: const Duration(milliseconds: 220),
      reverseTransitionDuration: const Duration(milliseconds: 180),
      transitionsBuilder: (c, a, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.015), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
          child: child,
        ),
      ),
    );

final rootNavigatorKey = GlobalKey<NavigatorState>();

final appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: '/',
  routes: [
    ShellRoute(
      builder: (c, s, child) => AppShell(location: s.uri.path, child: child),
      routes: [
        GoRoute(path: '/', pageBuilder: (c, s) => _fade(s, const HomeScreen())),
        GoRoute(
          path: '/recettes',
          pageBuilder: (c, s) => _fade(s, LibraryScreen(
                initialQuery: s.uri.queryParameters['q'],
                initialCategory: s.uri.queryParameters['categorie'],
                initialTag: s.uri.queryParameters['tag'],
                favorites: s.uri.queryParameters['favoris'] == '1',
              )),
        ),
        GoRoute(path: '/chercher', pageBuilder: (c, s) => _fade(s, SearchScreen(initialQuery: s.uri.queryParameters['q']))),
        GoRoute(path: '/planning', pageBuilder: (c, s) => _fade(s, const PlannerScreen())),
        GoRoute(path: '/courses', pageBuilder: (c, s) => _fade(s, const ShoppingScreen())),
        GoRoute(path: '/historique', pageBuilder: (c, s) => _fade(s, const HistoryScreen())),
        GoRoute(path: '/collection/:id', pageBuilder: (c, s) => _fade(s, CollectionScreen(id: s.pathParameters['id']!))),
        GoRoute(path: '/recette/:id', pageBuilder: (c, s) => _fade(s, RecipeDetailScreen(id: s.pathParameters['id']!))),
        GoRoute(path: '/recette/:id/modifier', pageBuilder: (c, s) => _fade(s, RecipeEditorScreen.edit(id: s.pathParameters['id']!))),
        GoRoute(path: '/recette/:id/thermomix', pageBuilder: (c, s) => _fade(s, ThermomixScreen(id: s.pathParameters['id']!))),
        GoRoute(path: '/nouvelle', pageBuilder: (c, s) => _fade(s, const RecipeEditorScreen.create())),
        GoRoute(
          path: '/importer',
          pageBuilder: (c, s) => _fade(s, ImportScreen(
                initialUrl: s.uri.queryParameters['url'],
                autoStart: s.uri.queryParameters['auto'] == '1',
                textMode: s.uri.queryParameters['mode'] == 'texte',
              )),
        ),
        GoRoute(
          path: '/parametres',
          pageBuilder: (c, s) => _fade(s, SettingsScreen(section: s.uri.queryParameters['section'])),
        ),
      ],
    ),
    GoRoute(
      path: '/cuisine/:id',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (c, s) => _fade(s, CookModeScreen(
            id: s.pathParameters['id']!,
            factor: double.tryParse(s.uri.queryParameters['facteur'] ?? '') ?? 1,
          )),
    ),
  ],
);
