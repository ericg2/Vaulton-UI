import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/event_stream.dart';
import '../../core/providers.dart';
import '../../core/util.dart';
import '../../core/widgets.dart';
import '../../core/workflow_models.dart';
import '../backups/job_detail_page.dart';
import 'workflow_editor.dart';
import 'workflow_run_graph.dart';
import 'workflow_retention.dart';
import 'workflow_copy.dart';

/// Lists reusable workflows and starts runs on the server.
class WorkflowsPage extends ConsumerStatefulWidget {
  const WorkflowsPage({super.key});
  @override
  ConsumerState<WorkflowsPage> createState() => _WorkflowsPageState();
}

class _WorkflowsPageState extends ConsumerState<WorkflowsPage> {
  final _list = GlobalKey<CursorListState<WorkflowDefinition>>();
  StreamSubscription<UiInvalidation>? _events;

  @override
  void initState() {
    super.initState();
    _events = ref.read(eventStreamProvider).events.listen((event) {
      if (mounted &&
          TickerMode.valuesOf(context).enabled &&
          (event.type == 'connected' || event.hasScope('workflows'))) {
        _list.currentState?.silentRefresh();
      }
    });
  }

  @override
  void dispose() {
    _events?.cancel();
    super.dispose();
  }

  Future<void> _edit([WorkflowDefinition? definition]) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => WorkflowEditor(definition: definition)),
    );
    if (saved == true && mounted) _list.currentState?.refresh();
  }

  Future<void> _run(WorkflowDefinition definition) async {
    if (definition.tasks.any((t) => t.mode == 'copy')) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Run Copy Tasks?'),
          scrollable: true,
          content: Text(
            'Copies may overwrite files at the destination.\n\n${copyScope(definition.tasks)}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Run Workflow'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    if (definition.tasks.any((t) => t.mode == 'retention')) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Run Retention Tasks?'),
          scrollable: true,
          content: Text(
            'These tasks can permanently delete snapshots.\n\n${retentionScope(definition.tasks)}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Run Workflow'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    try {
      final run = await ref.read(vaultonProvider).runWorkflow(definition.id);
      if (mounted) {
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => WorkflowRunPage(id: run.id)),
        );
      }
      if (mounted) _list.currentState?.refresh();
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    }
  }

  Future<void> _delete(WorkflowDefinition definition) async {
    final ok = await confirm(
      context,
      'Delete Workflow?',
      'Delete "${definition.name}"? Its run history will be kept.',
      ok: 'Delete',
      danger: true,
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(vaultonProvider).deleteWorkflow(definition.id);
      if (mounted) _list.currentState?.refresh();
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Workflows'),
      actions: [
        IconButton(
          tooltip: 'Run History',
          icon: const Icon(Icons.history),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const WorkflowHistoryPage()),
          ),
        ),
      ],
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => _edit(),
      icon: const Icon(Icons.add),
      label: const Text('New Workflow'),
    ),
    body: CursorList<WorkflowDefinition>(
      key: _list,
      fetch: (cursor) => ref.read(vaultonProvider).workflows(cursor: cursor),
      empty: 'No workflows yet.',
      emptyHint: 'Create a workflow to automate repository jobs.',
      emptyIcon: Icons.account_tree_outlined,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
      itemBuilder: (context, d, _) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(d.name, style: Theme.of(context).textTheme.titleLarge),
              Text(
                '${d.enabled ? 'Enabled' : 'Disabled'} · ${d.tasks.length} tasks',
              ),
              if (d.cron != null) Text('${d.cron} · ${d.timeZone}'),
              if (d.nextRunAt != null)
                Text('Next run: ${fmtDate(d.nextRunAt)}'),
              if (d.latestRunId != null)
                TextButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => WorkflowRunPage(id: d.latestRunId!),
                    ),
                  ),
                  child: Text(
                    'Last run: ${d.latestRunState} · ${fmtDate(d.latestRunAt)}',
                  ),
                ),
              if (d.lastError != null)
                Text(
                  d.lastError!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              Wrap(
                spacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: d.enabled ? () => _run(d) : null,
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Run Now'),
                  ),
                  TextButton(
                    onPressed: () => _edit(d),
                    child: const Text('Edit'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => WorkflowHistoryPage(
                          definitionId: d.id,
                          name: d.name,
                        ),
                      ),
                    ),
                    child: const Text('History'),
                  ),
                  IconButton(
                    tooltip: 'Delete Workflow',
                    onPressed: () => _delete(d),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Shows paginated workflow execution history.
class WorkflowHistoryPage extends ConsumerWidget {
  const WorkflowHistoryPage({super.key, this.definitionId, this.name});
  final String? definitionId, name;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(
      title: Text(name == null ? 'Workflow Runs' : 'Runs · $name'),
    ),
    body: CursorList<WorkflowRun>(
      fetch: (cursor) => ref
          .read(vaultonProvider)
          .workflowRuns(cursor: cursor, definitionId: definitionId),
      empty: 'No workflow runs yet.',
      itemBuilder: (context, run, _) => Card(
        child: ListTile(
          title: Text('Run · ${run.state}'),
          subtitle: Text('Version ${run.version} · ${fmtDate(run.createdAt)}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => WorkflowRunPage(id: run.id)),
          ),
        ),
      ),
    ),
  );
}

/// Displays a frozen workflow graph and live child job states.
class WorkflowRunPage extends ConsumerStatefulWidget {
  const WorkflowRunPage({super.key, required this.id});
  final String id;
  @override
  ConsumerState<WorkflowRunPage> createState() => _WorkflowRunPageState();
}

class _WorkflowRunPageState extends ConsumerState<WorkflowRunPage> {
  WorkflowRunDetail? _detail;
  Object? _error;
  Timer? _timer;
  bool _loading = false, _cancelling = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loading) return;
    _loading = true;
    try {
      final d = await ref.read(vaultonProvider).workflowRun(widget.id);
      if (!mounted) return;
      setState(() {
        _detail = d;
        _error = null;
      });
      _timer?.cancel();
      if (d.run.active) _timer = Timer(const Duration(seconds: 5), _load);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      _loading = false;
    }
  }

  Future<void> _acknowledge(String taskId) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Confirm Copy Stopped'),
        content: const Text(
          'Verify that the transfer has stopped in the storage backend. Acknowledging releases its reserved capacity.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Confirm Stopped'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ref
          .read(vaultonProvider)
          .acknowledgeWorkflowCopy(widget.id, taskId);
      await _load();
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    }
  }

  Future<void> _cancel() async {
    setState(() => _cancelling = true);
    try {
      await ref.read(vaultonProvider).cancelWorkflowRun(widget.id);
      await _load();
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Workflow Run'),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _load,
          icon: const Icon(Icons.refresh),
        ),
        if (_detail?.run.active == true)
          TextButton(
            onPressed: _cancelling || _detail!.run.cancelRequested
                ? null
                : _cancel,
            child: Text(_detail!.run.cancelRequested ? 'Cancelling' : 'Cancel'),
          ),
      ],
    ),
    body: _detail == null
        ? Center(
            child: _error == null
                ? const CircularProgressIndicator()
                : TextButton(onPressed: _load, child: Text('Retry · $_error')),
          )
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                _detail!.run.state,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              Text(
                'Version ${_detail!.run.version} · ${fmtDate(_detail!.run.createdAt)}',
              ),
              if (_error != null) Text('Could not refresh: $_error'),
              WorkflowRunGraph(
                tasks: _detail!.tasks,
                states: _detail!.taskRuns,
              ),
              for (final task in _detail!.tasks)
                Builder(
                  builder: (context) {
                    final state = _detail!.taskRuns
                        .where((r) => r.taskId == task.id)
                        .firstOrNull;
                    return Card(
                      child: Column(
                        children: [
                          ListTile(
                            title: Text('${task.id} · ${task.mode}'),
                            subtitle: Text(
                              [
                                if (state?.nextAttemptAt != null)
                                  'Retry scheduled · ${fmtDate(state!.nextAttemptAt)}'
                                else
                                  state?.state ?? 'Waiting',
                                if (state != null && state.attempts.isNotEmpty)
                                  'Attempts: ${state.attempts.length}',
                                if (task.dependsOn.isNotEmpty)
                                  'After ${task.dependsOn.join(', ')}',
                                if (state?.error != null) state!.error!,
                                if (state?.copy != null &&
                                    state!.copy!.totalBytes > 0)
                                  '${fmtBytes(state.copy!.doneBytes)} / ${fmtBytes(state.copy!.totalBytes)}',
                              ].join('\n'),
                            ),
                            trailing: state?.jobId == null
                                ? null
                                : IconButton(
                                    tooltip: 'Open Job',
                                    icon: const Icon(Icons.open_in_new),
                                    onPressed: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            JobDetailPage(jobId: state!.jobId!),
                                      ),
                                    ),
                                  ),
                          ),
                          if (state?.copy?.state == 'Uncertain')
                            TextButton(
                              onPressed: () => _acknowledge(task.id),
                              child: const Text('Confirm Copy Stopped'),
                            ),
                          if (state != null && state.attempts.length > 1)
                            Wrap(
                              children: [
                                for (final attempt in state.attempts)
                                  TextButton(
                                    onPressed: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            JobDetailPage(jobId: attempt.jobId),
                                      ),
                                    ),
                                    child: Text('Attempt ${attempt.number}'),
                                  ),
                              ],
                            ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
  );
}
