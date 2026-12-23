import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mijote/core/theme/app_theme.dart';
import 'package:mijote/features/editor/photo_dialog.dart';
import 'package:mijote/import/fetcher.dart';
import 'package:mijote/import/photo_search.dart';

const _json = {'content-type': 'application/json; charset=utf-8'};

final _commons = {
  'query': {
    'pages': [
      for (final i in [2, 1])
        {
          'index': i,
          'title': 'File:Penne $i.jpg',
          'imageinfo': [
            {
              'thumburl': 'https://upload.test/$i.jpg',
              'descriptionurl': 'https://commons.test/$i',
              'extmetadata': {
                'Artist': {'value': '<a href="x">Alice</a>'},
                'LicenseShortName': {'value': 'CC BY-SA 4.0'},
              },
            },
          ],
        },
    ],
  },
};
final _openverse = {
  'results': [
    {
      'url': 'https://flickr.test/a.jpg',
      'title': 'Chicken penne',
      'creator': 'Bob',
      'license': 'by',
      'license_version': '2.0',
      'foreign_landing_url': 'https://flickr.test/a',
    },
  ],
};

/// Répond sans réseau : la lecture HTTP réelle ne finit pas sous l'horloge
/// simulée des tests de widgets.
class _FakeSearch implements PhotoSearch {
  final queries = <String>[];
  @override
  Future<List<FoundPhoto>> search(String query) async {
    queries.add(query);
    return const [
      FoundPhoto(url: 'https://a.test/1.jpg', title: 'Penne 1', page: 'p1'),
      FoundPhoto(url: 'https://a.test/2.jpg', title: 'Penne 2', page: 'p2'),
    ];
  }

  @override
  Future<Uint8List?> download(FoundPhoto photo) async => Uint8List(3);
}

void main() {
  late List<http.Request> sent;
  setUp(() => sent = []);

  PhotoSearch photos({bool commons = true, bool openverse = true}) =>
      PhotoSearch(
        fetcher: Fetcher(
          client: MockClient((r) async {
            sent.add(r);
            return switch (r.url.host) {
              'commons.wikimedia.org' when commons => http.Response(
                jsonEncode(_commons),
                200,
                headers: _json,
              ),
              'api.openverse.org' when openverse => http.Response(
                jsonEncode(_openverse),
                200,
                headers: _json,
              ),
              _ => http.Response('', 429),
            };
          }),
        ),
      );

  test(
    'deux banques alternées, dans l’ordre, avec auteur et licence',
    () async {
      final found = await photos().search(' penne  poulet ');
      expect(found.map((p) => p.title), [
        'Penne 1',
        'Chicken penne',
        'Penne 2',
      ]);
      expect(
        found.first.credit,
        'Photo d\'illustration : Penne 1, Alice, CC BY-SA 4.0, '
        'https://commons.test/1',
      );
      expect(found[1].license, 'BY 2.0');
      expect(
        sent.first.url.queryParameters['gsrsearch'],
        startsWith('penne poulet '),
      );
    },
  );

  test('nom trop précis : nouvel essai avec deux mots', () async {
    final asked = <String>{};
    final search = PhotoSearch(
      fetcher: Fetcher(
        client: MockClient((r) async {
          asked.add(r.url.queryParameters['q'] ?? '');
          return http.Response('{}', 200, headers: _json);
        }),
      ),
    );
    expect(await search.search('Penne crémeuse au poulet fermier'), isEmpty);
    expect(
      asked,
      containsAll(['Penne crémeuse au poulet fermier', 'penne cremeuse']),
    );
  });

  test('une banque en panne : l’autre suffit ; les deux : erreur', () async {
    expect(await photos(commons: false).search('penne'), hasLength(1));
    await expectLater(
      photos(commons: false, openverse: false).search('penne'),
      throwsA(isA<FetchException>()),
    );
  });

  testWidgets('rien n’est envoyé avant la recherche, puis photo choisie', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    PickedPhoto? picked;
    final search = _FakeSearch();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => picked = await findPhotoDialog(
              context,
              query: 'Penne au poulet',
              search: search,
            ),
            child: const Text('ouvrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    expect(search.queries, isEmpty);
    await tester.tap(find.byTooltip('Chercher'));
    await tester.pumpAndSettle();
    expect(search.queries, ['Penne au poulet']);
    expect(find.byType(Image), findsNWidgets(2));
    expect(tester.takeException(), isNull);
    await tester.tap(find.byType(Image).first);
    await tester.pumpAndSettle();
    expect(picked?.photo.title, 'Penne 1');
    expect(picked?.bytes, hasLength(3));
  });
}
