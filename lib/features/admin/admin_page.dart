import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/scopes.dart';
import '../../core/util.dart';
import '../../core/vaulton.dart';
import '../../core/widgets.dart';
import '../backups/jobs_page.dart';
import '../backups/log_widgets.dart';

part 'admin_users_tab.dart';
part 'admin_vfs_tab.dart';
part 'admin_logs_tabs.dart';
part 'admin_audit_tab.dart';
part 'admin_maintenance_tab.dart';
part 'admin_user_dialog.dart';

class AdminPage extends ConsumerWidget {
  const AdminPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final u = ref.watch(userProvider)!;
    final tabs = <(String, Widget)>[
      ('System', const _StatusTab()),
      ('Users', const _UsersTab()),
      if (u.has(Scopes.jobsManage)) ('All Jobs', const JobsList(admin: true)),
      if (u.has(Scopes.adminVfs)) ('VFS', const _VfsTab()),
      if (u.has(Scopes.adminLogs)) ('Logs', const _LogsTab()),
      if (u.has(Scopes.adminLogs)) ('Audit', const _AuditTab()),
      if (u.has(Scopes.adminSettings)) ('Maintenance', const _MaintenanceTab()),
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Administration'),
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [for (final t in tabs) Tab(text: t.$1)],
          ),
        ),
        body: TabBarView(
          children: [
            for (var i = 0; i < tabs.length; i++)
              TabVisibility(index: i, child: tabs[i].$2),
          ],
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------- status
class _StatusCount {
  const _StatusCount(this.icon, this.label, this.value, this.color);
  final IconData icon;
  final String label;
  final int value;
  final Color color;
}

Widget _statusCountsTile(
  BuildContext context,
  String title,
  List<_StatusCount> counts,
  IconData icon,
) {
  return LayoutBuilder(
    builder: (context, constraints) {
      final narrow = constraints.maxWidth < 520;
      final badges = Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final c in counts)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: c.color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(c.icon, size: 14, color: c.color),
                  const SizedBox(width: 4),
                  Text(
                    '${c.value} ${c.label}',
                    style: Theme.of(context).textTheme.labelMedium
                        ?.copyWith(color: c.color, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
        ],
      );
      if (narrow) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [Icon(icon), const SizedBox(width: 16), Text(title)],
              ),
              const SizedBox(height: 8),
              badges,
            ],
          ),
        );
      }
      return ListTile(
        dense: true,
        leading: Icon(icon),
        title: Text(title),
        trailing: badges,
      );
    },
  );
}

class _StatusTab extends ConsumerWidget {
  const _StatusTab();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.read(vaultonProvider);
    final u = ref.watch(userProvider)!;
    final overview = v.adminOverview();
    return AsyncBody<Json>(
      load: v.status,
      builder: (ctx, s, reload) {
        Widget tile(String k, Object? val, [IconData? icon]) => ListTile(
          dense: true,
          leading: icon == null ? null : Icon(icon),
          title: Text(k),
          trailing: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: Text(
              '$val',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: Theme.of(ctx).textTheme.titleSmall,
            ),
          ),
        );
        final ok = toBool(s['backendReachable']);
        final backendError = toStr(s['backendError']);
        final cs = Theme.of(ctx).colorScheme;
        return RefreshIndicator(
          onRefresh: reload,
          child: ListView(
            children: [
              FutureBuilder<Json>(
                future: overview,
                builder: (ctx, snapshot) {
                  if (!snapshot.hasData) return const SizedBox.shrink();
                  final o = snapshot.data!;
                  String count(String key) => '${o[key] ?? 0}';
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.insights_outlined),
                              const SizedBox(width: 8),
                              Text(
                                'Server Statistics',
                                style: Theme.of(ctx).textTheme.titleMedium,
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              chip(
                                ctx,
                                '${count('users')} users',
                                icon: Icons.people_outline,
                              ),
                              chip(
                                ctx,
                                '${count('locations')} locations',
                                icon: Icons.storage_outlined,
                              ),
                              chip(
                                ctx,
                                '${count('dataFolders')} folders',
                                icon: Icons.folder_outlined,
                              ),
                              chip(
                                ctx,
                                '${count('backupVaults')} vaults',
                                icon: Icons.inventory_2_outlined,
                              ),
                              chip(
                                ctx,
                                '${count('cloudConnections')} cloud',
                                icon: Icons.cloud_outlined,
                              ),
                              if (toInt(o['personalLocations']) > 0)
                                chip(
                                  ctx,
                                  '${count('personalLocations')} personal',
                                  icon: Icons.lock_outline,
                                ),
                              chip(
                                ctx,
                                '${count('runningJobs')} running jobs',
                                icon: Icons.play_circle_outline,
                              ),
                              chip(
                                ctx,
                                '${count('queuedJobs')} queued',
                                icon: Icons.schedule,
                              ),
                              chip(
                                ctx,
                                '${count('activeTransfers')} transfers',
                                icon: Icons.swap_vert,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              Card(
                color: ok ? null : Theme.of(ctx).colorScheme.errorContainer,
                child: ListTile(
                  leading: Icon(
                    ok ? Icons.check_circle_outline : Icons.error_outline,
                  ),
                  title: Text(
                    ok
                        ? 'Storage Backend Reachable'
                        : 'Storage Backend Unreachable',
                  ),
                  subtitle: Text(
                    'Version ${s['version']} · ${s['environment']} · up ${fmtDuration(Duration(seconds: toInt(s['uptimeSeconds'])))}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: backendError == null || backendError.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'View Backend Error',
                          icon: const Icon(Icons.info_outline),
                          onPressed: () => showDialog<void>(
                            context: ctx,
                            builder: (dialogContext) {
                              final theme = Theme.of(dialogContext);
                              final colors = theme.colorScheme;
                              return AlertDialog(
                                insetPadding: const EdgeInsets.all(16),
                                title: const Text('Backend Diagnostics'),
                                content: SizedBox(
                                  width: 560,
                                  height:
                                      (MediaQuery.sizeOf(dialogContext).height -
                                              MediaQuery.viewInsetsOf(
                                                dialogContext,
                                              ).bottom -
                                              220)
                                          .clamp(160.0, 560.0)
                                          .toDouble(),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.all(12),
                                        decoration: BoxDecoration(
                                          color: colors.errorContainer,
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Icon(
                                              Icons.warning_amber_rounded,
                                              color: colors.onErrorContainer,
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                'The backend reported an error. Share these details with an administrator if you need help.',
                                                style: TextStyle(
                                                  color:
                                                      colors.onErrorContainer,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      Expanded(
                                        child: Container(
                                          width: double.infinity,
                                          padding: const EdgeInsets.all(12),
                                          decoration: BoxDecoration(
                                            color: colors.surfaceContainerHigh,
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                          child: SingleChildScrollView(
                                            child: SelectableText(
                                              backendError,
                                              style: theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                    fontFamily: 'monospace',
                                                  ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                actions: [
                                  TextButton.icon(
                                    onPressed: () => copyText(
                                      dialogContext,
                                      backendError,
                                      'Diagnostics copied.',
                                    ),
                                    icon: const Icon(Icons.copy_outlined),
                                    label: const Text('Copy Details'),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.pop(dialogContext),
                                    child: const Text('Close'),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                ),
              ),
              Section(
                'Overview',
                children: [
                  tile('Users', s['users'], Icons.people_outline),
                  tile('Locations', s['roots'], Icons.dns_outlined),
                  tile('Data Folders', s['dataPoints'], Icons.folder_outlined),
                  tile(
                    'Backup Vaults',
                    s['repoPoints'],
                    Icons.inventory_2_outlined,
                  ),
                  _statusCountsTile(ctx, 'Health', [
                    _StatusCount(
                      Icons.check_circle_outline,
                      'Healthy',
                      toInt(s['pointsHealthy']),
                      cs.primary,
                    ),
                    _StatusCount(
                      Icons.error_outline,
                      'Failed',
                      toInt(s['pointsFailed']),
                      cs.error,
                    ),
                    _StatusCount(
                      Icons.help_outline,
                      'Unknown',
                      toInt(s['pointsUnknown']),
                      cs.outline,
                    ),
                  ], Icons.monitor_heart_outlined),
                  _statusCountsTile(ctx, 'Jobs', [
                    _StatusCount(
                      Icons.schedule,
                      'Waiting',
                      toInt(s['jobsPending']),
                      cs.secondary,
                    ),
                    _StatusCount(
                      Icons.sync,
                      'Running',
                      toInt(s['jobsRunning']),
                      cs.tertiary,
                    ),
                  ], Icons.work_outline),
                  tile(
                    'Failed Jobs (24h)',
                    s['jobsFailedLast24h'],
                    Icons.warning_amber_outlined,
                  ),
                  tile(
                    'Enabled Schedules',
                    s['schedulesEnabled'],
                    Icons.schedule,
                  ),
                  tile(
                    'SMB',
                    toBool(s['smbRunning'])
                        ? 'Running · ${s['smbShares']} shares'
                        : 'Stopped',
                    Icons.folder_shared_outlined,
                  ),
                  tile(
                    'Email',
                    toBool(s['emailEnabled'])
                        ? 'Enabled · ${s['emailPending']} queued'
                        : 'Disabled',
                    Icons.email_outlined,
                  ),
                ],
              ),
              if (u.has(Scopes.adminVfs))
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        icon: const Icon(Icons.mark_email_read_outlined),
                        label: const Text('Send Test Email'),
                        onPressed: () async {
                          await guarded(ctx, v.testEmail);
                          if (ctx.mounted) toast(ctx, 'Test email sent.');
                        },
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

// ------------------------------------------------------------------ users
