import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaulton/core/models.dart';
import 'package:vaulton/features/workflows/workflow_editor.dart';

import '../../support/test_harness.dart';

void main() {
  for (final width in [320.0, 390.0, 768.0, 1280.0]) {
    testWidgets('task editing works at ${width.toInt()} pixels', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final point = Point(
        id: 'p',
        rootId: 'r',
        name: 'Point',
        maxBytes: 1,
        usedBytes: 0,
        isReady: true,
        isError: false,
      );
      final api = FakeVaulton(points: [point])..repoList = [point];
      await tester.pumpWidget(
        await pumpTestApp(const WorkflowEditor(), api: api),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Task'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Backup Repository').last);
      await tester.pumpAndSettle();
      expect(find.text('Repository'), findsOneWidget);
      expect(find.text('Data Point'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('copy fields fit at ${width.toInt()} pixels', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = FakeVaulton(points: []);
      await tester.pumpWidget(
        await pumpTestApp(const WorkflowEditor(), api: api),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Task'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy Between Data Points').last);
      await tester.pumpAndSettle();
      expect(find.text('Source Data Point'), findsOneWidget);
      expect(find.text('Destination Data Point'), findsOneWidget);
      expect(find.text('Source Path'), findsOneWidget);
      expect(find.text('Destination Path'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
