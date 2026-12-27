part of 'admin_page.dart';

class _VfsTab extends ConsumerStatefulWidget {
  const _VfsTab();
  @override
  ConsumerState<_VfsTab> createState() => _VfsTabState();
}

class _VfsTabState extends ConsumerState<_VfsTab> {
  final _key = GlobalKey<CursorListState<Json>>();

  Future<void> _resetQuota(Json p) async {
    final user = '${p['user']}';
    final pointId = '${p['pointId']}';
    final pointName = '${p['name']}';
    final ok = await confirm(
      context,
      'Reset Tracked Usage?',
      'This sets Vaulton’s recorded usage to zero. Only do this after the files have been deleted from the remote storage.',
      ok: 'Reset Usage',
      danger: true,
    );
    if (!ok || !mounted) return;

    await guarded(
      context,
      () => ref.read(vaultonProvider).resetQuota(user, pointId),
    );
    if (!mounted) return;
    await _key.currentState?.refresh();
    if (mounted) toast(context, 'Recorded usage reset for $pointName.');
  }

  @override
  Widget build(BuildContext context) {
    final v = ref.read(vaultonProvider);
    return CursorList<Json>(
      key: _key,
      empty: 'No storage entries yet.',
      fetch: (c) => v.vfs(cursor: c),
      itemBuilder: (ctx, p, i) {
        final err = toStr(p['error']);
        final health = '${p['health'] ?? 'Unknown'}';
        final updatedRaw =
            p['healthUpdatedAt'] ??
            p['updatedAt'] ??
            p['updated'] ??
            p['lastHealthCheck'];
        final updated = updatedRaw == null ? null : toDate(updatedRaw);
        final cs = Theme.of(ctx).colorScheme;
        final remote = toBool(p['remote']);
        return Card(
          child: LayoutBuilder(
            builder: (ctx2, constraints) {
              final narrow = constraints.maxWidth < 420;
              return ListTile(
                contentPadding: const EdgeInsets.only(left: 8, right: 4),
                leading: Icon(
                  err != null ? Icons.error_outline : Icons.storage_outlined,
                  color: err != null ? cs.error : null,
                ),
                title: Text(
                  '${p['name']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        chip(ctx, '${p['user']}'),
                        chip(ctx, remote ? 'Remote' : 'Local'),
                        chip(
                          ctx,
                          updated == null
                              ? health
                              : '$health · ${fmtDate(updated)}',
                          color: err != null ? cs.errorContainer : null,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${fmtBytes(toInt(p['usedBytes']))} of ${fmtBytes(toInt(p['maxBytes']))} · ${toBool(p['canWrite']) ? 'Can Make Changes' : 'View Only'}',
                    ),
                    if (err != null && err.isNotEmpty)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(0, 36),
                          ),
                          onPressed: () => showDialog<void>(
                            context: ctx,
                            builder: (dialogContext) => AlertDialog(
                              title: Text('Storage Issue · ${p['name']}'),
                              content: SingleChildScrollView(
                                child: SelectableText(err),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(dialogContext),
                                  child: const Text('Close'),
                                ),
                              ],
                            ),
                          ),
                          icon: const Icon(Icons.info_outline, size: 18),
                          label: const Text('View Error'),
                        ),
                      ),
                    if (narrow && remote)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Wrap(
                          children: [
                            OutlinedButton.icon(
                              onPressed: () => _resetQuota(p),
                              icon: const Icon(Icons.restart_alt, size: 18),
                              label: const Text('Reset Quota'),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                minimumSize: const Size(0, 36),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                isThreeLine: true,
                trailing: narrow
                    ? IconButton(
                        tooltip: 'Refresh User Storage',
                        icon: const Icon(Icons.refresh),
                        onPressed: () async {
                          await guarded(ctx, () => v.reloadVfs('${p['user']}'));
                          if (ctx.mounted) {
                            await _key.currentState?.refresh();
                            toast(ctx, 'Reloaded ${p['user']}.');
                          }
                        },
                      )
                    : Wrap(
                        spacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (remote)
                            OutlinedButton.icon(
                              onPressed: () => _resetQuota(p),
                              icon: const Icon(Icons.restart_alt),
                              label: const Text(
                                'Reset Quota',
                                textAlign: TextAlign.center,
                              ),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                minimumSize: const Size(0, 40),
                              ),
                            ),
                          IconButton(
                            tooltip: 'Refresh User Storage',
                            icon: const Icon(Icons.refresh),
                            onPressed: () async {
                              await guarded(
                                ctx,
                                () => v.reloadVfs('${p['user']}'),
                              );
                              if (ctx.mounted) {
                                await _key.currentState?.refresh();
                                toast(ctx, 'Reloaded ${p['user']}.');
                              }
                            },
                          ),
                        ],
                      ),
              );
            },
          ),
        );
      },
    );
  }
}
