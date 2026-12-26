import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:oasx/modules/home/models/script_statistics_models.dart';
import 'package:oasx/modules/home/widgets/statistics_detail_section.dart';

void main() {
  testWidgets('每轮结果与统计摘要按后端状态展示，兼容旧记录', (t) async {
    final runs = [
      for (final status in [
        'completed',
        'stopped',
        'abnormal',
        'waiting',
        'open',
        'ended',
        null,
      ])
        ScriptTaskRunRecord.fromJson({
          'start_time': '2026-12-25 10:13:14.000',
          'end_time': '2026-12-25 10:14:14.000',
          'duration_seconds': 60,
          if (status != null) 'status': status,
        }),
    ];
    expect(runs.map((r) => r.selectionKey).toSet(), hasLength(runs.length));
    expect(runs.last.status, isEmpty);
    await t.pumpWidget(
      GetMaterialApp(
        locale: const Locale('zh', 'CN'),
        home: Scaffold(
          body: SingleChildScrollView(
            child: ScriptStatisticsDetailSection(taskName: 'Duel', runs: runs),
          ),
        ),
      ),
    );
    for (final label in ['正常完成', '手动停止', '异常终止', '等待协作', '未收到结束记录', '已结束']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.textContaining('异常终止 1 次'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
