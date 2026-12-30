import 'models.dart';

/// A repository operation and its required successful predecessors.
class WorkflowTask {
  const WorkflowTask({
    required this.id,
    required this.repoId,
    required this.options,
    this.dependsOn = const [],
    this.maxAttempts = 1,
  });

  final String id, repoId;
  final Json options;
  final List<String> dependsOn;
  final int maxAttempts;

  String get mode => toStr(options['mode']) ?? '';

  WorkflowTask copyWith({
    String? repoId,
    Json? options,
    List<String>? dependsOn,
    int? maxAttempts,
  }) => WorkflowTask(
    id: id,
    repoId: repoId ?? this.repoId,
    options: options ?? this.options,
    dependsOn: dependsOn ?? this.dependsOn,
    maxAttempts: maxAttempts ?? this.maxAttempts,
  );

  Json toRequest() => {
    'id': id,
    'repoId': mode == 'copy' ? '00000000-0000-0000-0000-000000000000' : repoId,
    'options': options,
    'dependsOn': dependsOn,
    'maxAttempts': maxAttempts,
  };

  factory WorkflowTask.fromJson(Json json) => WorkflowTask(
    id: toStr(json['id']) ?? '',
    repoId: toStr(json['repoId']) ?? '',
    options: toJson(json['options']),
    dependsOn: toStrList(json['dependsOn']),
    maxAttempts: json['maxAttempts'] == null ? 1 : toInt(json['maxAttempts']),
  );
}

/// A saved workflow definition.
class WorkflowDefinition {
  const WorkflowDefinition({
    required this.id,
    required this.name,
    required this.version,
    required this.enabled,
    required this.tasks,
    this.cron,
    this.timeZone = 'UTC',
    this.failurePolicy = 'Stop',
    this.nextRunAt,
    this.lastRunAt,
    this.lastError,
    this.latestRunId,
    this.latestRunState,
    this.latestRunAt,
  });

  final String id, name, timeZone, failurePolicy;
  final int version;
  final bool enabled;
  final List<WorkflowTask> tasks;
  final String? cron, lastError;
  final DateTime? nextRunAt, lastRunAt;
  final String? latestRunId, latestRunState;
  final DateTime? latestRunAt;

  Json toRequest() => {
    'name': name,
    'failurePolicy': failurePolicy,
    'version': version,
    'enabled': enabled,
    'tasks': tasks.map((t) => t.toRequest()).toList(),
    'cron': cron,
    'timeZone': timeZone,
  };

  factory WorkflowDefinition.fromJson(Json json) => WorkflowDefinition(
    id: toStr(json['id']) ?? '',
    name: toStr(json['name']) ?? '',
    version: toInt(json['version']),
    enabled: toBool(json['enabled']),
    tasks: (json['tasks'] as List? ?? [])
        .map((t) => WorkflowTask.fromJson(toJson(t)))
        .toList(),
    cron: toStr(json['cron']),
    timeZone: toStr(json['timeZone']) ?? 'UTC',
    failurePolicy: toStr(json['failurePolicy']) ?? 'Stop',
    nextRunAt: toDate(json['nextRunAt']),
    lastRunAt: toDate(json['lastRunAt']),
    lastError: toStr(json['lastError']),
    latestRunId: toStr(toJson(json['latestRun'])['id']),
    latestRunState: toStr(toJson(json['latestRun'])['state']),
    latestRunAt: toDate(toJson(json['latestRun'])['createdAt']),
  );
}

/// A workflow run summary.
class WorkflowRun {
  const WorkflowRun({
    required this.id,
    required this.definitionId,
    required this.state,
    required this.cancelRequested,
    required this.version,
    this.createdAt,
    this.endAt,
  });
  final String id, definitionId, state;
  final bool cancelRequested;
  final int version;
  final DateTime? createdAt, endAt;
  bool get active => state == 'Waiting' || state == 'Running';

  factory WorkflowRun.fromJson(Json json) => WorkflowRun(
    id: toStr(json['id']) ?? '',
    definitionId: toStr(json['definitionId']) ?? '',
    state: toStr(json['state']) ?? '',
    cancelRequested: toBool(json['cancelRequested']),
    version: toInt(json['definitionVersion']),
    createdAt: toDate(json['createdAt']),
    endAt: toDate(json['endAt']),
  );
}

/// A task's execution state and optional repository job.
class WorkflowTaskRun {
  const WorkflowTaskRun({
    required this.taskId,
    required this.state,
    this.jobId,
    this.error,
    this.startedAt,
    this.endAt,
    this.nextAttemptAt,
    this.attempts = const [],
    this.copy,
  });
  final String taskId, state;
  final String? jobId, error;
  final DateTime? startedAt, endAt, nextAttemptAt;
  final List<WorkflowTaskAttempt> attempts;
  final WorkflowCopyProgress? copy;

  factory WorkflowTaskRun.fromJson(Json json) => WorkflowTaskRun(
    taskId: toStr(json['taskId']) ?? '',
    state: toStr(json['state']) ?? '',
    jobId: toStr(json['jobId']),
    error: toStr(json['error']),
    startedAt: toDate(json['startedAt']),
    endAt: toDate(json['endAt']),
    nextAttemptAt: toDate(json['nextAttemptAt']),
    copy: json['copy'] is Map
        ? WorkflowCopyProgress.fromJson(toJson(json['copy']))
        : null,
    attempts: (json['attempts'] as List? ?? [])
        .map((a) => WorkflowTaskAttempt.fromJson(toJson(a)))
        .toList(),
  );
}

/// Last observed state of a server-side copy.
class WorkflowCopyProgress {
  const WorkflowCopyProgress(this.state, this.doneBytes, this.totalBytes);
  final String state;
  final int doneBytes, totalBytes;
  factory WorkflowCopyProgress.fromJson(Json json) => WorkflowCopyProgress(
    toStr(json['state']) ?? '',
    toInt(json['doneBytes']),
    toInt(json['totalBytes']),
  );
}

/// One queued repository job for a workflow task.
class WorkflowTaskAttempt {
  const WorkflowTaskAttempt(this.number, this.jobId);
  final int number;
  final String jobId;
  factory WorkflowTaskAttempt.fromJson(Json json) =>
      WorkflowTaskAttempt(toInt(json['number']), toStr(json['jobId']) ?? '');
}

/// The frozen graph and current state of a run.
class WorkflowRunDetail {
  const WorkflowRunDetail(this.run, this.tasks, this.taskRuns);
  final WorkflowRun run;
  final List<WorkflowTask> tasks;
  final List<WorkflowTaskRun> taskRuns;

  factory WorkflowRunDetail.fromJson(Json json) => WorkflowRunDetail(
    WorkflowRun.fromJson(toJson(json['run'])),
    (json['tasks'] as List? ?? [])
        .map((t) => WorkflowTask.fromJson(toJson(t)))
        .toList(),
    (json['taskRuns'] as List? ?? [])
        .map((t) => WorkflowTaskRun.fromJson(toJson(t)))
        .toList(),
  );
}
