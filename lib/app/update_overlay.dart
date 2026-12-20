import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'providers.dart';

/// Carte affichée par-dessus toute l'application quand une mise à jour vient
/// d'être téléchargée (Windows) : installation automatique après un court
/// compte à rebours, sauf si l'utilisateur la reporte.
class AutoUpdateOverlay extends ConsumerWidget {
  const AutoUpdateOverlay({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final u = ref.watch(servicesProvider).updates;
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) {
        if (!u.autoInstallPending || u.latest == null) return const SizedBox.shrink();
        return Positioned(
          right: 20,
          bottom: 20,
          left: MediaQuery.sizeOf(context).width < 520 ? 20 : null,
          child: _Countdown(
            key: ValueKey(u.latest!.version),
            version: u.latest!.version,
            onInstall: () => u.installNow(),
            onLater: u.postponeInstall,
          ),
        );
      },
    );
  }
}

class _Countdown extends StatefulWidget {
  const _Countdown({super.key, required this.version, required this.onInstall, required this.onLater});
  final String version;
  final VoidCallback onInstall;
  final VoidCallback onLater;
  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  static const _seconds = 15;
  int _left = _seconds;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_left <= 1) {
        t.cancel();
        widget.onInstall();
      } else {
        setState(() => _left--);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Material(
      elevation: 8,
      color: cs.surface,
      borderRadius: BorderRadius.circular(18),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.system_update_alt_rounded, color: cs.primary),
              const SizedBox(width: 10),
              Expanded(child: Text('Mise à jour ${widget.version} prête', style: t.titleMedium)),
            ]),
            const SizedBox(height: 8),
            Text(
              'Clairemomix va se fermer quelques secondes pour l\'installer, puis se relancer '
              '(dans $_left s). Vos recettes ne sont pas touchées.',
              style: t.bodyMedium,
            ),
            const SizedBox(height: 10),
            LinearProgressIndicator(value: _left / _seconds),
            const SizedBox(height: 6),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton(
                onPressed: () {
                  _timer?.cancel();
                  widget.onLater();
                },
                child: const Text('Plus tard'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () {
                  _timer?.cancel();
                  widget.onInstall();
                },
                child: const Text('Installer maintenant'),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
