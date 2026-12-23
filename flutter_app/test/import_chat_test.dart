import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_tcm/catalog.dart';
import 'package:open_tcm/import_data.dart';
import 'package:open_tcm/import_page.dart';
import 'package:sembast/sembast_memory.dart' show databaseFactoryMemory;

void main() {
  testWidgets(
    'chat revises a mapping before confirmation and retries queued rows',
    (tester) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final requests = <Entry>[];
      final repo = Repository(
        database: await databaseFactoryMemory.openDatabase('conversation'),
        client: MockClient((req) async {
          final body = jsonDecode(utf8.decode(req.bodyBytes)) as Entry;
          requests.add(body);
          if (req.url.path.endsWith('/map')) {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'collection': 'tmc',
                  'mapping': {
                    'name': 0,
                    'taste': requests.length == 1 ? 1 : 3,
                    'meridian': 2,
                  },
                  'supportsUserSource': true,
                  'reply': '请核对中药字段',
                }),
              ),
              200,
            );
          }
          if (requests.length == 3) {
            return http.Response('{"error":"offline"}', 503);
          }
          return http.Response('{"inserted":1,"skipped":0}', 200);
        }),
      );
      addTearDown(repo.close);
      await tester.pumpWidget(
        MaterialApp(
          home: ImportPage(
            repo,
            () async {},
            pick: () async => Attachment.csv(
              'test.csv',
              CsvData(
                ['药名', '旧', '归经', '新'],
                [
                  ['样例', 'A', 'B', 'C'],
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.pumpAndSettle();
        await tester.ensureVisible(f);
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      expect(find.text('导入口令'), findsNothing);
      await tap(find.text('选择文件'));
      expect(requests, isEmpty);
      final send = find.byTooltip('发送给 DeepSeek');
      await tester.enterText(find.byType(TextField), '这是中药');
      await tap(send);
      expect(requests.single.containsKey('previous'), isFalse);
      expect(jsonEncode(requests.single), isNot(contains('样例')));
      expect(find.textContaining('导入到中药库'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '性味用新列');
      await tap(send);
      expect(requests.length, 2);
      expect(requests.last['history'].length, 2);
      expect(requests.last['previous']['mapping']['taste'], 1);
      expect(find.text('确认上传'), findsOneWidget);
      await tap(find.text('确认上传'));
      expect(requests.last['rows'].single['taste'], 'C');
      expect(requests.last['collection'], 'tmc');
      expect(requests.last['rows'].single['userSource'], '用户自建');
      await tap(find.textContaining('继续上传已确认'));
      expect(requests.length, 4);
      expect(requests[2], requests[3]);
      expect(await repo.pendingCount(), 0);
      expect(find.textContaining('上传完成'), findsOneWidget);
    },
  );

  test('TXT accepts UTF-8 and rejects binary or oversized text', () {
    expect(Attachment.decode('A.TXT', utf8.encode('资料')).source, '资料');
    for (final text in ['', 'a\x00b', 'a' * 12001]) {
      expect(
        () => Attachment.decode('a.txt', utf8.encode(text)),
        throwsFormatException,
      );
    }
  });

  testWidgets(
    'paste, clarify missing values, switch to TXT and upload only the new batch',
    (tester) async {
      final calls = <Entry>[];
      final repo = Repository(
        database: await databaseFactoryMemory.openDatabase('paste'),
        client: MockClient((req) async {
          final body = jsonDecode(utf8.decode(req.bodyBytes)) as Entry;
          calls.add(body);
          final response = switch (calls.length) {
            1 || 2 => {
              'collection': 'tmc',
              'supportsUserSource': true,
              'reply': '核对归经',
              'rows': [
                {
                  'name': '甲',
                  'taste': '乙',
                  'meridian': calls.length == 1 ? '' : '丙',
                },
              ],
            },
            3 => {
              'collection': 'prescription',
              'supportsUserSource': true,
              'reply': '核对方剂',
              'rows': [
                for (final n in ['A', 'B'])
                  {
                    'name': n,
                    'composition': 'C',
                    'mainIndication': 'D',
                    if (n == 'A') 'userSource': '讲义甲',
                  },
              ],
            },
            _ => {'inserted': 2, 'skipped': 0},
          };
          return http.Response.bytes(utf8.encode(jsonEncode(response)), 200);
        }),
      );
      addTearDown(repo.close);
      await tester.pumpWidget(
        MaterialApp(
          home: ImportPage(
            repo,
            () async {},
            pick: () async => const Attachment.text('资料.txt', 'A C D 和 B C D'),
          ),
        ),
      );
      Future<void> tap(Finder f) async {
        await tester.pumpAndSettle();
        await tester.ensureVisible(f);
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      final send = find.byTooltip('发送给 DeepSeek');
      await tester.enterText(find.byType(TextField), '甲 性味乙');
      await tap(send);
      expect(calls.single['source'], '甲 性味乙');
      expect(find.textContaining('第 1 条的归经'), findsOneWidget);
      expect(find.text('确认上传'), findsNothing);
      await tester.enterText(find.byType(TextField), '归经丙');
      await tap(send);
      expect(calls.last['source'], '甲 性味乙');
      expect(calls.last['previous']['rows'].single['name'], '甲');
      expect(find.text('确认上传'), findsOneWidget);
      await tap(find.text('新一批'));
      await tap(find.text('选择文件'));
      await tap(send);
      expect(calls.last['history'], isEmpty);
      expect(calls.last['source'], 'A C D 和 B C D');
      expect(find.textContaining('识别到 2 条'), findsOneWidget);
      expect(find.textContaining('有 1 条未提供用户来源'), findsOneWidget);
      await tap(find.text('确认上传'));
      expect(calls.length, 4);
      expect(calls.last['collection'], 'prescription');
      expect(calls.last['rows'].length, 2);
      expect(calls.last['rows'][0]['userSource'], '讲义甲');
      expect(calls.last['rows'][1]['userSource'], '用户自建');
    },
  );
}
