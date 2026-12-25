import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/providers.dart';
import '../../core/utils/format.dart';
import '../../core/utils/host.dart';
import '../../core/widgets/common.dart';
import '../../data/drive/drive_client.dart';
import '../../data/drive/drive_login.dart';
import '../../data/drive/drive_sync.dart';
import 'settings_widgets.dart';

/// Page web de Clairemomix (GitHub Pages), ouverte par l'iPhone.
const webAppUrl = 'https://quentin292.github.io/mijote/';

/// Liaison des appareils par le Google Drive de l'utilisateur.
class DriveSection extends ConsumerStatefulWidget {
  const DriveSection({super.key});
  @override
  ConsumerState<DriveSection> createState() => _DriveSectionState();
}

class _DriveSectionState extends ConsumerState<DriveSection> {
  final _id = TextEditingController();
  final _secret = TextEditingController();
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  DriveController get _drive => ref.read(servicesProvider).drive;

  @override
  void dispose() {
    _id.dispose();
    _secret.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    final id = _id.text.trim(), secret = _secret.text.trim();
    if (!id.endsWith('.apps.googleusercontent.com') || secret.isEmpty) {
      setState(() => _error = 'Collez l\'ID client (il finit par .apps.googleusercontent.com) et le code secret.');
      return;
    }
    await _connect(() => loginToDrive(
          clientId: id,
          clientSecret: secret,
          openBrowser: (u) => launchUrl(u, mode: LaunchMode.externalApplication),
        ));
  }

  Future<void> _useCode() async {
    final a = DriveAccount.decode(_code.text);
    if (a == null) {
      setState(() => _error = 'Ce code n\'est pas valable. Copiez-le en entier.');
      return;
    }
    await _connect(() async => a);
  }

  Future<void> _connect(Future<DriveAccount> Function() account) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _drive.connect(await account());
      _secret.clear();
      _code.clear();
    } on DriveException catch (e) {
      _error = e.message;
    } catch (e) {
      _error = 'La connexion a échoué : $e';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnect() async {
    final ok = await confirm(context,
        title: 'Déconnecter cet appareil de Google Drive ?',
        message: 'Vos recettes restent sur cet appareil et dans votre Drive. Elles ne seront plus échangées.',
        confirmLabel: 'Déconnecter');
    if (ok) await _drive.disconnect();
  }

  @override
  Widget build(BuildContext context) {
    final drive = ref.watch(servicesProvider).drive;
    return ListenableBuilder(
      listenable: drive,
      builder: (context, _) => SettingsCard(
        title: 'Google Drive',
        subtitle: 'Vos appareils partagent leurs recettes par votre Google Drive, même loin de la maison. '
            'Clairemomix n\'a accès qu\'à son propre dossier, jamais au reste de votre Drive.',
        children: drive.connected ? _connected(drive) : _disconnected(),
      ),
    );
  }

  List<Widget> _connected(DriveController drive) {
    final cs = Theme.of(context).colorScheme;
    return [
      InfoLine('État', switch (drive.phase) {
        DrivePhase.syncing => 'Synchronisation en cours…',
        DrivePhase.error => 'À vérifier',
        _ => 'Connecté',
      }),
      if (drive.lastSyncAt != null) InfoLine('Dernière synchronisation', formatRelative(drive.lastSyncAt!)),
      if (drive.error != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(drive.error!, style: TextStyle(color: cs.error)),
        ),
      if (drive.needsLogin)
        HelpText(onDesktop
            ? 'Touchez « Déconnecter », puis connectez-vous à nouveau.'
            : 'Reconnectez l\'ordinateur à Google, puis scannez à nouveau son code avec cet appareil.'),
      const SizedBox(height: 10),
      Wrap(spacing: 10, runSpacing: 10, children: [
        if (onDesktop)
          FilledButton.icon(
            onPressed: () => showDialog<void>(context: context, builder: (_) => _LinkDialog(account: drive.account!)),
            icon: const Icon(Icons.qr_code_2_rounded, size: 18),
            label: const Text('Relier un iPhone'),
          ),
        OutlinedButton.icon(
          onPressed: drive.phase == DrivePhase.syncing ? null : drive.syncNow,
          icon: const Icon(Icons.sync_rounded, size: 18),
          label: const Text('Synchroniser'),
        ),
        TextButton(onPressed: _disconnect, child: const Text('Déconnecter')),
      ]),
    ];
  }

  List<Widget> _disconnected() => [
        if (onDesktop) ...[
          const HelpText('Collez ici l\'identifiant « Application de bureau » créé dans votre projet Google Cloud.'),
          const SizedBox(height: 8),
          TextField(controller: _id, decoration: const InputDecoration(labelText: 'ID client')),
          const SizedBox(height: 10),
          TextField(controller: _secret, obscureText: true, decoration: const InputDecoration(labelText: 'Code secret du client')),
        ] else ...[
          const HelpText('Sur votre ordinateur, ouvrez Paramètres → Synchronisation → « Relier un iPhone » et scannez '
              'le code avec l\'appareil photo. Si cette page ne s\'est pas reliée toute seule, collez ici le code copié.'),
          const SizedBox(height: 8),
          TextField(controller: _code, obscureText: true, decoration: const InputDecoration(labelText: 'Code de liaison')),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: _busy ? null : (onDesktop ? _login : _useCode),
            child: Text(_busy ? 'Connexion…' : (onDesktop ? 'Se connecter à Google' : 'Relier cet appareil')),
          ),
        ),
        if (onDesktop) ...[
          const Divider(height: 32),
          const HelpText('Un autre ordinateur est déjà relié ? Sur celui-ci, ouvrez « Relier un iPhone », touchez '
              '« Copier le lien », puis collez-le ici. L\'ID client et le code secret ne sont alors pas nécessaires.'),
          const SizedBox(height: 8),
          TextField(controller: _code, obscureText: true, decoration: const InputDecoration(labelText: 'Lien copié')),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(onPressed: _busy ? null : _useCode, child: const Text('Relier avec ce lien')),
          ),
        ],
        if (kIsWeb) const HelpText('Sans liaison, vos recettes ne sont gardées que dans ce navigateur.'),
      ];
}

class _LinkDialog extends StatelessWidget {
  const _LinkDialog({required this.account});
  final DriveAccount account;

  @override
  Widget build(BuildContext context) {
    // Après le « # » : cette partie n'est jamais envoyée au site.
    final link = '$webAppUrl#lien=${account.encode()}';
    final t = Theme.of(context).textTheme;
    return AlertDialog(
      title: const Text('Relier un iPhone'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('1. Scannez ce code avec l\'appareil photo de l\'iPhone et ouvrez le lien dans Safari.\n'
                '2. Suivez les indications pour ajouter Clairemomix à l\'écran d\'accueil.', style: t.bodyMedium),
            const SizedBox(height: 16),
            Center(child: SizedBox.square(dimension: 300, child: CustomPaint(painter: _QrPainter(link)))),
            const SizedBox(height: 14),
            const HelpText('Ce code ouvre l\'accès à vos recettes : ne le partagez pas et ne le publiez pas.', icon: Icons.lock_outline_rounded),
          ]),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: link));
            if (context.mounted) showMessage(context, 'Lien copié.');
          },
          child: const Text('Copier le lien'),
        ),
        FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Terminé')),
      ],
    );
  }
}

/// QR code noir sur blanc, avec sa marge, quel que soit le thème.
class _QrPainter extends CustomPainter {
  _QrPainter(this.text)
      : _qr = QrImage(QrCode(payload: QrPayload.fromString(text), errorCorrectLevel: QrErrorCorrectLevel.low));
  final String text;
  final QrImage _qr;
  static const _margin = 4;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFFFFFFF));
    final cell = size.width / (_qr.moduleCount + 2 * _margin);
    final dark = Paint()
      ..color = const Color(0xFF000000)
      ..isAntiAlias = false;
    for (var y = 0; y < _qr.moduleCount; y++) {
      for (var x = 0; x < _qr.moduleCount; x++) {
        if (_qr.isDark(y, x)) canvas.drawRect(Rect.fromLTWH((x + _margin) * cell, (y + _margin) * cell, cell, cell), dark);
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.text != text;
}
