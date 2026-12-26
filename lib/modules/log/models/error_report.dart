import 'dart:convert';

import 'package:oasx/modules/home/models/script_analysis_models.dart';
import 'package:oasx/modules/log/log_browser_models.dart';

import 'log_task_context.dart';

/// 按 MARA 的 control.py 日志格式读取操作，同时兼容旧版英文日志。
final _action = RegExp(
  r'^(?:\d{4}-\d\d-\d\d\s+)?(\d\d:\d\d:\d\d(?:[.,]\d+)?)?\s*'
  r'(?:\|\s*(?:[^\s|]+[/\\])?control\.py:\d+\s*\|\s*\w+\s*\|\s*)?'
  r'(?:\[[\d.]+s\]\s*)?(点击|Click|滑动|Swipe)\s*\(\s*(\d{1,6})\s*,\s*(\d{1,6})\s*\)'
  r'(?:\s*(?:->|→)\s*\(\s*(\d{1,6})\s*,\s*(\d{1,6})\s*\))?(?:\s*@\s*(\S+))?',
);

String formatErrorAction(ScriptAnalysisOperation op) {
  final name = op.name.isEmpty ? '' : ' @ ${op.name}';
  final start = '(${op.x1}, ${op.y1})';
  return op.isSwipe
      ? '滑动 $start → (${op.x2}, ${op.y2})$name'
      : '点击 $start$name';
}

class ErrorLogSummary {
  const ErrorLogSummary(this._task, this.type, {this.actions = const []});
  final String _task;
  final String type;
  final List<ScriptAnalysisOperation> actions;

  String get task => canonicalLogTask(_task);
  String get taskTitle => logTaskLabel(task);
  String get typeTitle =>
      const {
        'GameTooManyClickError': '点击次数过多',
        'GameStuckError': '游戏卡住',
        'RemoteError': '远程调用失败',
        'MemoryError': '内存不足',
        'RuntimeException': '运行时异常',
        'GameNotRunningError': '游戏未运行',
        'RequestHumanTakeover': '需要人工接管',
        'TimeoutError': '操作超时',
      }[type] ??
      type;

  int get swipeCount => actions.where((op) => op.isSwipe).length;
  int get clickCount => actions.length - swipeCount;

  static final _exception = RegExp(
    r'^(?:[\w.]+\.)?([A-Za-z_]\w*(?:Error|Exception)|KeyboardInterrupt|SystemExit|RequestHumanTakeover)(?:[:：]|$)',
  );
  static final _level = RegExp(r'\|\s*(?:ERROR|CRITICAL|错误|严重)\s*\|\s*(.+)');

  factory ErrorLogSummary.parse(
    String text, {
    bool truncated = false,
    bool hasTail = false,
    bool includeActions = true,
  }) => ErrorLogSummary.fromLines(
    const LineSplitter().convert(text),
    truncated: truncated,
    hasTail: hasTail,
    includeActions: includeActions,
  );

  factory ErrorLogSummary.fromLines(
    List<String> lines, {
    bool truncated = false,
    bool hasTail = false,
    bool includeActions = true,
  }) {
    final context = LogTaskContext();
    final actions = <ScriptAnalysisOperation>[];
    String? errorTask;
    String? type;
    String? lastError;
    for (final line in lines) {
      context.consume(line);
      final message = _level.firstMatch(line)?.group(1)?.trim();
      final exception = _exception.firstMatch(message ?? line.trim());
      if (exception != null) {
        type = exception.group(1)!;
        errorTask = context.task;
      } else if (message != null && type == null) {
        lastError = message;
        errorTask = context.task;
      }
      if (!includeActions) continue;
      final match = _action.firstMatch(line);
      if (match == null) continue;
      final swipe = match[2] == '滑动' || match[2] == 'Swipe';
      if (swipe && match[5] == null) continue;
      actions.add(
        ScriptAnalysisOperation(
          timeText: match[1] ?? '',
          offsetMs: 0,
          isSwipe: swipe,
          x1: int.parse(match[3]!),
          y1: int.parse(match[4]!),
          x2: int.tryParse(match[5] ?? ''),
          y2: int.tryParse(match[6] ?? ''),
          name: match[7] ?? '',
          taskName: context.task ?? '',
          runIndex: 0,
        ),
      );
    }
    final incomplete = truncated && !hasTail;
    final reason = type ?? lastError ?? '未知错误';
    return ErrorLogSummary(
      incomplete ? '日志已截断，任务未确认' : errorTask ?? context.task ?? '未知任务',
      incomplete ? '仅有开头：$reason' : reason,
      actions: actions,
    );
  }
}

class ErrorTaskSettings {
  const ErrorTaskSettings(this.values, {this.schema = const {}});
  final Map<String, dynamic> values;
  final Map<String, dynamic> schema;
}

Future<ErrorTaskSettings> loadErrorTaskSettings(
  ScriptErrorLogDetail detail, {
  required ErrorLogSummary summary,
  required Future<ErrorTaskSettings> Function(String config, String task) load,
}) async {
  final config = detail.scriptName?.trim() ?? '';
  if (config.isEmpty ||
      detail.log.truncated ||
      !RegExp(r'^[A-Za-z][A-Za-z0-9_]*$').hasMatch(summary.task)) {
    return const ErrorTaskSettings({});
  }
  try {
    return await load(config, summary.task);
  } catch (_) {
    // 配置或任务已删除时仍可导出截图和日志。
    return const ErrorTaskSettings({});
  }
}

String buildErrorMarkdown(
  ScriptErrorLogDetail detail,
  List<ScriptErrorImageBytes> images, {
  ErrorLogSummary? parsed,
  bool includeTaskSettings = false,
  ErrorTaskSettings taskSettings = const ErrorTaskSettings({}),
  String Function(String)? translate,
}) {
  final summary =
      parsed ??
      ErrorLogSummary.parse(
        detail.log.content,
        truncated: detail.log.truncated,
        hasTail: detail.log.hasTail,
      );
  final output = StringBuffer('# OASX 错误报告\n\n');
  final task = summary.taskTitle;
  final reason = summary.typeTitle;
  output.writeln('- 配置：${_tableText(detail.scriptName ?? "归属未确认")}');
  output.writeln(
    '- 任务：${_tableText(task)}${task == summary.task ? "" : "（${_tableText(summary.task)}）"}',
  );
  output.writeln('- 时间：${_tableText(detail.time)}');
  output.writeln(
    '- 错误类型：${_tableText(reason)}${reason == summary.type ? "" : "（${_tableText(summary.type)}）"}\n',
  );
  if (detail.log.truncated) output.writeln('> 注意：日志已截断，以下为部分日志和操作。\n');
  output.writeln('## 操作路径\n');
  output.writeln('点击 ${summary.clickCount} 次，滑动 ${summary.swipeCount} 次。\n');
  if (summary.actions.isNotEmpty) {
    output.writeln('| 时间 | 操作 |\n| :--- | :--- |');
    for (final op in summary.actions) {
      output.writeln(
        '| ${op.timeText} | ${_tableText(formatErrorAction(op))} |',
      );
    }
    output.writeln();
  }
  if (includeTaskSettings) {
    output.writeln('## 任务详细设置\n');
    output.writeln('> 以下为导出时保存的任务设置（已脱敏），可能与报错时不同。\n');
    if (taskSettings.values.isEmpty) {
      output.writeln('未能获取当前任务设置。\n');
    }
    String label(String value) => translate?.call(value) ?? value;
    for (final group in taskSettings.values.entries) {
      if (group.value is! Map ||
          (group.value as Map).isEmpty ||
          _sensitiveKey.hasMatch(group.key)) {
        continue;
      }
      output.writeln('### ${_tableText(label(group.key))}\n');
      output.writeln('| 设置项 | 当前值 |\n| :--- | :--- |');
      final schema = taskSettings.schema[group.key];
      for (final entry in (group.value as Map).entries) {
        var title = entry.key.toString();
        if (schema is List) {
          for (final argument in schema.whereType<Map>()) {
            if (argument['name'] == entry.key) {
              title = argument['title']?.toString() ?? title;
              break;
            }
          }
        }
        output.writeln(
          '| ${_tableText(label(title))} | ${_tableText(_settingValue(entry.value, label, entry.key.toString()))} |',
        );
      }
      output.writeln();
    }
  }
  output.writeln('## 截图\n\n图片内嵌于本文件；请使用支持 data URI 的 Markdown 阅读器。\n');
  for (var i = 0; i < images.length; i++) {
    output.writeln(
      '![错误截图 ${i + 1}](data:image/png;base64,${base64Encode(images[i].bytes)})\n',
    );
  }
  // 使用比日志内容更长的围栏，避免日志被当成 Markdown 渲染。
  var length = 3;
  for (final run in RegExp(r'`{3,}').allMatches(detail.log.content)) {
    if (run.end - run.start >= length) length = run.end - run.start + 1;
  }
  final fence = '`' * length;
  output.writeln('## 日志\n\n${fence}text\n${detail.log.content}\n$fence');
  return output.toString();
}

String _tableText(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('\\', '&#92;')
    .replaceAll('|', '&#124;')
    .replaceAll('`', '&#96;')
    .replaceAll('*', '&#42;')
    .replaceAll('_', '&#95;')
    .replaceAll('[', '&#91;')
    .replaceAll(']', '&#93;')
    .replaceAll('\r\n', '\n')
    .replaceAll('\n', '<br>');

final _sensitiveKey = RegExp(
  r'password|passwd|account|token|cookie|secret|auth|credential|api_?key|private_?key|webhook|密码|账号|密钥|令牌',
  caseSensitive: false,
);

String _settingValue(
  dynamic value,
  String Function(String) label, [
  String key = '',
]) {
  if (_sensitiveKey.hasMatch(key)) return '已隐藏';
  if (value == null) return '';
  if (value is bool) return value ? '开启' : '关闭';
  if (value is List) return value.map((v) => _settingValue(v, label)).join('、');
  if (value is Map) {
    return value.entries
        .map(
          (e) =>
              '${label(e.key.toString())}：${_settingValue(e.value, label, e.key.toString())}',
        )
        .join('\n');
  }
  return label(value.toString());
}
