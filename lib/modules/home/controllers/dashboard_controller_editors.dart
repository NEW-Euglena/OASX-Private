part of 'dashboard_controller.dart';

/// 同一实例的同一任务共享一个编辑器，其余标签各自保留草稿。
class WorkbenchEditor {
  WorkbenchEditor(this.script, this.task, this.source);
  final String script;
  final String task;
  HomeTaskParameterEntrySource source;
  final editor = ArgsController();
  Future<void>? loaded;
  int revision = 0;

  Future<void> load(HomeDashboardController dashboard, {bool reload = false}) {
    final scope = dashboard.linkedScopeScriptsFor(script);
    if (reload) {
      revision++;
      loaded = null;
    }
    if (loaded != null) {
      editor.updateScopeScripts(scope, config: script);
      return loaded!;
    }
    return loaded = editor.loadGroups(
      config: script,
      task: task,
      stagingMode: true,
      scopeScripts: scope,
      saveArgumentOverride: (config, task, group, argument, type, value) =>
          dashboard.applyLinkedSetArgument(
            config: config,
            task: task,
            group: group,
            argument: argument,
            type: type,
            value: value,
          ),
    );
  }
}

extension HomeDashboardEditors on HomeDashboardController {
  WorkbenchEditor? editorFor(String script, String task) => editorTabs
      .firstWhereOrNull((item) => item.script == script && item.task == task);

  WorkbenchEditor? get activeEditor =>
      editorFor(activeScriptName.value, activeTaskName.value);

  void activateEditor(WorkbenchEditor tab) {
    if (!editorTabs.contains(tab) ||
        !_scriptService.scriptModelMap.containsKey(tab.script)) {
      return;
    }
    setActiveScript(tab.script);
    openTaskParameters(tab.task, source: tab.source);
    showWorkspacePage();
  }

  bool removeEditor(WorkbenchEditor tab, {bool discard = false}) {
    if (tab.editor.isSavingDraft.value ||
        (tab.editor.hasDraftChanges && !discard)) {
      return false;
    }
    if (activeEditor == tab) unawaited(closeTaskParameters());
    if (editorTabs.remove(tab)) tab.editor.dispose();
    return true;
  }

  void removeScriptEditors(String script) {
    for (final tab
        in editorTabs.where((tab) => tab.script == script).toList()) {
      removeEditor(tab, discard: true);
    }
    if (pinnedLogScript.value == script) pinnedLogScript.value = '';
  }

  String get logScriptName {
    final pinned = pinnedLogScript.value;
    return pinned.isNotEmpty &&
            _scriptService.scriptModelMap.containsKey(pinned)
        ? pinned
        : activeScriptName.value;
  }
}
