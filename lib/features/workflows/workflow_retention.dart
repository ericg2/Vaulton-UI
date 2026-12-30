import '../../core/models.dart';
import '../../core/workflow_models.dart';

/// Describes the repositories and rules affected by retention tasks.
String retentionScope(
  List<WorkflowTask> tasks, {
  Map<String, String> repositoryNames = const {},
}) {
  const labels = {
    'keepLast': 'Keep last',
    'keepHourly': 'Keep hourly',
    'keepDaily': 'Keep daily',
    'keepWeekly': 'Keep weekly',
    'keepMonthly': 'Keep monthly',
    'keepYearly': 'Keep yearly',
    'keepWithinDays': 'Keep within days',
    'reserveBytes': 'Reserve bytes',
    'reservePercent': 'Reserve percent',
  };
  return tasks
      .where((t) => t.mode == 'retention')
      .map((task) {
        final policy = toJson(task.options['policy']);
        final rules = labels.entries
            .where((e) => (policy[e.key] is num) && policy[e.key] > 0)
            .map((e) => '${e.value} ${policy[e.key]}')
            .join(', ');
        return '${repositoryNames[task.repoId] ?? task.repoId} · ${rules.isEmpty ? 'No rules' : rules}';
      })
      .join('\n');
}
