/// 两个周期来自同一次请求，切换时无需再读日志。
typedef TaskProgress = ({ProgressPeriod today, ProgressPeriod week});

TaskProgress parseTaskProgress(Map<String, dynamic> json) => (
  today: ProgressPeriod.fromJson(json['today']),
  week: ProgressPeriod.fromJson(json['week']),
);

class ProgressCounts {
  ProgressCounts.fromJson(Map<String, dynamic> json)
      : runs = json['runs'] as int,
        battles = json['battles'] as int,
        settled = json['settled'] as int;

  final int runs;
  final int battles;
  final int settled;
}

class TaskProgressRow extends ProgressCounts {
  TaskProgressRow(this.name, Map<String, dynamic> json)
      : status = json['status'] as String,
        combat = json['combat'] as bool,
        last = json['last'] as String,
        super.fromJson(json);

  final String name;
  final String status;
  final bool combat;
  final String last;
}

class ProgressPeriod {
  ProgressPeriod.fromJson(Map<String, dynamic> json)
      : start = json['start'] as String,
        end = json['end'] as String,
        totals = ProgressCounts.fromJson(json['totals']),
        tasks = [
          for (final entry in (json['tasks'] as Map<String, dynamic>).entries)
            TaskProgressRow(entry.key, entry.value),
        ] {
    tasks.sort((a, b) => b.last.compareTo(a.last));
  }

  final String start;
  final String end;
  final ProgressCounts totals;
  final List<TaskProgressRow> tasks;
}
