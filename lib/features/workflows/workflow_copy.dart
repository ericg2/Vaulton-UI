import '../../core/models.dart';
import '../../core/workflow_models.dart';

/// Describes the source and destination of each server-side copy.
String copyScope(
  List<WorkflowTask> tasks, {
  Map<String, String> pointNames = const {},
}) {
  String location(Json options, String pointKey, String pathKey) {
    final id = toStr(options[pointKey]) ?? 'Not selected';
    return '${pointNames[id] ?? id}:${options[pathKey] ?? '/'}';
  }

  return tasks
      .where((t) => t.mode == 'copy')
      .map(
        (t) =>
            '${location(t.options, 'sourcePointId', 'sourcePath')} → '
            '${location(t.options, 'destinationPointId', 'destinationPath')}',
      )
      .join('\n');
}
