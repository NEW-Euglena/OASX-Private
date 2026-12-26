import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_storage/get_storage.dart';
import 'package:oasx/modules/home/widgets/windows_tool_pane.dart';
import 'package:oasx/modules/home/widgets/workbench_log_dock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:oasx/modules/home/controllers/dashboard_controller.dart';
import 'package:oasx/modules/home/models/config_model.dart';
import 'package:oasx/modules/home/widgets/workbench_tabs.dart';
import 'package:oasx/modules/home/widgets/config_workbench.dart';
import 'package:oasx/translation/i18n.dart';
import 'package:oasx/api/sse_client.dart';
import 'package:oasx/modules/home/widgets/log_center_panel.dart';
import 'package:oasx/modules/log/log_browser_models.dart';
import 'package:oasx/modules/log/script_log_browser_controller.dart';
import 'package:oasx/service/script_service.dart';

import 'workspace_state_test.dart' show Offline, Store, FakeSocket;
import 'package:oasx/service/websocket_service.dart';
import 'package:oasx/modules/args/index.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final tmp = Directory.systemTemp.createTempSync('oasx-tabs-');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => tmp.path,
      );
  setUpAll(() async {
    await GetStorage('GetStorage', tmp.path).initStorage;
  });
  late HomeDashboardController ctl;
  late Store store;
  setUp(() {
    Get.put<WebSocketService>(FakeSocket());
    Get.put(ArgsController());
    final scripts = Get.put<ScriptService>(Offline());
    for (final name in ['实例甲', '实例乙']) {
      scripts.scriptModelMap[name] = ScriptModel(name);
      scripts.scriptOrderList.add(name);
    }
    store = Store();
    ctl = Get.put(HomeDashboardController(storage: store));
    ctl.setActiveScript('实例甲');
  });
  tearDown(Get.reset);
  void open(String task) =>
      ctl.openTaskParameters(task, source: HomeTaskParameterEntrySource.tasks);

  testWidgets('完整工作台切换同名任务不串写，关闭时返回进入前的页面', (t) async {
    t.view.physicalSize = const Size(1380, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    ctl.setWorkbenchSidebarCollapsed(true);
    Future<void> settle() async {
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.pump();
    }

    Future<WorkbenchEditor> seed(
      String name,
      HomeTaskParameterEntrySource source,
    ) async {
      ctl.setActiveScript(name);
      ctl.openTaskParameters('Duel', source: source);
      final tab = ctl.activeEditor!;
      tab.loaded = tab.editor.loadGroups(
        config: name,
        task: 'Duel',
        stagingMode: true,
        initialGroups: {
          'duel': [
            {'name': 'ban_name', 'type': 'string', 'value': name},
          ],
        },
      );
      await tab.loaded;
      return tab;
    }

    final a = await seed('实例甲', HomeTaskParameterEntrySource.overview);
    final b = await seed('实例乙', HomeTaskParameterEntrySource.tasks);
    ctl.activateEditor(a);
    await t.pumpWidget(
      GetMaterialApp(
        translations: Messages(),
        locale: const Locale('zh', 'CN'),
        home: Scaffold(
          body: ConfigWorkbench(
            controller: ctl,
            scriptService: Get.find<ScriptService>(),
            loadingAddScript: false,
            refreshingScripts: false,
            onAddScriptTap: () {},
            onRefreshScriptsTap: () {},
          ),
        ),
      ),
    );
    await settle();
    expect(t.takeException(), isNull);
    final field = find.byType(EditableText).last;
    await t.enterText(field, '仅在甲');
    await t.tap(find.textContaining('实例乙 · ').first);
    await settle();
    expect(ctl.activeEditor, b);
    expect(b.editor.findArgument('duel', 'ban_name')!.value, '实例乙');
    await t.tap(find.textContaining('实例甲 · ').first);
    await settle();
    expect(t.widget<EditableText>(field).controller.text, '仅在甲');
    await t.tap(find.byTooltip('关闭标签').first);
    await settle();
    await t.tap(find.text('放弃修改'));
    await settle();
    expect(ctl.activeWorkbenchTab.value, HomeWorkbenchTab.status);
    expect(ctl.editorTabs.single, b);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  });

  test('取消勾选当前实例时不在其他实例打开同名任务', () {
    ctl.toggleScriptSelected('实例乙', true);
    ctl.toggleScriptSelected('实例甲', true);
    open('Duel');
    ctl.toggleScriptSelected('实例甲', false);
    expect(ctl.activeScriptName.value, '实例乙');
    expect(ctl.activeTaskName.value, isEmpty);
    expect(ctl.editorTabs.single.script, '实例甲');
  });

  test('再次打开同一任务时采用最近的入口', () {
    open('Duel');
    final first = ctl.activeEditor!;
    ctl.openTaskParameters(
      'Duel',
      source: HomeTaskParameterEntrySource.overview,
    );
    open('Orochi');
    ctl.activateEditor(first);
    ctl.removeEditor(first);
    expect(ctl.activeWorkbenchTab.value, HomeWorkbenchTab.status);
  });

  testWidgets('工作台固定日志只有一个视口，小窗和底部布局不串实例', (t) async {
    t.view.physicalSize = const Size(1600, 840);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    ctl.pinnedLogScript.value = '实例甲';
    ctl.setActiveScript('实例乙');
    ctl.setLogsBelow(true);
    ctl.setLogHeight(185);
    final logs = Get.put(
      ScriptLogBrowserController(scriptName: '实例甲'),
      tag: '实例甲',
      permanent: true,
    );
    logs.lines.add(
      const ScriptLogLine(
        fileName: 'demo.log',
        lineNo: 1,
        offset: 0,
        byteLength: 5,
        text: 'alpha',
        lineTruncated: false,
      ),
    );
    logs.streamClient = ApiSseClient(
      url: Uri.parse('http://invalid.test'),
      onEvent: (_) {},
      onStateChanged: (_, __) {},
    );
    await t.pumpWidget(
      GetMaterialApp(
        translations: Messages(),
        locale: const Locale('zh', 'CN'),
        home: Scaffold(
          body: ConfigWorkbench(
            controller: ctl,
            scriptService: Get.find<ScriptService>(),
            loadingAddScript: false,
            refreshingScripts: false,
            onAddScriptTap: () {},
            onRefreshScriptsTap: () {},
          ),
        ),
      ),
    );
    for (final size in const [
      Size(1600, 840),
      Size(1160, 710),
      Size(940, 580),
      Size(1650, 840),
    ]) {
      t.view.physicalSize = size;
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      final panel = find.byType(LogCenterPanel, skipOffstage: false);
      expect(panel, findsOneWidget);
      expect(t.widget<LogCenterPanel>(panel).scriptName, '实例甲');
      expect(ctl.activeScriptName.value, '实例乙');
      expect(t.takeException(), isNull);
    }
    await t.pumpWidget(const SizedBox.shrink());
  });

  test('跨实例同名任务各有草稿，重新打开不重复创建或串写', () async {
    open('Duel');
    final a = ctl.activeEditor!;
    await a.editor.loadGroups(
      config: '实例甲',
      task: 'Duel',
      stagingMode: true,
      initialGroups: {
        'duel': [
          {'name': 'ban_name', 'type': 'string', 'value': '甲'},
        ],
      },
    );
    a.editor.stageArgumentChange('duel', 'ban_name', '草稿甲', 'string');
    open('Orochi');
    ctl.setActiveScript('实例乙');
    expect(ctl.activeTaskName.value, isEmpty);
    open('Duel');
    expect(ctl.activeEditor!.editor, isNot(a.editor));
    expect(ctl.editorTabs.length, 3);
    ctl.activateEditor(a);
    expect(ctl.activeScriptName.value, '实例甲');
    expect(ctl.activeEditor, a);
    expect(a.editor.findArgument('duel', 'ban_name')!.value, '草稿甲');
    expect(ctl.editorTabs.length, 3);
    expect(ctl.removeEditor(a), isFalse);
    expect(ctl.removeEditor(a, discard: true), isTrue);
    expect(ctl.editorTabs.length, 2);
    expect(ctl.activeTaskName.value, isEmpty);
    expect(store.data.toString(), isNot(contains('草稿甲')));
  });

  testWidgets('关闭未保存标签先确认，取消仍保留草稿', (tester) async {
    open('Duel');
    final a = ctl.activeEditor!;
    a.editor.dirtyFieldKeys.add('duel::ban_name');
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(body: WorkbenchTabs(controller: ctl)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('关闭标签'));
    await tester.pumpAndSettle();
    expect(find.text('放弃修改'), findsOneWidget);
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    expect(ctl.activeEditor, a);
    await tester.tap(find.byTooltip('关闭标签'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('放弃修改'));
    await tester.pumpAndSettle();
    expect(ctl.editorTabs, isEmpty);
    expect(tester.takeException(), isNull);
  });

  test('日志可跟随当前实例，也可独立固定，实例移除后回退', () {
    ctl.pinnedLogScript.value = '实例甲';
    ctl.setActiveScript('实例乙');
    expect(ctl.logScriptName, '实例甲');
    Get.find<ScriptService>().scriptModelMap.remove('实例甲');
    expect(ctl.logScriptName, '实例乙');
  });

  testWidgets('工具在标签间切换时保持会话，关闭后回到原页面', (t) async {
    WindowsToolPane.preview = (tool) => Text('预览 ${tool.label}');
    addTearDown(() => WindowsToolPane.preview = null);
    await t.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: WorkbenchFrame(controller: ctl, child: const Text('配置页')),
        ),
      ),
    );
    await t.tap(find.byTooltip('截图工具'));
    await t.pumpAndSettle();
    final first = t.state(find.byType(WindowsToolPane));
    await t.tap(find.byTooltip('棋局阵容'));
    await t.pumpAndSettle();
    expect(find.text('预览 棋局阵容'), findsOneWidget);
    await t.tap(find.text('截图工具'));
    await t.pumpAndSettle();
    expect(t.state(find.byType(WindowsToolPane)), same(first));
    await t.tap(find.byTooltip('关闭标签').first);
    await t.pumpAndSettle();
    expect(find.text('配置页'), findsOneWidget);
    expect(find.text('截图工具'), findsNothing);
    expect(t.takeException(), isNull);
  });

  test('工具沿用用户的后端地址和协议，限制 URL 类型', () {
    final uri = WorkbenchTool.capture.address('https://localhost:22567', true);
    expect(uri.path, '/tool/annotator');
    expect(uri.queryParameters['theme'], 'dark');
    expect(uri.port, 22567);
    expect(
      WorkbenchTool.lineup.address('localhost:22567', false).path,
      '/tool/chesslineup',
    );
    expect(
      () => WorkbenchTool.lineup.address('file:///test', false),
      throwsFormatException,
    );
  });

  testWidgets('底部独立面板可拖动，收起后不重置高度', (t) async {
    t.view.physicalSize = const Size(1100, 880);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    ctl.setLogsBelow(true);
    await t.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: WorkbenchLogDock(
            controller: ctl,
            panel: const Text('日志区'),
            child: const Text('配置页'),
          ),
        ),
      ),
    );
    expect(find.text('日志区'), findsOneWidget);
    await t.drag(
      find.byKey(const ValueKey('log-divider')),
      const Offset(0, -50),
    );
    await t.pumpAndSettle();
    final height = ctl.logHeight.value;
    expect(height, greaterThan(240));
    ctl.setLogsBelow(false);
    await t.pumpAndSettle();
    expect(find.text('日志区'), findsNothing);
    expect(ctl.logHeight.value, height);
    expect(t.takeException(), isNull);
  });

  test('布局记住宽高和上次选中的侧栏，不恢复异常数值', () {
    ctl.setLogHeight(271);
    ctl.setWorkbenchCollectionWidth(321);
    ctl.setWorkbenchSplitRatio(.57);
    ctl.setWorkbenchSidebarCollapsed(true);
    ctl.setActiveWorkbenchSidebarTabValue(HomeWorkbenchTab.resources);
    final second = HomeDashboardController(storage: store)..onInit();
    expect(second.workbenchCollectionWidth.value, 321);
    expect(second.logHeight.value, 271);
    expect(second.workbenchSplitRatio.value, closeTo(.57, .001));
    expect(second.workbenchSidebarCollapsed.value, isTrue);
    expect(second.activeWorkbenchSidebarTab.value, HomeWorkbenchTab.resources);
    second.setLogHeight(double.infinity);
    expect(second.logHeight.value.isFinite, isTrue);
    second.resetWorkbenchLayout();
    expect(second.workbenchSidebarCollapsed.value, isFalse);
    expect(second.workbenchCollectionWidth.value, 340);
    second.onClose();
  });
}
