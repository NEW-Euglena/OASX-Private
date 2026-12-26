import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:oasx/modules/home/widgets/analysis_panel.dart';
import 'package:oasx/modules/home/widgets/log_center_panel.dart';
import 'package:oasx/modules/log/log_browser_models.dart';
import 'package:oasx/modules/log/models/error_report.dart';
import 'package:oasx/modules/log/script_log_browser_controller.dart';
import 'package:oasx/translation/i18n.dart';

void main() {
  late ScriptLogBrowserController logs;
  late ScrollController list, vertical, horizontal;
  setUp(() {
    logs = ScriptLogBrowserController(scriptName: '桌面端');
    list = ScrollController();
    vertical = ScrollController();
    horizontal = ScrollController();
  });

  tearDown(() {
    logs.onClose();
    list.dispose();
    vertical.dispose();
    horizontal.dispose();
    Get.reset();
  });

  Future<void> pumpPanel(WidgetTester tester, {bool info = false}) async {
    await tester.binding.setSurfaceSize(const Size(290, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      GetMaterialApp(
        translations: Messages(),
        locale: const Locale('zh', 'CN'),
        home: Scaffold(
          body: info
              ? LogCenterInfoView(
                  controller: logs,
                  scrollController: list,
                  horizontalScrollController: horizontal,
                  onScrollNotification: (_) => false,
                )
              : LogCenterErrorView(
                  controller: logs,
                  listScrollController: list,
                  detailScrollController: vertical,
                  detailHorizontalScrollController: horizontal,
                ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('窄屏报错详情可展开操作轨迹，超过千行时按需渲染并可复制全文', (tester) async {
    const head =
        '[Task] Chess (Info)\n点击 (32, 45) @ BTN\n滑动 (1, 2) -> (3, 4)\n';
    final text = '$head${'普通行\n' * 2000}GameStuckError: 超时';
    logs.errorDetailVisible.value = true;
    logs.selectedErrorId.value = 'demo';
    logs.selectedErrorDetail.value = ScriptErrorLogDetail.fromJson({
      'id': 'demo',
      'script_name': '桌面端',
      'timestamp_ms': 1788964567785,
      'log': {'content': text},
      'images': [],
    });
    logs.selectedErrorSummary.value = ErrorLogSummary.parse(text);
    logs.selectedErrorLogLines.assignAll(text.split('\n'));
    await pumpPanel(tester);
    expect(find.text('桌面端 · 百鬼棋局 · 游戏卡住'), findsOneWidget);
    expect(find.byIcon(Icons.file_download_outlined), findsOneWidget);
    expect(find.byType(LogCenterLogText).evaluate().length, lessThan(200));
    expect(logs.includeErrorTaskSettings.value, isFalse);
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(logs.includeErrorTaskSettings.value, isTrue);
    await tester.tap(find.textContaining('操作路径'));
    await tester.pumpAndSettle();
    expect(find.byType(ScriptAnalysisCanvas), findsOneWidget);
    expect(find.textContaining('滑动 (1, 2) → (3, 4)'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.vertical_align_bottom_rounded));
    await tester.pumpAndSettle();
    expect(vertical.position.extentAfter, lessThan(2));
    logs.selectedErrorLogLines.assignAll(['只渲染了一行']);
    expect(logs.selectedErrorLogText, text);
    expect(tester.takeException(), isNull);
  });

  testWidgets('旧后端截断提示不会被当成完整错误，禁用配置附带', (tester) async {
    logs.errorDetailVisible.value = true;
    logs.selectedErrorDetail.value = ScriptErrorLogDetail.fromJson({
      'id': 'demo',
      'script_name': '桌面端',
      'log': {'content': '部分内容', 'truncated': true},
      'images': [],
    });
    logs.selectedErrorSummary.value = const ErrorLogSummary(
      'Chess',
      'GameStuckError',
    );
    await pumpPanel(tester);
    expect(find.textContaining('无法确认最终报错'), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing);
  });

  testWidgets('详情读取失败保留返回和重试按钮', (tester) async {
    logs.errorDetailVisible.value = true;
    logs.errorMessage.value = '详情请求失败（HTTP 404）';
    await pumpPanel(tester);
    expect(find.text(logs.errorMessage.value), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
    expect(find.byTooltip('重试'), findsOneWidget);
  });

  testWidgets('已有内容时也展示请求错误，保留运行日志', (tester) async {
    logs.lines.add(ScriptLogLine.fromJson({'text': '第一条日志'}));
    logs.infoError.value = '日志行格式无效';
    await pumpPanel(tester, info: true);
    expect(find.byType(LogCenterLogText), findsOneWidget);
    expect(find.text(logs.infoError.value), findsOneWidget);
    expect(find.byTooltip('重试'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
