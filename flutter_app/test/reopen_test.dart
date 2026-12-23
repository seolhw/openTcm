import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:open_tcm/catalog.dart';

import 'reopen_io.dart' if (dart.library.js_interop) 'reopen_web.dart';

void main() {
  test('reopen reads both catalogs offline and checks only versions', () async {
    final factory = localFactory;
    final name = testLocation(
      'reopen_test_${DateTime.now().microsecondsSinceEpoch}.db',
    );
    addTearDown(() => factory.deleteDatabase(name));
    final calls = <String>[];
    const state = {'version': 0, 'epoch': 'stable', 'floor': 0};
    var online = true;
    http.Client transport() => MockClient((req) async {
      final path = req.url.pathSegments.last;
      calls.add(path);
      if (!online) throw http.ClientException('offline');
      final isHerb = req.url.queryParameters['collection'] == 'tmc';
      final body = path == 'status'
          ? {'prescription': state, 'tmc': state}
          : {
              ...state,
              'hasMore': false,
              'upserts': [
                if (isHerb)
                  {'id': 1, 'name': '药材', 'taste': '性味', 'meridian': '归经'}
                else
                  {
                    'id': 1,
                    'name': '方剂',
                    'composition': '组成',
                    'mainIndication': '主治',
                    'effect': null,
                  },
              ],
            };
      return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
    });
    Future<Repository> open() async => Repository(
      database: await factory.openDatabase(name),
      client: transport(),
    );
    final first = await open();
    expect(await first.sync(), isTrue);
    await first.close();
    calls.clear();
    online = false;
    final second = await open();
    addTearDown(second.close);
    for (final c in Catalog.values) {
      final page = await second.search(c, [], ['name'], 1);
      expect(page.ready, isTrue);
      expect(page.total, 1);
      expect(page.docs.single['name'], c == Catalog.tmc ? '药材' : '方剂');
    }
    expect(calls, isEmpty);
    online = true;
    expect(await second.sync(), isFalse);
    expect(calls, ['status']);
  });
}
