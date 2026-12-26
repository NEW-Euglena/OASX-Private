part of 'script_log_browser_controller.dart';

extension ScriptLogBrowserStreamX on ScriptLogBrowserController {
  /// Starts the live info log stream.
  Future<void> startStream(int requestId) async {
    if (!isRequestActive(requestId)) {
      return;
    }
    Uri latestUri() => ApiClient().buildScriptLogStreamUri(
      scriptName,
      cursor: liveCursor,
      limitLines: kAutoScrollLogWindowLineLimit,
    );
    streamClient = ApiSseClient(
      url: latestUri(),
      urlProvider: latestUri,
      onEvent: (event) {
        if (isRequestActive(requestId)) handleStreamEvent(event);
      },
      onStateChanged: (state, message) {
        if (isRequestActive(requestId)) handleStreamState(state, message);
      },
    );
    unawaited(streamClient?.connect());
  }

  /// Stops the current live stream.
  Future<void> stopStream() async {
    final client = streamClient;
    streamClient = null;
    streamStatus.value = ScriptLogStreamStatus.idle;
    unawaited(client?.dispose());
  }

  /// Updates stream status from the generic SSE client.
  void handleStreamState(ApiSseConnectionState state, String? message) {
    streamStatus.value = switch (state) {
      ApiSseConnectionState.connecting => ScriptLogStreamStatus.connecting,
      ApiSseConnectionState.connected => ScriptLogStreamStatus.connected,
      ApiSseConnectionState.reconnecting => ScriptLogStreamStatus.reconnecting,
      ApiSseConnectionState.error => ScriptLogStreamStatus.error,
    };
    if (message != null && message.trim().isNotEmpty) {
      infoError.value = message;
    }
  }

  /// Parses one SSE event.
  void handleStreamEvent(ApiSseEvent event) {
    final payload = event.data.trim();
    if (payload.isEmpty) {
      return;
    }
    try {
      final data = jsonDecode(payload) as Map<String, dynamic>;
      switch (event.name.trim()) {
        case 'ready':
        case 'heartbeat':
        case 'rotate':
          if (data['cursor'] is! String || (data['cursor'] as String).isEmpty) {
            throw const FormatException('实时日志缺少游标');
          }
          updateLiveCursor(data['cursor']);
          break;
        case 'append':
          appendLiveLines(data);
          break;
        case 'snapshot':
          throw const FormatException('日志接口没有返回实时事件流');
        case 'error':
          if (data['code'] == 'LOG_CURSOR_STALE') {
            unawaited(refreshLatest());
            return;
          }
          infoError.value = data['message']?.toString() ?? payload;
          streamStatus.value = ScriptLogStreamStatus.error;
          break;
      }
    } catch (error) {
      // 格式错误后不继续消费心跳，防止新游标掩盖被丢弃的内容。
      unawaited(stopStream());
      infoError.value = '实时日志格式异常，请刷新日志';
      streamStatus.value = ScriptLogStreamStatus.error;
      printError(info: 'log[$scriptName] parse stream event: $error');
    }
  }

  /// Appends lines from an SSE append event.
  void appendLiveLines(Map<String, dynamic> data) {
    final rawLines = requireLogLines(data['lines']);
    if (data['next_cursor'] is! String ||
        (data['next_cursor'] as String).isEmpty) {
      throw const LogApiException('更新运行日志', '缺少下一页游标');
    }
    final parsed = rawLines
        .whereType<Map>()
        .map((item) => ScriptLogLine.fromJson(item.cast<String, dynamic>()))
        .toList();
    if (parsed.isNotEmpty) {
      final freshLines = parsed
          .where((line) => _lineKeys.add(line.key))
          .toList();
      if (freshLines.isNotEmpty) {
        lines.addAll(freshLines);
        for (final line in freshLines) {
          final score = _scoreScriptLogLineWidth(line.text);
          if (score > maxLineWidthScore) {
            maxLineWidthScore = score;
          }
        }
        trimToLiveWindow();
      }
    }
    updateLiveCursor(data['next_cursor']);
    if (autoScroll.value) {
      syncBottomAfterFrame();
    }
  }

  /// Updates the live cursor if the event carries one.
  void updateLiveCursor(dynamic cursor) {
    final value = cursor?.toString() ?? '';
    if (value.isNotEmpty) {
      liveCursor = value;
      infoError.value = '';
      streamStatus.value = ScriptLogStreamStatus.connected;
    }
  }
}
