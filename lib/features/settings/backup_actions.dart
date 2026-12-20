
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/widgets/common.dart';
import '../../data/backup_service.dart';

String _fileName() {
  final d = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  return 'mijote-sauvegarde-${d.year}-${two(d.month)}-${two(d.day)}.zip';
}

/// Exporte toutes les recettes (JSON + photos) dans un fichier choisi.
Future<void> exportBackupFlow(BuildContext context, WidgetRef ref) async {
  final services = ref.read(servicesProvider);
  try {
    final bytes = await services.backup.buildArchive();
    final uri = await FilePicker.saveFile(
      dialogTitle: 'Enregistrer la sauvegarde',
      fileName: _fileName(),
      bytes: bytes,
      mimeType: 'application/zip',
      windowsOptions: const WindowsOptions(saveExtensions: ['zip']),
    );
    if (uri == null) return;
    if (context.mounted) showMessage(context, 'Sauvegarde enregistrée (${(bytes.length / 1024 / 1024).toStringAsFixed(1)} Mo).');
  } catch (e) {
    if (context.mounted) showMessage(context, 'La sauvegarde a échoué : $e');
  }
}

/// Restaure une sauvegarde choisie par l'utilisateur (fusion sans perte).
Future<void> restoreBackupFlow(BuildContext context, WidgetRef ref) async {
  final services = ref.read(servicesProvider);
  final file = await FilePicker.pickFile(
    dialogTitle: 'Choisir une sauvegarde Clairemomix',
    type: FileType.custom,
    allowedExtensions: ['zip'],
  );
  if (file == null) return;
  final bytes = await file.readAsBytes();
  if (!context.mounted) return;
  final ok = await confirm(
    context,
    title: 'Restaurer cette sauvegarde ?',
    message: 'Les recettes de la sauvegarde seront fusionnées avec celles de cet appareil. '
        'Rien n\'est supprimé : pour chaque élément, la version la plus récente est conservée. '
        'Une sauvegarde de sécurité est créée avant l\'opération.',
    confirmLabel: 'Restaurer',
  );
  if (!ok) return;
  try {
    final report = await services.backup.restoreFrom(bytes);
    if (context.mounted) {
      showMessage(context,
          'Restauration terminée : ${report.merge.applied} élément(s) ajouté(s) ou mis à jour, ${report.images} photo(s).');
    }
  } on BackupException catch (e) {
    if (context.mounted) showMessage(context, e.message);
  } catch (e) {
    if (context.mounted) showMessage(context, 'Restauration impossible : $e');
  }
}
