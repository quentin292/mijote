import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/providers.dart';
import '../../app/update_service.dart';
import '../../app/version.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/utils/host.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/recipe_image.dart';
import '../../data/backup_service.dart';
import '../../domain/models.dart';
import 'ai_section.dart';
import 'backup_actions.dart';
import 'organization_sections.dart';
import 'palette_picker.dart';
import 'settings_widgets.dart';
import 'sync_section.dart';

enum SettingsSection {
  appearance('apparence', 'Apparence', Icons.palette_outlined),
  data('donnees', 'Données et sauvegardes', Icons.save_outlined),
  sync('synchronisation', 'Synchronisation', Icons.sync_rounded),
  importing('import', 'Import et IA', Icons.download_outlined),
  categories('categories', 'Catégories', Icons.grid_view_rounded),
  tags('etiquettes', 'Étiquettes', Icons.sell_outlined),
  collections('collections', 'Collections', Icons.collections_bookmark_outlined),
  trash('corbeille', 'Corbeille', Icons.delete_outline_rounded),
  about('a-propos', 'À propos', Icons.info_outline_rounded);

  const SettingsSection(this.key, this.label, this.icon);
  final String key;
  final String label;
  final IconData icon;

  /// Rubriques utiles ici : dans un navigateur, c'est l'ordinateur qui importe.
  static final available = [for (final s in values) if (!kIsWeb || s != importing) s];

  static SettingsSection? fromKey(String? k) =>
      available.where((s) => s.key == k || s.name == k).firstOrNull;
}

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key, this.section});
  final String? section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = SettingsSection.fromKey(section);
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final t = Theme.of(context).textTheme;
    final pad = Breakpoints.pagePadding(context);

    if (wide) {
      final sel = current ?? SettingsSection.appearance;
      return Scaffold(
        body: SafeArea(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
              width: 300,
              child: ListView(padding: EdgeInsets.fromLTRB(pad, 22, 12, 22), children: [
                Text('Paramètres', style: t.headlineLarge),
                const SizedBox(height: 18),
                for (final s in SettingsSection.available)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: ListTile(
                      leading: Icon(s.icon),
                      title: Text(s.label),
                      selected: s == sel,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
                      selectedTileColor: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.6),
                      onTap: () => context.go('/parametres?section=${s.key}'),
                    ),
                  ),
              ]),
            ),
            Expanded(
              child: ListView(
                key: PageStorageKey(sel),
                padding: EdgeInsets.fromLTRB(16, 22, pad, 40),
                children: [
                  Align(
                    alignment: Alignment.topLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 820),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Padding(padding: const EdgeInsets.only(top: 6, bottom: 18), child: Text(sel.label, style: t.headlineSmall)),
                        _SectionBody(section: sel),
                      ]),
                    ),
                  ),
                ],
              ),
            ),
          ]),
        ),
      );
    }

    // Mobile : liste des sections, puis la section choisie.
    if (current == null) {
      return Scaffold(
        body: SafeArea(
          bottom: false,
          child: ListView(padding: EdgeInsets.fromLTRB(pad, 22, pad, 40), children: [
            Text('Paramètres', style: t.headlineLarge),
            const SizedBox(height: 16),
            SettingsCard(
              padding: const EdgeInsets.symmetric(vertical: 6),
              children: [
                for (final s in SettingsSection.available)
                  ListTile(
                    leading: Icon(s.icon),
                    title: Text(s.label),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.go('/parametres?section=${s.key}'),
                  ),
              ],
            ),
          ]),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(current.label),
        leading: IconButton(
          tooltip: 'Retour',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.go('/parametres'),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(pad, 8, pad, 40),
        children: [_SectionBody(section: current)],
      ),
    );
  }
}

class _SectionBody extends StatelessWidget {
  const _SectionBody({required this.section});
  final SettingsSection section;

  @override
  Widget build(BuildContext context) => switch (section) {
        SettingsSection.appearance => const _AppearanceSection(),
        SettingsSection.data => const _DataSection(),
        SettingsSection.sync => const SyncSection(),
        SettingsSection.importing => const AiSection(),
        SettingsSection.categories => const CategoriesSection(),
        SettingsSection.tags => const TagsSection(),
        SettingsSection.collections => const CollectionsSection(),
        SettingsSection.trash => const _TrashSection(),
        SettingsSection.about => const _AboutSection(),
      };
}

// ------------------------------------------------------------- Apparence

class _AppearanceSection extends ConsumerWidget {
  const _AppearanceSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final palette = ref.watch(paletteProvider);
    final repo = ref.read(servicesProvider).repo;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SettingsCard(
        title: 'Thème',
        subtitle: 'Le mode automatique suit le réglage de votre système.',
        children: [
          SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(value: ThemeMode.light, icon: Icon(Icons.light_mode_outlined), label: Text('Clair')),
              ButtonSegment(value: ThemeMode.dark, icon: Icon(Icons.dark_mode_outlined), label: Text('Sombre')),
              ButtonSegment(value: ThemeMode.system, icon: Icon(Icons.brightness_auto_outlined), label: Text('Automatique')),
            ],
            selected: {mode},
            onSelectionChanged: (s) => repo.setSetting('ui.theme', s.first.name),
          ),
        ],
      ),
      SettingsCard(
        title: 'Couleurs',
        subtitle: 'Le changement est immédiat et ne concerne que cet appareil.',
        children: [
          PalettePicker(selected: palette, onSelected: (p) => repo.setSetting('ui.palette', p.name)),
        ],
      ),
    ]);
  }
}

// ------------------------------------------------------------- Données

class _DataSection extends ConsumerStatefulWidget {
  const _DataSection();
  @override
  ConsumerState<_DataSection> createState() => _DataSectionState();
}

class _DataSectionState extends ConsumerState<_DataSection> {
  late Future<List<BackupInfo>> _backups;
  late Future<int> _photos;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() {
    final s = ref.read(servicesProvider);
    _backups = s.backup.listAutoBackups();
    _photos = s.images.list().then((l) => l.length);
  }

  Future<void> _backupNow() async {
    setState(() => _busy = true);
    try {
      final f = await ref.read(servicesProvider).backup.createAutoBackup(reason: 'manuelle');
      if (mounted) showMessage(context, f == null ? 'Rien à sauvegarder pour l\'instant.' : 'Sauvegarde créée.');
    } catch (e) {
      if (mounted) showMessage(context, 'La sauvegarde a échoué : $e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _refresh();
        });
      }
    }
  }

  Future<void> _restoreLocal(BackupInfo b) async {
    final ok = await confirm(context,
        title: 'Restaurer la sauvegarde du ${formatDate(b.createdAt)} ?',
        message: 'Son contenu est fusionné avec vos recettes actuelles : rien n\'est supprimé, '
            'la version la plus récente de chaque élément est conservée.',
        confirmLabel: 'Restaurer');
    if (!ok) return;
    setState(() => _busy = true);
    try {
      final r = await ref.read(servicesProvider).backup.restoreFrom(await b.file.readAsBytes());
      if (mounted) showMessage(context, 'Restauration terminée : ${r.merge.applied} élément(s) mis à jour.');
    } on BackupException catch (e) {
      if (mounted) showMessage(context, e.message);
    } catch (e) {
      if (mounted) showMessage(context, 'La restauration a échoué : $e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _refresh();
        });
      }
    }
  }

  Future<void> _openFolder(Directory d) async {
    final ok = await launchUrl(Uri.file(d.path));
    if (!ok && mounted) showMessage(context, 'Impossible d\'ouvrir le dossier. Chemin : ${d.path}');
  }

  String _size(int bytes) =>
      bytes < 1024 * 1024 ? '${(bytes / 1024).toStringAsFixed(0)} Ko' : '${(bytes / 1024 / 1024).toStringAsFixed(1)} Mo';

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(servicesProvider);
    final recipes = ref.watch(recipesProvider).value ?? const <Recipe>[];
    final t = Theme.of(context).textTheme;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SettingsCard(
        title: 'Vos données',
        subtitle: 'Tout est enregistré sur cet appareil. Une copie va dans votre Google Drive seulement si vous le reliez.',
        children: [
          InfoLine('Recettes', '${recipes.length}'),
          FutureBuilder<int>(future: _photos, builder: (c, snap) => InfoLine('Photos', snap.hasData ? '${snap.data}' : '…')),
          InfoLine('Emplacement', kIsWeb ? 'Dans ce navigateur' : s.dataDir.path),
          if (onDesktop) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => _openFolder(s.dataDir),
                icon: const Icon(Icons.folder_open_outlined, size: 18),
                label: const Text('Ouvrir le dossier'),
              ),
            ),
          ],
        ],
      ),
      SettingsCard(
        title: 'Exporter et restaurer',
        subtitle: 'Le fichier de sauvegarde (.zip) contient toutes vos recettes au format JSON ouvert, '
            'avec les photos. Il peut être restauré sur n\'importe quel appareil Clairemomix.',
        children: [
          Wrap(spacing: 10, runSpacing: 10, children: [
            FilledButton.icon(
              onPressed: _busy ? null : () => exportBackupFlow(context, ref),
              icon: const Icon(Icons.upload_file_rounded, size: 18),
              label: const Text('Exporter une sauvegarde'),
            ),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () async {
                      await restoreBackupFlow(context, ref);
                      if (mounted) setState(_refresh);
                    },
              icon: const Icon(Icons.settings_backup_restore_rounded, size: 18),
              label: const Text('Restaurer depuis un fichier'),
            ),
          ]),
          const SizedBox(height: 10),
          const HelpText('Une restauration fusionne les données sans rien effacer. Une sauvegarde de sécurité '
              'est toujours créée juste avant.'),
        ],
      ),
      if (!kIsWeb) SettingsCard(
        title: 'Sauvegardes automatiques',
        subtitle: 'Une sauvegarde est créée chaque jour à l\'ouverture de Clairemomix. Les 10 plus récentes sont conservées.',
        trailing: TextButton.icon(
          onPressed: _busy ? null : _backupNow,
          icon: _busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.add_rounded, size: 18),
          label: const Text('Sauvegarder maintenant'),
        ),
        children: [
          FutureBuilder<List<BackupInfo>>(
            future: _backups,
            builder: (c, snap) {
              if (!snap.hasData) return const LinearProgressIndicator();
              final list = snap.data!;
              if (list.isEmpty) return const HelpText('Aucune sauvegarde automatique pour l\'instant.');
              return Column(children: [
                for (final b in list)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.inventory_2_outlined),
                    title: Text('${formatDay(b.createdAt)} à ${b.createdAt.hour.toString().padLeft(2, '0')}h${b.createdAt.minute.toString().padLeft(2, '0')}'),
                    subtitle: Text('${_size(b.sizeBytes)} · ${_label(b)}', style: t.bodySmall),
                    trailing: TextButton(onPressed: _busy ? null : () => _restoreLocal(b), child: const Text('Restaurer')),
                  ),
                if (onDesktop)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => _openFolder(s.backup.backupDir),
                      icon: const Icon(Icons.folder_open_outlined, size: 18),
                      label: const Text('Ouvrir le dossier des sauvegardes'),
                    ),
                  ),
              ]);
            },
          ),
        ],
      ),
    ]);
  }

  String _label(BackupInfo b) {
    final n = b.file.uri.pathSegments.last;
    if (n.contains('-avant-restauration-')) return 'avant restauration';
    if (n.contains('-manuelle-')) return 'manuelle';
    return 'automatique';
  }
}

// ------------------------------------------------------------- Corbeille

class _TrashSection extends ConsumerStatefulWidget {
  const _TrashSection();
  @override
  ConsumerState<_TrashSection> createState() => _TrashSectionState();
}

class _TrashSectionState extends ConsumerState<_TrashSection> {
  late Future<List<Recipe>> _deleted;

  @override
  void initState() {
    super.initState();
    _deleted = ref.read(servicesProvider).repo.deletedRecipes();
  }

  @override
  Widget build(BuildContext context) {
    // Recharge quand la bibliothèque change (suppression ou restauration).
    ref.listen(recipesProvider, (_, _) => setState(() => _deleted = ref.read(servicesProvider).repo.deletedRecipes()));
    final t = Theme.of(context).textTheme;
    return SettingsCard(
      title: 'Recettes supprimées',
      subtitle: 'Une recette supprimée n\'est jamais effacée définitivement : vous pouvez la restaurer à tout moment, '
          'et la restauration est transmise à vos autres appareils.',
      children: [
        FutureBuilder<List<Recipe>>(
          future: _deleted,
          builder: (c, snap) {
            if (!snap.hasData) return const LinearProgressIndicator();
            final list = snap.data!..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
            if (list.isEmpty) return const HelpText('La corbeille est vide.', icon: Icons.check_circle_outline_rounded);
            return Column(children: [
              for (final r in list)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(Radii.sm),
                    child: SizedBox(width: 48, height: 48, child: RecipeImage(recipe: r, iconSize: 20, cacheWidth: 120)),
                  ),
                  title: Text(r.title),
                  subtitle: Text('Supprimée ${formatRelative(r.updatedAt)}', style: t.bodySmall),
                  trailing: FilledButton.tonal(
                    onPressed: () async {
                      await ref.read(servicesProvider).repo.restoreRecipe(r.id);
                      if (context.mounted) {
                        showMessage(context, '« ${r.title} » est de retour dans vos recettes.',
                            action: 'Ouvrir', onAction: () => context.push('/recette/${r.id}'));
                      }
                    },
                    child: const Text('Restaurer'),
                  ),
                ),
            ]);
          },
        ),
      ],
    );
  }
}

// ------------------------------------------------------------- À propos

class _AboutSection extends ConsumerWidget {
  const _AboutSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SettingsCard(children: [
        Row(children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(Radii.md)),
            child: Icon(Icons.soup_kitchen_rounded, color: cs.onPrimary, size: 30),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Clairemomix', style: t.headlineSmall),
              Text('Version $appVersion · votre carnet de recettes personnel', style: t.bodyMedium),
            ]),
          ),
        ]),
      ]),
      if (!kIsWeb) const _UpdatesCard(),
      SettingsCard(
        title: 'Confidentialité',
        children: const [
          HelpText('Vos recettes sont stockées sur vos appareils, et dans votre Google Drive si vous le reliez.', icon: Icons.lock_outline_rounded),
          HelpText('Pas de compte, pas de publicité, pas de revente de données, aucun envoi silencieux.', icon: Icons.block_rounded),
          HelpText('Lors d\'un import, Clairemomix télécharge la page publique du lien que vous avez fourni, comme le ferait un navigateur.',
              icon: Icons.public_rounded),
          HelpText('La synchronisation locale se fait directement entre vos appareils, chiffrée (AES-256-GCM).', icon: Icons.sync_lock_rounded),
          HelpText('L\'IA est désactivée par défaut. Si vous l\'activez, Paramètres → Import et IA détaille ce qui est transmis.',
              icon: Icons.auto_awesome_outlined),
        ],
      ),
      SettingsCard(
        title: 'Formats et licences',
        children: [
          const HelpText('Sauvegardes : archive ZIP contenant mijote-data.json (format JSON documenté) et le dossier images/.'),
          const HelpText('Polices : Inter et DM Serif Display, sous licence SIL Open Font License.'),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: () => showLicensePage(context: context, applicationName: 'Clairemomix', applicationVersion: appVersion),
              child: const Text('Licences des composants'),
            ),
          ),
        ],
      ),
    ]);
  }
}


class _UpdatesCard extends ConsumerWidget {
  const _UpdatesCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final u = ref.watch(servicesProvider).updates;
    final t = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) {
        final busy = u.phase == UpdatePhase.checking || u.phase == UpdatePhase.downloading;
        return SettingsCard(
          title: 'Mises à jour',
          subtitle: u.canSelfInstall
              ? 'À chaque lancement, Clairemomix vérifie s\'il existe une nouvelle version, la télécharge '
                  'et l\'installe automatiquement (puis se relance).'
              : 'À chaque lancement, Clairemomix vérifie s\'il existe une nouvelle version et vous la signale.',
          trailing: Switch(value: u.autoEnabled, onChanged: (v) => u.setAuto(v)),
          children: [
            InfoLine('Version installée', appVersion),
            if (u.lastCheck != null) InfoLine('Dernière vérification', formatRelative(u.lastCheck!)),
            if (u.message != null) InfoLine('État', u.message!),
            if (u.phase == UpdatePhase.downloading) ...[
              const SizedBox(height: 6),
              LinearProgressIndicator(value: u.progress),
            ],
            const SizedBox(height: 10),
            Wrap(spacing: 10, runSpacing: 10, children: [
              OutlinedButton.icon(
                onPressed: busy ? null : () => u.check(download: true),
                icon: busy
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Vérifier maintenant'),
              ),
              if (u.phase == UpdatePhase.ready && u.canSelfInstall)
                FilledButton.icon(
                  onPressed: () async {
                    final ok = await confirm(context,
                        title: 'Installer la version ${u.latest?.version} ?',
                        message: 'Clairemomix va se fermer quelques secondes puis se relancer. Vos recettes ne sont pas touchées.',
                        confirmLabel: 'Installer');
                    if (ok) await u.installNow();
                  },
                  icon: const Icon(Icons.system_update_alt_rounded, size: 18),
                  label: const Text('Installer et relancer'),
                ),
              if (u.updateAvailable && !u.canSelfInstall)
                FilledButton.icon(
                  onPressed: () => launchUrl(Uri.parse(u.latest!.pageUrl)),
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  label: Text('Télécharger la version ${u.latest!.version}'),
                ),
            ]),
            const SizedBox(height: 6),
            Text('Source : versions publiées sur github.com/$updateRepo. Aucune donnée personnelle n\'est envoyée.',
                style: t.bodySmall),
          ],
        );
      },
    );
  }
}
