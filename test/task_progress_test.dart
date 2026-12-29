import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:oasx/modules/home/controllers/dashboard_controller.dart';
import 'package:oasx/modules/home/models/home_workbench_layout.dart';
import 'package:oasx/modules/home/models/task_progress.dart';
import 'package:oasx/modules/home/widgets/task_progress_panel.dart';
import 'package:oasx/translation/i18n.dart';

TaskProgress sample({int battles = 44}) {
  Map<String, dynamic> period(bool week) {
    final starts = week ? 88 : battles;
    return {
      'start': week ? '2026-12-28' : '2026-12-30',
      'end': '2026-12-30',
      'totals': {'runs': 5, 'battles': starts, 'settled': starts - 2},
      'tasks': <String, dynamic>{
        'Pets': {
          'status': 'completed', 'combat': false, 'last': '2026-12-30 09:22',
          'runs': 1, 'battles': 0, 'settled': 0,
        },
        'BondlingFairyland': {
          'status': 'unexecuted', 'combat': true, 'last': '',
          'runs': 0, 'battles': 0, 'settled': 0,
        },
        'RyouToppa': {
          'status': 'executed', 'combat': true, 'last': '2026-12-30 10:11',
          'runs': 4, 'battles': starts, 'settled': starts - 2,
        },
      },
    };
  }

  return parseTaskProgress({'today': period(false), 'week': period(true)});
}

Widget panel(String script, Future<TaskProgress> Function(String) loader) {
  return GetMaterialApp(
    translations: Messages(),
    locale: const Locale('zh', 'CN'),
    home: Scaffold(
      body: SizedBox(
        width: 296,
        child: TaskProgressPanel(scriptName: script, load: loader),
      ),
    ),
  );
}

void main() {
  tearDown(() => Get.reset());

  test('三栏右侧和窄窗口均可在日志与统计之间访问进度', () {
    for (final mode in HomeWorkbenchLayoutMode.values) {
      final tabs = mode == HomeWorkbenchLayoutMode.threePane
          ? resolveHomeWorkbenchSidebarTabs(mode)
          : resolveHomeWorkbenchTabs(mode);
      final logs = tabs.indexOf(HomeWorkbenchTab.logs);
      expect(tabs[logs + 1], HomeWorkbenchTab.progress);
      expect(tabs[logs + 2], HomeWorkbenchTab.stats);
    }
    expect(isHomeWorkbenchSidebarTab(HomeWorkbenchTab.progress), isTrue);
    expect(resolveHomeWorkbenchTabs(HomeWorkbenchLayoutMode.threePane),
        isNot(contains(HomeWorkbenchTab.progress)));
  });

  testWidgets('窄栏展示三种状态、三个合计和每项计数，切换本周不发请求', (t) async {
    var calls = 0;
    await t.pumpWidget(panel('示例', (_) async {
      calls++;
      return sample();
    }));
    await t.pumpAndSettle();
    for (final label in ['运行次数', '开战场次', '实际结算场次', '已完成', '已执行', '未执行', '寮突破', '契灵之境']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('5'), findsOneWidget);
    expect(find.text('44'), findsNWidgets(2));
    expect(find.text('42'), findsNWidgets(2));
    expect(find.text('—'), findsNWidgets(2));
    expect(find.text('0'), findsNWidgets(3));
    await t.tap(find.text('本周'));
    await t.pumpAndSettle();
    expect(find.text('88'), findsNWidgets(2));
    expect(find.text('86'), findsNWidgets(2));
    expect(find.text('44'), findsNothing);
    expect(calls, 1);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('切换配置后忽略先前的响应，关闭面板后停止刷新', (t) async {
    final lateData = Completer<TaskProgress>();
    final calls = <String>[];
    Future<TaskProgress> load(String name) async {
      calls.add(name);
      if (name == 'A') return lateData.future;
      return sample(battles: 77);
    }

    await t.pumpWidget(panel('A', load));
    await t.pumpWidget(panel('B', load));
    await t.pumpAndSettle();
    lateData.complete(sample());
    await t.pumpAndSettle();
    expect(find.text('77'), findsNWidgets(2));
    expect(find.text('44'), findsNothing);
    await t.pump(const Duration(seconds: 10));
    expect(calls, ['A', 'B', 'B']);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 30));
    expect(calls.length, 3);
  });

  testWidgets('后端不可用时提示重试，不使用上一份数据代替', (t) async {
    var calls = 0;
    await t.pumpWidget(panel('A', (_) async {
      if (calls++ == 0) throw Exception('404');
      return sample();
    }));
    await t.pumpAndSettle();
    expect(find.textContaining('无法读取进度'), findsOneWidget);
    await t.tap(find.byIcon(Icons.refresh_rounded));
    await t.pumpAndSettle();
    expect(find.text('44'), findsNWidgets(2));
    await t.pumpWidget(const SizedBox.shrink());
  });
}
