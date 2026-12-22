import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:open_tcm/catalog.dart';
import 'package:open_tcm/import_data.dart';
import 'package:sembast/sembast_memory.dart';

void main() {
  test(
    'CSV quoted multiline, missing cells, duplicates, text preservation',
    () {
      final csv = CsvData.parse(
        utf8.encode(
          '\ufeff名称,组成,主治\r\n001,"甲,乙\n丙",测试\r\n001,"甲,乙\n丙",测试\r\n缺失,甲,\r\n',
        ),
      );
      final preview = csv.convert(Catalog.prescription, {
        'name': 0,
        'composition': 1,
        'mainIndication': 2,
      });
      expect(preview.rows.single, {
        'name': '001',
        'composition': '甲,乙\n丙',
        'mainIndication': '测试',
      });
      expect(preview.duplicates, 1);
      expect(preview.errors, [4]);
      expect(
        () => csv.convert(Catalog.tmc, {'name': 1}),
        throwsFormatException,
      );
    },
  );
  test('large records split below the serverless request limit', () async {
    final repo = Repository(
      database: await databaseFactoryMemory.openDatabase('large'),
    );
    addTearDown(repo.close);
    final value = '字' * 40000;
    await repo.queueImport(
      Catalog.tmc,
      List.generate(35, (i) => {'name': 'row$i', 'taste': value}),
    );
    expect(await repo.pendingCount(), 2);
    var received = 0;
    await repo.pushPending((id, item) async {
      expect(utf8.encode(jsonEncode(item)).length, lessThan(4000000));
      received += (item['payload']['rows'] as List).length;
    });
    expect(received, 35);
  });
  test('queue batches survive a failed upload', () async {
    final repo = Repository(
      database: await databaseFactoryMemory.openDatabase('queue'),
    );
    addTearDown(repo.close);
    await repo.queueImport(
      Catalog.tmc,
      List.generate(501, (i) => {'name': 'sample$i'}),
    );
    expect(await repo.pendingCount(), 2);
    await expectLater(
      repo.pushPending((id, item) async => throw Exception('offline')),
      throwsException,
    );
    final sizes = <int>[];
    await repo.pushPending(
      (id, item) async => sizes.add(item['payload']['rows'].length),
    );
    expect(sizes, [500, 1]);
    expect(await repo.pendingCount(), 0);
  });
}
