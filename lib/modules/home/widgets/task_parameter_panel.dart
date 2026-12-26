import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:oasx/modules/args/index.dart';
import 'package:oasx/modules/home/controllers/dashboard_controller.dart';
import 'package:oasx/modules/home/models/config_model.dart';
import 'package:oasx/modules/home/widgets/task_json_transfer_actions.dart';
import 'package:oasx/translation/i18n_content.dart';

class TaskParameterPanel extends StatefulWidget {
  const TaskParameterPanel({
    super.key,
    required this.controller,
    required this.scriptModel,
    required this.onBack,
  });

  final HomeDashboardController controller;
  final ScriptModel scriptModel;
  final Future<void> Function() onBack;

  @override
  State<TaskParameterPanel> createState() => _TaskParameterPanelState();
}

class _TaskParameterPanelState extends State<TaskParameterPanel> {
  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final tab = widget.controller.activeEditor;
      if (tab == null || tab.script != widget.scriptModel.name) {
        return const SizedBox.shrink();
      }
      final scriptName = tab.script;
      final taskName = tab.task;
      final dragPayload = widget.controller.activeDragPayload.value;
      final canDragGroups = widget.controller.canUseDesktopDragCopy;
      final future = tab.load(widget.controller);
      final loadKey = '$scriptName/$taskName/${tab.revision}';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () async {
                  await widget.onBack();
                },
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  taskName.tr,
                  style: Theme.of(context).textTheme.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TaskJsonTransferActions(
                configName: scriptName,
                taskName: taskName,
                key: ObjectKey(tab),
                editor: tab.editor,
                onImported: () async {
                  if (!mounted) return;
                  final reload = tab.load(widget.controller, reload: true);
                  setState(() {});
                  await reload;
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: FutureBuilder<void>(
              key: ValueKey(loadKey),
              future: future,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Text('${I18n.error.tr}: ${snapshot.error}'),
                  );
                }
                return Args(
                  key: ValueKey<String>('args-$loadKey'),
                  argsController: tab.editor,
                  scriptName: scriptName,
                  taskName: taskName,
                  groupDraggable: canDragGroups,
                  stagingMode: true,
                  activeDragPayload: dragPayload,
                  groupDragPayloadBuilder: canDragGroups
                      ? (groupName) => widget.controller.buildGroupDragPayload(
                          sourceConfig: scriptName,
                          taskName: taskName,
                          groupName: groupName,
                        )
                      : null,
                  onGroupDragStarted: widget.controller.startConfigDrag,
                  onGroupDragEnded: widget.controller.clearConfigDrag,
                  onCancel: () async {
                    widget.controller.removeEditor(tab);
                    await widget.controller.closeTaskParameters();
                  },
                );
              },
            ),
          ),
        ],
      );
    });
  }
}
