import 'package:flutter_test/flutter_test.dart';
import 'package:vaulton/core/workflow_models.dart';

void main() {
  test('workflow requests preserve task options and dependencies', () {
    final definition = WorkflowDefinition.fromJson({
      'id': 'workflow',
      'name': 'Daily',
      'version': 2,
      'enabled': true,
      'cron': '0 2 * * *',
      'timeZone': 'UTC',
      'tasks': [
        {
          'id': 'backup',
          'repoId': 'repo',
          'options': {'mode': 'backup', 'dataId': 'data', 'path': '/'},
          'dependsOn': [],
        },
        {
          'id': 'check',
          'repoId': 'repo',
          'options': {'mode': 'check'},
          'dependsOn': ['backup'],
        },
      ],
    });
    expect(definition.tasks.last.mode, 'check');
    expect(definition.toRequest()['tasks'][1]['dependsOn'], ['backup']);
    expect(definition.toRequest()['version'], 2);
  });

  test('run detail retains linked job and terminal state', () {
    final detail = WorkflowRunDetail.fromJson({
      'run': {'id': 'run', 'state': 'Failed'},
      'tasks': [],
      'taskRuns': [
        {'taskId': 'check', 'state': 'Failed', 'jobId': 'job'},
      ],
    });
    expect(detail.run.active, false);
    expect(detail.taskRuns.single.jobId, 'job');
  });
}
