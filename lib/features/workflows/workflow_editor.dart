import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/cron_picker.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/timezones.dart';
import '../../core/workflow_models.dart';
import 'workflow_retention.dart';
import 'workflow_copy.dart';

/// Edits a workflow using server validation and the repository job contracts.
class WorkflowEditor extends ConsumerStatefulWidget {
  const WorkflowEditor({super.key, this.definition});
  final WorkflowDefinition? definition;

  @override
  ConsumerState<WorkflowEditor> createState() => _WorkflowEditorState();
}

class _WorkflowEditorState extends ConsumerState<WorkflowEditor> {
  late final _name = TextEditingController(text: widget.definition?.name ?? '');
  late final _cron = TextEditingController(
    text: widget.definition?.cron ?? '0 2 * * *',
  );
  late final List<WorkflowTask> _tasks = [...?widget.definition?.tasks];
  late bool _enabled = widget.definition?.enabled ?? true;
  late bool _scheduled = widget.definition?.cron != null;
  late String _zone = widget.definition?.timeZone ?? 'UTC';
  late String _failurePolicy = widget.definition?.failurePolicy ?? 'Stop';
  String? _selected, _error;
  bool _busy = false;
  late final Future<(List<Point>, List<Point>)> _points = _loadPoints();
  final Map<String, Offset> _positions = {};

  Future<(List<Point>, List<Point>)> _loadPoints() async {
    final api = ref.read(vaultonProvider);
    Future<List<Point>> all(
      Future<Paged<Point>> Function(String?) fetch,
    ) async {
      final items = <Point>[];
      String? cursor;
      do {
        final page = await fetch(cursor);
        items.addAll(page.items);
        cursor = page.hasMore ? page.nextCursor : null;
      } while (cursor != null);
      return items;
    }

    return (
      await all((c) => api.datas(cursor: c, limit: 200)),
      await all((c) => api.repos(cursor: c, limit: 200)),
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _cron.dispose();
    super.dispose();
  }

  Json get _request => {
    'name': _name.text.trim(),
    'enabled': _enabled,
    'failurePolicy': _failurePolicy,
    if (widget.definition != null) 'version': widget.definition!.version,
    'tasks': _tasks.map((t) => t.toRequest()).toList(),
    'cron': _scheduled ? _cron.text.trim() : null,
    'timeZone': _zone,
  };

  void _add(String mode) {
    if (_tasks.length >= 64) return;
    var n = 1;
    while (_tasks.any((t) => t.id == 'task$n')) {
      n++;
    }
    final id = 'task$n';
    setState(() {
      _tasks.add(
        WorkflowTask(
          id: id,
          repoId: '',
          options: {
            'mode': mode,
            if (mode == 'backup') 'path': '/',
            if (mode == 'retention') 'policy': {'keepLast': 1},
            if (mode == 'copy') ...{'sourcePath': '/', 'destinationPath': '/'},
          },
        ),
      );
      _selected = id;
      _error = null;
    });
  }

  void _template(String template) {
    if (_tasks.isNotEmpty) return;
    setState(() {
      if (template == 'backup-check') {
        _tasks.addAll([
          const WorkflowTask(
            id: 'backup',
            repoId: '',
            options: {'mode': 'backup', 'path': '/'},
          ),
          const WorkflowTask(
            id: 'check',
            repoId: '',
            options: {'mode': 'check'},
            dependsOn: ['backup'],
          ),
        ]);
      } else if (template == 'parallel-backups') {
        _tasks.addAll([
          const WorkflowTask(
            id: 'backup1',
            repoId: '',
            options: {'mode': 'backup', 'path': '/'},
          ),
          const WorkflowTask(
            id: 'backup2',
            repoId: '',
            options: {'mode': 'backup', 'path': '/'},
          ),
        ]);
      }
      _selected = _tasks.firstOrNull?.id;
    });
  }

  Future<void> _previewSchedule() async {
    try {
      final times = await ref
          .read(vaultonProvider)
          .previewCron(_cron.text, tz: _zone);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Next Occurrences'),
          content: Text(
            times.isEmpty
                ? 'No upcoming occurrences.'
                : 'Times shown in your local time zone.\n\n${times.map((t) => t.toLocal().toString().split('.').first).join('\n')}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  void _duplicateBackup(WorkflowTask task) {
    if (_tasks.length >= 64) return;
    var n = 1;
    while (_tasks.any((t) => t.id == 'task$n')) {
      n++;
    }
    setState(() {
      final id = 'task$n';
      _tasks.add(WorkflowTask(id: id, repoId: '', options: {...task.options}));
      _selected = id;
    });
  }

  void _shareSource(WorkflowTask task) {
    final dataId = task.options['dataId'];
    if (dataId == null) return;
    setState(() {
      for (var i = 0; i < _tasks.length; i++) {
        final other = _tasks[i];
        if (other.mode == 'backup' && other.id != task.id) {
          _tasks[i] = other.copyWith(
            options: {
              ...other.options,
              'dataId': dataId,
              'path': task.options['path'] ?? '/',
            },
          );
        }
      }
    });
  }

  void _change(WorkflowTask task) => setState(() {
    _tasks[_tasks.indexWhere((t) => t.id == task.id)] = task;
    _error = null;
  });

  Future<void> _submit({required bool save}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ref.read(vaultonProvider);
      if (save) {
        if (_tasks.any((t) => t.mode == 'copy')) {
          final (datas, _) = await _points;
          if (!mounted) return;
          final scope = copyScope(
            _tasks,
            pointNames: {for (final p in datas) p.id: p.name},
          );
          final ok = await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
              title: const Text('Confirm Copy Destinations'),
              scrollable: true,
              content: Text(
                'Copies may overwrite files at the destination.\n\n$scope',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('Continue'),
                ),
              ],
            ),
          );
          if (ok != true || !mounted) return;
        }
        if (_tasks.any((t) => t.mode == 'retention')) {
          final (_, repos) = await _points;
          if (!mounted) return;
          final scope = retentionScope(
            _tasks,
            repositoryNames: {for (final r in repos) r.id: r.name},
          );
          final ok = await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
              title: const Text('Confirm Retention'),
              scrollable: true,
              content: Text(
                'These tasks can permanently delete snapshots.\n\n$scope',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('Save'),
                ),
              ],
            ),
          );
          if (ok != true || !mounted) return;
        }
        await api.saveWorkflow(_request, id: widget.definition?.id);
        if (mounted) Navigator.pop(context, true);
      } else {
        final result = await api.previewWorkflow(_request);
        if (!mounted) return;
        final layers = (result['layers'] as List? ?? [])
            .map((e) => (e as List).join(', '))
            .join('\n');
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Execution Order'),
            content: Text(layers.isEmpty ? 'No tasks.' : layers),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Close'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _remove(String id) => setState(() {
    _tasks.removeWhere((t) => t.id == id);
    for (var i = 0; i < _tasks.length; i++) {
      _tasks[i] = _tasks[i].copyWith(
        dependsOn: _tasks[i].dependsOn.where((d) => d != id).toList(),
      );
    }
    _positions.remove(id);
    _selected = null;
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.definition == null ? 'New Workflow' : 'Edit Workflow'),
      actions: [
        IconButton(
          tooltip: 'Validate Workflow',
          onPressed: _busy ? null : () => _submit(save: false),
          icon: const Icon(Icons.fact_check_outlined),
        ),
        TextButton(
          onPressed: _busy ? null : () => _submit(save: true),
          child: const Text('Save'),
        ),
      ],
    ),
    body: FutureBuilder<(List<Point>, List<Point>)>(
      future: _points,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Text('Could not load storage: ${snapshot.error}'),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final (datas, repos) = snapshot.data!;
        return LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 850;
            final inspector = _selected == null
                ? null
                : _tasks.where((t) => t.id == _selected).firstOrNull;
            final palette = PopupMenuButton<String>(
              tooltip: 'Add Task',
              onSelected: _add,
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'backup',
                  child: Text('Backup Repository'),
                ),
                PopupMenuItem(value: 'check', child: Text('Check Repository')),
                PopupMenuItem(
                  value: 'copy',
                  child: Text('Copy Between Data Points'),
                ),
                PopupMenuItem(
                  value: 'retention',
                  child: Text('Apply Retention'),
                ),
              ],
              child: const Padding(
                padding: EdgeInsets.all(12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add),
                    SizedBox(width: 8),
                    Text('Add Task'),
                  ],
                ),
              ),
            );
            final graph = wide
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(height: 300, child: _canvas()),
                      if (_tasks.isNotEmpty)
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final task in _tasks)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                    label: Text(
                                      '${task.id} · ${_label(task.mode)}',
                                    ),
                                    selected: _selected == task.id,
                                    onSelected: (_) =>
                                        setState(() => _selected = task.id),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  )
                : Column(
                    children: [
                      for (final t in _tasks)
                        ListTile(
                          selected: t.id == _selected,
                          leading: const Icon(Icons.account_tree_outlined),
                          title: Text('${t.id} · ${_label(t.mode)}'),
                          subtitle: Text(
                            t.dependsOn.isEmpty
                                ? 'No dependencies'
                                : 'After ${t.dependsOn.join(', ')}',
                          ),
                          onTap: () => setState(() => _selected = t.id),
                        ),
                    ],
                  );
            final panel = inspector == null
                ? const SizedBox.shrink()
                : _inspector(inspector, datas, repos);
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'Workflow Name'),
                ),
                SwitchListTile(
                  title: const Text('Enabled'),
                  value: _enabled,
                  onChanged: (v) => setState(() => _enabled = v),
                ),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Tasks',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    palette,
                    if (_tasks.isEmpty)
                      PopupMenuButton<String>(
                        tooltip: 'Starter Templates',
                        onSelected: _template,
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'backup-check',
                            child: Text('Backup Then Check'),
                          ),
                          PopupMenuItem(
                            value: 'parallel-backups',
                            child: Text('Parallel Backups'),
                          ),
                        ],
                        child: const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text('Starter Templates'),
                        ),
                      ),
                  ],
                ),
                if (wide && inspector != null)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: graph),
                      const SizedBox(width: 12),
                      SizedBox(width: 300, child: panel),
                    ],
                  )
                else ...[
                  graph,
                  if (inspector != null) panel,
                ],
                const Divider(),
                DropdownButtonFormField<String>(
                  initialValue: _failurePolicy,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'On Task Failure',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'Stop',
                      child: Text('Stop Workflow'),
                    ),
                    DropdownMenuItem(
                      value: 'ContinueIndependent',
                      child: Text('Continue Independent Tasks'),
                    ),
                  ],
                  onChanged: (v) =>
                      setState(() => _failurePolicy = v ?? 'Stop'),
                ),
                SwitchListTile(
                  title: const Text('Recurring Schedule'),
                  value: _scheduled,
                  onChanged: (v) => setState(() => _scheduled = v),
                ),
                if (_scheduled) ...[
                  CronField(controller: _cron),
                  DropdownButtonFormField<String>(
                    initialValue: _zone,
                    decoration: const InputDecoration(labelText: 'Time Zone'),
                    items: timeZoneOptions(extra: _zone)
                        .map(
                          (z) => DropdownMenuItem(
                            value: z,
                            child: Text(z, overflow: TextOverflow.ellipsis),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setState(() => _zone = v ?? 'UTC'),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _previewSchedule,
                      icon: const Icon(Icons.schedule),
                      label: const Text('Preview Schedule'),
                    ),
                  ),
                ],
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                if (_busy) const LinearProgressIndicator(),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: _busy ? null : () => _submit(save: false),
                      child: const Text('Validate'),
                    ),
                    FilledButton(
                      onPressed: _busy ? null : () => _submit(save: true),
                      child: const Text('Save Workflow'),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    ),
  );

  String _label(String mode) => switch (mode) {
    'backup' => 'Backup Repository',
    'check' => 'Check Repository',
    'retention' => 'Apply Retention',
    'copy' => 'Copy Data',
    _ => mode,
  };

  Widget _inspector(WorkflowTask task, List<Point> datas, List<Point> repos) {
    final options = task.options;
    void updateOptions(Json next) => _change(task.copyWith(options: next));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${task.id} · ${_label(task.mode)}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Remove Task',
                  onPressed: () => _remove(task.id),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
            if (task.mode != 'copy')
              _picker(
                'Repository',
                task.repoId,
                repos,
                (id) => _change(task.copyWith(repoId: id)),
              ),
            if (task.mode == 'copy') ...[
              _picker(
                'Source Data Point',
                '${options['sourcePointId'] ?? ''}',
                datas,
                (id) => updateOptions({...options, 'sourcePointId': id}),
              ),
              TextFormField(
                key: ValueKey('source-path-${task.id}'),
                initialValue: '${options['sourcePath'] ?? '/'}',
                decoration: const InputDecoration(labelText: 'Source Path'),
                onChanged: (v) => updateOptions({...options, 'sourcePath': v}),
              ),
              _picker(
                'Destination Data Point',
                '${options['destinationPointId'] ?? ''}',
                datas,
                (id) => updateOptions({...options, 'destinationPointId': id}),
              ),
              TextFormField(
                key: ValueKey('destination-path-${task.id}'),
                initialValue: '${options['destinationPath'] ?? '/'}',
                decoration: const InputDecoration(
                  labelText: 'Destination Path',
                ),
                onChanged: (v) =>
                    updateOptions({...options, 'destinationPath': v}),
              ),
              const Text('Files at the destination may be overwritten.'),
            ],
            if (task.mode == 'check')
              DropdownButtonFormField<int>(
                key: ValueKey('attempts-${task.id}'),
                initialValue: task.maxAttempts,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Maximum Attempts',
                ),
                items: [
                  for (final n in [1, 2, 3])
                    DropdownMenuItem(value: n, child: Text('$n')),
                ],
                onChanged: (n) {
                  if (n != null) _change(task.copyWith(maxAttempts: n));
                },
              ),
            if (task.mode == 'backup') ...[
              _picker(
                'Data Point',
                '${options['dataId'] ?? ''}',
                datas,
                (id) => updateOptions({...options, 'dataId': id}),
              ),
              TextFormField(
                key: ValueKey('path-${task.id}'),
                initialValue: '${options['path'] ?? '/'}',
                decoration: const InputDecoration(labelText: 'Source Path'),
                onChanged: (v) => updateOptions({...options, 'path': v}),
              ),
            ],
            if (task.mode == 'backup')
              Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: _tasks.length >= 64
                        ? null
                        : () => _duplicateBackup(task),
                    icon: const Icon(Icons.copy_outlined),
                    label: const Text('Duplicate for Another Repository'),
                  ),
                  if (_tasks.where((t) => t.mode == 'backup').length > 1)
                    TextButton(
                      onPressed: options['dataId'] == null
                          ? null
                          : () => _shareSource(task),
                      child: const Text('Use Source for All Backups'),
                    ),
                ],
              ),
            if (task.mode == 'retention') ...[
              const Text(
                'Retention can permanently delete snapshots in this repository.',
              ),
              TextFormField(
                key: ValueKey('keep-${task.id}'),
                initialValue:
                    '${(options['policy'] as Map?)?['keepLast'] ?? 1}',
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Keep Last'),
                onChanged: (v) => updateOptions({
                  ...options,
                  'policy': {
                    ...toJson(options['policy']),
                    'keepLast': int.tryParse(v) ?? 0,
                  },
                }),
              ),
            ],
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text('Run after these tasks succeed'),
            ),
            for (final other in _tasks.where((t) => t.id != task.id))
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${other.id} · ${_label(other.mode)}'),
                value: task.dependsOn.contains(other.id),
                onChanged: (v) => _change(
                  task.copyWith(
                    dependsOn: [
                      ...task.dependsOn.where((d) => d != other.id),
                      if (v == true) other.id,
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _picker(
    String label,
    String value,
    List<Point> points,
    ValueChanged<String> change,
  ) => DropdownButtonFormField<String>(
    key: ValueKey('$label-$_selected'),
    initialValue: points.any((p) => p.id == value) ? value : null,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: points
        .map(
          (p) => DropdownMenuItem(
            value: p.id,
            child: Text(p.name, overflow: TextOverflow.ellipsis),
          ),
        )
        .toList(),
    onChanged: (v) {
      if (v != null) change(v);
    },
  );

  Widget _canvas() {
    const size = Size(180, 68);
    final positions = <String, Offset>{};
    final pending = [..._tasks];
    var layer = 0;
    while (pending.isNotEmpty) {
      var ready = pending
          .where((t) => t.dependsOn.every(positions.containsKey))
          .toList();
      if (ready.isEmpty) ready = [pending.first];
      for (var i = 0; i < ready.length; i++) {
        final t = ready[i];
        positions[t.id] =
            _positions[t.id] ?? Offset(16 + layer * 220.0, 16 + i * 88.0);
        pending.remove(t);
      }
      layer++;
    }
    final width = positions.values.fold<double>(
      400,
      (v, p) => v > p.dx + 200 ? v : p.dx + 200,
    );
    final height = positions.values.fold<double>(
      290,
      (v, p) => v > p.dy + 88 ? v : p.dy + 88,
    );
    return ClipRect(
      child: InteractiveViewer(
        constrained: false,
        minScale: .35,
        maxScale: 2.5,
        child: SizedBox(
          width: width,
          height: height,
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _Edges(
                    _tasks,
                    positions,
                    size,
                    Theme.of(context).colorScheme.outline,
                  ),
                ),
              ),
              for (final t in _tasks)
                Positioned(
                  left: positions[t.id]!.dx,
                  top: positions[t.id]!.dy,
                  width: size.width,
                  height: size.height,
                  child: Semantics(
                    button: true,
                    label: 'Select ${t.id}, ${_label(t.mode)}',
                    child: GestureDetector(
                      onTap: () => setState(() => _selected = t.id),
                      onPanUpdate: (d) => setState(() {
                        final p = positions[t.id]! + d.delta;
                        _positions[t.id] = Offset(
                          p.dx.clamp(0, 3000),
                          p.dy.clamp(0, 3000),
                        );
                      }),
                      child: Card(
                        color: _selected == t.id
                            ? Theme.of(context).colorScheme.secondaryContainer
                            : null,
                        child: Center(
                          child: Text(
                            '${t.id}\n${_label(t.mode)}',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Edges extends CustomPainter {
  _Edges(this.tasks, this.positions, this.size, this.color);
  final List<WorkflowTask> tasks;
  final Map<String, Offset> positions;
  final Size size;
  final Color color;
  @override
  void paint(Canvas canvas, Size _) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;
    for (final task in tasks) {
      final end = positions[task.id];
      if (end == null) continue;
      for (final dep in task.dependsOn) {
        final start = positions[dep];
        if (start == null) continue;
        canvas.drawLine(
          start + Offset(size.width, size.height / 2),
          end + Offset(0, size.height / 2),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _Edges oldDelegate) => true;
}
