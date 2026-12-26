import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oasx/modules/home/models/script_analysis_models.dart';
import 'package:oasx/modules/home/widgets/analysis_click_chart.dart';

void main() {
  testWidgets('旧后端兼容，七个有效日期按时间排序，窄屏和零值可展示', (tester) async {
    expect(ScriptAnalysisDay.fromJson({}, '2026-12-25').randomClickTrend, isEmpty);
    final day = ScriptAnalysisDay.fromJson({
      'random_click_trend': {
        '未知': 123,
        for (int i = 8; i >= 1; --i) '2026-12-0$i': (i == 2 ? 0 : i * 1000),
      },
    }, '2026-12-25');
    expect(day.randomClickTrend.keys.first, '2026-12-02');
    expect(day.randomClickTrend.length, 7);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 268,
      child: RandomClickTrend(counts: day.randomClickTrend),
    ))));
    expect(find.text('12/08'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
    expect(find.text('8000'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
