import 'package:flutter_test/flutter_test.dart';
import 'package:open_tcm/catalog.dart';
import 'package:sembast/sembast_memory.dart';

void main() {
  test(
    'three sources, mixed types, descending id and pagination across tables',
    () async {
      final db = await databaseFactoryMemory.openDatabase('search');
      final repo = Repository(database: db);
      addTearDown(repo.close);
      final herbs = intMapStoreFactory.store('tmc');
      final formulas = intMapStoreFactory.store('prescription');
      await herbs.record(1).put(db, {'name': '麻黄', 'source': '1'});
      for (var i = 1; i <= 25; i++) {
        await formulas.record(i).put(db, {
          'id': i,
          'name': '测试$i',
          'composition': '麻黄',
          'source': i == 25 ? '2' : '1',
        });
      }
      await formulas.record(26).put(db, {'name': '新导入', 'composition': '麻黄'});
      Future<SearchPage> query(int page, Set<String> sources) =>
          repo.searchCatalogs(
            [Catalog.tmc, Catalog.prescription],
            ['麻黄'],
            ['name', 'composition'],
            sources,
            page,
          );
      final first = await query(1, sourceNames.keys.toSet());
      expect(first.total, 27);
      expect(first.hits.first.catalog, Catalog.tmc);
      expect(first.hits[1].row['name'], '新导入');
      final next = await query(2, sourceNames.keys.toSet());
      expect(next.hits.map((item) => item.row['id']), [3, 2, 1]);
      expect((await query(1, {'2'})).hits.single.row['id'], 25);
      expect((await query(1, {'1'})).total, 25);
      await herbs.record(2).put(db, {'name': '麻黄测试', 'source': '3'});
      await formulas.record(27).put(db, {
        'name': '自建方',
        'composition': '麻黄',
        'source': '3',
      });
      expect((await query(1, {'3'})).total, 2);
      expect((await query(1, {'1', '2'})).total, 26);
    },
  );
}
