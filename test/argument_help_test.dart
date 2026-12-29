import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:oasx/modules/args/index.dart';
import 'package:oasx/translation/i18n.dart';

const help = '一段超过二十个字符的后端参数说明，直到最后一个字都要能正常阅读。';
const soul = 'switch_group_team_help';

Future<void> showArgs(
  WidgetTester tester,
  List<Map<String, dynamic>> args, {
  String group = 'test',
  bool locked = false,
}) async {
  final controller = Get.put(ArgsController());
  controller.groupsName.value = [group];
  controller.groupsData.value = {
    group: GroupsModel(
      groupName: group,
      members: args.map(ArgumentModel.fromJson).toList(),
    ),
  };
  await tester.pumpWidget(
    GetMaterialApp(
      translations: Messages(),
      locale: const Locale('zh', 'CN'),
      home: Scaffold(
        body: Args(
          scriptName: 'demo',
          taskName: 'Duel',
          groupDraggable: false,
          lockImmediateScheduling: locked,
          setArgumentOverride: (_, __, ___, ____, _____, ______) =>
              fail('查看说明不应修改任务配置'),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Map<String, dynamic> arg(String name, String description) => {
  'name': name,
  'value': '-1,-1',
  'type': 'string',
  'description': description,
};

void main() {
  tearDown(() => Get.reset());

  testWidgets('悬停和长按显示完整说明，未翻译的新字段使用后端标题', (tester) async {
    await showArgs(tester, [
      arg('extra_setting_test', help)..['title'] = '后端新标题',
    ]);
    expect(find.text('后端新标题'), findsOneWidget);
    final tip = find.byTooltip(help);
    expect(tip, findsOneWidget);
    final icon = find.byIcon(Icons.info_outline_rounded);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(tester.getCenter(icon));
    await tester.pump(const Duration(milliseconds: 430));
    await tester.pumpAndSettle();
    expect(
      find.text(help, findRichText: true).evaluate().length,
      greaterThanOrEqualTo(2),
    );
    await mouse.removePointer();
    await tester.pumpAndSettle();
    await tester.longPress(icon);
    await tester.pumpAndSettle();
    expect(
      find.text(help, findRichText: true).evaluate().length,
      greaterThanOrEqualTo(2),
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏两个御魂参数共用一份行内说明，仍各有提示且保留初始值', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await showArgs(tester, [
      arg('switch_group_team', soul),
      arg('other_team', soul),
    ]);
    final msg = soul.tr;
    expect(msg, contains('1–8'));
    expect(msg, contains('1–7'));
    expect(find.byTooltip(msg), findsNWidgets(2));
    expect(find.text(msg), findsOneWidget);
    expect(find.text('-1,-1'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('名仕禁选保留后端说明并补齐示例', (tester) async {
    await showArgs(tester, [arg('ban_name', '留空跳过。')]);
    expect(find.text('名仕禁选核对'), findsOneWidget);
    final hint = tester
        .widgetList<Tooltip>(find.byType(Tooltip))
        .firstWhere((tip) => tip.message?.contains('2,辉夜姬') == true);
    expect(hint.message, startsWith('留空跳过。'));
    expect(hint.message, contains('第五手'));
    expect(hint.message, contains('五手可填'));
  });

  testWidgets('批量编辑的下次运行时间仍受保护', (tester) async {
    await showArgs(
      tester,
      [arg('next_run', help)],
      group: 'scheduler',
      locked: true,
    );
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    expect(find.byTooltip(help), findsOneWidget);
  });
}
