import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:oasx/modules/home/models/script_analysis_models.dart';

/// 趋势按实例统计，与单日任务筛选独立。
class RandomClickTrend extends StatelessWidget {
  const RandomClickTrend({super.key, required this.counts});
  final Map<String, int> counts;

  @override
  Widget build(BuildContext context) {
    if (counts.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final peak = counts.values.fold<int>(1, (a, b) => math.max(a, b));
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('随机点击趋势', style: theme.textTheme.titleSmall),
          Text('本实例全部任务 · 最近 ${counts.length} 个有日志的日期',
              style: theme.textTheme.bodySmall),
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (final entry in counts.entries)
              Expanded(
                child: Tooltip(
                  message: '${entry.key} · 随机点击 ${entry.value} 次',
                  child: Column(children: [
                    FittedBox(fit: BoxFit.scaleDown, child: Text('${entry.value}')),
                    const SizedBox(height: 4),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: 16,
                      height: 2 + 62 * entry.value.clamp(0, peak) / peak,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(5),
                        color: entry.value > 0 ? theme.colorScheme.primary
                            : theme.colorScheme.outlineVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    FittedBox(fit: BoxFit.scaleDown, child: Text(
                      entry.key.substring(5).replaceFirst('-', '/'),
                      style: theme.textTheme.bodySmall,
                    )),
                  ]),
                ),
              ),
          ]),
        ]),
      ),
    );
  }
}

/// 与热力图共用日期、任务和单轮筛选。
class AnalysisClickChart extends StatefulWidget {
  const AnalysisClickChart({
    super.key,
    required this.operations,
    required this.labels,
  });
  final List<ScriptAnalysisOperation> operations;
  final Map<String, String> labels;
  @override
  State<AnalysisClickChart> createState() => _AnalysisClickChartState();
}

class _AnalysisClickChartState extends State<AnalysisClickChart> {
  bool _byTask = false;
  bool _expanded = false;
  late ScriptClickSummary summary = ScriptClickSummary(widget.operations);

  @override
  void didUpdateWidget(covariant AnalysisClickChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.operations, oldWidget.operations)) {
      summary = ScriptClickSummary(widget.operations);
    }
  }

  @override
  Widget build(BuildContext context) {
    final english = Get.locale?.languageCode == 'en';
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rows = _byTask
        ? summary.ranking
        : [
            for (int i = 0; i < 6; i++)
              MapEntry(
                '${(4 * i).toString().padLeft(2, "0")}–${(4 * i + 4).toString().padLeft(2, "0")}',
                summary.periods[i],
              ),
          ];
    final peak = rows.fold(1, (max, row) => math.max(max, row.value.total));
    String label(String key) {
      if (!_byTask) return key;
      if (key.isEmpty) return english ? 'Between tasks' : '任务间隙';
      return english ? key : widget.labels[key] ?? key.tr;
    }

    final randomLabel = english ? 'Random clicks' : '随机点击';
    Widget choice(bool task, String title) => ChoiceChip(
      selected: _byTask == task,
      showCheckmark: false,
      label: Text(title),
      visualDensity: VisualDensity.compact,
      onSelected: (_) => setState(() => _byTask = task),
    );
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                choice(false, english ? 'Four-hour bins' : '每四小时'),
                choice(true, english ? 'Task ranking' : '任务排名'),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 14,
              runSpacing: 4,
              children: [
                Text(
                  '${english ? "Total clicks" : "总点击"} ${summary.total}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.primary,
                  ),
                ),
                Tooltip(
                  message: english
                      ? 'Control names marked as random'
                      : '按控件名中的 random 或“随机”标记统计，已计入总点击',
                  child: Text(
                    '$randomLabel ${summary.random}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.tertiary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (summary.total == 0)
              Text(english ? 'No clicks in this selection' : '当前范围没有点击记录')
            else
              for (final row in rows.take(_expanded ? rows.length : 6))
                _bar(context, label(row.key), row.value, peak, randomLabel),
            if (rows.length > 6)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => setState(() => _expanded = !_expanded),
                  child: Text(
                    _expanded
                        ? (english ? 'Collapse' : '收起')
                        : (english
                              ? 'Show all (${rows.length})'
                              : '查看全部 ${rows.length} 项'),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _bar(
    BuildContext context,
    String label,
    ClickCount count,
    int peak,
    String randomLabel,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Tooltip(
      message: '$label · ${count.total} · $randomLabel ${count.random}',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            SizedBox(
              width: _byTask ? 84 : 52,
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    Container(
                      height: 10,
                      color: colors.surfaceContainerHighest,
                    ),
                    FractionallySizedBox(
                      widthFactor: count.total / peak,
                      child: Container(height: 10, color: colors.primary),
                    ),
                    FractionallySizedBox(
                      widthFactor: count.random / peak,
                      child: Container(height: 10, color: colors.tertiary),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text('${count.total}', style: theme.textTheme.labelMedium),
            if (count.random > 0)
              Text(
                '  (${count.random})',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.tertiary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
