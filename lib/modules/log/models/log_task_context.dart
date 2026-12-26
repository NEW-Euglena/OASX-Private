import 'package:get/get.dart';
import 'package:oasx/translation/i18n.dart';

final _spacing = RegExp(r'[\s_]');
final _taskKey = RegExp(r'^[A-Z]');
final _localTitles = <String, String>{
  ...Messages().all_cn_translate,
  'Chess': '百鬼棋局',
};

/// 在界面取值时才应用翻译，避免解析隔离区读取或缓存过期的后端词条。
String canonicalLogTask(String value) {
  String normalize(String text) => text.replaceAll(_spacing, '').toUpperCase();
  final normalized = normalize(value);
  for (final translations in [...Get.translations.values, _localTitles]) {
    for (final entry in translations.entries) {
      if (normalize(entry.key) == normalized ||
          (entry.value == value && _taskKey.hasMatch(entry.key))) {
        return entry.key;
      }
    }
  }
  return value;
}

String logTaskLabel(String key) {
  final label = key.tr;
  return label == key ? _localTitles[key] ?? key : label;
}

/// 只认调度器、任务头和任务模块路径，跳过战斗、结算等子标题。
class LogTaskContext {
  static final _explicit = RegExp(
    r'\[(?:Task|任务)\]\s+([\w\u4e00-\u9fff]+)(?:\s*[(（]|$)|'
    r'(?:Scheduler:\s*Start task|(?:调度器[：:]\s*)?开始任务)\s*[：:]?\s*[`"\x27]?([\w\u4e00-\u9fff]+)',
  );
  static final _rule = RegExp(r'^═{15,}$');
  static final _title = RegExp(r'^─{10,}\s*(.*?)\s*─{10,}$');
  static final _module = RegExp(r'tasks[/\\]([^/\\]+)[/\\]script_task\.py');
  String? _task;
  String? _fallback;
  String? get task => _task ?? _fallback;
  bool _separator = false;
  String? _heading;

  void consume(String line) {
    final trimmed = line.trim();
    if (_rule.hasMatch(trimmed)) {
      if (_heading != null) {
        final title = _heading!;
        _task = title.toUpperCase() == 'START' || title == '启动' ? null : title;
        _fallback = null;
      }
      _heading = null;
      _separator = true;
      return;
    }
    _heading = _separator ? _title.firstMatch(trimmed)?.group(1)?.trim() : null;
    _separator = false;
    final explicit = _explicit.firstMatch(trimmed);
    if (explicit != null) {
      _task = explicit.group(1) ?? explicit.group(2);
    }
    if (line.contains('module_path:') || trimmed.startsWith('File ')) {
      final path = _module.firstMatch(line);
      if (path != null) _fallback = path.group(1);
    }
  }
}
