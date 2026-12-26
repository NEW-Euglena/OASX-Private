import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oasx/modules/home/widgets/task_status_panel.dart';
import 'package:oasx/modules/home/widgets/task_status_row.dart';

void main() {
  final today = DateTime(2026, 12, 31);
  TaskStatusViewData row(
    String time, [
    TaskStatusType type = TaskStatusType.waiting,
  ]) =>
      TaskStatusViewData(rowId: time, name: '测试任务', type: type, timeText: time);

  test('八天分布跨年，运行中与过期待执行计入今天，未知日期不误计', () {
    final days = taskDateCounts([
      row('', TaskStatusType.running),
      row('2026-12-22 10:00:00', TaskStatusType.pending),
      row('2026-12-31 23:59:59'),
      row('2027-01-01 00:00:00'),
      row('2027-01-07 23:59:00'),
      row('2027-01-08 00:00:00'),
      row('待定'),
    ], today);
    expect(days.keys.length, 8);
    expect(days.values, [3, 1, 0, 0, 0, 0, 0, 1]);
    expect(taskScheduleDay(row('待定'), today), isNull);
  });

  testWidgets('点击切换日期，再点取消，窄面板不溢出', (tester) async {
    DateTime? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 298,
            child: StatefulBuilder(
              builder: (context, update) => TaskDateDistribution(
                counts: taskDateCounts([row('2027-01-01 12:00:00')], today),
                selectedDate: picked,
                onSelected: (day) => update(() => picked = day),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('schedule-day-1')));
    await tester.pump();
    expect(picked, DateTime(2027, 1, 1));
    await tester.tap(find.byKey(const ValueKey('schedule-day-1')));
    await tester.pump();
    expect(picked, isNull);
    expect(tester.takeException(), isNull);
  });
}
