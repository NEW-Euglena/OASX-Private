import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:oasx/modules/args/index.dart';
import 'package:oasx/translation/i18n.dart';
import 'package:oasx/modules/home/controllers/dashboard_controller.dart';
import 'package:oasx/modules/home/models/config_model.dart';
import 'package:oasx/modules/home/models/taskitem_model.dart';
import 'package:oasx/modules/home/widgets/task_status_panel.dart';
import 'package:oasx/modules/home/widgets/task_status_row.dart';
import 'package:oasx/service/script_service.dart';
import 'package:oasx/service/websocket_service.dart';

class FakeSocket extends WebSocketService {
  final client = WebSocketClient(name: 'test', url: 'ws://invalid');
  @override
  Future<WebSocketClient> connect({
    required String name,
    String? url,
    MessageListener? listener,
    bool force = false,
  }) async => client;
}

class _OfflineSchedule extends ArgsController {
  final changes = <(String, String, String)>[];

  @override
  Future<bool> updateScriptTaskNextRun(String config, String task, String nextRun) async {
    changes.add((config, task, nextRun));
    return true;
  }
}

class Store implements HomeDashboardStorage {
  final data = <String, dynamic>{};
  @override
  dynamic read(String key) => data[key];
  @override
  void write(String key, dynamic value) {
    data[key] = value;
  }
}

class Offline extends ScriptService {
  @override
  // 离线测试不可执行父类的真实后端连接。
  // ignore: must_call_super
  Future<void> onInit() async {}
  @override
  Future<void> onClose() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final tmp = Directory.systemTemp.createTempSync('oasx-workspace-test-');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => tmp.path,
      );
  setUpAll(() async {
    await GetStorage('GetStorage', tmp.path).initStorage;
  });
  tearDown(() => Get.reset());
  for (final ms in [0, 149, 151]) {
    testWidgets('本地草稿在输入后 $ms 毫秒离开', (t) async {
      final c = Get.put(ArgsController())..isDraftMode.value = true;
      final arg = ArgumentModel.fromJson({
        'name': 'ban_name',
        'type': 'string',
        'value': '旧值',
        'description': '核对禁选名称',
      });
      c.groupsName.value = ['duel_celeb_config'];
      c.groupsData.value = {
        'duel_celeb_config': GroupsModel(
          groupName: 'duel_celeb_config',
          members: [arg],
        ),
      };
      await t.pumpWidget(
        GetMaterialApp(
          translations: Messages(),
          locale: const Locale('zh', 'CN'),
          home: Scaffold(
            body: Args(
              scriptName: 'test',
              taskName: 'Duel',
              stagingMode: true,
              groupDraggable: false,
              setArgumentOverride: (_, __, ___, ____, _____, ______) =>
                  fail('不可远程写入'),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, '新设置');
      await t.pump(Duration(milliseconds: ms));
      final before = c.hasDraftChanges;
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(milliseconds: 400));
      expect(before, isTrue);
      expect(c.hasDraftChanges, isTrue);
      expect(t.takeException(), isNull);
      expect(arg.value, '新设置');
    });
  }
  testWidgets('连接建立不代表脚本在运行，等待后端状态', (t) async {
    final socket = FakeSocket();
    Get.put<WebSocketService>(socket);
    final ss = Get.put<ScriptService>(Offline());
    await ss.connectScript('test');
    final model = ss.scriptModelMap['test']!;
    socket.client.status.value = WsStatus.connected;
    await t.pump();
    expect(model.state.value, ScriptState.updating);
    ss.wsListener('{"state":1}', 'test');
    expect(model.state.value, ScriptState.running);
    socket.client.status.value = WsStatus.reconnecting;
    await t.pump();
    expect(model.state.value, ScriptState.updating);
    ss.wsListener('{"state":0}', 'test');
    socket.client.status.value = WsStatus.connected;
    await t.pump();
    expect(model.state.value, ScriptState.inactive);
  });
  testWidgets('从真实总览行拖动改期，取消和排期过期不写入，确认只改当前实例', (t) async {
    Get.put<WebSocketService>(FakeSocket());
    final ss = Get.put<ScriptService>(Offline());
    final model = ScriptModel('甲');
    final today = DateUtils.dateOnly(DateTime.now());
    String stamp(int delta) => '${DateTime(today.year, today.month, today.day + delta).toIso8601String().split('T').first} 13:24:35';
    final row = TaskItemModel('甲', 'Duel', stamp(1));
    model.waitingTaskList.add(row);
    ss.scriptModelMap['甲'] = model;
    ss.scriptModelMap['乙'] = ScriptModel('乙');
    ss.scriptOrderList.addAll(['甲', '乙']);
    final ctl = HomeDashboardController(storage: Store());
    ctl.activeScriptName.value = '甲';
    final args = _OfflineSchedule();
    Get.put<ArgsController>(args);
    await t.pumpWidget(GetMaterialApp(
      translations: Messages(),
      locale: const Locale('zh', 'CN'),
      home: Scaffold(body: TaskStatusPanel(
        controller: ctl,
        scriptModel: model,
        canQuickScheduleTask: (name) => ctl.canQuickScheduleTask(model, name),
        onSetNextRun: (_, __) async => fail('不得进入联动改期路径'),
        onQuickRun: (_) async {},
        onQuickWait: (_) async {},
        onEditTask: (_) async {},
      )),
    ));
    await t.pumpAndSettle();
    Future<void> drag() async {
      final start = t.getCenter(find.text('Duel'.tr).first);
      final end = t.getCenter(find.byKey(const ValueKey('schedule-day-2')));
      final gesture = await t.startGesture(start);
      await gesture.moveBy(const Offset(0, -27));
      await t.pump();
      await gesture.moveTo(end);
      await t.pump();
      await gesture.up();
      await t.pumpAndSettle();
      expect(find.textContaining('仅修改实例「甲」'), findsOneWidget);
    }
    await drag();
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    expect(args.changes, isEmpty);
    await drag();
    row.nextRun.value = stamp(3);
    await t.pump();
    await t.tap(find.text('确认改期'));
    await t.pumpAndSettle();
    expect(args.changes, isEmpty);
    await drag();
    await t.tap(find.text('确认改期'));
    await t.pumpAndSettle();
    expect(args.changes, [('甲', 'Duel', stamp(2))]);
    await t.pumpWidget(const SizedBox.shrink());
    expect(t.takeException(), isNull);
  });

  testWidgets('停止后任务行状态', (t) async {
    Get.put(WebSocketService());
    final ss = Get.put<ScriptService>(Offline());
    final model = ScriptModel('test')..state.value = ScriptState.running;
    model.runningTask.value = TaskItemModel('test', 'Orochi', '');
    ss.scriptModelMap['test'] = model;
    ss.scriptOrderList.add('test');
    final ctl = HomeDashboardController(storage: Store());
    ctl.activeScriptName.value = 'test';
    Get.put(ArgsController());
    await t.pumpWidget(
      GetMaterialApp(
        translations: Messages(),
        locale: const Locale('zh', 'CN'),
        home: Scaffold(
          body: TaskStatusPanel(
            controller: ctl,
            scriptModel: model,
            canQuickScheduleTask: (name) =>
                ctl.canQuickScheduleTask(model, name),
            onSetNextRun: (_, __) async {},
            onQuickRun: (_) async {},
            onQuickWait: (_) async {},
            onEditTask: (_) async {},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final row = find.byType(TaskStatusRow);
    expect(row, findsOneWidget);
    for (final state in [
      ScriptState.running,
      ScriptState.inactive,
      ScriptState.running,
      ScriptState.inactive,
    ]) {
      ss.wsListener(
        '{"state":${state == ScriptState.running ? 1 : 0}}',
        'test',
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      final w = t.widget<TaskStatusRow>(row);
      expect(w.canQuickSchedule, state == ScriptState.inactive);
      expect(w.swipeEnabled, state == ScriptState.inactive);
    }
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
