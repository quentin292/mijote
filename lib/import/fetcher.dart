import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

class FetchException implements Exception {
  FetchException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class FetchedPage {
  FetchedPage(this.finalUrl, this.body, this.statusCode, this.contentType);
  final String finalUrl;
  final String body;
  final int statusCode;
  final String? contentType;
}

/// Client HTTP pour l'import : délais, taille maximale, en-têtes de navigateur.
class Fetcher {
  Fetcher({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  static const desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36';
  static const maxBytes = 8 * 1024 * 1024;

  Future<FetchedPage> get(String url, {Map<String, String>? headers, Duration timeout = const Duration(seconds: 20)}) async {
    final req = http.Request('GET', Uri.parse(url))
      ..followRedirects = true
      ..maxRedirects = 8
      ..headers.addAll({
        // Dans un navigateur, cet en-tête ferait refuser la requête (CORS).
        if (!kIsWeb) 'User-Agent': desktopUa,
        'Accept': 'text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8',
        'Accept-Language': 'fr-FR,fr;q=0.9,en;q=0.7',
        ...?headers,
      });
    http.StreamedResponse res;
    try {
      res = await _client.send(req).timeout(timeout);
    } on TimeoutException {
      throw FetchException('Le site met trop de temps à répondre.');
    } catch (e) {
      throw FetchException(kIsWeb
          ? 'Ce site ne se laisse pas lire par une page web.'
          : 'Impossible de joindre le site. Vérifiez votre connexion Internet.');
    }
    final bytes = await _readLimited(res.stream, timeout);
    final body = _decode(bytes, res.headers['content-type']);
    // Adresse après redirections : `request` garde toujours celle de départ.
    final finalUrl = switch (res) {
      http.BaseResponseWithUrl(url: final u) => u.toString(),
      _ => res.request?.url.toString() ?? url,
    };
    if (res.statusCode >= 400) {
      throw FetchException(_statusMessage(res.statusCode), statusCode: res.statusCode);
    }
    return FetchedPage(finalUrl, body, res.statusCode, res.headers['content-type']);
  }

  Future<Uint8List?> getBytes(String url, {int maxSize = 10 * 1024 * 1024, Map<String, String>? headers}) async {
    try {
      final req = http.Request('GET', Uri.parse(url))
        ..headers.addAll({if (!kIsWeb) 'User-Agent': desktopUa, ...?headers});
      final res = await _client.send(req).timeout(const Duration(seconds: 20));
      if (res.statusCode >= 400) return null;
      return await _readLimited(res.stream, const Duration(seconds: 30), max: maxSize);
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List> _readLimited(Stream<List<int>> stream, Duration timeout, {int max = maxBytes}) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in stream.timeout(timeout)) {
      builder.add(chunk);
      if (builder.length > max) break;
    }
    return builder.takeBytes();
  }

  String _decode(Uint8List bytes, String? contentType) {
    final ct = contentType?.toLowerCase() ?? '';
    if (ct.contains('iso-8859-1') || ct.contains('windows-1252')) {
      return latin1.decode(bytes, allowInvalid: true);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  String _statusMessage(int code) {
    if (code == 401 || code == 403) {
      return 'Le site refuse l\'accès automatique à cette page (code $code).';
    }
    if (code == 404) return 'Cette page est introuvable (404). Le lien est peut-être expiré.';
    if (code == 429) return 'Le site limite les requêtes. Réessayez dans quelques minutes.';
    return 'Le site a renvoyé une erreur ($code).';
  }

  void close() => _client.close();
}
