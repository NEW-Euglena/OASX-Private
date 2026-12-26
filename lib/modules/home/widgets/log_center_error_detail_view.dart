part of 'log_center_panel.dart';

/// Error detail page with progressive image and log rendering.
class LogCenterErrorDetailView extends StatelessWidget {
  /// Creates one error detail view.
  const LogCenterErrorDetailView({
    super.key,
    required this.controller,
    required this.detailScrollController,
    required this.detailHorizontalScrollController,
  });

  /// Log browser controller.
  final ScriptLogBrowserController controller;

  /// Vertical scroll controller for the detail log list.
  final ScrollController detailScrollController;

  /// Horizontal scroll controller for non-wrapped detail log text.
  final ScrollController detailHorizontalScrollController;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final detail = controller.selectedErrorDetail.value;
      if (detail == null) {
        return _buildLoading(context);
      }
      return _buildDetailScrollView(
        context,
        detail,
        title: _formatDetailTime(detail),
      );
    });
  }

  /// Builds detail header while data is still loading.
  Widget _buildLoading(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(context, _selectedErrorTitle()),
        Expanded(
          child: Center(
            child: controller.errorDetailLoading.value
                ? const CircularProgressIndicator()
                : controller.errorMessage.value.isEmpty
                ? Text(I18n.homeLogSelectError.tr)
                : _buildDetailError(),
          ),
        ),
      ],
    );
  }

  /// Builds a detail header with a back action.
  Widget _buildHeader(BuildContext context, String title, {Widget? trailing}) {
    return Row(
      children: [
        IconButton(
          tooltip: I18n.back.tr,
          onPressed: controller.backToErrorList,
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleSmall),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing],
      ],
    );
  }

  /// Builds the action that scrolls the error detail view to the latest line.
  Widget _buildScrollToBottomButton() {
    return IconButton(
      tooltip: I18n.homeLogScrollToBottom.tr,
      onPressed: _scrollDetailToBottom,
      icon: const Icon(Icons.vertical_align_bottom_rounded),
    );
  }

  Widget _buildDetailError() => _LogRequestError(
    controller.errorMessage.value,
    () => controller.selectError(controller.selectedErrorId.value),
  );

  Widget _buildReportButton() {
    final busy = controller.exportingErrorReport.value;
    return IconButton(
      tooltip: '导出错误报告（Markdown，包含原始日志和截图）',
      onPressed: busy ? null : controller.exportErrorReport,
      icon: busy
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.file_download_outlined),
    );
  }

  Widget _buildSummary(BuildContext context, ScriptErrorLogDetail detail) {
    final summary = controller.selectedErrorSummary.value;
    final canAttach =
        summary != null &&
        detail.scriptName?.isNotEmpty == true &&
        (!detail.log.truncated || detail.log.hasTail) &&
        RegExp(r'^[A-Za-z][A-Za-z0-9_]*$').hasMatch(summary.task);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (controller.errorMessage.value.isNotEmpty) _buildDetailError(),
        if (summary != null) ...[
          SelectableText(
            '${detail.scriptName ?? "归属未确认"} · ${summary.taskTitle} · ${summary.typeTitle}',
            style: theme.textTheme.titleSmall,
          ),
          if (summary.typeTitle != summary.type)
            SelectableText(summary.type, style: theme.textTheme.bodySmall),
        ],
        if (detail.log.truncated)
          Text(
            detail.log.hasTail
                ? '超大日志仅预览首尾。当前仅统计预览中的操作，导出时读取全文。'
                : '后端只返回了日志开头，无法确认最终报错。请更新后端后重新打开。',
            style: TextStyle(color: theme.colorScheme.error),
          ),
        if (canAttach)
          CheckboxListTile(
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            value: controller.includeErrorTaskSettings.value,
            title: const Text('导出时附带当前任务的脱敏设置'),
            onChanged: controller.exportingErrorReport.value
                ? null
                : (value) => controller.includeErrorTaskSettings.value =
                      value ?? false,
          ),
        if (summary != null && summary.actions.isNotEmpty)
          _buildActionPath(context, summary),
      ],
    );
  }

  Widget _buildActionPath(BuildContext context, ErrorLogSummary summary) {
    final actions = summary.actions;
    final recent = actions.length > 30
        ? actions.sublist(actions.length - 30)
        : actions;
    return ExpansionTile(
      key: ValueKey(controller.selectedErrorId.value),
      tilePadding: EdgeInsets.zero,
      title: Text(
        '操作路径 · 点击 ${summary.clickCount} 次 · 滑动 ${summary.swipeCount} 次',
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      children: [
        if (recent.length < actions.length)
          const Text('显示最后 30 次操作，导出报告包含全部操作。'),
        AspectRatio(
          aspectRatio: 16 / 9,
          child: ScriptAnalysisCanvas(
            operations: recent,
            canvasWidth: 1280,
            canvasHeight: 720,
            showClicks: true,
            showSwipes: true,
            showTrajectory: true,
            showGrid: true,
            density: false,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: SelectableText(
            recent
                .map((op) => '${op.timeText}  ${formatErrorAction(op)}')
                .join('\n'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }

  /// Builds the image strip for the selected error detail.
  Widget _buildImages(ScriptErrorLogDetail detail) {
    if (detail.images.isEmpty) {
      return const SizedBox.shrink();
    }
    return SizedBox(
      height: 156,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: detail.images.length,
        separatorBuilder: (context, index) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          return LogCenterErrorImageCard(
            controller: controller,
            detail: detail,
            image: detail.images[index],
          );
        },
      ),
    );
  }

  /// Builds the unified vertical scroll view for the whole detail page.
  Widget _buildDetailScrollView(
    BuildContext context,
    ScriptErrorLogDetail detail, {
    required String title,
  }) {
    return Scrollbar(
      controller: detailScrollController,
      interactive: true,
      thumbVisibility: true,
      child: CustomScrollView(
        controller: detailScrollController,
        slivers: [
          SliverToBoxAdapter(
            child: _buildHeader(
              context,
              title,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [_buildReportButton(), _buildScrollToBottomButton()],
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
          SliverToBoxAdapter(child: _buildSummary(context, detail)),
          SliverToBoxAdapter(child: _buildImages(detail)),
          if (detail.images.isNotEmpty)
            const SliverToBoxAdapter(child: SizedBox(height: 6)),
          ..._buildLogSlivers(context),
        ],
      ),
    );
  }

  /// Formats the selected detail timestamp.
  String _formatDetailTime(ScriptErrorLogDetail detail) {
    return controller.formatErrorTimestamp(detail.timestampMs, detail.time);
  }

  /// Resolves one title for the current selected error.
  String _selectedErrorTitle() {
    final selectedId = controller.selectedErrorId.value;
    final index = controller.errorItems.indexWhere((item) {
      return item.id == selectedId;
    });
    if (index < 0) {
      return controller.selectedErrorTitle.value.isEmpty
          ? I18n.homeLogSelectError.tr
          : controller.selectedErrorTitle.value;
    }
    final item = controller.errorItems[index];
    return controller.formatErrorTimestamp(item.timestampMs, item.time);
  }

  /// Scrolls the detail log viewport to the current bottom edge.
  void _scrollDetailToBottom() {
    if (!detailScrollController.hasClients) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!detailScrollController.hasClients) {
        return;
      }
      final target = detailScrollController.position.maxScrollExtent;
      final distance = (detailScrollController.offset - target).abs();
      if (distance > 400) {
        detailScrollController.jumpTo(target);
        return;
      }
      detailScrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }
}
