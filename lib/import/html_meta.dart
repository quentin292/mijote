import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import '../core/utils/text.dart';

/// Métadonnées publiques d'une page (Open Graph, Twitter, balises standard).
class PageMeta {
  PageMeta({this.title, this.description, this.image, this.siteName, this.author, this.video, this.canonical});
  String? title;
  String? description;
  String? image;
  String? siteName;
  String? author;
  String? video;
  String? canonical;
}

Document parseHtml(String body) => html_parser.parse(body);

String? _meta(Document d, List<String> keys) {
  for (final k in keys) {
    final el = d.querySelector('meta[property="$k"]') ??
        d.querySelector('meta[name="$k"]') ??
        d.querySelector('meta[itemprop="$k"]');
    final c = el?.attributes['content'];
    if (c != null && c.trim().isNotEmpty) return decodeEntities(c.trim());
  }
  return null;
}

PageMeta extractMeta(Document d, String baseUrl) {
  String? abs(String? u) {
    if (u == null) return null;
    try {
      return Uri.parse(baseUrl).resolve(u).toString();
    } catch (_) {
      return u;
    }
  }

  return PageMeta(
    title: _meta(d, ['og:title', 'twitter:title']) ?? d.querySelector('title')?.text.trim(),
    description: _meta(d, ['og:description', 'twitter:description', 'description']),
    image: abs(_meta(d, ['og:image', 'og:image:secure_url', 'twitter:image', 'twitter:image:src'])),
    siteName: _meta(d, ['og:site_name', 'application-name']),
    author: _meta(d, ['author', 'article:author']),
    video: abs(_meta(d, ['og:video:secure_url', 'og:video:url', 'og:video'])),
    canonical: d.querySelector('link[rel="canonical"]')?.attributes['href'],
  );
}

/// Décode les entités HTML résiduelles (&amp;, &#39;…).
String decodeEntities(String s) {
  if (!s.contains('&')) return s;
  return html_parser.parseFragment(s).text ?? s;
}

/// Texte lisible principal de la page (pour l'analyse locale ou l'IA).
String extractReadableText(Document d, {int maxChars = 12000}) {
  final clone = d.body?.clone(true);
  if (clone == null) return '';
  for (final sel in ['script', 'style', 'noscript', 'nav', 'header', 'footer', 'aside', 'form', 'iframe', 'svg', '[aria-hidden="true"]', '.comments', '#comments', '.advertisement', '.ad', '.share']) {
    for (final e in clone.querySelectorAll(sel)) {
      e.remove();
    }
  }
  final main = clone.querySelector('article') ?? clone.querySelector('main') ?? clone;
  final buf = StringBuffer();
  void walk(Node n) {
    if (n is Text) {
      final t = cleanSpaces(n.text);
      if (t.isNotEmpty) buf.write('$t ');
    } else if (n is Element) {
      final block = const {'p', 'li', 'h1', 'h2', 'h3', 'h4', 'h5', 'div', 'br', 'tr', 'section'}.contains(n.localName);
      if (n.localName == 'li') buf.write('\n- ');
      for (final c in n.nodes) {
        walk(c);
      }
      if (block) buf.write('\n');
    }
  }
  walk(main);
  final text = buf.toString().split('\n').map(cleanSpaces).where((l) => l.isNotEmpty && l != '-').join('\n');
  return text.length > maxChars ? text.substring(0, maxChars) : text;
}

/// Tous les blocs JSON-LD de la page, décodés.
List<dynamic> extractJsonLd(Document d) {
  final out = <dynamic>[];
  for (final s in d.querySelectorAll('script[type="application/ld+json"]')) {
    final raw = s.text.trim();
    if (raw.isEmpty) continue;
    try {
      out.add(jsonDecode(raw));
    } catch (_) {
      // Certains sites mettent des retours à la ligne invalides dans les chaînes.
      try {
        out.add(jsonDecode(raw.replaceAll(RegExp(r'[\n\r\t]'), ' ')));
      } catch (_) {}
    }
  }
  return out;
}
