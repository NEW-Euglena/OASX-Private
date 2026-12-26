import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_nb_net/flutter_net.dart';
import 'package:get/get.dart' hide Response;
import 'package:oasx/translation/i18n_content.dart';

/// 下载失败也可能收到字节形式的 JSON。只展示提示字段，不回显校验输入。
String apiErrorMessage(dynamic data) {
  if (data is List<int>) {
    data = utf8.decode(data, allowMalformed: true);
  }
  if (data is String) {
    try {
      data = jsonDecode(data);
    } on FormatException {
      // 纯文本错误保留原文。
    }
  }
  if (data is Map) data = data['message'] ?? data['detail'] ?? data['error'];
  if (data is List) {
    data = data.whereType<Map>()
        .map((item) => item['msg'] ?? item['message'])
        .whereType<String>().take(3).join('；');
  }
  if (data is Map) data = data['message'] ?? data['msg'] ?? data['error'];
  if (data is! String || data.trim().isEmpty) return I18n.networkUnknownError.tr;
  final text = data.trim();
  return text.length <= 500 ? text : '${text.substring(0, 500)}…';
}

class ApiInterceptor extends Interceptor {
  static const _startTimeKey = 'api_start_time';
  static const _maxLen = 200; // 限制控制台打印长度。

  bool _isTaskList(RequestOptions request) => request.uri.pathSegments
      .any((part) => part.toLowerCase().replaceAll('_', '').startsWith('customtask'));

  String _short(Object? data) {
    if (data == null) return 'null';
    if (data is Uint8List) return '${data.length} bytes';
    final str = data.toString();
    if (str.length > _maxLen) {
      return '${str.substring(0, _maxLen)}...';
    }
    return str;
  }

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    options.extra[_startTimeKey] = DateTime.now().millisecondsSinceEpoch;

    if (_isTaskList(options)) {
      printInfo(info: '[${options.method}] 自定义任务');
      return super.onRequest(options, handler);
    }
    final method = options.method;
    final uri = options.uri.toString();
    final queryParams = options.queryParameters;
    final data = options.data;

    printInfo(
      info:
          '[$method]$uri | query=${_short(queryParams)} | body=${_short(data)}',
    );
    return super.onRequest(options, handler);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    final start = response.requestOptions.extra[_startTimeKey] as int?;
    final duration = start != null
        ? DateTime.now().millisecondsSinceEpoch - start
        : null;
    final status = response.statusCode;
    final privateTask = _isTaskList(response.requestOptions);
    final uri = privateTask ? '自定义任务' : response.requestOptions.uri;
    printInfo(
      info:
          '[$status]$uri | ${duration ?? '-'} ms | data=${privateTask ? "已隐藏" : _short(response.data)}',
    );
    response.data = {'code': status, 'error': '', 'data': response.data};
    handler.resolve(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    if (err.response == null) {
      handler.next(err);
      return;
    }
    final code = err.response!.statusCode ?? 0;
    final msg = apiErrorMessage(err.response!.data);
    // 日志失败由当前面板展示，游标过期会自行恢复，避免轮询时重复弹窗。
    if (!err.requestOptions.uri.path.startsWith('/logs/')) {
      switch (code) {
        case 403:
          break;
        case 404:
          showNetErrCodeSnackBar(I18n.networkNotFound.tr, code);
          break;
        case 500:
        case 400:
          showErrSnackBar(I18n.networkServerError.tr, code, msg);
          break;
        default:
          showNetErrCodeSnackBar(msg, code);
          break;
      }
    }
    err.response?.data = {'code': code, 'error': msg, 'data': ''};
    handler.resolve(err.response!);
  }

  void showNetErrSnackBar() {
    Get.snackbar(
      I18n.networkError.tr,
      I18n.networkConnectTimeout.tr,
      duration: const Duration(seconds: 5),
    );
  }

  void showNetErrCodeSnackBar(String msg, int code) {
    Get.snackbar(
      I18n.networkError.tr,
      '${I18n.networkErrorCode.tr}: $code | $msg',
      duration: const Duration(seconds: 5),
    );
  }

  void showErrSnackBar(String title, int code, String msg) {
    Get.snackbar('$title | $code', msg, duration: const Duration(seconds: 5));
  }
}
