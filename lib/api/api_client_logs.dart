part of 'api_client.dart';

extension ApiClientLogsX on ApiClient {
  /// Loads latest or older script log window.
  Future<ScriptLogWindow> getScriptLogWindow(
    String scriptName, {
    String? cursor,
    int limitLines = 500,
    int limitBytes = 262144,
  }) async {
    final query = <String, dynamic>{
      'limit_lines': limitLines,
      'limit_bytes': limitBytes,
    };
    final normalizedCursor = cursor?.trim();
    if (normalizedCursor != null && normalizedCursor.isNotEmpty) {
      query['cursor'] = normalizedCursor;
    }
    final res = await request(
      () => get(
        '/logs/${Uri.encodeComponent(scriptName)}',
        queryParameters: query,
        options: _noCacheOptions(),
      ),
    );
    return ScriptLogWindow.fromJson(
      requireLogJsonResponse(
        operation: '读取运行日志',
        success: res.isSuccess,
        data: res.data,
        statusCode: res.code,
        error: res.error,
        fields: const {'lines': List},
      ),
    );
  }

  /// Builds script log SSE URI for live tailing.
  Uri buildScriptLogStreamUri(
    String scriptName, {
    String? cursor,
    int limitLines = 200,
    int limitBytes = 131072,
  }) {
    final base = _baseUri();
    final query = <String, String>{
      'limit_lines': limitLines.toString(),
      'limit_bytes': limitBytes.toString(),
    };
    final normalizedCursor = cursor?.trim();
    if (normalizedCursor != null && normalizedCursor.isNotEmpty) {
      query['cursor'] = normalizedCursor;
    }
    return base.replace(
      pathSegments: [
        ...base.pathSegments.where((segment) => segment.isNotEmpty),
        'logs',
        scriptName,
        'stream',
      ],
      queryParameters: query,
    );
  }

  /// Loads one page of error logs.
  Future<ScriptErrorLogList> getScriptErrorLogs({
    String? date,
    String? scriptName,
    int limit = 100,
    String? cursor,
  }) async {
    final query = <String, dynamic>{'limit': limit};
    final normalizedDate = date?.trim();
    if (normalizedDate != null && normalizedDate.isNotEmpty) {
      query['date'] = normalizedDate;
    }
    final normalizedScript = scriptName?.trim();
    final backend = address;
    var pageCursor = cursor?.trim();
    final visited = <String>{if (pageCursor != null) pageCursor};
    while (true) {
      if (pageCursor != null && pageCursor.isNotEmpty) {
        query['cursor'] = pageCursor;
      }
      final res = await request(
        () => get(
          '/logs/errors',
          queryParameters: query,
          options: _noCacheOptions(),
        ),
      );
      if (address != backend) {
        throw const LogApiException('读取错误日志列表', '后端已切换，请刷新');
      }
      final page = ScriptErrorLogList.fromJson(
        requireLogJsonResponse(
          operation: '读取错误日志列表',
          success: res.isSuccess,
          data: res.data,
          statusCode: res.code,
          error: res.error,
          fields: const {'items': List},
        ),
      );
      final items = <ScriptErrorLogItem>[];
      // 仅对旧记录补查所属实例，限制同时读取的详情数量。
      for (var offset = 0; offset < page.items.length; offset += 4) {
        final batch = page.items.skip(offset).take(4).toList();
        final resolved = await Future.wait(
          batch.map(
            (item) => _errorOwnership.resolve(
              item,
              backend: backend,
              loadDetail: (id) => getScriptErrorLogDetail(
                id,
                logLimitBytes: 65536,
                preview: true,
              ),
            ),
          ),
        );
        for (final item in resolved) {
          if (normalizedScript == null || normalizedScript.isEmpty) {
            items.add(item);
          } else if (errorLogBelongsInView(item, normalizedScript)) {
            items.add(
              item.scriptName == normalizedScript
                  ? item
                  : item.withScriptName(null),
            );
          }
        }
      }
      final next = page.nextCursor;
      if (page.hasMore &&
          (next == null ||
              next.isEmpty ||
              next == pageCursor ||
              visited.contains(next))) {
        throw const LogApiException('读取错误日志列表', '服务器返回的翻页游标无效');
      }
      if (items.isNotEmpty || !page.hasMore) {
        return ScriptErrorLogList(
          date: page.date,
          scriptName: normalizedScript,
          items: items,
          nextCursor: next,
          hasMore: page.hasMore,
        );
      }
      // 整页都来自其他配置时继续翻页，避免漏掉后面的错误。
      visited.add(next!);
      pageCursor = next;
    }
  }

  /// 列表只预览首尾，详情按 UTF-8 边界续读，老后端没有偏移字段时保留截断提示。
  Future<ScriptErrorLogDetail> getScriptErrorLogDetail(
    String errorId, {
    int logLimitBytes = 1048576,
    bool preview = false,
    bool forExport = false,
  }) async {
    final backend = address;
    Future<Map<String, dynamic>> read(int? offset) async {
      final res = await request(
        () => get(
          '/logs/errors/${Uri.encodeComponent(errorId)}',
          queryParameters: {
            'log_limit_bytes': logLimitBytes,
            if (offset != null) 'log_offset_bytes': offset,
          },
          options: _noCacheOptions(),
        ),
      );
      final data = requireLogJsonResponse(
        operation: '读取错误日志详情',
        success: res.isSuccess,
        data: res.data,
        statusCode: res.code,
        error: res.error,
        fields: const {'id': String, 'log': Map, 'images': List},
      );
      if (address != backend || data['id'] != errorId) {
        throw const LogApiException('读取错误日志详情', '后端或错误记录已切换，请重新选择');
      }
      final log = data['log'] as Map;
      if (log['content'] is! String ||
          log['size'] is! int ||
          log['size'] < 0 ||
          log['truncated'] is! bool ||
          (data['images'] as List).any(
            (item) =>
                item is! Map ||
                item['name'] is! String ||
                (item['name'] as String).isEmpty,
          )) {
        throw const LogApiException('读取错误日志详情', '日志内容或截图信息无效');
      }
      if (log['offset'] != null &&
          (log['offset'] != offset ||
              (log['truncated'] == false &&
                  (log['next_offset'] != null ||
                      utf8.encode(log['content'] as String).length !=
                          log['size'])))) {
        throw const LogApiException('读取错误日志详情', '日志长度或起始位置不符');
      }
      return data;
    }

    final first = await read(preview ? null : 0);
    final log = first['log'] as Map;
    if (preview || log['offset'] == null || log['truncated'] == false) {
      return ScriptErrorLogDetail.fromJson(first);
    }
    final size = log['size'] as int;
    // 超大文件只在明确导出时完整拼接，列表和详情页保持有限的渲染量。
    if (!forExport && size > 8 * 1024 * 1024) {
      return ScriptErrorLogDetail.fromJson(await read(null));
    }
    final content = StringBuffer();
    var offset = 0;
    var part = log;
    while (true) {
      final next = part['next_offset'];
      if (part['offset'] != offset ||
          part['size'] != size ||
          (next != null &&
              (next is! int ||
                  next <= offset ||
                  next >= size ||
                  next - offset > logLimitBytes ||
                  next - offset < logLimitBytes - 3)) ||
          (next == null && size - offset > logLimitBytes)) {
        throw const LogApiException('续读日志', '文件大小或分段位置已变化，请重新打开');
      }
      final text = part['content'] as String;
      if (offset + utf8.encode(text).length != (next ?? size)) {
        throw const LogApiException('续读日志', '实际内容与分段字节数不符，请重新打开');
      }
      content.write(text);
      if (next == null) break;
      offset = next as int;
      part = (await read(offset))['log'] as Map;
    }
    first['log'] = <String, dynamic>{
      ...Map<String, dynamic>.from(log),
      'content': content.toString(),
      'truncated': false,
      'has_tail': true,
      'next_offset': null,
    };
    return ScriptErrorLogDetail.fromJson(first);
  }

  /// Downloads one error image as bytes.
  Future<ScriptErrorImageBytes> getScriptErrorImage(
    String errorId,
    String imageName,
  ) async {
    final response = await NetOptions.instance.dio.get<dynamic>(
      '/logs/errors/${Uri.encodeComponent(errorId)}/images/${Uri.encodeComponent(imageName)}',
      options: _noCacheOptions(responseType: ResponseType.bytes),
    );
    return ScriptErrorImageBytes(
      fileName: imageName,
      bytes: requireLogImageResponse(response.data, response.statusCode),
    );
  }

  /// Resolves the absolute image URI for display widgets.
  String buildScriptErrorImageUrl(String errorId, String imageName) {
    final base = _baseUri();
    return base
        .replace(
          pathSegments: [
            ...base.pathSegments.where((segment) => segment.isNotEmpty),
            'logs',
            'errors',
            errorId,
            'images',
            imageName,
          ],
        )
        .toString();
  }

  Options _noCacheOptions({ResponseType? responseType}) {
    // 请求跨隔离区传递，避免捕获文件缓存的锁。
    final cacheOptions = CacheOptions(
      store: MemCacheStore(),
      policy: CachePolicy.noCache,
    );
    return Options(
      extra: cacheOptions.toExtra(),
      headers: const {'Cache-Control': 'no-cache', 'Pragma': 'no-cache'},
      responseType: responseType,
    );
  }

  Uri _baseUri() {
    final normalized = address.trim().isEmpty
        ? ApiClient._defaultAddress
        : address.trim();
    return Uri.parse(normalized);
  }
}
