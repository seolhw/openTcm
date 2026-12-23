import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_tcm/main.dart';
import 'package:open_tcm/search_widgets.dart';
import 'package:open_tcm/catalog.dart';

void main() {
  testWidgets('Android menu, combined filters, keyboard search and back', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    double? checkPosition;
    Future<void> menu(String title) async {
      await tester.tap(find.byTooltip('菜单'));
      await settle();
      final width = tester
          .getSize(find.byType(PopupMenuItem<Section>).first)
          .width;
      final checkX = tester.getCenter(find.byIcon(Icons.check)).dx;
      expect(width, 168);
      expect(checkX, checkPosition ??= checkX);
      await tester.tap(find.text(title).last);
      await settle();
    }

    await tester.pumpWidget(const OpenTcm());
    expect(find.textContaining('同步'), findsNothing);
    expect(find.byIcon(Icons.sync), findsNothing);
    expect(find.text('没有找到相关结果'), findsOneWidget);
    expect(find.byType(FilterPanel), findsNothing);
    await tester.tap(find.text('高级搜索选项'));
    await settle();
    expect(find.text('搜索类型'), findsOneWidget);
    expect(find.text('初始数据库'), findsOneWidget);
    expect(find.text('经方100首'), findsOneWidget);
    await tester.tap(find.text('方剂'));
    await settle();
    expect(find.text('药物组成'), findsNothing);
    expect(find.text('归经'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '麻黄 肺');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await settle();
    expect(find.byType(InputChip), findsNWidgets(2));
    expect(find.byType(FilterPanel), findsNothing);
    await menu('处方库');
    expect(find.text('搜索处方名称…'), findsOneWidget);
    await menu('中药库');
    await tester.binding.handlePopRoute();
    await settle();
    expect(find.byType(InputChip), findsNWidgets(2));
    await menu('中药库');
    expect(find.text('搜索中药名称…'), findsOneWidget);
    await menu('导入助手');
    expect(find.text('选择文件'), findsOneWidget);
    await tester.pageBack();
    await settle();
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('compact menu accommodates large system text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const OpenTcm());
    await tester.tap(find.byTooltip('菜单'));
    await tester.pumpAndSettle();
    final item = find.byType(PopupMenuItem<Section>).first;
    expect(tester.getSize(item).width, greaterThan(168));
    expect(tester.getSize(item).width, lessThanOrEqualTo(304));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('long card title and source wrap with large system font', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(1.6)),
            child: const SizedBox(
              width: 300,
              child: SingleChildScrollView(
                child: RecordCard(
                  (
                    catalog: Catalog.prescription,
                    row: {
                      'name': '较长的方剂名称',
                      'id': 11092,
                      'composition': '测试组成',
                      'source': '2',
                    },
                  ),
                  1,
                  ['方剂'],
                  showType: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('方剂 · 经方100首'), findsOneWidget);
    expect(find.text('组成'), findsOneWidget);
  });
}
