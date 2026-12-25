/// Remplace `whisper_ggml` dans un navigateur, où il ne peut pas être compilé.
/// [Transcriber.supported] y est faux : rien d'ici n'est appelé.
library;

enum WhisperModel {
  base,
  small;

  int get sizeBytes => 0;
  String get sha256 => '';
  Uri get modelUri => throw _unsupported;
}

class WhisperController {
  Future<String> getPath(WhisperModel model) => throw _unsupported;

  Future<TranscribeResult?> transcribe({
    required WhisperModel model,
    required String audioPath,
    String lang = 'fr',
    bool withSegments = false,
    int? maxContext,
    bool suppressNonSpeechTokens = false,
    void Function(int percent)? onProgress,
  }) =>
      throw _unsupported;
}

class TranscribeResult {
  const TranscribeResult(this.transcription);
  final Transcription transcription;
}

class Transcription {
  const Transcription(this.text, this.segments);
  final String text;
  final List<Transcription>? segments;
}

final _unsupported = UnsupportedError('Transcription indisponible dans un navigateur.');
