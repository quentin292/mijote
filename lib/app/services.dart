import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/backup_service.dart';
import '../data/db/database.dart';
import '../data/image_store.dart';
import '../data/repository.dart';
import '../data/sync/sync_controller.dart';
import '../data/sync/sync_service.dart';
import '../domain/models.dart';
import '../import/ai/ai_provider.dart';
import '../import/import_service.dart';
import 'defaults.dart';

/// Services de l'application, créés une seule fois au démarrage.
class AppServices {
  AppServices._(this.dataDir, this.db, this.repo, this.images, this.backup, this.sync);

  final Directory dataDir;
  final AppDatabase db;
  final AppRepository repo;
  final ImageStore images;
  final BackupService backup;
  final SyncController sync;
  static const _secure = FlutterSecureStorage();

  /// Le coffre sécurisé du système est-il utilisable ? Sous Linux, libsecret
  /// exige une session D-Bus (sinon le greffon interrompt l'application).
  static bool get secureStorageAvailable =>
      !Platform.isLinux || (Platform.environment['DBUS_SESSION_BUS_ADDRESS'] ?? '').isNotEmpty;

  static Future<AppServices> create() async {
    final support = await getApplicationSupportDirectory();
    final dataDir = Directory(p.join(support.path, 'Clairemomix'));
    await dataDir.create(recursive: true);
    final db = AppDatabase.open(File(p.join(dataDir.path, 'mijote.sqlite')));

    // Identifiant unique et durable de cet appareil.
    var deviceId = (await (db.select(db.settings)..where((s) => s.key.equals('device.id'))).getSingleOrNull())?.value;
    if (deviceId == null) {
      deviceId = newId();
      await db.into(db.settings).insert(SettingsCompanion.insert(key: 'device.id', value: deviceId));
    }
    final repo = AppRepository(db, deviceId);
    await repo.init();
    await seedDefaultsIfNeeded(repo);

    final images = ImageStore(Directory(p.join(dataDir.path, 'images')));
    final backup = BackupService(repo, images, Directory(p.join(dataDir.path, 'sauvegardes')));
    final name = await repo.getSetting('device.name') ?? _defaultDeviceName();
    final engine = SyncEngine(repo: repo, images: images, deviceName: name);
    final sync = SyncController(engine, repo)..enabled = (await repo.getSetting('sync.enabled')) != '0';
    return AppServices._(dataDir, db, repo, images, backup, sync);
  }

  static String _defaultDeviceName() {
    if (Platform.isIOS) return 'iPhone';
    if (Platform.isMacOS) return 'Mac';
    if (Platform.isWindows) {
      final h = Platform.localHostname;
      return h.isEmpty ? 'PC Windows' : h;
    }
    return Platform.localHostname;
  }

  Future<void> renameDevice(String name) async {
    await repo.setSetting('device.name', name);
    sync.engine.deviceName = name;
    if (sync.enabled) {
      await sync.stop();
      await sync.start();
    }
  }

  // ------------------------------------------------------------------ IA

  Future<AiConfig> loadAiConfig() async {
    String? key;
    try {
      key = secureStorageAvailable ? await _secure.read(key: 'ai.apiKey') : null;
    } catch (_) {
      key = null;
    }
    return AiConfig(
      kind: AiKind.fromName(await repo.getSetting('ai.kind')),
      baseUrl: await repo.getSetting('ai.baseUrl') ?? '',
      model: await repo.getSetting('ai.model') ?? '',
      apiKey: key,
    );
  }

  /// Enregistre la configuration IA. La clé API va dans le coffre sécurisé
  /// du système (jamais dans la base, les sauvegardes ou le code source).
  Future<void> saveAiConfig(AiConfig c) async {
    await repo.setSetting('ai.kind', c.kind.name);
    await repo.setSetting('ai.baseUrl', c.baseUrl);
    await repo.setSetting('ai.model', c.model);
    if (!secureStorageAvailable) {
      if (c.apiKey != null && c.apiKey!.isNotEmpty) {
        throw StateError('Le coffre sécurisé du système est indisponible : la clé API n\'a pas été enregistrée.');
      }
      return;
    }
    if (c.apiKey == null || c.apiKey!.isEmpty) {
      await _secure.delete(key: 'ai.apiKey');
    } else {
      await _secure.write(key: 'ai.apiKey', value: c.apiKey);
    }
  }

  Future<ImportService> importer() async {
    final cfg = await loadAiConfig();
    return ImportService(ai: AiProvider.fromConfig(cfg));
  }

  Future<void> dispose() async {
    sync.dispose();
    await repo.dispose();
    await db.close();
  }
}
