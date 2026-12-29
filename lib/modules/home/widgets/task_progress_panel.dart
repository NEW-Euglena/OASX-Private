import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:oasx/api/api_client.dart';
import 'package:oasx/modules/common/widgets/mist_glass.dart';
import 'package:oasx/modules/home/models/task_progress.dart';
import 'package:oasx/translation/i18n_content.dart';

class TaskProgressPanel extends StatefulWidget {
  const TaskProgressPanel({super.key, required this.scriptName, this.load});

  final String scriptName;
  final Future<TaskProgress> Function(String)? load;

  @override
  State<TaskProgressPanel> createState() => _TaskProgressPanelState();
}

class _TaskProgressPanelState extends State<TaskProgressPanel> {
  TaskProgress? _data;
  Timer? _refresh;
  int _request = 0;
  bool _week = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(TaskProgressPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scriptName != widget.scriptName) {
      _data = null;
      _failed = false;
      _load();
    }
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    _refresh?.cancel();
    final request = ++_request;
    final script = widget.scriptName;
    if (script.isEmpty) return;
    try {
      final data = await (widget.load ?? ApiClient().getTaskProgress)(script);
      if (!mounted || request != _request) return;
      setState(() {
        _data = data;
        _failed = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() => _failed = true);
    }
    // 请求结束后再计时，避免慢请求重叠。离开面板即停止刷新。
    _refresh = Timer(const Duration(seconds: 10), _load);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.scriptName.isEmpty) {
      return Center(child: Text(I18n.homeNoScriptSelected.tr));
    }
    final data = _data;
    if (_failed) {
      return Center(
        child: TextButton.icon(
          icon: const Icon(Icons.refresh_rounded),
          label: Text('${I18n.progressError.tr} · ${I18n.retry.tr}'),
          onPressed: _load,
        ),
      );
    }
    if (data == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final period = _week ? data.week : data.today;
    final range = _week ? '${period.start} – ${period.end}' : period.end;
    final theme = Theme.of(context);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(I18n.progressTitle.tr, style: theme.textTheme.titleMedium,
                  maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            for (final week in [false, true])
              Padding(
                padding: const EdgeInsets.only(left: 5),
                child: MistPillChip(
                  label: (week ? I18n.progressWeek : I18n.progressToday).tr,
                  selected: _week == week,
                  compact: true,
                  onTap: () => setState(() => _week = week),
                ),
              ),
          ],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: Text('$range · ${widget.scriptName}', style: theme.textTheme.bodySmall,
              maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: ListView(
            key: ValueKey((widget.scriptName, _week)),
            padding: EdgeInsets.zero,
            children: [
              _summary(theme, period),
              const SizedBox(height: 10),
              _line(theme, null),
              if (period.tasks.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text(I18n.progressEmpty.tr, textAlign: TextAlign.center),
                ),
              for (final row in period.tasks) _line(theme, row),
              const SizedBox(height: 10),
              Text(I18n.progressHint.tr, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ],
    );
  }

  Widget _summary(ThemeData theme, ProgressPeriod period) {
    final size = period.tasks.length;
    final finished = period.tasks.where((t) => t.status == 'completed').length;
    final ran = period.tasks.where((t) => t.status == 'executed').length;
    final totals = period.totals;
    final accent = theme.colorScheme.primary;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final label in [
                '${I18n.progressFinished.tr} $finished / $size',
                '${I18n.progressRan.tr} $ran',
                '${I18n.progressIdle.tr} ${size - ran - finished}',
              ])
                Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(label))),
            ],
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: size == 0 ? 0 : finished / size,
            borderRadius: BorderRadius.circular(6),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final (label, value) in [
                (I18n.homeStatsRunCount.tr, totals.runs),
                (I18n.progressBattles.tr, totals.battles),
                (I18n.progressSettled.tr, totals.settled),
              ])
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      children: [
                        Text('$value', style: theme.textTheme.titleLarge?.copyWith(
                          color: accent, fontWeight: FontWeight.w600,
                        )),
                        Text(label, style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _line(ThemeData theme, TaskProgressRow? row) {
    final colors = theme.colorScheme;
    final (status, color) = switch (row?.status) {
      'completed' => (I18n.progressFinished.tr, theme.brightness == Brightness.dark
          ? Colors.tealAccent.shade100 : Colors.teal.shade800),
      'executed' => (I18n.progressRan.tr, theme.brightness == Brightness.dark
          ? Colors.amber.shade200 : Colors.orange.shade900),
      _ => (I18n.progressIdle.tr, colors.onSurfaceVariant),
    };
    final counts = row == null
        ? [I18n.progressRunsShort.tr, I18n.progressBattlesShort.tr, I18n.progressSettledShort.tr]
        : ['${row.runs}', row.combat ? '${row.battles}' : '—', row.combat ? '${row.settled}' : '—'];
    final name = row?.name.tr ?? I18n.homeTasksTab.tr;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 9),
      decoration: BoxDecoration(
        color: row == null ? colors.surfaceContainerHighest.withValues(alpha: 0.5) : null,
        border: Border(bottom: BorderSide(color: theme.dividerColor.withValues(alpha: 0.18))),
      ),
      child: DefaultTextStyle(
        style: (row == null ? theme.textTheme.labelSmall : theme.textTheme.bodyMedium)!,
        child: Row(
          children: [
            Expanded(
              flex: 9,
              child: Tooltip(
                message: row == null || row.last.isEmpty ? name : '$name · ${row.last}',
                child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
            Expanded(
              flex: 6,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: row == null ? Text(I18n.homeStatusTab.tr) : Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(status, style: theme.textTheme.labelMedium?.copyWith(color: color)),
                  ),
                ),
              ),
            ),
            for (final count in counts)
              Expanded(
                flex: 4,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text(count)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
