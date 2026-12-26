import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:oasx/modules/args/index.dart';

void main() {
  test('保存途中继续输入时，下一次输入仍留在草稿中', () async {
    final controller = ArgsController();
    final write = Completer<bool>();
    final writes = <dynamic>[];
    await controller.loadGroups(
      config: 'demo',
      task: 'Duel',
      stagingMode: true,
      initialGroups: {
        'duel': [
          {'name': 'ban_name', 'value': '甲', 'type': 'string'},
        ],
      },
      saveArgumentOverride: (config, task, group, field, type, value) {
        writes.add(value);
        return write.future;
      },
    );
    controller.stageArgumentChange('duel', 'ban_name', '乙', 'string');
    final saving = controller.saveDraftChanges();
    controller.stageArgumentChange('duel', 'ban_name', '丙', 'string');
    write.complete(true);
    expect(await saving, isFalse);
    expect(controller.hasDraftChanges, isTrue);
    expect(await controller.saveDraftChanges(), isTrue);
    expect(writes, ['乙', '丙']);
    expect(controller.hasDraftChanges, isFalse);
  });

  testWidgets('多选联动保留非互斥项，撤销恢复原值', (tester) async {
    final c = ArgsController();
    addTearDown(Get.reset);
    await c.loadGroups(
      config: 'demo',
      task: 'demo',
      stagingMode: true,
      initialGroups: {
        'mode_group': [
          {
            'name': 'chosen',
            'type': 'multi_enum',
            'enumEnum': ['战斗', '协助', '收取'],
            'ui_exclusive_groups': [
              ['战斗', '协助'],
            ],
            'value': ['战斗', '收取'],
          },
        ],
      },
    );
    final model = c.findArgument('mode_group', 'chosen')!;
    expect(c.validateArgument(model, ['战斗', '协助']), isNotNull);
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: Args(
            scriptName: 'demo',
            taskName: 'demo',
            argsController: c,
            stagingMode: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MultiEnumDropdown));
    await tester.pumpAndSettle();
    await tester.tap(find.text('协助'));
    await tester.pumpAndSettle();
    expect(model.value, ['协助', '收取']);
    await tester.tapAt(const Offset(1, 1));
    await tester.pumpAndSettle();
    await c.discardDraftChanges();
    await tester.pumpAndSettle();
    expect(model.value, ['战斗', '收取']);
    expect(find.text('战斗, 收取'), findsOneWidget);
  });

  test('接口文案优先并携带互斥规则', () {
    Get.addTranslations({
      'zh_CN': {'mode': 'stale client title', 'old_help': 'stale description'},
    });
    Get.locale = const Locale('zh', 'CN');
    addTearDown(Get.reset);
    final model = ArgumentModel.fromJson({
      'name': 'mode',
      'type': 'multi_enum',
      'value': ['A'],
      'description': 'old_help',
      'ui_text': {
        'zh_CN': {
          'title': 'Backend title',
          'description': 'Backend description',
          'options': {'A': 'Backend option'},
        },
      },
      'ui_exclusive_groups': [
        ['A', 'B'],
      ],
    });
    expect(model.label, 'Backend title');
    expect(model.descriptionText, 'Backend description');
    expect(model.optionLabel('A'), 'Backend option');
    expect(model.exclusiveGroups, [
      ['A', 'B'],
    ]);
  });
  testWidgets('行内说明保留全文，悬浮时也能查看', (tester) async {
    tester.view.physicalSize = const Size(1200, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = Get.put(ArgsController());
    addTearDown(Get.reset);
    controller.groupsName.value = ['presets'];
    controller.groupsData.value = {
      'presets': GroupsModel(
        groupName: 'presets',
        members: [
          ArgumentModel.fromJson({
            'name': 'first_preset',
            'type': 'string',
            'value': '1,2',
          }),
          ArgumentModel.fromJson({
            'name': 'last_preset',
            'type': 'string',
            'value': '3,4',
            'description': 'Preset format',
            'ui_description_below': true,
          }),
          ArgumentModel.fromJson({
            'name': 'enabled',
            'type': 'boolean',
            'value': false,
          }),
          ArgumentModel.fromJson({
            'name': 'mark_type',
            'type': 'enum',
            'enumEnum': ['a', 'b'],
            'value': 'a',
          }),
        ],
      ),
    };
    await tester.pumpWidget(
      const GetMaterialApp(
        home: Scaffold(
          body: Args(scriptName: 'TEST', taskName: 'PresetTask'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final inputs = find.byType(TextFormField);
    final instructions = find.text('Preset format');
    expect(inputs, findsNWidgets(2));
    final labels = find.byWidgetPredicate(
      (w) => w is SelectableText && w.data != 'Preset format',
    );
    final controls = [
      inputs.first,
      inputs.last,
      find.byType(Checkbox),
      find.byType(DropdownButtonFormField<String>),
    ];
    for (var i = 0; i < controls.length; i++) {
      final row = find.ancestor(
        of: controls[i],
        matching: find.byType(ArgumentView),
      );
      expect(find.descendant(of: row, matching: labels.at(i)), findsOneWidget);
    }
    expect(instructions, findsOneWidget);
    expect(find.byTooltip('Preset format'), findsOneWidget);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(tester.getCenter(inputs.last));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(instructions, findsNWidgets(2));
    await mouse.removePointer();
    await tester.pumpAndSettle();
  });
  testWidgets('隐藏开关保留动态布局，后端可关闭合并', (tester) async {
    final controller = Get.put(ArgsController());
    addTearDown(Get.reset);
    final rows = <String, List<Map<String, dynamic>>>{
      'display': [
        {
          'name': 'enabled',
          'ui_hidden': true,
          'type': 'boolean',
          'value': true,
          'ui_layout': {
            'version': 1,
            'sections': [
              {
                'id': 'combined',
                'title': 'API combined section',
                'variants': [
                  {
                    'id': 'first',
                    'label': 'First option',
                    'groups': [
                      {'name': 'first_group'},
                    ],
                  },
                  {
                    'id': 'second',
                    'label': 'Second option',
                    'groups': [
                      {'name': 'second_group'},
                    ],
                  },
                ],
              },
            ],
          },
        },
      ],
      'first_group': [
        {'name': 'first_value', 'type': 'string', 'value': 'first'},
      ],
      'second_group': [
        {'name': 'second_value', 'type': 'string', 'value': 'second'},
      ],
      'future_group': [
        {'name': 'future_value', 'type': 'string', 'value': 'future'},
      ],
    };
    controller.groupsData.value = rows.map(
      (name, fields) => MapEntry(
        name,
        GroupsModel(
          groupName: name,
          members: fields.map(ArgumentModel.fromJson).toList(),
        ),
      ),
    );
    controller.groupsName.value = rows.keys.toList();
    controller.isDraftMode.value = true;
    await tester.pumpWidget(
      const GetMaterialApp(
        home: Scaffold(
          body: Args(
            scriptName: 'TEST',
            taskName: 'ArbitraryTask',
            groupDraggable: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('API combined section'), findsOneWidget);
    expect(find.text('first_value'), findsOneWidget);
    expect(find.text('second_value'), findsNothing);
    expect(find.text('future_group'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('api-combined-category')));
    await tester.pumpAndSettle();
    final option = find.text('Second option').last;
    final align = tester.widget<Align>(
      find.ancestor(of: option, matching: find.byType(Align)).first,
    );
    expect(align.alignment, Alignment.centerRight);
    await tester.tap(option);
    await tester.pumpAndSettle();
    expect(find.text('second_value'), findsOneWidget);
    expect(find.text('first_value'), findsNothing);
    expect(find.byType(Checkbox), findsNothing);
    expect(find.text('display'), findsNothing);
    controller.findArgument('display', 'enabled')!.value = false;
    controller.groupsData.refresh();
    await tester.pumpAndSettle();
    expect(find.text('API combined section'), findsNothing);
    expect(find.text('first_group'), findsOneWidget);
    expect(find.text('second_group'), findsOneWidget);
    expect(controller.findArgument('display', 'enabled')!.value, false);
    expect(
      controller.findArgument('first_group', 'first_value')!.value,
      'first',
    );
    expect(
      controller.findArgument('second_group', 'second_value')!.value,
      'second',
    );
    expect(tester.takeException(), isNull);
  });
}
