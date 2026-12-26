import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:oasx/modules/home/controllers/dashboard_controller.dart';
import 'package:oasx/modules/home/widgets/windows_tool_pane.dart';
import 'package:oasx/utils/platform_utils.dart';

/// 在切换工具时保持主工作台和已打开的工具页，不重复创建截图会话。
class WorkbenchFrame extends StatefulWidget {
  const WorkbenchFrame({
    super.key,
    required this.controller,
    required this.child,
  });
  final HomeDashboardController controller;
  final Widget child;
  @override
  State<WorkbenchFrame> createState() => _WorkbenchFrameState();
}

class _WorkbenchFrameState extends State<WorkbenchFrame> {
  final _tools = <WorkbenchTool, GlobalKey<WindowsToolPaneState>>{};
  WorkbenchTool? _active;

  Future<void> _open(WorkbenchTool tool) async {
    if (!PlatformUtils.isWindows && !WindowsToolPane.hasPreview) {
      final ok = await tool.openExternal(
        Theme.of(context).brightness == Brightness.dark,
      );
      if (!ok && mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('无法打开工具，请检查后端地址')));
      }
      return;
    }
    setState(() {
      _tools.putIfAbsent(tool, () => GlobalKey<WindowsToolPaneState>());
      _active = tool;
    });
  }

  Future<void> _close(WorkbenchTool tool) async {
    final pane = _tools[tool]?.currentState;
    if (pane != null && !await pane.confirmClose()) return;
    if (!mounted) return;
    setState(() {
      _tools.remove(tool);
      if (_active == tool) _active = null;
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      WorkbenchTabs(
        controller: widget.controller,
        tools: _tools.keys.toList(),
        activeTool: _active,
        onOpenTool: _open,
        onCloseTool: _close,
        onHome: () => setState(() => _active = null),
      ),
      Expanded(
        child: IndexedStack(
          index: _active == null
              ? 0
              : _tools.keys.toList().indexOf(_active!) + 1,
          sizing: StackFit.expand,
          children: [
            widget.child,
            for (final item in _tools.entries)
              WindowsToolPane(key: item.value, tool: item.key),
          ],
        ),
      ),
    ],
  );
}

class WorkbenchTabs extends StatelessWidget {
  const WorkbenchTabs({
    super.key,
    required this.controller,
    this.tools = const [],
    this.activeTool,
    this.onOpenTool,
    this.onCloseTool,
    this.onHome,
  });
  final HomeDashboardController controller;
  final List<WorkbenchTool> tools;
  final WorkbenchTool? activeTool;
  final ValueChanged<WorkbenchTool>? onOpenTool, onCloseTool;
  final VoidCallback? onHome;

  Future<void> _close(BuildContext context, WorkbenchEditor tab) async {
    if (tab.editor.isSavingDraft.value) return;
    if (tab.editor.hasDraftChanges) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('关闭 ${tab.script} · ${tab.task.tr}'),
          content: const Text('这个标签里还有未保存的参数。关闭后将放弃这些修改。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('继续编辑'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('放弃修改'),
            ),
          ],
        ),
      );
      if (discard != true) return;
    }
    controller.removeEditor(tab, discard: true);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget tab(
      String label,
      bool active,
      VoidCallback select,
      VoidCallback? close, {
      bool dirty = false,
    }) {
      return Padding(
        padding: const EdgeInsets.only(right: 4),
        child: Material(
          color: active
              ? colors.secondaryContainer
              : colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(9),
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: select,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(width: 10),
                if (dirty)
                  Padding(
                    padding: const EdgeInsets.only(right: 5),
                    child: Tooltip(
                      message: '有未保存的修改',
                      child: Icon(Icons.circle, size: 7, color: colors.primary),
                    ),
                  ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 180),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
                IconButton(
                  tooltip: '关闭标签',
                  icon: const Icon(Icons.close_rounded, size: 16),
                  onPressed: close,
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Material(
      color: Colors.transparent,
      child: SizedBox(
        height: 44,
        child: Obx(() {
          final active = controller.activeEditor;
          final below = controller.dockLogsBelow.value;
          return Row(
            children: [
              IconButton(
                tooltip: '返回工作台',
                icon: const Icon(Icons.dashboard_outlined, size: 20),
                onPressed: () {
                  onHome?.call();
                  controller.setActiveWorkbenchTabValue(
                    HomeWorkbenchTab.status,
                  );
                },
              ),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final editor in controller.editorTabs)
                        tab(
                          '${editor.script} · ${editor.task.tr}',
                          activeTool == null && active == editor,
                          () {
                            onHome?.call();
                            controller.activateEditor(editor);
                          },
                          editor.editor.isSavingDraft.value
                              ? null
                              : () => _close(context, editor),
                          dirty: editor.editor.hasDraftChanges,
                        ),
                      for (final tool in tools)
                        tab(
                          tool.label,
                          activeTool == tool,
                          () => onOpenTool?.call(tool),
                          () => onCloseTool?.call(tool),
                        ),
                      TextButton.icon(
                        onPressed: () {
                          onHome?.call();
                          controller.clearActiveTask();
                          controller.setActiveWorkbenchTabValue(
                            HomeWorkbenchTab.tasks,
                          );
                          controller.showWorkspacePage();
                        },
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('任务'),
                      ),
                    ],
                  ),
                ),
              ),
              for (final tool in WorkbenchTool.values)
                IconButton(
                  tooltip: tool.label,
                  icon: Icon(tool.icon, size: 20),
                  onPressed: () => onOpenTool?.call(tool),
                  visualDensity: VisualDensity.compact,
                ),
              IconButton(
                tooltip: below ? '收起底部日志' : '打开独立日志',
                icon: Icon(
                  Icons.vertical_split_outlined,
                  size: 20,
                  color: below ? colors.primary : null,
                ),
                onPressed: () {
                  onHome?.call();
                  controller.setLogsBelow(!below);
                },
              ),
              PopupMenuButton<String>(
                tooltip: '工作台选项',
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'reset', child: Text('恢复默认布局')),
                  for (final tool in WorkbenchTool.values)
                    PopupMenuItem(
                      value: tool.id,
                      child: Text('在浏览器打开${tool.label}'),
                    ),
                ],
                onSelected: (value) async {
                  if (value == 'reset') {
                    controller.resetWorkbenchLayout();
                    return;
                  }
                  final tool = WorkbenchTool.fromId(value);
                  if (tool == null) return;
                  final opened = await tool.openExternal(
                    Theme.of(context).brightness == Brightness.dark,
                  );
                  if (!opened && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('请检查 OAS 后端连接')),
                    );
                  }
                },
              ),
            ],
          );
        }),
      ),
    );
  }
}
