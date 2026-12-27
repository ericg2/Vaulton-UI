part of 'admin_page.dart';

class _MaintenanceTab extends ConsumerWidget {
  const _MaintenanceTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.read(vaultonProvider);
    final cs = Theme.of(context).colorScheme;
    return AsyncBody<Json>(
      load: v.selfBackupStatus,
      builder: (ctx, data, reload) {
        final status = toJson(data['status']);
        final backups = (data['backups'] as List? ?? const [])
            .map(toJson)
            .toList();
        final success = status['lastSuccess'] == true;
        final lastRun = toDate(status['lastRun']);
        final enabled = toBool(data['enabled']);

        return RefreshIndicator(
          onRefresh: reload,
          child: ListView(
            children: [
              Card(
                color: success || status['lastRun'] == null
                    ? null
                    : cs.errorContainer,
                child: ListTile(
                  leading: Icon(
                    status['lastRun'] == null
                        ? Icons.schedule
                        : success
                        ? Icons.check_circle_outline
                        : Icons.error_outline,
                  ),
                  title: Text(
                    status['lastRun'] == null
                        ? 'No Self-Backup Yet'
                        : success
                        ? 'Last Self-Backup Succeeded'
                        : 'Last Self-Backup Failed',
                  ),
                  subtitle: Text(
                    [
                      if (lastRun != null) fmtDate(lastRun),
                      if (status['lastDurationMs'] != null)
                        '${toInt(status['lastDurationMs'])} ms',
                      if (status['lastPath'] != null) '${status['lastPath']}',
                      if (status['lastError'] != null) '${status['lastError']}',
                    ].join(' · '),
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              Section(
                'Automatic Copies',
                children: [
                  ListTile(
                    leading: const Icon(Icons.timer_outlined),
                    title: const Text('Interval'),
                    trailing: Text(
                      enabled
                          ? 'Every ${toInt(data['intervalHours'])} h'
                          : 'Disabled',
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.history),
                    title: const Text('Keep'),
                    trailing: Text('${toInt(data['retain'])} copies'),
                  ),
                  ListTile(
                    leading: const Icon(Icons.folder_outlined),
                    title: const Text('Directory'),
                    subtitle: Text('${data['directory'] ?? ''}'),
                  ),
                  ListTile(
                    leading: const Icon(Icons.update),
                    title: const Text('Next Run'),
                    trailing: Text(
                      status['nextRun'] == null
                          ? 'After the next API start'
                          : fmtDate(toDate(status['nextRun'])),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.backup_outlined),
                    label: const Text('Run Backup Now'),
                    onPressed: () async {
                      final r = await guarded(ctx, v.runSelfBackup);
                      if (r == null || !ctx.mounted) return;
                      toast(ctx, 'Self-backup written to ${r['path']}');
                      await reload();
                    },
                  ),
                ),
              ),
              Section(
                'Copies On Disk',
                children: backups.isEmpty
                    ? [
                        const ListTile(
                          leading: Icon(Icons.inbox_outlined),
                          title: Text('No copies yet.'),
                        ),
                      ]
                    : [
                        for (final b in backups)
                          ListTile(
                            leading: const Icon(Icons.inventory_2_outlined),
                            title: Text('${b['name']}'),
                            subtitle: Text(
                              '${fmtBytes(toInt(b['bytes']))} · '
                              '${fmtDate(toDate(b['createdAt']))}',
                            ),
                          ),
                      ],
              ),
            ],
          ),
        );
      },
    );
  }
}
