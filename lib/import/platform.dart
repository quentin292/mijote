import '../domain/models.dart';

SourcePlatform detectPlatform(String url) {
  final host = Uri.tryParse(url.trim())?.host.toLowerCase() ?? '';
  if (host.contains('instagram.com') || host == 'instagr.am') return SourcePlatform.instagram;
  if (host.contains('tiktok.com')) return SourcePlatform.tiktok;
  if (host.contains('youtube.com') || host == 'youtu.be') return SourcePlatform.youtube;
  if (host.contains('pinterest.') || host == 'pin.it') return SourcePlatform.pinterest;
  if (host.contains('facebook.com') || host == 'fb.watch' || host == 'fb.com') {
    return SourcePlatform.facebook;
  }
  if (host.isEmpty) return SourcePlatform.manual;
  return SourcePlatform.website;
}

/// Extrait une URL d'un texte partagé (« Regarde ça https://… »).
String? extractUrl(String text) {
  final m = RegExp(r'https?://[^\s<>"]+').firstMatch(text);
  if (m == null) return null;
  return m.group(0)!.replaceAll(RegExp(r'[).,;!?]+$'), '');
}

/// Adresse complète d'une publication TikTok, sans paramètres de suivi ;
/// null pour un lien court (vm.tiktok.com, vt.tiktok.com, tiktok.com/t/…).
String? tiktokPostUrl(String url) {
  final u = Uri.tryParse(url);
  if (u == null || !u.host.endsWith('tiktok.com')) return null;
  final m = RegExp(r'^/@[^/]*/(?:video|photo)/\d+').firstMatch(u.path);
  return m == null ? null : 'https://www.tiktok.com${m.group(0)}';
}

/// Identifiant de vidéo YouTube.
String? youtubeId(String url) {
  final u = Uri.tryParse(url);
  if (u == null) return null;
  if (u.host == 'youtu.be') return u.pathSegments.firstOrNull;
  if (u.queryParameters['v'] != null) return u.queryParameters['v'];
  final seg = u.pathSegments;
  final i = seg.indexWhere((s) => s == 'shorts' || s == 'embed' || s == 'live');
  if (i >= 0 && i + 1 < seg.length) return seg[i + 1];
  return null;
}
