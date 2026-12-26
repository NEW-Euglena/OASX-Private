import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_nb_net/flutter_net.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Response, FormData, MultipartFile;
import 'package:get_storage/get_storage.dart';
import 'package:oasx/api/api_client.dart';
import 'package:oasx/api/api_interceptor.dart';
import 'package:oasx/api/log_api_response.dart';
import 'package:oasx/api/sse_client.dart';
import 'package:oasx/modules/log/log_browser_models.dart';
import 'package:oasx/modules/log/models/error_log_ownership.dart';
import 'package:oasx/modules/log/models/error_report.dart';
import 'package:oasx/modules/log/script_log_browser_controller.dart';
import 'package:oasx/modules/home/controllers/dashboard_controller.dart';
import 'package:oasx/modules/home/models/config_model.dart';
import 'package:oasx/service/script_service.dart';
import 'package:oasx/service/websocket_service.dart';

import 'workspace_state_test.dart' show FakeSocket, Offline, Store;

// 捕获交给保存对话框的实际字节，并模拟用户取消选址，测试不写入用户目录。
class _ReportPicker extends FilePicker {
  Uint8List? data;
  String? name;
  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    data = bytes;
    name = fileName;
    return null;
  }
}

class _Adapter implements HttpClientAdapter {
  late ResponseBody Function(RequestOptions) respond;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancelFuture,
  ) async => respond(options);
  @override
  void close({bool force = false}) {}
}

// 保留实际响应处理，测试中不弹通知。
class _SilentInterceptor extends ApiInterceptor {
  @override
  void showNetErrCodeSnackBar(String msg, int code) {}
  @override
  void showErrSnackBar(String title, int code, String msg) {}
}

ResponseBody jsonResponse(Object body, [int status = 200]) =>
    ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

Map<String, dynamic> item(String id, [String? script]) => {
  'id': id,
  'directory': id,
  'script_name': script,
  'legacy': script == null,
  'timestamp_ms': 1788964567785,
  'time': '2026-09-09T22:36:07',
  'log_size': 120,
  'image_count': 0,
};

Map<String, dynamic> detail(String id, String text) => {
  ...item(id),
  'log': <String, dynamic>{
    'file_name': 'log.txt',
    'content': text,
    'size': text.length,
    'limit_bytes': 1048576,
    'truncated': false,
  },
  'images': <Object>[],
};

Map<String, dynamic> page(List<Object> items, {String? next}) => {
  'items': items,
  'has_more': next != null,
  'next_cursor': next,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final temporary = Directory.systemTemp.createTempSync('oasx-log-api-test-');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/connectivity'),
        (call) async => 'wifi',
      );
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => temporary.path,
      );
  late ApiClient api;
  final adapter = _Adapter();
  var index = 0;
  setUpAll(() async {
    final storage = GetStorage('GetStorage', temporary.path);
    await storage.initStorage;
    await storage.write('temporaryDirectory', temporary.path);
    api = ApiClient();
    final dio = NetOptions.instance.dio;
    dio.httpClientAdapter = adapter;
    dio.interceptors.removeWhere((entry) => entry is ApiInterceptor);
    dio.interceptors.add(_SilentInterceptor());
  });
  setUp(() => api.setAddress('http://oasx-log-test-${index++}.invalid'));

  test('等待顺延逐个写入联动实例，跳过缺少任务的实例并保留失败结果', () async {
    addTearDown(Get.reset);
    Get.put<WebSocketService>(FakeSocket());
    final scripts = Get.put<ScriptService>(Offline());
    final ctl = HomeDashboardController(storage: Store());
    ctl.toggleLinkMode();
    for (final name in ['A', 'B', 'C', 'D']) {
      scripts.scriptModelMap[name] = ScriptModel(name);
      ctl.setScriptLinked(name, true);
    }
    final writes = <String>[];
    adapter.respond = (request) {
      final path = request.uri.path;
      if (request.method == 'GET') {
        return jsonResponse(path.startsWith('/C/') ? {} : {'enabled': true});
      }
      writes.add(path);
      return jsonResponse(!path.startsWith('/B/'));
    };
    expect(await ctl.quickScheduleTask(
      scriptName: 'A', taskName: 'Pets', runNow: false,
    ), isFalse);
    expect(writes, [
      '/A/Pets/sync_next_run',
      '/B/Pets/sync_next_run',
      '/D/Pets/sync_next_run',
    ]);
    writes.clear();
    ctl.toggleLinkMode();
    expect(await ctl.quickScheduleTask(
      scriptName: 'A', taskName: 'Pets', runNow: false,
    ), isTrue);
    expect(writes, ['/A/Pets/sync_next_run']);
  });

  test(
    // 切换标签会请求列表并启动定时器，放在已隔离网络的用例中验证。
    'switching from info to error preserves latest refresh intent',
    () async {
      adapter.respond = (_) => jsonResponse(page([]));
      final controller = ScriptLogBrowserController(scriptName: 'demo');

      controller.selectTab(ScriptLogBrowserTab.error);

      expect(controller.shouldRefreshLatestOnInfoResume, isTrue);
      await controller.errorListLoading.stream
          .firstWhere((value) => !value)
          .timeout(const Duration(seconds: 5));
      controller.onClose();
    },
  );

  test(
    'stale stream cursor reloads latest window and replaces both cursors',
    () async {
      var requests = 0;
      adapter.respond = (request) {
        requests++;
        expect(request.queryParameters.containsKey('cursor'), isFalse);
        return jsonResponse({
          'script_name': 'demo',
          'lines': <Object>[],
          'older_cursor': null,
          'live_cursor': 'fresh-live',
          'has_older': false,
          'reached_start': true,
        });
      };
      final controller = ScriptLogBrowserController(scriptName: 'demo');
      controller.liveCursor = 'deleted-file';
      controller.olderCursor = 'deleted-history';
      controller.handleStreamEvent(
        ApiSseEvent(
          id: '',
          name: 'error',
          data:
              '{"code":"LOG_CURSOR_STALE","message":"Cursor file is no longer available"}',
        ),
      );
      for (var i = 0; i < 50 && controller.liveCursor != 'fresh-live'; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(requests, 1);
      expect(controller.liveCursor, 'fresh-live');
      expect(controller.olderCursor, isNull);
      controller.onClose();
    },
  );

  for (final endpoint in ['window', 'errors', 'detail', 'image']) {
    test('$endpoint HTTP failure throws actual status and message', () async {
      adapter.respond = (_) =>
          jsonResponse({'detail': 'fixture log unavailable'}, 404);
      Future<Object?> call() => switch (endpoint) {
        'window' => api.getScriptLogWindow('oas1'),
        'errors' => api.getScriptErrorLogs(scriptName: 'oas1'),
        'detail' => api.getScriptErrorLogDetail('1788964567785'),
        _ => api.getScriptErrorImage('1788964567785', 'test.png'),
      };
      await expectLater(
        call(),
        throwsA(
          isA<LogApiException>()
              .having((e) => e.statusCode, 'status', 404)
              .having(
                (e) => e.toString(),
                'message',
                contains('fixture log unavailable'),
              ),
        ),
      );
    });
  }

  test('malformed successful response is not an empty log', () async {
    adapter.respond = (_) => jsonResponse({'unexpected': 'payload'});
    await expectLater(
      api.getScriptLogWindow('oas1'),
      throwsA(isA<LogApiException>()),
    );
    await expectLater(
      api.getScriptErrorLogs(),
      throwsA(isA<LogApiException>()),
    );
    await expectLater(
      api.getScriptErrorLogDetail('1788964567785'),
      throwsA(isA<LogApiException>()),
    );
  });

  test('genuinely empty log responses remain valid', () async {
    adapter.respond = (request) => request.path == '/logs/errors'
        ? jsonResponse(page([]))
        : jsonResponse({'lines': []});
    expect((await api.getScriptLogWindow('oas1')).lines, isEmpty);
    expect((await api.getScriptErrorLogs(scriptName: 'oas1')).items, isEmpty);
  });

  test(
    'legacy ownership, unknown group, pagination and cached reads',
    () async {
      var detailReads = 0;
      adapter.respond = (request) {
        if (request.path == '/logs/errors') {
          expect(request.queryParameters.containsKey('script_name'), isFalse);
          if (!request.queryParameters.containsKey('cursor')) {
            return jsonResponse(
              page([item('oas2_1788964567780', 'oas2')], next: 'second'),
            );
          }
          return jsonResponse(
            page([
              item('1788964567785'),
              item('1788964567786'),
              item('1788964567787'),
            ]),
          );
        }
        detailReads++;
        final id = request.path.split('/').last;
        return jsonResponse(
          detail(id, switch (id) {
            '1788964567785' =>
              '2026-09-09 22:36:00.000 | INFO | Start scheduler loop: oas1',
            '1788964567786' =>
              '[Task] RealmRaid (Enable)\nValueError: no config identity',
            _ => 'Start scheduler loop: oas2',
          }),
        );
      };
      final result = await api.getScriptErrorLogs(scriptName: 'oas1');
      expect(result.items.map((e) => e.id), ['1788964567785', '1788964567786']);
      expect(result.items.map((e) => e.scriptName), ['oas1', null]);
      expect(result.hasMore, isFalse);
      await api.getScriptErrorLogs(scriptName: 'oas1');
      expect(detailReads, 3);
    },
  );

  test(
    'failed ownership lookup stays retryable instead of becoming unknown',
    () async {
      var fail = true;
      adapter.respond = (request) {
        if (request.path == '/logs/errors') {
          return jsonResponse(page([item('1788964567785')]));
        }
        return fail
            ? jsonResponse({'detail': 'read failed'}, 500)
            : jsonResponse(
                detail('1788964567785', 'Start scheduler loop: oas1'),
              );
      };
      await expectLater(
        api.getScriptErrorLogs(scriptName: 'oas1'),
        throwsA(isA<LogApiException>()),
      );
      fail = false;
      expect(
        (await api.getScriptErrorLogs(
          scriptName: 'oas1',
        )).items.single.scriptName,
        'oas1',
      );
    },
  );

  test(
    'repeated paging cursor fails instead of hiding older results',
    () async {
      adapter.respond = (_) => jsonResponse(
        page([item('oas2_1788964567780', 'oas2')], next: 'same'),
      );
      await expectLater(
        api.getScriptErrorLogs(scriptName: 'oas1'),
        throwsA(isA<LogApiException>()),
      );
    },
  );

  test('task titles and conflicting identities never determine a config', () {
    expect(
      inferErrorLogScriptName('[Task] Oas1 (Enable)\nNotifier: OAS1'),
      isNull,
    );
    expect(
      inferErrorLogScriptName('Start scheduler loop: oas1\n[Config] oas2'),
      isNull,
    );
    expect(
      inferErrorLogScriptName('Start scheduler loop: oas1', truncated: true),
      isNull,
    );
    expect(inferErrorLogScriptName('[ConfigName] mumu-1'), 'mumu-1');
    expect(inferErrorLogScriptName('Script oas1 process exit'), 'oas1');
    final legacy = ScriptErrorLogItem.fromJson(
      item('1788964567785'),
    ).withScriptName('oas');
    expect(errorLogBelongsInView(legacy, 'oas_2'), isFalse);
  });

  test(
    'empty screenshot bytes fail rather than creating a broken report',
    () async {
      adapter.respond = (_) => ResponseBody.fromBytes([], 200);
      await expectLater(
        api.getScriptErrorImage('1788964567785', 'test.png'),
        throwsA(isA<LogApiException>()),
      );
    },
  );

  test('超长日志跨 UTF-8 边界续读，首尾预览不重复请求全文', () async {
    final calls = <int?>[];
    final first = '首行\n${'a' * 8}';
    const last = '点击🙂尾';
    final offset = utf8.encode(first).length;
    final size = offset + utf8.encode(last).length;
    adapter.respond = (request) {
      final start = request.queryParameters['log_offset_bytes'] as int?;
      calls.add(start);
      final result = detail(
        'demo',
        start == null
            ? '首行…尾'
            : start == 0
            ? first
            : last,
      );
      (result['log'] as Map<String, dynamic>).addAll({
        'size': size,
        'offset': start,
        'truncated': true,
        'next_offset': start == 0 ? offset : null,
        'has_tail': start != 0,
      });
      return jsonResponse(result);
    };
    final preview = await api.getScriptErrorLogDetail(
      'demo',
      logLimitBytes: 16,
      preview: true,
    );
    expect(preview.log.content, '首行…尾');
    expect(preview.log.hasTail, isTrue);
    expect(preview.log.truncated, isTrue);
    expect(calls, [null]);
    final full = await api.getScriptErrorLogDetail('demo', logLimitBytes: 16);
    expect(calls, [null, 0, offset]);
    expect(full.log.content, first + last);
    expect(full.log.truncated, isFalse);
  });

  test('旧后端无偏移信息时保留截断状态，不误拼相同的一页', () async {
    var requests = 0;
    adapter.respond = (request) {
      requests++;
      final result = detail('demo', '日志开头');
      (result['log'] as Map<String, dynamic>).addAll({
        'size': 2097152,
        'truncated': true,
      });
      return jsonResponse(result);
    };
    final data = await api.getScriptErrorLogDetail('demo', forExport: true);
    expect(data.log.truncated, isTrue);
    expect(data.log.hasTail, isFalse);
    expect(requests, 1);
  });

  for (final mode in ['原地循环', '跨段大小变化', '缺失后续页', '字节数不符']) {
    test('拒绝错误日志分段异常：$mode', () async {
      adapter.respond = (request) {
        final offset = request.queryParameters['log_offset_bytes'] as int;
        final result = detail('demo', mode == '字节数不符' ? 'x' : '12345678');
        (result['log'] as Map<String, dynamic>).addAll({
          'size': mode == '跨段大小变化' && offset != 0 ? 17 : 16,
          'truncated': true,
          'offset': offset,
          'next_offset': mode == '原地循环'
              ? 0
              : (mode == '缺失后续页' || offset != 0 ? null : 8),
        });
        return jsonResponse(result);
      };
      await expectLater(
        api.getScriptErrorLogDetail('demo', logLimitBytes: 8),
        throwsA(
          isA<LogApiException>().having((e) => e.operation, '操作', '续读日志'),
        ),
      );
    });
  }

  test('列表摘要可缓存，选择详情带回旧记录中确认的实例', () async {
    final requests = <int?>[];
    adapter.respond = (request) {
      requests.add(request.queryParameters['log_offset_bytes'] as int?);
      return jsonResponse(
        detail('demo', '[Task] Chess (Enable)\nGameStuckError: 点击'),
      );
    };
    final controller = ScriptLogBrowserController(scriptName: 'oas1');
    final old = ScriptErrorLogItem.fromJson(
      item('demo'),
    ).withScriptName('oas1');
    controller.errorItems.add(old);
    final results = await Future.wait([
      controller.errorSummary(old),
      controller.errorSummary(old),
    ]);
    expect(results.first.taskTitle, '百鬼棋局');
    expect(results.last.typeTitle, '游戏卡住');
    expect(requests, [null]);
    await controller.selectError('demo');
    expect(requests, [null, 0]);
    expect(controller.selectedErrorDetail.value?.scriptName, 'oas1');
    expect(controller.includeErrorTaskSettings.value, isFalse);
    controller.onClose();
  });

  test('下划线配置的共享前缀保留可见，不冒认具体实例', () async {
    adapter.respond = (_) => jsonResponse(
      page([
        item('oas_123', 'oas'),
        item('oas_2_456', 'oas_2'),
        item('other_789', 'other'),
      ]),
    );
    final items = (await api.getScriptErrorLogs(scriptName: 'oas_2')).items;
    expect(items.map((item) => item.scriptName), [null, 'oas_2']);
  });

  test('损坏的行、列表条目和伪图片不会被解释成空记录', () async {
    adapter.respond = (_) => jsonResponse({
      'lines': [null],
      'items': [{}],
    });
    await expectLater(
      api.getScriptLogWindow('demo'),
      throwsA(isA<LogApiException>()),
    );
    await expectLater(
      api.getScriptErrorLogs(),
      throwsA(isA<LogApiException>()),
    );
    await expectLater(
      api.getScriptErrorImage('demo', 'x.png'),
      throwsA(isA<LogApiException>()),
    );
  });

  test('增量日志去重，异常帧不推进游标', () {
    final controller = ScriptLogBrowserController(scriptName: 'demo');
    final line = {'file_name': 'a', 'text': '中文', 'line_no': 1, 'offset': 0};
    final valid = ApiSseEvent(
      id: '',
      name: 'append',
      data: jsonEncode({
        'lines': [line, line],
        'next_cursor': 'good',
      }),
    );
    controller.handleStreamEvent(valid);
    controller.handleStreamEvent(valid);
    expect(controller.lines.length, 1);
    controller.handleStreamEvent(
      ApiSseEvent(
        id: '',
        name: 'append',
        data: '{"lines":[{"no_text":true}],"next_cursor":"bad"}',
      ),
    );
    expect(controller.liveCursor, 'good');
    expect(controller.infoError.value, contains('格式'));
    controller.onClose();
  });

  for (final attach in [false, true]) {
    test('导出实际 Markdown 字节并核对图片，附带配置为 $attach', () async {
      final picker = _ReportPicker();
      FilePicker.platform = picker;
      const png =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
      final requests = <String>[];
      adapter.respond = (request) {
        requests.add(request.path);
        if (request.path == '/config/task/export') {
          expect(request.queryParameters['config_name'], 'demo');
          expect(request.queryParameters['task_name'], 'Chess');
          return jsonResponse({
            'chess': {
              'opts': {'setting': '当前值', 'token': 'DONT_LEAK'},
            },
          });
        }
        if (request.path == '/demo/Chess/args') {
          return jsonResponse({
            'opts': [
              {'name': 'setting', 'title': '任务参数', 'value': 'RAW_CONFIG'},
            ],
          });
        }
        return ResponseBody.fromBytes(base64Decode(png), 200);
      };
      final controller = ScriptLogBrowserController(scriptName: 'demo');
      const content = '[Task] Chess (Info)\n点击 (1, 2)\nGameStuckError: 游戏卡住';
      final data = detail('case', content)
        ..['script_name'] = 'demo'
        ..['images'] = [
          {'name': 'shot.png'},
        ];
      controller.selectedErrorId.value = 'case';
      controller.selectedErrorDetail.value = ScriptErrorLogDetail.fromJson(
        data,
      );
      if (attach) {
        controller.selectedErrorSummary.value = ErrorLogSummary.parse(content);
      }
      controller.errorDetailVisible.value = true;
      controller.includeErrorTaskSettings.value = attach;
      await controller.exportErrorReport();
      expect(controller.exportingErrorReport.value, isFalse);
      expect(picker.name, endsWith('.md'));
      final md = utf8.decode(picker.data!);
      expect(requests, [
        if (attach) ...['/config/task/export', '/demo/Chess/args'],
        '/logs/errors/case/images/shot.png',
      ]);
      expect(md, contains('data:image/png;base64,$png'));
      expect(md, contains(content));
      expect(md.contains('任务详细设置'), attach);
      expect(md.contains('任务参数'), attach);
      expect(md.contains('当前值'), attach);
      expect(md, isNot(contains('DONT_LEAK')));
      expect(md, isNot(contains('RAW_CONFIG')));
      controller.onClose();
    });
  }
}
