import 'dart:typed_data';

class LogApiException implements Exception {
  const LogApiException(this.operation, this.message, [this.statusCode]);
  final String operation;
  final String message;
  final int? statusCode;

  @override
  String toString() =>
      '$operation失败${statusCode == null ? '' : '（HTTP $statusCode）'}：$message';
}

Map<String, dynamic> requireLogJsonResponse({
  required String operation,
  required bool success,
  required dynamic data,
  required Map<String, Type> fields,
  int? statusCode,
  String? error,
}) {
  if (!success ||
      (statusCode != null && (statusCode < 200 || statusCode >= 300))) {
    throw LogApiException(
      operation,
      error?.isNotEmpty == true ? error! : '日志请求未成功',
      statusCode != null && statusCode > 0 ? statusCode : null,
    );
  }
  if (data is! Map) {
    throw LogApiException(operation, '服务器返回的日志格式无效', statusCode);
  }
  final map = Map<String, dynamic>.from(data);
  for (final entry in fields.entries) {
    final value = map[entry.key];
    final valid = entry.value == List
        ? value is List
        : entry.value == Map
        ? value is Map
        : entry.value == String
        ? value is String
        : false;
    if (!valid) {
      throw LogApiException(operation, '服务器返回的日志字段无效：${entry.key}', statusCode);
    }
  }
  if (fields.containsKey('lines')) {
    requireLogLines(map['lines']);
  }
  if (fields.containsKey('items') &&
      (map['items'] as List).any(
        (item) =>
            item is! Map ||
            item['id'] is! String ||
            (item['id'] as String).isEmpty ||
            item['timestamp_ms'] is! int ||
            item['log_size'] is! int ||
            item['image_count'] is! int ||
            (item['script_name'] != null && item['script_name'] is! String),
      )) {
    throw LogApiException(operation, '服务器返回了无效的错误记录', statusCode);
  }
  return map;
}

/// 窗口和增量共用校验，损坏的行不能被跳过后继续推进游标。
List requireLogLines(dynamic value) {
  if (value is! List ||
      value.any(
        (line) =>
            line is! Map ||
            line['text'] is! String ||
            line['file_name'] is! String ||
            line['offset'] is! int ||
            line['line_no'] is! int,
      )) {
    throw const LogApiException('读取运行日志', '日志行格式无效');
  }
  return value;
}

Uint8List requireLogImageResponse(dynamic payload, int? statusCode) {
  var data = payload;
  if (payload is Map) {
    final code = payload['code'];
    if (code is int) statusCode = code;
    final error = payload['error']?.toString();
    if ((statusCode != null && statusCode >= 400) ||
        (error != null && error.isNotEmpty)) {
      throw LogApiException(
        '下载错误截图',
        error?.isNotEmpty == true ? error! : '截图请求未成功',
        statusCode,
      );
    }
    data = payload['data'];
  }
  if (statusCode != null && statusCode >= 400) {
    throw LogApiException('下载错误截图', '截图请求未成功', statusCode);
  }
  const png = [137, 80, 78, 71, 13, 10, 26, 10];
  if (data is! List ||
      data.length <= png.length ||
      !png.asMap().entries.every((e) => data[e.key] == e.value) ||
      (data is! Uint8List && data.any((v) => v is! int || v < 0 || v > 255))) {
    throw LogApiException('下载错误截图', '服务器没有返回有效的 PNG 截图', statusCode);
  }
  return data is Uint8List ? data : Uint8List.fromList(data.cast<int>());
}
