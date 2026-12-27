part of 'files_page.dart';

class _Breadcrumbs extends StatelessWidget {
  const _Breadcrumbs({
    required this.point,
    required this.segs,
    required this.onTap,
  });
  final Point point;
  final List<String> segs;
  final void Function(int count) onTap;
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (var i = 0; i <= segs.length; i++) ...[
                if (i > 0)
                  const Center(child: Icon(Icons.chevron_right, size: 18)),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    minimumSize: const Size(0, 40),
                  ),
                  onPressed: i == segs.length ? null : () => onTap(i),
                  child: Text(i == 0 ? point.name : segs[i - 1]),
                ),
              ],
            ],
          ),
        ),
        if (point.maxBytes > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: LayoutBuilder(
              builder: (c, constraints) {
                final narrow = constraints.maxWidth < 360;
                if (!narrow) {
                  return Row(
                    children: [
                      Expanded(
                        child: UsageBar(
                          used: point.usedBytes,
                          max: point.maxBytes,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        '${fmtBytes(point.usedBytes)} / ${fmtBytes(point.maxBytes)}',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    UsageBar(used: point.usedBytes, max: point.maxBytes),
                    const SizedBox(height: 4),
                    Text(
                      '${fmtBytes(point.usedBytes)} / ${fmtBytes(point.maxBytes)}',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ],
                );
              },
            ),
          ),
      ],
    );
  }
}

/// Uploads shown as rows at the top of the file list, each with its own spinning
/// progress ring, instead of a floating panel that covers the list. A folder
/// upload is grouped into one row. Finished uploads disappear because the real
/// file appears in the list; failed ones stay with Retry / Overwrite / Dismiss.
class _PendingUploads extends ConsumerWidget {
  const _PendingUploads({
    required this.pointId,
    required this.dir,
    required this.since,
    required this.onDismiss,
  });
  final String pointId, dir;
  final DateTime since;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(transferProvider);
    final prefix = dir == '/' ? '/' : '$dir/';
    final groups = <String, List<TransferTask>>{};
    List<TransferTask>? batchTasks;
    for (final t in all) {
      if (t.kind != TKind.upload ||
          t.pointId != pointId ||
          !t.remotePath.startsWith(prefix)) {
        continue;
      }
      final show =
          t.active || (t.state == TState.failed && t.createdAt.isAfter(since));
      if (!show) continue;

      if (batchTasks != null) {
        batchTasks.add(t);
        continue;
      }

      final rel = t.remotePath.substring(prefix.length);
      final slash = rel.indexOf('/');
      groups
          .putIfAbsent(slash < 0 ? rel : rel.substring(0, slash), () => [])
          .add(t);
      // A large selection should never create thousands of widgets in this header.
      if (groups.length > 40) {
        batchTasks = groups.values.expand((tasks) => tasks).toList();
        groups.clear();
      }
    }
    if ((batchTasks == null && groups.isEmpty) ||
        (batchTasks != null && batchTasks.isEmpty)) {
      return const SizedBox(width: double.infinity);
    }

    final mgr = ref.read(transferProvider.notifier);
    final entries = <MapEntry<String, List<TransferTask>>>[];
    if (batchTasks != null) {
      entries.add(
        MapEntry('Bulk upload (${batchTasks.length} files)', batchTasks),
      );
    } else {
      entries.addAll(groups.entries);
    }

    return Column(
      children: [
        for (final e in entries)
          _PendingRow(
            key: ValueKey('pending:${e.key}'),
            name: e.key,
            tasks: e.value,
            isFolder: e.value.any(
              (t) => t.remotePath.substring(prefix.length).contains('/'),
            ),
            isBatch: batchTasks != null,
            onCancel: () {
              for (final t in e.value.where((t) => t.active)) {
                mgr.cancel(t.id);
              }
            },
            onRetry: ({bool overwrite = false}) {
              for (final t in e.value.where((t) => t.state == TState.failed)) {
                mgr.retry(t.id, overwrite: overwrite);
              }
            },
            onDismiss: () {
              for (final t in e.value.where((t) => !t.active)) {
                mgr.remove(t.id);
              }
              onDismiss();
            },
          ),
        const Divider(height: 1),
      ],
    );
  }
}

class _PendingRow extends StatelessWidget {
  const _PendingRow({
    super.key,
    required this.name,
    required this.tasks,
    required this.isFolder,
    this.isBatch = false,
    required this.onCancel,
    required this.onRetry,
    required this.onDismiss,
  });
  final String name;
  final List<TransferTask> tasks;
  final bool isFolder, isBatch;
  final VoidCallback onCancel, onDismiss;
  final void Function({bool overwrite}) onRetry;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final active = tasks.where((x) => x.active).toList();
    final failed = tasks.where((x) => x.state == TState.failed).toList();
    final busy = active.isNotEmpty;

    // One ring for the whole row: bytes sent / bytes total across its files.
    final total = tasks.fold<int>(0, (a, x) => a + x.total);
    final sent = tasks.fold<int>(0, (a, x) => a + x.done);
    final fraction = total > 0 ? (sent / total).clamp(0, 1).toDouble() : null;
    final running = active.any((x) => x.state == TState.running);

    final String subtitle;
    if (busy) {
      if (isFolder || isBatch) {
        subtitle =
            '${active.length} file${active.length == 1 ? '' : 's'} uploading${fraction != null && running ? ' · ${(fraction * 100).round()}%' : ''}';
      } else if (!running) {
        subtitle = active.first.error ?? 'Waiting…';
      } else {
        subtitle = fraction == null
            ? 'Uploading…'
            : 'Uploading · ${(fraction * 100).round()}% · ${fmtBytes(sent)} of ${fmtBytes(total)}';
      }
    } else {
      final err = failed.isEmpty ? null : failed.first.error;
      subtitle = isFolder || isBatch
          ? '${failed.length} file${failed.length == 1 ? '' : 's'} failed${err != null ? ' · $err' : ''}'
          : (err ?? 'Upload failed');
    }
    final exists = failed.any(
      (x) => x.error?.toLowerCase().contains('exist') ?? false,
    );

    return Container(
      color: busy
          ? cs.primaryContainer.withValues(alpha: 0.35)
          : cs.errorContainer.withValues(alpha: 0.5),
      child: ListTile(
        leading: SizedBox(
          width: 24,
          height: 24,
          child: busy
              ? Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 24,
                      height: 24,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween<double>(begin: 0, end: fraction ?? 0),
                        duration: const Duration(milliseconds: 250),
                        // value == null spins freely (waiting / size unknown); otherwise a determinate ring.
                        builder: (_, v, _) => CircularProgressIndicator(
                          value: (running && fraction != null) ? v : null,
                          strokeWidth: 2.5,
                        ),
                      ),
                    ),
                    Icon(
                      isFolder ? Icons.folder : Icons.upload,
                      size: 11,
                      color: cs.primary,
                    ),
                  ],
                )
              : Icon(Icons.error_outline, color: cs.error),
        ),
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          subtitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: t.bodySmall?.copyWith(
            color: busy ? cs.onSurfaceVariant : cs.error,
          ),
        ),
        trailing: busy
            ? IconButton(
                tooltip: 'Cancel Upload',
                icon: const Icon(Icons.close),
                onPressed: onCancel,
              )
            : ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 0,
                  children: [
                    if (exists && (!isFolder || isBatch))
                      TextButton(
                        onPressed: () => onRetry(overwrite: true),
                        child: Text(isBatch ? 'Overwrite All' : 'Overwrite'),
                      ),
                    IconButton(
                      tooltip: 'Retry',
                      icon: const Icon(Icons.refresh),
                      onPressed: () => onRetry(),
                    ),
                    IconButton(
                      tooltip: 'Dismiss',
                      icon: const Icon(Icons.close),
                      onPressed: onDismiss,
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
