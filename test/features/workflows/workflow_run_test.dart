import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaulton/core/workflow_models.dart';
import 'package:vaulton/features/workflows/workflows_page.dart';

import '../../support/test_harness.dart';

class _RunApi extends FakeVaulton {
  bool cancelled = false;

  @override
  Future<WorkflowRunDetail> workflowRun(String id) async => WorkflowRunDetail(
    WorkflowRun(
      id: id,
      definitionId: 'definition',
      state: cancelled ? 'Cancelled' : 'Running',
      cancelRequested: cancelled,
      version: 1,
    ),
    const [
      WorkflowTask(id: 'backup', repoId: 'repo', options: {'mode': 'backup'}),
      WorkflowTask(
        id: 'check',
        repoId: 'repo',
        options: {'mode': 'check'},
        dependsOn: ['backup'],
      ),
    ],
    const [
      WorkflowTaskRun(taskId: 'backup', state: 'Running', jobId: 'job'),
      WorkflowTaskRun(taskId: 'check', state: 'Waiting'),
    ],
  );

  @override
  Future<void> cancelWorkflowRun(String id) async => cancelled = true;
}

void main() {
  testWidgets('run detail shows dependencies and requests cancellation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _RunApi();
    await tester.pumpWidget(
      await pumpTestApp(const WorkflowRunPage(id: 'run'), api: api),
    );
    await tester.pumpAndSettle();
    expect(find.text('After backup', findRichText: true), findsNothing);
    expect(find.byTooltip('Open Job'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(api.cancelled, isTrue);
    expect(find.text('Cancelled'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
