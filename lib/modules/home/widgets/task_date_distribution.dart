part of 'task_status_panel.dart';

DateTime? taskScheduleDay(TaskStatusViewData task, DateTime today) {
  if (task.type == TaskStatusType.running) return today;
  final parsed = DateTime.tryParse(task.timeText)?.toLocal();
  if (parsed == null) return task.type == TaskStatusType.pending ? today : null;
  final day = DateUtils.dateOnly(parsed);
  return day.isBefore(today) ? today : day;
}

Map<DateTime, int> taskDateCounts(
  Iterable<TaskStatusViewData> rows,
  DateTime today,
) {
  final counts = {
    for (var i = 0; i < 8; i++)
      DateTime(today.year, today.month, today.day + i): 0,
  };
  for (final row in rows) {
    final day = taskScheduleDay(row, today);
    if (day != null && counts.containsKey(day)) counts[day] = counts[day]! + 1;
  }
  return counts;
}

class TaskDateDistribution extends StatelessWidget {
  const TaskDateDistribution({
    super.key,
    required this.counts,
    required this.selectedDate,
    required this.onSelected,
  });
  final Map<DateTime, int> counts;
  final DateTime? selectedDate;
  final ValueChanged<DateTime?> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final peak = counts.values.fold<int>(1, (a, b) => a > b ? a : b);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: SizedBox(
        height: 62,
        child: Row(
          children: [
            for (final (index, pair) in counts.entries.indexed)
              Expanded(
                child: Builder(
                  builder: (context) {
                    final day = pair.key;
                    final active = day == selectedDate;
                    final label = index == 0 ? '今天' : '${day.month}/${day.day}';
                    final full =
                        '${day.month} 月 ${day.day} 日 周${'一二三四五六日'[day.weekday - 1]} · ${pair.value} 项';
                    return Semantics(
                      selected: active,
                      button: true,
                      label: full,
                      child: Tooltip(
                        message: active ? '再次点击显示全部日期' : '$full，点击筛选',
                        child: Material(
                          color: active
                              ? colors.secondaryContainer
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          child: InkWell(
                            key: ValueKey('schedule-day-$index'),
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => onSelected(active ? null : day),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      '${pair.value}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        color: active
                                            ? colors.primary
                                            : colors.onSurface,
                                      ),
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  height: 19,
                                  child: Align(
                                    alignment: Alignment.bottomCenter,
                                    child: FractionallySizedBox(
                                      widthFactor: .56,
                                      child: Container(
                                        height: pair.value == 0
                                            ? 1
                                            : 3 + 16 * pair.value / peak,
                                        decoration: BoxDecoration(
                                          color: pair.value == 0
                                              ? colors.outlineVariant
                                              : active || index == 0
                                              ? colors.primary
                                              : colors.primary.withValues(
                                                  alpha: .46,
                                                ),
                                          borderRadius: BorderRadius.circular(
                                            3,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      label,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
