import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oasx/api/api_interceptor.dart';
import 'package:oasx/api/update_info_model.dart';
import 'package:oasx/modules/home/updater_view.dart';
import 'package:oasx/modules/server/widgets/deploy_yaml_editor.dart';

void main() {
  test('下载接口的字节响应取出实际错误，不泄漏验证请求的原始输入', () {
    expect(apiErrorMessage(utf8.encode('{"detail":{"message":"找不到下载包"}}')),
        '找不到下载包');
    expect(apiErrorMessage(utf8.encode('连接已中断')), '连接已中断');
    expect(apiErrorMessage({'detail': [{'msg': '请输入数字', 'input': '隐私字段'}]}),
        '请输入数字');
  });

  testWidgets('版本信息不可用时可重试，单次更新期间不可重复点击', (tester) async {
    var loads = 0;
    var updates = 0;
    final pending = Completer<void>();
    final commit = ['12345678', '作者', '2026', '测试'];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: UpdaterView(
      load: () async {
        if (++loads == 1) return UpdateInfoModel();
        return UpdateInfoModel(isUpdate: true, branch: 'mine',
            currentCommit: commit, latestCommit: commit, commit: [commit]);
      },
      execute: () {
        updates++;
        return pending.future;
      },
    ))));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    expect(loads, 2);
    final button = find.byKey(const ValueKey('oas-update'));
    expect(tester.getCenter(button).dx, lessThan(800));
    await tester.tap(button);
    await tester.tap(button);
    await tester.pump();
    expect(tester.widget<TextButton>(button).onPressed, isNull);
    expect(updates, 1);
    pending.complete();
    await tester.pumpAndSettle();
    expect(tester.widget<TextButton>(button).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });

  for (final width in [360.0, 920.0]) {
    testWidgets('部署分区切换保留修改，复制和保存包含全部分区 $width', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 620));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = DeployYamlEditorController();
      String? copied, saved;
      controller.onCopy = (value) => copied = value;
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: DeployYamlEditor(
        controller: controller,
        navigation: true,
        content: 'Deploy:\n  Git:\n    Branch: mine\n  Update:\n    Interval: 10\n',
        maxHeight: 540,
        onSave: (value) => saved = value,
      ))));
      await tester.pumpAndSettle();
      expect(find.text('Branch'), findsOneWidget);
      await tester.enterText(find.byType(EditableText).first, 'test');
      await tester.pump();
      expect(controller.hasUnsavedChanges, isTrue);
      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();
      expect(find.text('Interval'), findsOneWidget);
      controller.copy();
      expect(copied, contains('Branch: test'));
      expect(copied, contains('Interval: 10'));
      controller.save();
      expect(saved, copied);
      expect(controller.hasUnsavedChanges, isFalse);
      expect(tester.takeException(), isNull);
    });
  }
}
