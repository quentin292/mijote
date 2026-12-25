import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/utils/host.dart';
import '../data/drive/drive_client.dart';
import '../data/drive/drive_sync.dart';
import '../data/drive/web_link.dart';
import '../data/web_image_store.dart';
import '../import/media/audio_fetcher.dart';
import '../import/media/transcriber.dart';
import '../import/media/ytdlp.dart';
import 'update_service.dart';
import '../data/backup_service.dart';
import '../data/db/database.dart';
import '../data/image_store.dart';
import '../data/repository.dart';
import '../data/sync/sync_controller.dart';
import '../data/sync/sync_service.dart';
import '../domain/models.dart';
import '../import/ai/ai_provider.dart';
import '../import/ai/claude.dart';
import '../import/import_service.dart';
import '../import/pending_import.dart';
import 'defaults.dart';

/// Services de l'application, créés une seule fois au démarrage.
class AppServices {
  AppServices._(this.dataDir, this.db, this.repo, this.images, this.backup, this.sync, this.ytdlp, this.updates);

  final Directory dataDir;
  final AppDatabase db;
  final AppRepository repo;
  final ImageStore images;
  final BackupService backup;
  final SyncController sync;
  final YtDlpManager ytdlp;
  final UpdateController updates;

  /// Liaison par Google Drive ; inactive tant qu'aucun compte n'est relié.
  late final drive = DriveController(
    DriveSyncEngine(repo, images),
    repo,
    deviceName: () => sync.engine.deviceName,
    load: _loadDriveAccount,
    store: _storeDriveAccount,
    // Les liens envoyés depuis l'iPhone sont lus par l'ordinateur.
    afterSync: onDesktop ? () => completePendingImports(repo, images, importer) : null,
  );
  // Mac : Trousseau de session. L'autre est réservé aux applications signées
  // avec un compte développeur Apple (erreur -34018).
  static const _secure = FlutterSecureStorage(mOptions: MacOsOptions(usesDataProtectionKeychain: false));

  /// Le coffre sécurisé du système est-il utilisable ? Sous Linux, libsecret
  /// exige une session D-Bus (sinon le greffon interrompt l'application).
  static bool get secureStorageAvailable =>
      !onLinux || (Platform.environment['DBUS_SESSION_BUS_ADDRESS'] ?? '').isNotEmpty;

  static Future<AppServices> create() async {
    // Un navigateur n'a pas de dossier : la base y porte seulement un nom.
    final dataDir = Directory(kIsWeb ? 'navigateur' : p.join((await getApplicationSupportDirectory()).path, 'Clairemomix'));
    if (!kIsWeb) await dataDir.create(recursive: true);
    final db = AppDatabase.open(p.join(dataDir.path, 'mijote.sqlite'));

    // Identifiant unique et durable de cet appareil.
    var deviceId = (await (db.select(db.settings)..where((s) => s.key.equals('device.id'))).getSingleOrNull())?.value;
    if (deviceId == null) {
      deviceId = newId();
      await db.into(db.settings).insert(SettingsCompanion.insert(key: 'device.id', value: deviceId));
    }
    final repo = AppRepository(db, deviceId);
    await repo.init();
    await seedDefaultsIfNeeded(repo);

    final images = kIsWeb ? WebImageStore(db) : ImageStore(Directory(p.join(dataDir.path, 'images')));
    final backup = BackupService(repo, images, Directory(p.join(dataDir.path, 'sauvegardes')));
    final name = await repo.getSetting('device.name') ?? _defaultDeviceName();
    final engine = SyncEngine(repo: repo, images: images, deviceName: name);
    final sync = SyncController(engine, repo)..enabled = !kIsWeb && (await repo.getSetting('sync.enabled')) != '0';
    final ytdlp = YtDlpManager(Directory(p.join(dataDir.path, 'outils')));
    final updates = UpdateController(repo, Directory(p.join(dataDir.path, 'mises-a-jour')), ytdlp);
    return AppServices._(dataDir, db, repo, images, backup, sync, ytdlp, updates);
  }

  static String _defaultDeviceName() {
    if (kIsWeb) return 'Page web';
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

  // ------------------------------------------------------- Google Drive

  /// Relie l'appareil au lancement : lien reçu par le QR code, sinon compte
  /// déjà enregistré.
  Future<void> startDrive() async {
    final link = takeWebLink();
    final received = link == null ? null : DriveAccount.decode(link);
    received == null ? await drive.start() : await drive.connect(received);
  }

  Future<DriveAccount?> _loadDriveAccount() async {
    if (!secureStorageAvailable) return null;
    try {
      return DriveAccount.decode(await _secure.read(key: 'drive.account') ?? '');
    } catch (_) {
      return null;
    }
  }

  Future<void> _storeDriveAccount(DriveAccount? a) async {
    if (!secureStorageAvailable) {
      if (a == null) return;
      throw StateError('le coffre sécurisé du système est indisponible.');
    }
    a == null ? await _secure.delete(key: 'drive.account') : await _secure.write(key: 'drive.account', value: a.encode());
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

  // -------------------------------------------------------------- Claude

  late final claudeBudget = ClaudeBudget(read: repo.getSetting, write: repo.setSetting);

  /// Claude, seulement s'il est activé et qu'une clé est enregistrée.
  Future<ClaudeClient?> claude() async {
    if (await repo.getSetting('claude.enabled') != '1' || !secureStorageAvailable) return null;
    String? key;
    try {
      key = await _secure.read(key: 'claude.apiKey');
    } catch (_) {}
    return key == null || key.isEmpty ? null : ClaudeClient(apiKey: key, budget: claudeBudget);
  }

  Future<bool> hasClaudeKey() async {
    if (!secureStorageAvailable) return false;
    try {
      return (await _secure.read(key: 'claude.apiKey') ?? '').isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// La clé va uniquement dans le coffre sécurisé du système, et Claude est
  /// activé. Vide : elle est effacée et Claude est désactivé.
  Future<void> saveClaudeKey(String key) async {
    if (key.isEmpty) await repo.setSetting('claude.enabled', '0');
    if (!secureStorageAvailable) {
      if (key.isEmpty) return;
      throw StateError('Le coffre sécurisé du système est indisponible : la clé API n\'a pas été enregistrée.');
    }
    key.isEmpty ? await _secure.delete(key: 'claude.apiKey') : await _secure.write(key: 'claude.apiKey', value: key);
    if (key.isNotEmpty) await repo.setSetting('claude.enabled', '1');
  }

  // ----------------------------------------------- Transcription audio

  Future<TranscriptionSettings> loadTranscriptionSettings() async => TranscriptionSettings(
        enabled: (await repo.getSetting('transcription.enabled')) == '1',
        model: TranscriptionModel.fromName(await repo.getSetting('transcription.model')),
        language: (await repo.getSetting('transcription.lang')) ?? 'fr',
      );

  Future<void> saveTranscriptionSettings(TranscriptionSettings t) async {
    await repo.setSetting('transcription.enabled', t.enabled ? '1' : '0');
    await repo.setSetting('transcription.model', t.model.name);
    await repo.setSetting('transcription.lang', t.language);
  }

  Transcriber transcriber(TranscriptionSettings t) => Transcriber(t, AudioFetcher(ytdlp: ytdlp));

  Future<ImportService> importer() async {
    final cfg = await loadAiConfig();
    final t = await loadTranscriptionSettings();
    Transcriber? tr;
    if (t.enabled && Transcriber.supported) {
      final candidate = transcriber(t);
      if (await candidate.isModelReady(t.model)) tr = candidate;
    }
    final reader = await claude();
    return ImportService(
      ai: AiProvider.fromConfig(cfg),
      claude: reader,
      claudeKeyMissing: reader == null && await repo.getSetting('claude.enabled') == '1',
      // Activée avec Claude, sauf si l'utilisateur l'a coupée.
      comparer: await repo.getSetting('claude.compare') == '0' ? null : reader,
      pageReader: kIsWeb ? reader : null,
      readPost: ytdlp.isInstalled ? ytdlp.describe : null,
      categories: [for (final c in await repo.loadCategories()) c.name],
      transcriber: tr,
    );
  }

  Future<void> dispose() async {
    sync.dispose();
    drive.dispose();
    updates.dispose();
    await repo.dispose();
    await db.close();
  }
}
