/// Sauvegarde et restauration au format ouvert :
/// une archive ZIP contenant `manifest.json`, `mijote-data.json` (toutes les
/// données en JSON lisible) et le dossier `images/`.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;

import 'image_store.dart';
import 'repository.dart';

class BackupInfo {
  BackupInfo(this.file, this.createdAt, this.sizeBytes);
  final File file;
  final DateTime createdAt;
  final int sizeBytes;
}

class RestoreReport {
  RestoreReport(this.merge, this.images, this.exportedAt);
  final MergeReport merge;
  final int images;
  final DateTime? exportedAt;
}

class BackupException implements Exception {
  BackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

class BackupService {
  BackupService(this.repo, this.images, this.backupDir);
  final AppRepository repo;
  final ImageStore images;
  final Directory backupDir;

  static const format = 'mijote-backup';
  static const formatVersion = 1;

  /// Construit l'archive complète en mémoire.
  Future<Uint8List> buildArchive() async {
    final entities = await repo.changesSince('');
    final archive = Archive();
    final manifest = {
      'format': format,
      'version': formatVersion,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'device': repo.deviceId,
      'counts': {
        for (final t in EntityTypes.all) t: entities.where((e) => e.type == t && !e.deleted).length,
      },
    };
    final data = utf8.encode(const JsonEncoder.withIndent('  ').convert({
      ...manifest,
      'entities': entities.map((e) => e.toJson()).toList(),
    }));
    archive.addFile(ArchiveFile.bytes('manifest.json', utf8.encode(const JsonEncoder.withIndent('  ').convert(manifest))));
    archive.addFile(ArchiveFile.bytes('mijote-data.json', data));
    final referenced = await repo.referencedImages();
    for (final name in referenced) {
      final bytes = await images.read(name);
      if (bytes != null) {
        archive.addFile(ArchiveFile.bytes('images/$name', bytes)..compression = CompressionType.none);
      }
    }
    final zip = ZipEncoder().encodeBytes(archive);
    return Uint8List.fromList(zip);
  }

  /// Écrit une sauvegarde de façon atomique dans [target].
  Future<File> exportTo(File target) async {
    final bytes = await buildArchive();
    final tmp = File('${target.path}.part');
    await tmp.writeAsBytes(bytes, flush: true);
    if (await target.exists()) await target.delete();
    return tmp.rename(target.path);
  }

  /// Restaure (fusionne) une sauvegarde. Les données existantes ne sont
  /// jamais effacées : la version la plus récente de chaque élément gagne.
  Future<RestoreReport> restoreFrom(Uint8List zipBytes) async {
    Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(zipBytes);
    } catch (_) {
      throw BackupException('Ce fichier n\'est pas une archive de sauvegarde valide.');
    }
    final dataFile = archive.findFile('mijote-data.json');
    if (dataFile == null) throw BackupException('Archive incomplète : données manquantes.');
    final Map<String, dynamic> data;
    try {
      data = jsonDecode(utf8.decode(dataFile.content)) as Map<String, dynamic>;
    } catch (_) {
      throw BackupException('Les données de la sauvegarde sont illisibles.');
    }
    if (data['format'] != format) throw BackupException('Ce fichier ne provient pas de Clairemomix.');
    if ((data['version'] as int? ?? 0) > formatVersion) {
      throw BackupException('Sauvegarde créée par une version plus récente de Clairemomix. Mettez l\'application à jour.');
    }
    // Sécurité automatique avant restauration.
    await createAutoBackup(reason: 'avant-restauration');
    var imageCount = 0;
    for (final f in archive.files) {
      if (!f.isFile || !f.name.startsWith('images/')) continue;
      final name = p.basename(f.name);
      if (!ImageStore.isValidName(name)) continue;
      await images.write(name, Uint8List.fromList(f.content));
      imageCount++;
    }
    final entities = ((data['entities'] as List?) ?? const [])
        .map((e) => SyncEntity.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    final merge = await repo.mergeEntities(entities, fromDevice: (data['device'] as String?) ?? 'sauvegarde');
    return RestoreReport(merge, imageCount, DateTime.tryParse(data['exportedAt'] as String? ?? ''));
  }

  // ----------------------------------------------- Sauvegardes automatiques

  Future<List<BackupInfo>> listAutoBackups() async {
    if (kIsWeb) return [];
    if (!await backupDir.exists()) return [];
    final files = backupDir.listSync().whereType<File>().where((f) => f.path.endsWith('.zip')).toList();
    final out = files.map((f) {
      final stat = f.statSync();
      return BackupInfo(f, stat.modified, stat.size);
    }).toList();
    out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return out;
  }

  Future<File?> createAutoBackup({String reason = 'auto', int keep = 10}) async {
    if (kIsWeb) return null;
    final entities = await repo.changesSince('');
    if (entities.isEmpty) return null;
    await backupDir.create(recursive: true);
    final stamp = DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first;
    final f = await exportTo(File(p.join(backupDir.path, 'mijote-$reason-$stamp.zip')));
    final all = await listAutoBackups();
    for (final old in all.skip(keep)) {
      try {
        await old.file.delete();
      } catch (_) {}
    }
    return f;
  }

  /// Sauvegarde quotidienne si la dernière date de plus de 24 h.
  Future<void> autoBackupIfDue() async {
    final all = await listAutoBackups();
    if (all.isNotEmpty && DateTime.now().difference(all.first.createdAt).inHours < 24) return;
    await createAutoBackup();
  }
}
