part of 'task_status_panel.dart';

/// 详情只读取选中任务的调度信息，不加载到参数编辑器的草稿中。
class TaskScheduleDetail extends StatefulWidget {
  const TaskScheduleDetail({
    super.key,
    required this.task,
    required this.script,
    required this.load,
    required this.close,
    required this.edit,
  });

  final TaskStatusViewData task;
  final String script;
  final Future<Map<String, dynamic>> Function() load;
  final VoidCallback close;
  final VoidCallback edit;

  @override
  State<TaskScheduleDetail> createState() => _TaskScheduleDetailState();
}

class _TaskScheduleDetailState extends State<TaskScheduleDetail> {
  late Future<Map<String, dynamic>> _request = widget.load();

  @override
  Widget build(BuildContext context) {
    final row = widget.task;
    final state = switch (row.type) {
      TaskStatusType.running => '运行中',
      TaskStatusType.pending => '待执行',
      TaskStatusType.waiting => '等待中',
    };
    return ListView(
      primary: false,
      padding: const EdgeInsets.all(8),
      children: [
        Row(children: [
          Expanded(child: Text(row.name.tr, style: Theme.of(context).textTheme.titleMedium)),
          IconButton(
            tooltip: '返回任务列表',
            onPressed: widget.close,
            icon: const Icon(Icons.close),
          ),
        ]),
        Text('${widget.script} · $state'),
        const Divider(),
        FutureBuilder<Map<String, dynamic>>(
          future: _request,
          builder: (context, snapshot) {
            final items = snapshot.data?['scheduler'];
            final fields = {
              if (items is List)
                for (final f in items.whereType<Map>()) f['name']: f['value'],
            };
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('下次运行'),
              Text(row.timeText.isNotEmpty ? row.timeText :
                  (fields['next_run']?.toString() ?? '—')),
              if (snapshot.connectionState != ConnectionState.done)
                const LinearProgressIndicator()
              else if (snapshot.hasError || fields.isEmpty)
                TextButton.icon(
                  onPressed: () {
                    final next = widget.load();
                    setState(() {
                      _request = next;
                    });
                  },
                  icon: const Icon(Icons.refresh),
                  label: const Text('调度信息不可用，重试'),
                )
              else
                for (final field in const {
                  'success_interval': '成功间隔',
                  'priority': '优先级',
                }.entries) ...[
                  const SizedBox(height: 12),
                  Text(field.value),
                  Text(fields[field.key]?.toString() ?? '—'),
                ],
            ]);
          },
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: widget.edit,
          icon: const Icon(Icons.edit_outlined, size: 16),
          label: const Text('编辑任务参数'),
        ),
      ],
    );
  }
}
