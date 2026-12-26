import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:oasx/modules/home/controllers/dashboard_controller.dart';
import 'package:oasx/modules/home/widgets/log_center_panel.dart';

/// 底部与侧栏共享日志会话，同一时间只绑定一个可滚动的视口。
class WorkbenchLogDock extends StatefulWidget {
  const WorkbenchLogDock({
    super.key,
    required this.controller,
    required this.child,
    this.panel,
  });
  final HomeDashboardController controller;
  final Widget child;
  @visibleForTesting
  final Widget? panel;

  @override
  State<WorkbenchLogDock> createState() => _WorkbenchLogDockState();
}

class _WorkbenchLogDockState extends State<WorkbenchLogDock> {
  double? _drag;
  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return LayoutBuilder(
      builder: (context, box) => Obx(() {
        final below = controller.dockLogsBelow.value;
        final compact = below && box.maxHeight < 620;
        final maximum = (box.maxHeight - 420).clamp(180.0, 1200.0);
        final height = (_drag ?? controller.logHeight.value).clamp(
          180.0,
          maximum,
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              bottom: below && !compact ? height + 10 : 0,
              child: Offstage(offstage: compact, child: widget.child),
            ),
            if (below && !compact)
              Positioned(
                left: 0,
                right: 0,
                bottom: height,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeUpDown,
                  child: GestureDetector(
                    key: const ValueKey('log-divider'),
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragUpdate: (details) => setState(() {
                      _drag = ((_drag ?? height) - details.delta.dy).clamp(
                        180.0,
                        maximum,
                      );
                    }),
                    onVerticalDragCancel: () => setState(() => _drag = null),
                    onVerticalDragEnd: (_) {
                      controller.setLogHeight(_drag ?? height);
                      setState(() => _drag = null);
                    },
                    child: const SizedBox(
                      height: 10,
                      child: Center(
                        child: SizedBox(
                          width: 56,
                          child: Divider(thickness: 3),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (below)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: compact ? box.maxHeight : height,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    child:
                        widget.panel ??
                        WorkbenchLogPanel(controller: controller, docked: true),
                  ),
                ),
              ),
          ],
        );
      }),
    );
  }
}

class WorkbenchLogPanel extends StatelessWidget {
  const WorkbenchLogPanel({
    super.key,
    required this.controller,
    this.docked = false,
  });
  final HomeDashboardController controller;
  final bool docked;
  @override
  Widget build(BuildContext context) => Obx(() {
    if (!docked && controller.dockLogsBelow.value) {
      return Center(
        child: TextButton.icon(
          onPressed: () => controller.setLogsBelow(false),
          icon: const Icon(Icons.open_in_browser_rounded),
          label: const Text('将底部日志移回这里'),
        ),
      );
    }
    final script = controller.logScriptName;
    final pinned = controller.pinnedLogScript.value;
    final names = controller.orderedScripts.map((model) => model.name).toList();
    final fixed = names.contains(pinned);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: PopupMenuButton<String>(
                tooltip: '选择日志实例',
                initialValue: fixed ? pinned : '',
                onSelected: (value) => controller.pinnedLogScript.value = value,
                itemBuilder: (_) => [
                  const PopupMenuItem(value: '', child: Text('跟随当前实例')),
                  for (final name in names)
                    PopupMenuItem(value: name, child: Text('固定到 $name')),
                ],
                child: Row(
                  children: [
                    Icon(
                      fixed ? Icons.push_pin_outlined : Icons.sync_rounded,
                      size: 16,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        script.isEmpty
                            ? '选择实例'
                            : '${fixed ? "固定" : "跟随"} · $script',
                        style: Theme.of(context).textTheme.labelLarge,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const Icon(Icons.arrow_drop_down),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: docked ? '移回日志页' : '固定在底部',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                docked ? Icons.close_rounded : Icons.vertical_align_bottom,
                size: 18,
              ),
              onPressed: () => controller.setLogsBelow(!docked),
            ),
          ],
        ),
        Expanded(
          child: script.isEmpty
              ? const Center(child: Text('暂无可用的实例'))
              : LogCenterPanel(scriptName: script),
        ),
      ],
    );
  });
}
