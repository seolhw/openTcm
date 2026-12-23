import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_tcm/catalog.dart';
import 'package:open_tcm/study.dart';
import 'package:open_tcm/study_page.dart';
import 'package:sembast/sembast_io.dart' show databaseFactoryIo;
import 'package:sembast/sembast_memory.dart' show databaseFactoryMemory;
import 'package:sembast/sembast.dart' hide Finder;

Hit herb(int id) => (
  catalog: Catalog.tmc,
  row: {'id': id, 'name': '样例$id', 'taste': '性味内容', 'meridian': '归经内容'},
);

void main() {
  test('classics initialize once from published data and preserve personal progress', () async {
    final dir = await Directory.systemTemp.createTemp('study-defaults');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/local.db';
    final db = await databaseFactoryIo.openDatabase(path);
    final repo = Repository(database: db);
    final store = StudyStore(repo);
    final stage = intMapStoreFactory.store('stage_prescription');
    final meta = stringMapStoreFactory
        .store('sync_meta')
        .record('prescription');
    Entry row(int id) => {
      'id': id,
      'name': '方$id',
      'source': id == 101
          ? '1'
          : id.isEven
          ? '2'
          : 2,
      'composition': '甲、乙',
      'mainIndication': '示例',
      'effect': id == 1 ? '示例' : null,
    };
    await stage.records([for (var i = 1; i <= 101; i++) i]).put(db, [
      for (var i = 1; i <= 101; i++) row(i),
    ]);
    expect(await store.initializeClassics(), isFalse);
    await meta.put(db, {'slot': true});
    await stage.record(100).delete(db);
    expect(await store.initializeClassics(), isFalse);
    await stage.record(100).put(db, row(100));
    final now = DateTime(2026, 12, 23, 8);
    await store.add(
      (catalog: Catalog.prescription, row: row(100)),
      {'composition'},
    );
    final first = (await store.plan(now)).all.single;
    await store.rate(first, Recall.good, now);
    final ready = store.initialized.first;
    expect(await store.initializeClassics(), isTrue);
    await ready.timeout(const Duration(seconds: 3));
    final plan = await store.plan(now);
    expect(plan.all.length, 201);
    expect(plan.all.map((c) => c.id).toSet().length, 100);
    expect(plan.all.any((c) => c.id == 101), isFalse);
    expect(plan.all.first.count, 1);
    expect(plan.queue.map((c) => c.id).toSet().length, 5);
    final deleted = plan.queue.first;
    await store.remove(deleted);
    await repo.close();
    final reopened = Repository(
      database: await databaseFactoryIo.openDatabase(path),
    );
    addTearDown(reopened.close);
    final again = StudyStore(reopened);
    expect(await again.initializeClassics(), isTrue);
    final after = await again.plan(now);
    expect(after.all.length, 200);
    expect(after.all.any((c) => c.key == deleted.key), isFalse);
    expect(after.all.first.count, 1);
  });

  test('daily limit groups fields, persists across restart and prioritizes due reviews', () async {
    final dir = await Directory.systemTemp.createTemp('study');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/study.db';
    var repo = Repository(database: await databaseFactoryIo.openDatabase(path));
    var store = StudyStore(repo);
    final now = DateTime(2026, 12, 23, 9);
    for (var i = 0; i < 6; i++) {
      expect(await store.add(herb(i), {'taste', 'meridian'}), 2);
    }
    var p = await store.plan(now);
    expect(p.queue.length, 10);
    final first = p.queue.first;
    await store.rate(first, Recall.forgot, now);
    await store.rate(first, Recall.easy, now);
    await repo.close();
    repo = Repository(database: await databaseFactoryIo.openDatabase(path));
    addTearDown(repo.close);
    store = StudyStore(repo);
    expect(await store.add(herb(first.id), {first.field}), 0);
    p = await store.plan(now.add(const Duration(minutes: 9)));
    expect(p.done, 1);
    expect(p.queue.length, 9);
    expect(p.due, 0);
    p = await store.plan(now.add(const Duration(minutes: 10)));
    expect(p.queue.first.key, first.key);
    expect(p.due, 1);
    expect(p.queue.first.count, 1);
    for (final card in p.queue) {
      await store.rate(card, Recall.good, now.add(const Duration(minutes: 10)));
    }
    expect(
      (await store.plan(now.add(const Duration(hours: 2)))).queue,
      isEmpty,
    );
    final tomorrow = await store.plan(
      now.add(const Duration(days: 1, hours: 1)),
    );
    expect(tomorrow.due, 10);
    expect(tomorrow.queue.length, 12);
    expect(tomorrow.queue.last.count, 0);
    await store.remove(tomorrow.queue.first);
    expect((await store.plan(now)).all.length, 11);
  });

  test('whole and reverse use only available fields', () {
    final Hit hit = (
      catalog: Catalog.prescription,
      row: {'id': 1, 'name': '例方', 'composition': '组成内容', 'effect': null},
    );
    expect(answerFor(hit, reverse), '例方');
    expect(answerFor(hit, whole), '药物组成\n组成内容');
    expect(answerFor(hit, 'effect'), isNull);
    expect(answerFor(herb(1), reverse), isNull);
  });

  testWidgets('choose whole card, recall before revealing and persist rating', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = await databaseFactoryMemory.openDatabase('study-screen');
    final repo = Repository(database: db);
    addTearDown(repo.close);
    final seed = intMapStoreFactory.store('tmc').record(1).put(db, herb(1).row);
    await tester.pumpAndSettle();
    await seed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => addToStudy(context, repo, herb(1)),
              child: const Text('加入记忆库'),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(String name) async {
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
    }

    await tap('加入记忆库');
    expect(find.text('加入记忆库 · 2 张'), findsOneWidget);
    await tap('整条记忆');
    await tap('加入记忆库 · 1 张');
    await tap('去学习');
    await tap('开始学习');
    expect(find.textContaining('性味内容'), findsNothing);
    await tap('显示答案');
    expect(find.textContaining('性味内容'), findsOneWidget);
    await tap('记得');
    expect(find.text('当前任务已完成'), findsOneWidget);
    expect(find.textContaining('已完成 1'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
