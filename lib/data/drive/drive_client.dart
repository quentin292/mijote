/// Accès à Google Drive par son API, sans serveur ni script intermédiaire.
///
/// L'autorisation demandée (`drive.appdata`) ne donne accès qu'au dossier
/// caché réservé à Clairemomix : le reste du Drive est invisible pour
/// l'application.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

const driveScope = 'https://www.googleapis.com/auth/drive.appdata';

class DriveException implements Exception {
  DriveException(this.message, {this.needsLogin = false});
  final String message;

  /// L'autorisation a expiré ou a été retirée : il faut se reconnecter.
  final bool needsLogin;
  @override
  String toString() => message;
}

/// Identifiant Google créé par l'utilisateur, et autorisation obtenue.
class DriveAccount {
  const DriveAccount({required this.clientId, required this.clientSecret, required this.refreshToken});
  final String clientId;
  final String clientSecret;
  final String refreshToken;

  Map<String, dynamic> toJson() => {'i': clientId, 's': clientSecret, 'r': refreshToken};

  /// Texte transmis à l'iPhone par le QR code. Il donne accès au dossier de
  /// Clairemomix dans Drive : il ne doit être ni journalisé ni synchronisé.
  String encode() => base64Url.encode(utf8.encode(jsonEncode(toJson()))).replaceAll('=', '');

  /// Accepte le code seul ou le lien complet. Null si le texte n'est pas valable.
  static DriveAccount? decode(String text) {
    try {
      final code = text.trim().split('#lien=').last;
      final j = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(code)))) as Map;
      final a = DriveAccount(clientId: j['i'] as String, clientSecret: j['s'] as String, refreshToken: j['r'] as String);
      return a.clientId.isEmpty || a.refreshToken.isEmpty ? null : a;
    } catch (_) {
      return null;
    }
  }
}

class DriveFile {
  const DriveFile(this.id, this.name, this.md5);
  final String id;
  final String name;
  final String md5;
}

class DriveClient {
  DriveClient(this.account, {http.Client? client}) : _client = client ?? http.Client();

  final DriveAccount account;
  final http.Client _client;

  static final _tokenUri = Uri.parse('https://oauth2.googleapis.com/token');
  static const _files = 'https://www.googleapis.com/drive/v3/files';
  static const _upload = 'https://www.googleapis.com/upload/drive/v3/files';

  String? _token;
  DateTime _expires = DateTime(0);

  Future<String> _accessToken() async {
    final t = _token;
    if (t != null && DateTime.now().isBefore(_expires)) return t;
    final j = await _requestToken(_client, {
      'grant_type': 'refresh_token',
      'refresh_token': account.refreshToken,
      'client_id': account.clientId,
      'client_secret': account.clientSecret,
    });
    _expires = DateTime.now().add(Duration(seconds: (j['expires_in'] as int? ?? 3600) - 60));
    return _token = j['access_token'] as String;
  }

  /// Échange le code reçu après la connexion contre une autorisation durable.
  static Future<DriveAccount> exchangeCode({
    required String clientId,
    required String clientSecret,
    required String code,
    required String verifier,
    required String redirectUri,
    http.Client? client,
  }) async {
    final c = client ?? http.Client();
    try {
      final j = await _requestToken(c, {
        'grant_type': 'authorization_code',
        'code': code,
        'code_verifier': verifier,
        'redirect_uri': redirectUri,
        'client_id': clientId,
        'client_secret': clientSecret,
      });
      if (!'${j['scope']}'.split(' ').contains(driveScope)) {
        throw DriveException('L\'accès à Google Drive n\'a pas été accordé : cochez la case correspondante lors de la connexion.');
      }
      final refresh = j['refresh_token'] as String?;
      if (refresh == null) throw DriveException('Google n\'a pas donné d\'autorisation durable. Réessayez.');
      return DriveAccount(clientId: clientId, clientSecret: clientSecret, refreshToken: refresh);
    } finally {
      if (client == null) c.close();
    }
  }

  static Future<Map<String, dynamic>> _requestToken(http.Client client, Map<String, String> body) async {
    final http.Response res;
    try {
      res = await client.post(_tokenUri, body: body).timeout(const Duration(seconds: 20));
    } catch (_) {
      throw DriveException('Google est injoignable. Vérifiez la connexion Internet.');
    }
    final Map<String, dynamic> j;
    try {
      j = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      throw DriveException('Réponse inattendue de Google (${res.statusCode}).');
    }
    if (res.statusCode == 200) return j;
    throw switch (j['error']) {
      'invalid_grant' => DriveException('La connexion à Google a expiré ou a été retirée : reconnectez-vous.', needsLogin: true),
      'invalid_client' => DriveException('Google ne reconnaît pas cet identifiant : vérifiez l\'ID client et le code secret.', needsLogin: true),
      _ => DriveException('Google a refusé la connexion (${j['error'] ?? res.statusCode}).'),
    };
  }

  Future<http.Response> _send(String method, Uri uri, {Map<String, String> headers = const {}, List<int>? body}) async {
    final token = await _accessToken();
    final req = http.Request(method, uri)
      ..headers.addAll({'Authorization': 'Bearer $token', ...headers});
    if (body != null) req.bodyBytes = body;
    final http.Response res;
    try {
      res = await http.Response.fromStream(await _client.send(req)).timeout(const Duration(seconds: 90));
    } catch (_) {
      throw DriveException('Google Drive est injoignable. Vérifiez la connexion Internet.');
    }
    if (res.statusCode < 300) return res;
    if (res.statusCode == 401) {
      _token = null;
      throw DriveException('Google Drive a refusé la connexion. Réessayez.');
    }
    if (res.body.contains('accessNotConfigured') || res.body.contains('SERVICE_DISABLED')) {
      throw DriveException('« Google Drive API » n\'est pas activée dans votre projet Google Cloud.');
    }
    if (res.body.contains('storageQuotaExceeded')) throw DriveException('Votre Google Drive est plein.');
    throw DriveException('Google Drive a répondu ${res.statusCode}.');
  }

  /// Tous les fichiers de Clairemomix.
  Future<List<DriveFile>> list() async {
    final out = <DriveFile>[];
    String? page;
    do {
      final res = await _send('GET', Uri.parse(_files).replace(queryParameters: {
        'spaces': 'appDataFolder',
        'pageSize': '1000',
        'fields': 'nextPageToken,files(id,name,md5Checksum)',
        'pageToken': ?page,
      }));
      final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      for (final f in j['files'] as List) {
        out.add(DriveFile((f as Map)['id'] as String, f['name'] as String, f['md5Checksum'] as String? ?? ''));
      }
      page = j['nextPageToken'] as String?;
    } while (page != null);
    return out;
  }

  Future<Uint8List> download(String id) async =>
      (await _send('GET', Uri.parse('$_files/$id').replace(queryParameters: {'alt': 'media'}))).bodyBytes;

  /// Remplace le contenu de [id], ou crée le fichier [name] si [id] est null.
  Future<void> write(String name, List<int> bytes, {String? id}) async {
    if (id != null) {
      await _send('PATCH', Uri.parse('$_upload/$id').replace(queryParameters: {'uploadType': 'media'}),
          headers: {'Content-Type': 'application/octet-stream'}, body: bytes);
      return;
    }
    const boundary = 'clairemomix-7f3b91d2c4';
    await _send('POST', Uri.parse(_upload).replace(queryParameters: {'uploadType': 'multipart'}),
        headers: {'Content-Type': 'multipart/related; boundary=$boundary'},
        body: [
          ...utf8.encode('--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n'
              '${jsonEncode({'name': name, 'parents': ['appDataFolder']})}\r\n'
              '--$boundary\r\nContent-Type: application/octet-stream\r\n\r\n'),
          ...bytes,
          ...utf8.encode('\r\n--$boundary--'),
        ]);
  }

  void close() => _client.close();
}
