import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_tcm/main.dart';

void main() {
  testWidgets('mobile navigation and keyword chips', (tester) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const OpenTcm());
    await tester.tap(find.byTooltip('导入助手'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('选择 CSV'), findsOneWidget);
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('中药'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '麻黄 肺');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(find.byType(InputChip), findsNWidgets(2));
    await tester.tap(find.text('方剂库'));
    await tester.pump();
    expect(find.text('搜索方剂名称'), findsOneWidget);
    await tester.tap(find.text('中药库'));
    await tester.pump();
    expect(find.text('搜索中药名称'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
