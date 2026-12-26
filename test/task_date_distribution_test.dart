import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oasx/modules/common/models/config_drag_payload.dart';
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

  test('改期仅作用于原实例原排期，跨年保留时分秒，拒绝运行中、旧数据和非总览拖拽', () {
    final entry = row('2026-12-31 13:56:29');
    final payload = ConfigDragPayload.task(
      sourceConfigName: '甲', taskName: entry.name, scheduleRowId: entry.rowId,
    );
    final next = DateTime(2027, 1, 2);
    expect(proposedScheduleTime(payload, '甲', [entry], next), DateTime(2027, 1, 2, 13, 56, 29));
    expect(proposedScheduleTime(payload, '乙', [entry], next), isNull);
    expect(proposedScheduleTime(payload, '甲', [entry], today), isNull);
    expect(proposedScheduleTime(payload, '甲', [row('2026-12-31 13:57:00')], next), isNull);
    expect(proposedScheduleTime(payload, '甲', [entry, row('', TaskStatusType.running)], next), isNull);
    expect(proposedScheduleTime(ConfigDragPayload.task(sourceConfigName: '甲',
        taskName: entry.name), '甲', [entry], next), isNull);
  });

  testWidgets('拖到日期格请求改期，点击筛选独立', (tester) async {
    final task = row('2026-12-31 13:56:29');
    DateTime? drop;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Column(children: [
      TaskDateDistribution(
        counts: taskDateCounts([task], today),
        selectedDate: null,
        onSelected: (_) => fail('拖拽不应切换筛选'),
        canDrop: (payload, day) => proposedScheduleTime(payload, '甲', [task], day) != null,
        onDrop: (_, day) => drop = day,
      ),
      Draggable<ConfigDragPayload>(
        data: ConfigDragPayload.task(sourceConfigName: '甲', taskName: task.name,
            scheduleRowId: task.rowId),
        feedback: const Icon(Icons.schedule),
        child: const Text('移动'),
      ),
    ]))));
    final start = tester.getCenter(find.text('移动'));
    final end = tester.getCenter(find.byKey(const ValueKey('schedule-day-3')));
    await tester.dragFrom(start, end - start);
    await tester.pumpAndSettle();
    expect(drop, DateTime(2027, 1, 3));
  });

  testWidgets('任务详情在窄面板内可重试、编辑和退出', (tester) async {
    var requests = 0;
    var edits = 0;
    var closes = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 246,
      child: TaskScheduleDetail(
        script: '甲', task: row('2026-12-31 11:22:33'),
        load: () async => ++requests == 1 ? {} : {'scheduler': [
          {'name': 'success_interval', 'value': '00:15:00'},
          {'name': 'priority', 'value': 42},
        ]},
        close: () => closes++, edit: () => edits++,
      ),
    ))));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    expect(find.text('00:15:00'), findsOneWidget);
    expect(find.text('42'), findsOneWidget);
    expect(find.text('2026-12-31 11:22:33'), findsOneWidget);
    await tester.tap(find.text('编辑任务参数'));
    await tester.tap(find.byIcon(Icons.close));
    expect([requests, edits, closes], [2, 1, 1]);
    expect(tester.takeException(), isNull);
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
