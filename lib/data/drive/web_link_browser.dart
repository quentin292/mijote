import 'package:web/web.dart' as web;

/// Lien de connexion mis de côté par `index.html` quand la page a été ouverte
/// depuis le QR code. Lu une seule fois.
String? takeWebLink() {
  const key = 'clairemomix.lien';
  final v = web.window.localStorage.getItem(key);
  if (v != null) web.window.localStorage.removeItem(key);
  return v;
}
