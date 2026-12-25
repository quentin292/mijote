/// Transcription locale de l'audio d'une vidéo avec Whisper (whisper.cpp).
///
/// Le modèle est téléchargé une seule fois depuis Hugging Face (empreinte
/// SHA-256 vérifiée), puis tout se fait sur l'appareil : aucun son ni texte
/// n'est envoyé à un service externe.
library;

import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../core/utils/host.dart';
import '../../domain/models.dart';
import 'audio_fetcher.dart';
import 'whisper_stub.dart' if (dart.library.ffi) 'package:whisper_ggml/whisper_ggml.dart';

enum TranscriptionModel {
  base(WhisperModel.base, 'Rapide', 'Bonne qualité, transcription rapide'),
  small(WhisperModel.small, 'Précis', 'Meilleure compréhension, plus lent');

  const TranscriptionModel(this.whisper, this.label, this.detail);
  final WhisperModel whisper;
  final String label;
  final String detail;

  int get sizeBytes => whisper.sizeBytes;
  String get sizeLabel => '${(sizeBytes / 1024 / 1024).round()} Mo';

  static TranscriptionModel fromName(String? s) =>
      TranscriptionModel.values.firstWhere((e) => e.name == s, orElse: () => TranscriptionModel.base);
}

class TranscriptionSettings {
  const TranscriptionSettings({this.enabled = false, this.model = TranscriptionModel.base, this.language = 'fr'});
  final bool enabled;
  final TranscriptionModel model;

  /// « fr » ou « auto ».
  final String language;
}

class TranscriptionException implements Exception {
  TranscriptionException(this.message);
  final String message;
  @override
  String toString() => message;
}

class Transcriber {
  Transcriber(this.settings, this.audio);
  final TranscriptionSettings settings;
  final AudioFetcher audio;
  final _whisper = WhisperController();

  static bool get supported =>
      !kIsWeb &&
      (Platform.isWindows || Platform.isMacOS || Platform.isIOS || Platform.isAndroid || Platform.isLinux);

  Future<File> modelFile(TranscriptionModel m) async => File(await _whisper.getPath(m.whisper));

  Future<bool> isModelReady(TranscriptionModel m) async {
    final f = await modelFile(m);
    return f.existsSync() && f.lengthSync() == m.sizeBytes;
  }

  /// Télécharge le modèle avec suivi de progression et vérification SHA-256.
  Future<void> downloadModel(TranscriptionModel m, {void Function(double)? onProgress, http.Client? client}) async {
    final target = await modelFile(m);
    if (await isModelReady(m)) return;
    await target.parent.create(recursive: true);
    final partial = File('${target.path}.download');
    final c = client ?? http.Client();
    try {
      final res = await c.send(http.Request('GET', m.whisper.modelUri)).timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) throw TranscriptionException('Téléchargement du modèle impossible (${res.statusCode}).');
      final sink = partial.openWrite();
      final digestSink = _DigestSink();
      final hasher = sha256.startChunkedConversion(digestSink);
      var received = 0;
      try {
        await for (final chunk in res.stream) {
          sink.add(chunk);
          hasher.add(chunk);
          received += chunk.length;
          onProgress?.call(received / m.sizeBytes);
        }
      } finally {
        await sink.close();
      }
      hasher.close();
      if (received != m.sizeBytes || digestSink.value.toString() != m.whisper.sha256) {
        throw TranscriptionException('Le modèle téléchargé est incomplet ou altéré. Réessayez.');
      }
      if (target.existsSync()) await target.delete();
      await partial.rename(target.path);
    } catch (e) {
      if (partial.existsSync()) await partial.delete();
      if (e is TranscriptionException) rethrow;
      throw TranscriptionException('Téléchargement du modèle interrompu : $e');
    } finally {
      if (client == null) c.close();
    }
  }

  Future<void> deleteModel(TranscriptionModel m) async {
    final f = await modelFile(m);
    if (f.existsSync()) await f.delete();
  }

  /// Récupère l'audio de [url] et le transcrit. Les fichiers temporaires
  /// sont supprimés dans tous les cas.
  Future<String> transcribeUrl(String url, SourcePlatform platform,
      {void Function(String)? onProgress, void Function(String)? log}) async {
    if (!await isModelReady(settings.model)) {
      throw TranscriptionException('Le modèle de transcription n\'est pas encore téléchargé (Paramètres → Import et IA).');
    }
    final tmp = await Directory.systemTemp.createTemp('clairemomix-audio-');
    try {
      onProgress?.call('Téléchargement de l\'audio de la vidéo…');
      final file = await audio.fetch(url, platform, tmp, log: log);
      return await transcribeFile(file, onProgress: onProgress);
    } finally {
      try {
        await tmp.delete(recursive: true);
      } catch (_) {}
    }
  }

  Future<String> transcribeFile(File file, {void Function(String)? onProgress}) async {
    onProgress?.call('Transcription de l\'audio sur cet appareil…');
    // Whisper y travaille, mais macOS ne crée pas ce dossier de lui-même.
    if (onMacOS) await (await getTemporaryDirectory()).create(recursive: true);
    final result = await _whisper.transcribe(
      model: settings.model.whisper,
      audioPath: file.path,
      lang: settings.language,
      withSegments: true,
      maxContext: 0,
      suppressNonSpeechTokens: true,
      onProgress: (pct) => onProgress?.call('Transcription de l\'audio sur cet appareil… $pct %'),
    );
    if (result == null) throw TranscriptionException('La transcription a échoué (format audio non reconnu ?).');
    final segs = result.transcription.segments;
    final text = (segs != null && segs.isNotEmpty)
        ? segs.map((s) => s.text.trim()).where((s) => s.isNotEmpty).join('\n')
        : result.transcription.text.trim();
    if (text.replaceAll(RegExp(r'[\s.…\[\]()♪]+'), '').length < 15) {
      throw TranscriptionException('Aucune parole exploitable dans cette vidéo (musique seule ?).');
    }
    return text;
  }
}

class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}
