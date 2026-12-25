import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../data/db/database.dart';
import '../../data/sync/sync_controller.dart';
import '../../data/sync/sync_service.dart';
import 'drive_section.dart';
import 'settings_widgets.dart';

/// Réglages de synchronisation : Google Drive ou réseau local.
class SyncSection extends ConsumerWidget {
  const SyncSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ref.watch(servicesProvider);
    final sync = services.sync;
    final peers = ref.watch(peersProvider).value ?? const <SyncPeerRow>[];
    final conflicts = ref.watch(conflictsProvider).value ?? const <ConflictRow>[];
    final t = Theme.of(context).textTheme;

    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final running = sync.engine.isRunning;
        final unpaired = sync.discovered.values.where((d) => !peers.any((p) => p.deviceId == d.deviceId)).toList();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const DriveSection(),
          if (!kIsWeb) SettingsCard(
            title: 'Synchronisation locale',
            subtitle: 'Vos appareils échangent leurs recettes directement, sur le même réseau Wi-Fi. '
                'Aucun serveur, aucun compte : les données sont chiffrées de bout en bout entre vos appareils.',
            trailing: Switch(value: sync.enabled, onChanged: (v) => sync.setEnabled(v)),
            children: [
              if (!sync.enabled)
                const HelpText('La synchronisation est désactivée. Vos recettes restent uniquement sur cet appareil.')
              else ...[
                InfoLine('Cet appareil', sync.engine.deviceName),
                InfoLine('État', running ? _phaseLabel(sync) : 'Serveur arrêté'),
                if (running)
                  InfoLine('Adresse locale',
                      sync.localAddresses.isEmpty ? 'Aucun réseau détecté' : sync.localAddresses.map((a) => '$a:${sync.engine.port}').join('\n')),
                if (sync.lastSyncAt != null) InfoLine('Dernière synchronisation', formatRelative(sync.lastSyncAt!)),
                if (sync.lastMessage != null) InfoLine('Dernier message', sync.lastMessage!),
                if (!sync.discoveryAvailable)
                  const HelpText('La découverte automatique (Bonjour/mDNS) n\'est pas disponible ici : '
                      'saisissez l\'adresse de l\'autre appareil lors de l\'appairage.'),
                const SizedBox(height: 10),
                Wrap(spacing: 10, runSpacing: 10, children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      final name = await promptText(context, title: 'Nom de cet appareil', initial: sync.engine.deviceName,
                          hint: 'ex. PC du salon, iPhone de Quentin');
                      if (name != null && name.trim().isNotEmpty) await services.renameDevice(name.trim());
                    },
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Renommer'),
                  ),
                  if (peers.isNotEmpty)
                    OutlinedButton.icon(
                      onPressed: sync.phase == SyncPhase.syncing ? null : () => sync.syncAll(),
                      icon: const Icon(Icons.sync_rounded, size: 18),
                      label: const Text('Tout synchroniser'),
                    ),
                ]),
              ],
            ],
          ),
          if (sync.enabled) ...[
            SettingsCard(
              title: 'Associer un appareil',
              subtitle: 'À faire une seule fois par appareil. Ouvrez Clairemomix sur les deux appareils, '
                  'connectés au même réseau.',
              children: [
                Wrap(spacing: 10, runSpacing: 10, children: [
                  FilledButton.icon(
                    onPressed: running ? () => _showCodeDialog(context, ref) : null,
                    icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                    label: const Text('Afficher un code'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: running ? () => _joinDialog(context, ref) : null,
                    icon: const Icon(Icons.link_rounded, size: 18),
                    label: const Text('Saisir un code'),
                  ),
                ]),
                const SizedBox(height: 10),
                const HelpText('Sur le premier appareil, touchez « Afficher un code ». Sur le second, touchez '
                    '« Saisir un code », choisissez l\'appareil et tapez le code affiché.'),
                if (unpaired.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('Appareils Clairemomix détectés sur le réseau', style: t.labelLarge),
                  for (final d in unpaired)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.devices_rounded),
                      title: Text(d.name),
                      subtitle: Text('${d.host}:${d.port} · non associé'),
                      trailing: TextButton(onPressed: () => _joinDialog(context, ref, preset: d), child: const Text('Associer')),
                    ),
                ],
              ],
            ),
            SettingsCard(
              title: 'Appareils associés',
              children: [
                if (peers.isEmpty)
                  const HelpText('Aucun appareil associé pour l\'instant.')
                else
                  for (final p in peers) _PeerTile(peer: p),
              ],
            ),
          ],
          SettingsCard(
            title: 'Modifications simultanées',
            subtitle: 'Si une recette a été modifiée sur deux appareils avant qu\'ils ne se synchronisent, '
                'la version la plus récente est appliquée et l\'autre est conservée ici. Rien n\'est perdu.',
            children: [
              if (conflicts.isEmpty)
                const HelpText('Aucune version en attente.', icon: Icons.check_circle_outline_rounded)
              else
                for (final c in conflicts) _ConflictTile(conflict: c),
            ],
          ),
          if (!kIsWeb) SettingsCard(
            title: 'Bon à savoir',
            children: const [
              HelpText('Les appareils se synchronisent automatiquement quand ils sont sur le même réseau et que '
                  'Clairemomix est ouvert : quelques secondes après chaque modification, puis toutes les 2 minutes.'),
              HelpText('Sur iPhone et iPad, la synchronisation n\'a lieu que lorsque l\'application est ouverte '
                  '(iOS n\'autorise pas un serveur local en arrière-plan).'),
              HelpText('Sous Windows, autorisez Clairemomix dans le pare-feu quand Windows le demande (réseau privé), '
                  'sinon les autres appareils ne pourront pas le joindre.'),
              HelpText('En dehors du réseau local, reliez Google Drive ou utilisez une sauvegarde (Données → Exporter) que vous '
                  'restaurez sur l\'autre appareil : la fusion est sans perte.'),
            ],
          ),
        ]);
      },
    );
  }

  String _phaseLabel(SyncController s) => switch (s.phase) {
        SyncPhase.syncing => 'Synchronisation en cours…',
        SyncPhase.error => 'Erreur lors de la dernière synchronisation',
        SyncPhase.idle => 'Prêt — à l\'écoute sur le port ${s.engine.port}',
      };
}

class _PeerTile extends ConsumerWidget {
  const _PeerTile({required this.peer});
  final SyncPeerRow peer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(servicesProvider).sync;
    final online = sync.discovered.containsKey(peer.deviceId);
    final status = sync.peerStatus[peer.deviceId] ?? peer.lastError;
    final cs = Theme.of(context).colorScheme;
    final parts = <String>[
      online ? 'Sur le réseau' : 'Hors ligne ou non détecté',
      if (peer.lastSyncAt != null) 'synchronisé ${formatRelative(peer.lastSyncAt!)}' else 'jamais synchronisé',
    ];
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: online ? cs.primaryContainer : cs.surfaceContainerHighest,
        child: Icon(Icons.devices_rounded, color: online ? cs.onPrimaryContainer : cs.onSurfaceVariant),
      ),
      title: Text(peer.name),
      subtitle: Text([parts.join(' · '), if (status != null && status.isNotEmpty) status].join('\n')),
      isThreeLine: status != null && status.isNotEmpty,
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          tooltip: 'Synchroniser maintenant',
          icon: const Icon(Icons.sync_rounded),
          onPressed: sync.phase == SyncPhase.syncing
              ? null
              : () async {
                  try {
                    final r = await sync.syncPeer(peer);
                    if (r != null && context.mounted) showMessage(context, 'Synchronisé : ${r.describe()}');
                  } on SyncException catch (e) {
                    if (context.mounted) showMessage(context, e.message);
                  }
                },
        ),
        IconButton(
          tooltip: 'Oublier cet appareil',
          icon: const Icon(Icons.link_off_rounded),
          onPressed: () async {
            final ok = await confirm(context,
                title: 'Oublier « ${peer.name} » ?',
                message: 'Les deux appareils ne se synchroniseront plus. Aucune recette n\'est supprimée. '
                    'Vous pourrez les associer à nouveau plus tard.',
                confirmLabel: 'Oublier',
                destructive: true);
            if (ok) await ref.read(servicesProvider).repo.deletePeer(peer.deviceId);
          },
        ),
      ]),
    );
  }
}

class _ConflictTile extends ConsumerWidget {
  const _ConflictTile({required this.conflict});
  final ConflictRow conflict;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(servicesProvider).repo;
    final peers = ref.watch(peersProvider).value ?? const <SyncPeerRow>[];
    final from = conflict.fromDevice == repo.deviceId
        ? 'cet appareil'
        : peers.where((p) => p.deviceId == conflict.fromDevice).map((p) => p.name).firstOrNull ?? 'un autre appareil';
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(conflict.title, style: t.titleSmall),
        Text('Version écartée venant de $from · ${formatRelative(conflict.createdAt)}', style: t.bodySmall),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 6, children: [
          TextButton(onPressed: () => context.push('/recette/${conflict.entityId}'), child: const Text('Voir la version actuelle')),
          TextButton(
            onPressed: () async {
              await repo.restoreConflict(conflict);
              if (context.mounted) showMessage(context, 'Cette version est maintenant la version actuelle.');
            },
            child: const Text('Utiliser cette version'),
          ),
          TextButton(
            onPressed: () async {
              await repo.keepConflictAsCopy(conflict);
              if (context.mounted) showMessage(context, 'Version conservée comme recette séparée.');
            },
            child: const Text('Garder les deux'),
          ),
          TextButton(onPressed: () => repo.dismissConflict(conflict), child: const Text('Ignorer')),
        ]),
        const Divider(height: 18),
      ]),
    );
  }
}

// ------------------------------------------------------------------ Appairage

Future<void> _showCodeDialog(BuildContext context, WidgetRef ref) async {
  final sync = ref.read(servicesProvider).sync;
  final code = sync.engine.startPairing();
  await showDialog<void>(
    context: context,
    builder: (c) => _CodeDialog(code: code, addresses: sync.localAddresses, port: sync.engine.port ?? defaultSyncPort),
  );
  sync.engine.cancelPairing();
}

class _CodeDialog extends ConsumerStatefulWidget {
  const _CodeDialog({required this.code, required this.addresses, required this.port});
  final String code;
  final List<String> addresses;
  final int port;
  @override
  ConsumerState<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends ConsumerState<_CodeDialog> {
  late final Timer _timer;
  int _left = 180;
  int _peersAtStart = -1;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _left--);
      if (_left <= 0) Navigator.of(context).pop();
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final peers = ref.watch(peersProvider).value ?? const [];
    if (_peersAtStart < 0) _peersAtStart = peers.length;
    final paired = peers.length > _peersAtStart;
    final spaced = '${widget.code.substring(0, 4)} ${widget.code.substring(4)}';
    return AlertDialog(
      title: Text(paired ? 'Appareil associé' : 'Code d\'association'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (paired) ...[
            Row(children: [
              Icon(Icons.check_circle_rounded, color: cs.primary, size: 32),
              const SizedBox(width: 12),
              Expanded(child: Text('« ${peers.last.name} » est maintenant associé. La synchronisation démarre automatiquement.', style: t.bodyLarge)),
            ]),
          ] else ...[
            Text('Sur l\'autre appareil, ouvrez Paramètres → Synchronisation → « Saisir un code », puis tapez :', style: t.bodyMedium),
            const SizedBox(height: 18),
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(Radii.md)),
                child: SelectableText(spaced,
                    style: t.displaySmall?.copyWith(letterSpacing: 4, fontFamily: 'Inter', fontWeight: FontWeight.w600, color: cs.onPrimaryContainer)),
              ),
            ),
            const SizedBox(height: 14),
            if (widget.addresses.isNotEmpty)
              Text('Adresse de cet appareil (si la détection automatique ne le trouve pas) : '
                  '${widget.addresses.map((a) => '$a:${widget.port}').join(' ou ')}', style: t.bodySmall),
            const SizedBox(height: 6),
            Text('Le code expire dans ${_left ~/ 60}:${(_left % 60).toString().padLeft(2, '0')}.', style: t.bodySmall),
          ],
        ]),
      ),
      actions: [
        FilledButton(onPressed: () => Navigator.pop(context), child: Text(paired ? 'Terminé' : 'Fermer')),
      ],
    );
  }
}

Future<void> _joinDialog(BuildContext context, WidgetRef ref, {DiscoveredDevice? preset}) async {
  await showDialog<void>(context: context, builder: (c) => _JoinDialog(preset: preset));
}

class _JoinDialog extends ConsumerStatefulWidget {
  const _JoinDialog({this.preset});
  final DiscoveredDevice? preset;
  @override
  ConsumerState<_JoinDialog> createState() => _JoinDialogState();
}

class _JoinDialogState extends ConsumerState<_JoinDialog> {
  final _code = TextEditingController();
  final _host = TextEditingController();
  DiscoveredDevice? _selected;
  bool _manual = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selected = widget.preset;
  }

  @override
  void dispose() {
    _code.dispose();
    _host.dispose();
    super.dispose();
  }

  (String, int)? _target() {
    if (!_manual && _selected != null) return (_selected!.host, _selected!.port);
    final raw = _host.text.trim();
    if (raw.isEmpty) return null;
    final idx = raw.lastIndexOf(':');
    if (idx > 0 && !raw.substring(0, idx).contains(':')) {
      final port = int.tryParse(raw.substring(idx + 1));
      if (port != null) return (raw.substring(0, idx), port);
    }
    return (raw, defaultSyncPort);
  }

  Future<void> _submit() async {
    final target = _target();
    final code = _code.text.replaceAll(RegExp(r'\s'), '').toUpperCase();
    if (target == null) {
      setState(() => _error = 'Choisissez un appareil ou saisissez son adresse.');
      return;
    }
    if (code.length != 8) {
      setState(() => _error = 'Le code comporte 8 caractères.');
      return;
    }
    if (InternetAddress.tryParse(target.$1) == null && !target.$1.contains('.')) {
      setState(() => _error = 'Adresse invalide (exemple : 192.168.1.20).');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final sync = ref.read(servicesProvider).sync;
    try {
      final name = await sync.engine.pairWith(target.$1, target.$2, code);
      unawaited(sync.syncAll(silent: true));
      if (!mounted) return;
      Navigator.pop(context);
      showMessage(context, 'Associé à « $name ». La synchronisation démarre.');
    } on SyncException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = 'L\'association a échoué : $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(servicesProvider).sync;
    final t = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final found = sync.discovered.values.toList();
        return AlertDialog(
          title: const Text('Associer à un appareil'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('1. Choisissez l\'appareil qui affiche le code', style: t.labelLarge),
                const SizedBox(height: 6),
                if (found.isEmpty && !_manual)
                  const HelpText('Recherche des appareils Clairemomix sur le réseau… Si rien n\'apparaît, saisissez l\'adresse affichée sur l\'autre appareil.'),
                if (!_manual && found.isNotEmpty)
                  RadioGroup<String>(
                    groupValue: _selected?.deviceId,
                    onChanged: (id) => setState(() => _selected = found.where((d) => d.deviceId == id).firstOrNull),
                    child: Column(children: [
                      for (final d in found)
                        RadioListTile<String>(
                          value: d.deviceId,
                          title: Text(d.name),
                          subtitle: Text('${d.host}:${d.port}'),
                          contentPadding: EdgeInsets.zero,
                        ),
                    ]),
                  ),
                if (_manual)
                  TextField(
                    controller: _host,
                    autofocus: true,
                    decoration: const InputDecoration(labelText: 'Adresse de l\'appareil', hintText: '192.168.1.20 ou 192.168.1.20:47862'),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() => _manual = !_manual),
                    child: Text(_manual ? 'Choisir dans la liste' : 'Saisir l\'adresse manuellement'),
                  ),
                ),
                const SizedBox(height: 8),
                Text('2. Tapez le code affiché', style: t.labelLarge),
                const SizedBox(height: 6),
                TextField(
                  controller: _code,
                  textCapitalization: TextCapitalization.characters,
                  onSubmitted: (_) => _submit(),
                  decoration: const InputDecoration(hintText: 'ABCD 1234'),
                  style: t.titleLarge?.copyWith(letterSpacing: 3),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(_error!, style: t.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error)),
                ],
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Annuler')),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Associer'),
            ),
          ],
        );
      },
    );
  }
}
