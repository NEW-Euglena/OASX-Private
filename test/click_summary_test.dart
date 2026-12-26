import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:oasx/modules/home/models/script_analysis_models.dart';
import 'package:oasx/modules/home/widgets/analysis_click_chart.dart';

ScriptAnalysisOperation op(
  String ts,
  String task,
  String name, {
  bool swipe = false,
}) => ScriptAnalysisOperation.fromJson({
  'ts': ts,
  'name': name,
  'task': task,
  'type': swipe ? 'swipe' : 'click',
  'offset_ms': 5000,
});

void main() {
  final ops = [
    op('00:00:00.000', 'Duel', 'SAFE_RANDOM_CLICK'),
    op('03:59:59.999', 'Duel', 'ok'),
    op('04:00:00.000', 'Duel', 'random_click'),
    op('11:12:00.000', 'Orochi', 'random_click', swipe: true),
    op('23:59:59.999', 'Orochi', 'SETTLEMENT_RANDOM_CLICK'),
    op('19:00:00.000', '', '随机点击'),
    op('16:00:00.000', 'Orochi', 'READY'),
  ];

  test('使用日志时钟划分六个时段，仅统计点击，任务间隙单独列出', () {
    final summary = ScriptClickSummary(ops);
    expect(summary.total, 6);
    expect(summary.random, 4);
    expect(summary.periods.map((v) => v.total), [2, 1, 0, 0, 2, 1]);
    expect(summary.periods.map((v) => v.random), [1, 1, 0, 0, 1, 1]);
    expect(summary.ranking.map((v) => v.key), ['Duel', 'Orochi', '']);
    expect(summary.ranking.first.value.total, 3);
    expect(summary.ranking.first.value.random, 2);
  });

  test('单轮筛选后数据同步，滑动不会生成点击排名', () {
    final filtered = ScriptClickSummary(
      ops.where((v) => v.taskName == 'Orochi'),
    );
    expect(filtered.total, 2);
    expect(filtered.ranking.single.key, 'Orochi');
    expect(ScriptClickSummary(ops.where((v) => v.isSwipe)).ranking, isEmpty);
  });

  testWidgets('窄面板可在时段和任务排名间切换，显示随机点击', (t) async {
    await t.pumpWidget(
      GetMaterialApp(
        locale: const Locale('zh', 'CN'),
        home: Scaffold(
          body: SizedBox(
            width: 285,
            child: SingleChildScrollView(
              child: AnalysisClickChart(
                operations: ops,
                labels: const {'Duel': '斗技', 'Orochi': '八岐大蛇'},
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('00–04'), findsOneWidget);
    expect(find.textContaining('随机点击 4'), findsOneWidget);
    await t.tap(find.text('任务排名'));
    await t.pumpAndSettle();
    expect(find.text('斗技'), findsOneWidget);
    expect(find.text('任务间隙'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
