import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:open_tcm/catalog.dart';
import 'package:open_tcm/import_page.dart';
import 'package:sembast/sembast_memory.dart' hide Finder;

void main() {
  testWidgets(
    'local deletion lookup, cancel, login and delete only selected ID',
    (tester) async {
      final db = await databaseFactoryMemory.openDatabase('delete');
      final requests = <http.Request>[];
      final repo = Repository(
        database: db,
        client: MockClient((req) async {
          requests.add(req);
          if (req.url.path == '/api/users/login') {
            return http.Response('{"token":"demo"}', 200);
          }
          return http.Response(
            '{"collection":"tmc","id":2,"deleted":true}',
            200,
          );
        }),
      );
      addTearDown(repo.close);
      final seed = db.transaction((txn) async {
        for (final i in [1, 2]) {
          await intMapStoreFactory.store('tmc').record(i).put(txn, {
            'id': i,
            'name': '测试药',
            'source': i == 1 ? '1' : '3',
            'userSource': '内部资料',
            'taste': '示例',
            'updatedAt': '2026-01-01T00:00:00Z',
          });
        }
      });
      await tester.pumpAndSettle();
      await seed;
      await tester.pumpWidget(MaterialApp(home: ImportPage(repo, () async {})));
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tester.enterText(find.byType(TextField), '删除 测试药');
      await tester.pumpAndSettle();
      await tap(find.byTooltip('查找自建资料'));
      expect(find.textContaining('测试药 #1'), findsNothing);
      final item = find.textContaining('测试药 #2');
      await tap(item);
      await tap(find.text('取消'));
      expect(requests, isEmpty);
      await tap(item);
      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.first, 'demo@example.com');
      await tester.enterText(fields.last, 'example-only');
      await tester.pumpAndSettle();
      await tap(find.text('确认删除'));
      expect(requests.map((r) => r.url.path), [
        '/api/users/login',
        '/sync/delete',
      ]);
      expect(requests.last.headers['Authorization'], 'JWT demo');
      expect(jsonDecode(utf8.decode(requests.last.bodyBytes))['id'], 2);
      expect(find.textContaining('已从共享数据库删除'), findsOneWidget);
    },
  );
}
