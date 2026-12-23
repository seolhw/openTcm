import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_tcm/catalog.dart';
import 'package:open_tcm/composition_quiz.dart';
import 'package:open_tcm/study.dart';
import 'package:open_tcm/study_page.dart';
import 'package:sembast/sembast.dart' hide Finder;
import 'package:sembast/sembast_memory.dart' show databaseFactoryMemory;

void main() {
  test('exclude dosage and directions and give exact feedback', () {
    final quiz = CompositionQuiz.make(
      '桂枝6～12g、芍药6～12g、炙甘草3～6g、生姜三片、大枣12枚。水煎服，分三次服。',
      ['茯苓、甘草、桂枝'],
    )!;
    expect(quiz.answers, {'桂枝', '芍药', '炙甘草', '生姜', '大枣'});
    expect(quiz.options.toSet(), {...quiz.answers, '茯苓'});
    quiz.toggle('桂枝');
    quiz.toggle('茯苓');
    expect(quiz.feedback, contains('选对 1/5'));
    expect(quiz.feedback, contains('漏选　芍药'));
    expect(quiz.feedback, contains('多选　茯苓'));
    quiz.toggle('茯苓');
    quiz.selected.addAll(quiz.answers);
    expect(quiz.feedback, contains('全部答对了'));
  });
  test('ambiguous source uses intact single choice answers', () {
    const text = '桂枝、白；10g、芍药';
    final q = CompositionQuiz.make(text, ['茯苓、白术'])!;
    expect(q.fullText, isTrue);
    q.toggle('茯苓、白术');
    expect(q.feedback, contains('有误'));
    q.toggle(text);
    expect(q.selected, {text});
    expect(q.feedback, '回答正确');
  });
  testWidgets('tap a library card, submit and practice without scheduling', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = await databaseFactoryMemory.openDatabase('choice-ui');
    final repo = Repository(database: db);
    addTearDown(repo.close);
    final Hit hit = (
      catalog: Catalog.prescription,
      row: {'name': '样例方', 'composition': '桂枝、芍药', 'id': 1},
    );
    final table = intMapStoreFactory.store('prescription');
    final seed = db.transaction((t) async {
      await table.record(1).put(t, hit.row);
      await table.record(2).put(t, {
        'id': 2,
        'name': '其他方',
        'composition': '茯苓、白术',
      });
    });
    await tester.pumpAndSettle();
    await seed;
    final add = StudyStore(repo).add(hit, {'composition'});
    await tester.pumpAndSettle();
    await add;
    await tester.pumpWidget(MaterialApp(home: StudyPage(repo, library: true)));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('样例方 · 药物组成');
    expect(find.text('桂枝、芍药'), findsNothing);
    await tap('桂枝');
    await tap('白术');
    await tap('提交答案');
    expect(find.textContaining('漏选　芍药'), findsOneWidget);
    expect(find.textContaining('多选　白术'), findsOneWidget);
    await tap('返回记忆库');
    expect(find.textContaining('已学 0 次'), findsOneWidget);
    await tap('今日学习');
    await tap('开始学习');
    await tap('桂枝');
    await tap('芍药');
    await tap('提交答案');
    expect(find.textContaining('全部答对了'), findsOneWidget);
    await tap('记得');
    expect(find.text('当前任务已完成'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
