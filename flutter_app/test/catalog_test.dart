import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:open_tcm/catalog.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sembast/sembast_io.dart';
import 'package:sembast/sembast_memory.dart' show databaseFactoryMemory;

Future<Repository> create({http.Client? client}) async {
  final dir = await Directory.systemTemp.createTemp('open_tcm_test');
  addTearDown(() => dir.delete(recursive: true));
  final db = await databaseFactoryIo.openDatabase('${dir.path}/catalog.db');
  final repo = Repository(database: db, client: client);
  addTearDown(repo.close);
  return repo;
}

void main() {
  test(
    'public origin supplies all routes unless explicitly overridden',
    () async {
      expect(
        Repository.syncBase('https://example.org/', ''),
        'https://example.org/sync',
      );
      expect(
        Repository.syncBase(
          'https://example.org',
          'http://127.0.0.1:8787/sync/',
        ),
        'http://127.0.0.1:8787/sync',
      );
      expect(
        () => Repository.syncBase('https://example.org/?key=private', ''),
        throwsFormatException,
      );
      final paths = <String>[];
      final repo = Repository(
        appBaseUrl: 'https://example.org/',
        client: MockClient((req) async {
          expect(req.headers.containsKey("Authorization"), isFalse);
          paths.add(req.url.toString());
          return http.Response('{}', 200);
        }),
        database: await databaseFactoryMemory.openDatabase('routes'),
      );
      addTearDown(repo.close);
      await expectLater(repo.sync(), throwsA(anything));
      await repo.postImport('map', {});
      await repo.postImport('import', {});
      expect(paths, [
        'https://example.org/sync/status',
        'https://example.org/sync/map',
        'https://example.org/sync/import',
      ]);
    },
  );
  test('resume full pages, skip unchanged data, update, delete, rollback and reset', () async {
    var v = 0, floor = 0, interrupted = true;
    final paths = <String>[];
    final herb = {'id': 7, 'name': '麻黄', 'taste': '辛', 'meridian': '肺'};
    Entry formula(int id) => {
      'id': id,
      'name': '方$v',
      'composition': '药',
      'mainIndication': '甲',
      'effect': null,
    };
    http.Response json(Entry data) =>
        http.Response.bytes(utf8.encode(jsonEncode(data)), 200);
    final repo = await create(
      client: MockClient((req) async {
        final q = req.url.queryParameters;
        final route = req.url.pathSegments.last;
        paths.add(route);
        final meta = {'version': v, 'epoch': 'demo', 'floor': floor};
        if (route == 'status') return json({'prescription': meta, 'tmc': meta});
        final p = q['collection'] == 'prescription';
        if (route == 'full') {
          if (p && v == 0 && q['after'] == '0') {
            return json({
              ...meta,
              'upserts': [formula(1)],
              'hasMore': true,
            });
          }
          if (p && interrupted) {
            interrupted = false;
            throw const SocketException('offline');
          }
          return json({
            ...meta,
            'upserts': p ? [formula(2)] : [herb],
            'hasMore': false,
          });
        }
        return json({
          ...meta,
          'hasMore': false,
          'upserts': p ? [if (v == 1) formula(1) else {}] : [],
          'deletedIds': p ? [2] : [7],
        });
      }),
    );
    Future<Results> formulas() => repo.search(Catalog.prescription, [], [], 1);
    final progress = <int>[];
    await expectLater(
      repo.sync(onProgress: (_, n) => progress.add(n)),
      throwsA(isA<SocketException>()),
    );
    expect(progress, [1]);
    expect(await repo.hasLocalCatalogs(), false);
    expect((await formulas()).ready, false);
    paths.clear();
    await Future.wait([
      repo.sync(onProgress: (_, n) => progress.add(n)),
      repo.sync(),
    ]);
    expect(progress, [1, 2, 1]);
    expect(await repo.hasLocalCatalogs(), true);
    expect(paths, ['status', 'full', 'full']);
    expect((await formulas()).total, 2);
    expect(
      (await repo.search(
        Catalog.tmc,
        ['麻黄', '肺'],
        ['name', 'meridian'],
        1,
      )).total,
      1,
    );
    paths.clear();
    expect(await repo.sync(), false);
    expect(paths, ['status']);
    await repo.enqueue('r1', Catalog.tmc, herb);
    v = 1;
    await repo.sync();
    expect((await formulas()).docs.single['name'], '方1');
    expect((await repo.search(Catalog.tmc, [], [], 1)).total, 0);
    v = 2;
    await expectLater(repo.sync(), throwsA(anything));
    expect((await formulas()).docs.single['name'], '方1');
    floor = 2;
    await repo.sync();
    expect((await formulas()).docs.single['name'], '方2');
    await expectLater(
      repo.pushPending((_, _) async => throw Exception('failed')),
      throwsException,
    );
    final sent = <String>[];
    await repo.pushPending((id, _) async => sent.add(id));
    await repo.pushPending((id, _) async => sent.add(id));
    expect(sent, ['r1']);
  });
  if (const bool.fromEnvironment('LIVE_SYNC')) {
    test('PostgreSQL to disk and offline reopen', () async {
      final repo = await create();
      expect(await repo.sync(), isTrue);
      expect(await repo.sync(), isFalse);
      final path = (await repo.db).path;
      await repo.close();
      final offline = Repository(
        database: await databaseFactoryIo.openDatabase(path),
        client: MockClient((_) async => throw StateError('network')),
      );
      addTearDown(offline.close);
      for (final c in Catalog.values) {
        final result = await offline.search(c, [], [], 1);
        debugPrint('${c.name}: ${result.total}');
        expect(result.total, greaterThan(0));
        expect(
          (await offline.search(
            c,
            [result.docs.first['name']],
            ['name'],
            1,
          )).total,
          greaterThan(0),
        );
      }
    }, timeout: const Timeout(Duration(minutes: 2)));
  }
}
