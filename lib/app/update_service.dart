/// Mises à jour automatiques de Clairemomix et de ses outils.
///
/// - À chaque lancement, l'application consulte les versions publiées sur
///   GitHub (dépôt public quentin292/mijote), puis toutes les 6 heures tant
///   qu'elle reste ouverte.
/// - Windows : si une version plus récente existe, l'installateur est
///   téléchargé en arrière-plan puis installé en silence (compte à rebours
///   de quelques secondes, annulable) ; l'application se relance seule.
///   Une mise à jour reportée s'installe au lancement suivant.
/// - macOS : de même, l'application se remplace elle-même (`mac_update.dart`).
///   Si macOS l'empêche, la nouvelle version est seulement signalée.
/// - iPhone, Android : l'application signale la nouvelle version et ouvre la
///   page de téléchargement (ces systèmes interdisent à une app de se
///   remplacer elle-même hors magasin).
/// - yt-dlp (outil de récupération des vidéos) est tenu à jour chaque semaine.
/// Aucune donnée personnelle n'est envoyée : ce sont de simples lectures
/// publiques de GitHub.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../core/utils/host.dart';
import '../data/repository.dart';
import '../import/media/ytdlp.dart';
import 'mac_update.dart';
import 'version.dart';

const updateRepo = 'quentin292/mijote';

class ReleaseInfo {
  ReleaseInfo(this.version, this.pageUrl, this.notes, this.installer);
  final String version;
  final String pageUrl;
  final String notes;

  /// Fichier d'installation pour cet ordinateur.
  final Uri? installer;
}

enum UpdatePhase { idle, checking, downloading, ready, upToDate, error }

/// Compare deux versions « 1.2.3 ». Renvoie > 0 si [a] est plus récente.
int compareVersions(String a, String b) {
  List<int> parts(String v) =>
      v.replaceFirst(RegExp(r'^v'), '').split(RegExp(r'[.+-]')).take(3).map((e) => int.tryParse(e) ?? 0).toList();
  final x = parts(a), y = parts(b);
  for (var i = 0; i < 3; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}

class UpdateController extends ChangeNotifier {
  UpdateController(this.repo, this.dir, this.ytdlp, {http.Client? client}) : _client = client ?? http.Client();

  final AppRepository repo;
  final Directory dir;
  final YtDlpManager ytdlp;
  final http.Client _client;

  UpdatePhase phase = UpdatePhase.idle;
  ReleaseInfo? latest;
  String? message;
  double? progress;
  DateTime? lastCheck;
  bool autoEnabled = true;
  Timer? _timer;

  /// Vrai quand une mise à jour vient d'être téléchargée automatiquement et
  /// doit être installée : l'interface affiche alors un compte à rebours.
  bool autoInstallPending = false;

  bool get canSelfInstall => onWindows || (_macApp != null && !_macBlocked);

  /// Application à remplacer sur Mac.
  late final Directory? _macApp = onMacOS ? replaceableMacApp(Platform.resolvedExecutable) : null;

  /// macOS a empêché le dernier remplacement : ne pas recommencer sans fin.
  bool _macBlocked = false;

  bool get updateAvailable => latest != null && compareVersions(latest!.version, appVersion) > 0;

  File _installerFor(String version) => File(p.join(dir.path, 'Clairemomix-$version-${onMacOS ? 'macOS.zip' : 'Installation.exe'}'));

  /// Au démarrage : installe une mise à jour déjà téléchargée, puis planifie
  /// les vérifications. Renvoie vrai si l'application va être relancée.
  Future<bool> startup() async {
    autoEnabled = (await repo.getSetting('update.auto')) != '0';
    final last = await repo.getSetting('update.lastCheck');
    lastCheck = last == null ? null : DateTime.tryParse(last);
    final tried = await repo.getSetting('update.macTried') ?? '';
    _macBlocked = tried.isNotEmpty && compareVersions(tried, appVersion) > 0;
    if (autoEnabled && canSelfInstall) {
      final pending = await repo.getSetting('update.pending');
      if (pending != null && compareVersions(pending, appVersion) > 0 && _installerFor(pending).existsSync()) {
        if (await installNow(pending)) return true;
      }
    }
    await _cleanupOld();
    if (autoEnabled) {
      // Vérification immédiate à chaque lancement.
      unawaited(_autoTick());
    }
    return false;
  }

  Future<void> setAuto(bool v) async {
    autoEnabled = v;
    await repo.setSetting('update.auto', v ? '1' : '0');
    _timer?.cancel();
    if (v) {
      unawaited(_autoTick());
    } else {
      autoInstallPending = false;
    }
    notifyListeners();
  }

  Future<void> _autoTick() async {
    _timer?.cancel();
    try {
      if (phase != UpdatePhase.checking && phase != UpdatePhase.downloading) {
        await check(download: true);
        if (autoEnabled && canSelfInstall && phase == UpdatePhase.ready && updateAvailable) {
          autoInstallPending = true;
          notifyListeners();
        }
      }
      await _updateYtDlpWeekly();
    } catch (e) {
      debugPrint('Mise à jour automatique : $e');
    }
    if (autoEnabled) _timer = Timer(const Duration(hours: 6), _autoTick);
  }

  /// Interroge GitHub. Si [download] et si l'application peut
  /// s'installer seule, télécharge l'installateur.
  Future<void> check({bool download = false}) async {
    phase = UpdatePhase.checking;
    message = null;
    notifyListeners();
    try {
      final res = await _client.get(Uri.parse('https://api.github.com/repos/$updateRepo/releases/latest'),
          headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'Clairemomix'}).timeout(const Duration(seconds: 20));
      lastCheck = DateTime.now();
      await repo.setSetting('update.lastCheck', lastCheck!.toIso8601String());
      if (res.statusCode == 404) {
        phase = UpdatePhase.upToDate;
        message = 'Aucune version publiée pour l\'instant.';
        notifyListeners();
        return;
      }
      if (res.statusCode != 200) throw HttpException('GitHub a répondu ${res.statusCode}');
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      final tag = (j['tag_name'] as String? ?? '').replaceFirst(RegExp(r'^v'), '');
      Uri? installer;
      for (final a in (j['assets'] as List? ?? const [])) {
        final name = (a as Map)['name'] as String? ?? '';
        if (name.endsWith(onMacOS ? '-macOS.zip' : '-Windows-Installation.exe')) installer = Uri.parse(a['browser_download_url'] as String);
      }
      latest = ReleaseInfo(tag, j['html_url'] as String? ?? 'https://github.com/$updateRepo/releases', j['body'] as String? ?? '', installer);
      if (!updateAvailable) {
        phase = UpdatePhase.upToDate;
        message = 'Clairemomix est à jour (version $appVersion).';
      } else if (download && canSelfInstall && installer != null) {
        await _download(latest!);
      } else {
        phase = UpdatePhase.idle;
        message = 'La version ${latest!.version} est disponible.';
      }
    } catch (e) {
      phase = UpdatePhase.error;
      message = 'Vérification impossible : $e';
    }
    notifyListeners();
  }

  Future<void> _download(ReleaseInfo r) async {
    final target = _installerFor(r.version);
    if (target.existsSync() && target.lengthSync() > 1024 * 1024) {
      phase = UpdatePhase.ready;
      await repo.setSetting('update.pending', r.version);
      return;
    }
    phase = UpdatePhase.downloading;
    progress = 0;
    notifyListeners();
    await dir.create(recursive: true);
    final tmp = File('${target.path}.download');
    final res = await _client.send(http.Request('GET', r.installer!)..headers['User-Agent'] = 'Clairemomix');
    if (res.statusCode != 200) throw HttpException('téléchargement refusé (${res.statusCode})');
    final total = res.contentLength ?? 0;
    var n = 0;
    final sink = tmp.openWrite();
    try {
      await for (final c in res.stream) {
        sink.add(c);
        n += c.length;
        if (total > 0) {
          progress = n / total;
          notifyListeners();
        }
      }
    } finally {
      await sink.close();
    }
    if (total > 0 && n != total) {
      await tmp.delete();
      throw HttpException('téléchargement incomplet');
    }
    await tmp.rename(target.path);
    await repo.setSetting('update.pending', r.version);
    phase = UpdatePhase.ready;
    progress = null;
    message = 'La version ${r.version} est prête : elle s\'installera au prochain lancement.';
  }

  /// L'utilisateur reporte l'installation : elle aura lieu au prochain lancement.
  void postponeInstall() {
    autoInstallPending = false;
    message = 'La version ${latest?.version} s\'installera au prochain lancement.';
    notifyListeners();
  }

  /// Lance l'installation et ferme l'application, relancée une fois la mise à
  /// jour terminée. Renvoie faux si l'installation n'a pas pu commencer.
  Future<bool> installNow([String? version]) async {
    final v = version ?? latest?.version;
    if (v == null || !canSelfInstall) return false;
    final file = _installerFor(v);
    if (!file.existsSync()) return false;
    await repo.setSetting('update.pending', '');
    if (_macApp case final current?) {
      await repo.setSetting('update.macTried', v);
      try {
        final next = await unpackMacUpdate(file, Directory(p.join(dir.path, 'nouvelle')), v);
        await replaceMacApp(current: current, next: next, waitFor: pid);
      } catch (e) {
        debugPrint('Mise à jour du Mac : $e');
        await file.delete();
        _macBlocked = true;
        autoInstallPending = false;
        phase = UpdatePhase.idle;
        message = 'La version $v n\'a pas pu s\'installer seule : téléchargez-la.';
        notifyListeners();
        return false;
      }
      exit(0);
    }
    await Process.start(file.path, ['/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS'],
        mode: ProcessStartMode.detached);
    exit(0);
  }

  Future<void> _cleanupOld() async {
    if (!dir.existsSync()) return;
    for (final f in dir.listSync().whereType<File>()) {
      final m = RegExp(r'Clairemomix-(.+)-(?:Installation\.exe|macOS\.zip)').firstMatch(p.basename(f.path));
      if (m != null && compareVersions(m.group(1)!, appVersion) <= 0) {
        try {
          f.deleteSync();
        } catch (_) {}
      }
    }
  }

  Future<void> _updateYtDlpWeekly() async {
    if (!ytdlp.isInstalled) return;
    final last = DateTime.tryParse(await repo.getSetting('ytdlp.lastUpdate') ?? '');
    if (last != null && DateTime.now().difference(last) < const Duration(days: 7)) return;
    try {
      await ytdlp.updateIfNeeded();
      await repo.setSetting('ytdlp.lastUpdate', DateTime.now().toIso8601String());
    } catch (e) {
      debugPrint('Mise à jour de yt-dlp : $e');
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
