import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:oasx/api/api_client.dart';
import 'package:oasx/config/theme.dart';
import 'package:oasx/modules/args/index.dart' show ArgsController;
import 'package:oasx/modules/common/models/config_drag_payload.dart';
import 'package:oasx/utils/time_utils.dart';
import 'package:oasx/modules/home/controllers/dashboard_controller.dart';
import 'package:oasx/modules/home/models/config_model.dart';
import 'package:oasx/modules/home/widgets/task_status_row.dart';
import 'package:oasx/translation/i18n_content.dart';

part 'task_date_distribution.dart';
part 'task_schedule_detail.dart';

/// Renders the overview task list for the active config workbench.
class TaskStatusPanel extends StatefulWidget {
  const TaskStatusPanel({
    super.key,
    required this.controller,
    required this.scriptModel,
    required this.canQuickScheduleTask,
    required this.onSetNextRun,
    required this.onQuickRun,
    required this.onQuickWait,
    required this.onEditTask,
  });

  final HomeDashboardController controller;
  final ScriptModel scriptModel;
  final bool Function(String taskName) canQuickScheduleTask;
  final Future<void> Function(String taskName, String nextRun) onSetNextRun;
  final Future<void> Function(String taskName) onQuickRun;
  final Future<void> Function(String taskName) onQuickWait;
  final Future<void> Function(String taskName) onEditTask;

  @override
  State<TaskStatusPanel> createState() => _TaskStatusPanelState();
}

class _TaskStatusPanelState extends State<TaskStatusPanel> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final Set<String> _hiddenTaskIds = <String>{};
  String _searchQuery = '';
  DateTime? _selectedDate;
  String? _inspected;
  bool _moving = false;
  Timer? _midnight;

  @override
  void initState() {
    super.initState();
    _watchDate();
  }

  void _watchDate() {
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(tomorrow.difference(now), () {
      if (!mounted) return;
      setState(() => _selectedDate = null);
      _watchDate();
    });
  }

  @override
  void didUpdateWidget(covariant TaskStatusPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scriptModel.name == widget.scriptModel.name) {
      return;
    }
    _inspected = null;
    _clearSearchState();
    _scrollTaskListToTop();
  }

  @override
  void dispose() {
    _midnight?.cancel();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final dragPayload = widget.controller.activeDragPayload.value;
      final quickScheduleLocked = widget.controller.isBulkQuickScheduling || _moving;
      final rawTasks = _collectTasks(widget.scriptModel);
      _pruneHiddenTaskIds(rawTasks);
      final today = DateUtils.dateOnly(DateTime.now());
      final matching = rawTasks
          .where((task) => !_hiddenTaskIds.contains(task.rowId))
          .where(_matchesTaskQuery)
          .toList();
      final visibleTasks = matching
          .where((task) => _selectedDate == null || taskScheduleDay(task, today) == _selectedDate)
          .toList();
      return Column(
        children: [
          _OverviewMetricCard(controller: widget.controller),
          const SizedBox(height: 10),
          _buildSearchField(),
          TaskDateDistribution(
            counts: taskDateCounts(matching, today),
            selectedDate: _selectedDate,
            canDrop: (payload, day) => _proposedTime(payload, day) != null,
            onDrop: (payload, day) => unawaited(_moveTask(payload, day)),
            onSelected: (day) {
              setState(() => _selectedDate = day);
              _scrollTaskListToTop();
            },
          ),
          Expanded(
            child: _withDetails(visibleTasks, visibleTasks.isEmpty
                ? Center(child: Text(_emptyMessage))
                : ListView.separated(
                    key: const PageStorageKey<String>('home-task-status-list'),
                    controller: _scrollController,
                    padding: EdgeInsets.zero,
                    itemCount: visibleTasks.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final task = visibleTasks[index];
                      return Obx(() => TaskStatusRow(
                        key: ValueKey(task.rowId),
                        controller: widget.controller,
                        sourceScriptName: widget.scriptModel.name,
                        task: task,
                        canQuickSchedule: widget.canQuickScheduleTask(
                          task.name,
                        ),
                        quickScheduleLocked: quickScheduleLocked,
                        onSetNextRun: widget.onSetNextRun,
                        onQuickRun: widget.onQuickRun,
                        onQuickWait: widget.onQuickWait,
                        onEditTask: widget.onEditTask,
                        onDisableTask: _disableTask,
                        onDismissed: _markTaskHidden,
                        onInspect: () => setState(() {
                          _inspected = _inspected == task.name ? null : task.name;
                        }),
                        dragEnabled: widget.controller.canUseDesktopDragCopy ||
                            (task.type != TaskStatusType.running &&
                                DateTime.tryParse(task.timeText) != null),
                        swipeEnabled: !_isSwipeDisabled(task),
                        activeDragPayload: dragPayload,
                      ));
                    },
                  )),
          ),
        ],
      );
    });
  }

  Widget _withDetails(List<TaskStatusViewData> rows, Widget list) {
    final row = rows.where((r) => r.name == _inspected).firstOrNull;
    if (row == null) return list;
    final script = widget.scriptModel.name;
    final detail = TaskScheduleDetail(
      key: ValueKey((script, row.name, row.timeText)),
      task: row,
      script: script,
      load: () => ApiClient().getScriptTask(script, row.name),
      close: () => setState(() => _inspected = null),
      edit: () => widget.onEditTask(row.name),
    );
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < 670) return detail;
      return Row(children: [
        Expanded(child: list),
        const VerticalDivider(width: 18),
        SizedBox(width: 246, child: detail),
      ]);
    });
  }

  DateTime? _proposedTime(ConfigDragPayload payload, DateTime day) {
    final script = widget.scriptModel.name;
    if (_moving || widget.controller.isBulkQuickScheduling ||
        widget.controller.activeScriptName.value != script ||
        !widget.canQuickScheduleTask(payload.taskName) ||
        _hiddenTaskIds.contains(payload.scheduleRowId) ||
        day.isBefore(DateUtils.dateOnly(DateTime.now()))) {
      return null;
    }
    return proposedScheduleTime(payload, script, _collectTasks(widget.scriptModel), day);
  }

  Future<void> _moveTask(ConfigDragPayload payload, DateTime day) async {
    final proposed = _proposedTime(payload, day);
    if (proposed == null) return;
    final script = payload.sourceConfigName;
    final name = payload.taskName;
    final time = formatDateTime(proposed);
    final past = !proposed.isAfter(DateTime.now());
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('调整「${name.tr}」日期'),
        content: Text('仅修改实例「$script」的下次运行时间。\n$time'
            '${past ? "\n该时间已到，脚本运行时可能立即执行。" : ""}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('确认改期')),
        ],
      ),
    );
    if (!mounted || confirm != true) return;
    if (_proposedTime(payload, day) != proposed ||
        (!past && !proposed.isAfter(DateTime.now()))) {
      _notify('任务状态或时间已变化，请重新拖动');
      return;
    }
    setState(() => _moving = true);
    try {
      final ok = await Get.find<ArgsController>().updateScriptTaskNextRun(script, name, time);
      if (!mounted) return;
      if (ok && widget.scriptModel.name == script && _selectedDate != null) {
        setState(() => _selectedDate = day);
      }
      _notify(ok ? '$script · ${name.tr} 已改到 $time' : '改期失败，请检查连接');
    } catch (_) {
      if (mounted) _notify('无法确认改期结果，请刷新任务列表核对');
    } finally {
      if (mounted) setState(() => _moving = false);
    }
  }

  void _notify(String message) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(message)));
  }

  /// Builds the local overview search field above the task list.
  Widget _buildSearchField() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      height: 31,
      child: TextField(
      controller: _searchController,
      style: const TextStyle(fontSize: 12),
      decoration: InputDecoration(
        isDense: true,
        prefixIcon: Icon(
          Icons.search_rounded,
          size: 17,
          color: isDark ? const Color(0xFF8A93AB) : const Color(0xFF9AA3B8),
        ),
        prefixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: 31),
        hintText: I18n.taskSearchHint.tr,
        hintStyle: TextStyle(
          fontSize: 11.5,
          color: isDark ? const Color(0xFF8A93AB) : const Color(0xFF9AA3B8),
        ),
        filled: true,
        fillColor: isDark ? const Color(0x14FFFFFF) : const Color(0xB3FFFFFF),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 0,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(
            color: isDark ? const Color(0x1FFFFFFF) : const Color(0x171E283A),
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(
            color: isDark ? const Color(0x1FFFFFFF) : const Color(0x171E283A),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: MistPalette.accent),
        ),
      ),
      onChanged: (value) => setState(() {
        _searchQuery = value.trim().toLowerCase();
      }),
      ),
    );
  }

  /// Returns the placeholder message for the current filtered view.
  String get _emptyMessage {
    return _searchQuery.isEmpty ? I18n.homeNoTask.tr : I18n.taskNotFound.tr;
  }

  /// Collects the current overview task snapshot from the active script model.
  List<TaskStatusViewData> _collectTasks(ScriptModel model) {
    final tasks = <TaskStatusViewData>[];
    final runningName = model.runningTask.value.taskName.value.trim();
    if (runningName.isNotEmpty) {
      tasks.add(
        TaskStatusViewData(
          rowId: 'running::$runningName',
          name: runningName,
          type: TaskStatusType.running,
        ),
      );
    }
    for (final entry in model.pendingTaskList.indexed) {
      final name = entry.$2.taskName.value.trim();
      if (name.isEmpty) {
        continue;
      }
      final timeText = entry.$2.nextRun.value.trim();
      tasks.add(
        TaskStatusViewData(
          rowId: 'pending::${entry.$1}::$name::$timeText',
          name: name,
          type: TaskStatusType.pending,
          timeText: timeText,
        ),
      );
    }
    for (final entry in model.waitingTaskList.indexed) {
      final name = entry.$2.taskName.value.trim();
      if (name.isEmpty) {
        continue;
      }
      final timeText = entry.$2.nextRun.value.trim();
      tasks.add(
        TaskStatusViewData(
          rowId: 'waiting::${entry.$1}::$name::$timeText',
          name: name,
          type: TaskStatusType.waiting,
          timeText: timeText,
        ),
      );
    }
    return tasks;
  }

  /// Returns whether one overview task matches the local search query.
  bool _matchesTaskQuery(TaskStatusViewData task) {
    if (_searchQuery.isEmpty) {
      return true;
    }
    final localized = task.name.tr.toLowerCase();
    final original = task.name.toLowerCase();
    return localized.contains(_searchQuery) || original.contains(_searchQuery);
  }

  /// Requests disabling one overview task across the current linker scope.
  Future<bool> _disableTask(String taskName) {
    return widget.controller.toggleTaskEnabled(
      scriptName: widget.scriptModel.name,
      taskName: taskName,
      enable: false,
    );
  }

  /// Returns whether the overview row must reject left-swipe interaction.
  bool _isSwipeDisabled(TaskStatusViewData task) {
    return widget.scriptModel.state.value == ScriptState.running &&
        task.type == TaskStatusType.running;
  }

  /// Records one task that already finished its left-slide removal animation.
  void _markTaskHidden(String rowId) {
    setState(() {
      _hiddenTaskIds.add(rowId);
    });
  }

  /// Clears local search and hidden-row state when the active config changes.
  void _clearSearchState() {
    _selectedDate = null;
    _hiddenTaskIds.clear();
    _searchController.clear();
    _searchQuery = '';
  }

  void _scrollTaskListToTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) {
        return;
      }
      _scrollController.jumpTo(0);
    });
  }

  /// Releases optimistic hidden rows once the backend snapshot no longer emits them.
  void _pruneHiddenTaskIds(List<TaskStatusViewData> tasks) {
    final activeIds = tasks.map((task) => task.rowId).toSet();
    final staleIds = _hiddenTaskIds
        .where((rowId) => !activeIds.contains(rowId))
        .toList();
    if (staleIds.isEmpty) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || staleIds.isEmpty) {
        return;
      }
      setState(() {
        _hiddenTaskIds.removeAll(staleIds);
      });
    });
  }
}


/// 「晨雾玻璃」总览指标条：总开关 / 运行中任务 / 控制脚本 / 下次调度。
class _OverviewMetricCard extends StatelessWidget {
  const _OverviewMetricCard({required this.controller});

  final HomeDashboardController controller;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            MistPalette.accent.withValues(alpha: 0.08),
            const Color(0xFF7C5BFA).withValues(alpha: 0.05),
          ],
        ),
        color: isDark ? const Color(0x0AFFFFFF) : const Color(0x99FFFFFF),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: isDark ? const Color(0x1FFFFFFF) : const Color(0x171E283A),
        ),
      ),
      child: Obx(() {
        final script = controller.activeScriptModel;
        var runningCount = 0;
        var enabledTotal = 0;
        var nextSchedule = '';
        if (script != null) {
          if (script.runningTask.value.taskName.value.trim().isNotEmpty) {
            runningCount += 1;
          }
          enabledTotal =
              script.pendingTaskList.length +
              script.waitingTaskList.length +
              runningCount;
          final times = <String>[
            for (final task in script.pendingTaskList)
              if (task.nextRun.value.trim().isNotEmpty) task.nextRun.value,
            for (final task in script.waitingTaskList)
              if (task.nextRun.value.trim().isNotEmpty) task.nextRun.value,
          ]..sort();
          if (times.isNotEmpty) {
            nextSchedule = times.first;
          }
        }
        return LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: constraints.maxWidth,
            ),
            child: IntrinsicWidth(
            child: Row(
              children: [
                _masterSwitch(context),
                const SizedBox(width: 16),
                _verticalDivider(isDark),
                const SizedBox(width: 16),
                _metric(
                  context,
                  I18n.mistMetricRunningTasks.tr,
                  '$runningCount',
                  suffix: ' / $enabledTotal ${I18n.mistMetricEnabled.tr}',
                ),
                const SizedBox(width: 16),
                _verticalDivider(isDark),
                const SizedBox(width: 16),
                _metric(
                  context,
                  I18n.mistMetricControlScripts.tr,
                  '${controller.validControlScriptCount}',
                  suffix: ' ${I18n.mistMetricCountUnit.tr}',
                ),
                const Spacer(),
                _metric(
                  context,
                  I18n.mistMetricNextSchedule.tr,
                  nextSchedule.isEmpty ? '—' : nextSchedule,
                  accent: true,
                ),
              ],
            ),
            ),
          ),
          ),
        );
      }),
    );
  }

  Widget _masterSwitch(BuildContext context) {
    return Obx(() {
      final isDark = Theme.of(context).brightness == Brightness.dark;
      final on = controller.isAllControlScriptsRunning();
      final enabled = !controller.isBatchSwitching.value;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _metricLabel(context, I18n.mistMetricMaster.tr),
          const SizedBox(height: 2),
          GestureDetector(
            onTap: enabled
                ? () => controller.toggleAllControlScripts(!on)
                : null,
            child: Container(
              width: 40,
              height: 22,
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                gradient: on ? MistPalette.runGradient : null,
                color: on
                    ? null
                    : (isDark
                        ? const Color(0x1FFFFFFF)
                        : const Color(0x14232A3B)),
                borderRadius: BorderRadius.circular(999),
                boxShadow: on
                    ? [
                        BoxShadow(
                          color: MistPalette.runGreen.withValues(alpha: 0.4),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : null,
              ),
              child: Align(
                alignment: on ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: 17,
                  height: 17,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    });
  }

  Widget _metric(
    BuildContext context,
    String label,
    String value, {
    String suffix = '',
    bool accent = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _metricLabel(context, label),
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 14,
                fontFamily: 'Cascadia Code',
                fontWeight: FontWeight.w600,
                color: accent
                    ? MistPalette.accent
                    : (isDark
                        ? const Color(0xFFE8ECF7)
                        : const Color(0xFF232A3B)),
              ),
            ),
            if (suffix.isNotEmpty)
              Text(
                suffix,
                style: TextStyle(
                  fontSize: 10.5,
                  color: isDark
                      ? const Color(0xFF8A93AB)
                      : const Color(0xFF9AA3B8),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _metricLabel(BuildContext context, String label) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.14,
          color: isDark ? const Color(0xFF8A93AB) : const Color(0xFF9AA3B8),
        ),
      ),
    );
  }

  Widget _verticalDivider(bool isDark) {
    return Container(
      width: 1,
      height: 30,
      color: isDark ? const Color(0x1FFFFFFF) : const Color(0x171E283A),
    );
  }
}
