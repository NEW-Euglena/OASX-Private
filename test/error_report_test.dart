import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:oasx/modules/log/log_browser_models.dart';
import 'package:oasx/modules/log/models/error_report.dart';

const text = '''
═══════════════════════════════════════
──────────── BONDLINGFAIRYLAND ─────────────
═══════════════════════════════════════
2026-12-19 21:15:06.709 | control.py:0100 | INFO | [0.17s] 点击 (  33,   33) @ UI_BACK
2026-12-19 21:15:07.215 | control.py:0190 | INFO | [0.21s] 滑动 ( 11, 22) -> (33, 44)
2026-12-19 21:15:08.312 | other.py:0100 | INFO | 点击 ( 11, 44)
Click (11,22) @ English
Swipe (11,22) -> (33,44)
──────────── 结算 ─────────────
2026-12-19 21:15:08.415 | action.py:0077 | ERROR | GameTooManyClickError: 点击次数过多
```
''';

ScriptErrorLogDetail fixture({
  String? script = '桌面端',
  bool truncated = false,
}) => ScriptErrorLogDetail.fromJson({
  'id': '1788964567785',
  'script_name': script,
  'time': '2026-12-19 21:15:08',
  'log': {'content': text, 'truncated': truncated},
  'images': [],
});

void main() {
  test('中文和英文点击滑动共用分组，忽略子标题与正文中的伪操作', () {
    final summary = ErrorLogSummary.parse(text);
    expect(summary.task, 'BondlingFairyland');
    expect(summary.taskTitle, '契灵之境');
    expect(summary.typeTitle, '点击次数过多');
    expect(summary.actions.map((e) => e.isSwipe), [false, true, false, true]);
    expect(summary.actions.first.timeText, '21:15:06.709');
    expect(summary.actions.first.name, 'UI_BACK');
    expect(summary.actions[1].x2, 33);
    expect(summary.actions[1].y2, 44);
  });

  test('只认报错时刻的任务，兼容中英文调度、模块路径与回溯', () {
    for (final marker in [
      '[任务] Chess (已启用)',
      '调度器：开始任务 `Chess`',
      'Scheduler: Start task `Chess`',
      'File "D:\\oas\\tasks\\Chess\\script_task.py", line 42',
      'module_path: tasks/Chess/script_task.py',
    ]) {
      final result = ErrorLogSummary.parse(
        '$marker\nmodule.GameStuckError: 失败\n[Task] Duel (Enable)',
      );
      expect(result.task, 'Chess', reason: marker);
      expect(result.taskTitle, '百鬼棋局');
      expect(result.type, 'GameStuckError');
    }
  });

  test('只取开头时不对任务或最终异常下结论，首尾预览可以显示异常', () {
    expect(ErrorLogSummary.parse(text, truncated: true).task, contains('未确认'));
    final preview = ErrorLogSummary.parse(
      text,
      truncated: true,
      hasTail: true,
      includeActions: false,
    );
    expect(preview.taskTitle, '契灵之境');
    expect(preview.type, 'GameTooManyClickError');
    expect(preview.actions, isEmpty);
  });

  test('独立报告包含操作表、原文、图片和足够长的代码围栏，默认不含设置', () {
    final markdown = buildErrorMarkdown(fixture(), [
      ScriptErrorImageBytes(
        fileName: 'screen.png',
        bytes: Uint8List.fromList([1, 2, 3]),
      ),
    ]);
    for (final value in [
      '桌面端',
      '契灵之境',
      'GameTooManyClickError',
      '点击 2 次，滑动 2 次',
      '(11, 22) → (33, 44)',
      'data:image/png;base64,AQID',
      '````text',
      text,
    ]) {
      expect(markdown, contains(value));
    }
    expect(markdown, isNot(contains('任务详细设置')));
  });

  test('可选配置只取已确认的任务，敏感值和嵌套内容不会误写入表格', () async {
    var calls = 0;
    Future<ErrorTaskSettings> load(String config, String task) async {
      expect(config, '桌面端');
      expect(task, 'BondlingFairyland');
      calls++;
      return const ErrorTaskSettings({
        'group': {
          'token': 'SECRET_VALUE',
          'nested': {'password': 'SECRET_VALUE'},
          'message': '文字|换行\n[链接](test)',
          'enabled': true,
        },
      });
    }

    final summary = ErrorLogSummary.parse(text);
    final settings = await loadErrorTaskSettings(
      fixture(),
      summary: summary,
      load: load,
    );
    await loadErrorTaskSettings(
      fixture(script: null),
      summary: summary,
      load: load,
    );
    await loadErrorTaskSettings(
      fixture(truncated: true),
      summary: summary,
      load: load,
    );
    expect(calls, 1);
    final md = buildErrorMarkdown(
      fixture(),
      [],
      includeTaskSettings: true,
      taskSettings: settings,
    );
    expect(md, contains('已隐藏'));
    expect(md, contains('开启'));
    expect(md, isNot(contains('SECRET_VALUE')));
    expect(md, contains('文字&#124;换行<br>&#91;链接&#93;'));
  });
}
