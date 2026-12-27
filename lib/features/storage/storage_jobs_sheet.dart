part of 'storage_page.dart';

class DataJobsPage extends ConsumerWidget {
  const DataJobsPage({super.key, required this.data});
  final Point data;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: Text('Jobs · ${data.name}')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => startBackup(context, ref, data: data),
      icon: const Icon(Icons.backup),
      label: const Text('Backup'),
    ),
    body: JobsList(dataId: data.id),
  );
}

/// Details for one storage location, including who it is shared with.
class _RootSheet extends StatefulWidget {
  const _RootSheet({
    required this.root,
    required this.vaulton,
    required this.onShare,
    required this.onEdit,
    required this.onDelete,
    required this.onReconnect,
  });
  final Root root;
  final Vaulton vaulton;
  final VoidCallback onShare, onEdit, onDelete, onReconnect;
  @override
  State<_RootSheet> createState() => _RootSheetState();
}

class _RootSheetState extends State<_RootSheet> {
  List<Json>? _shares;
  bool _failed = false;
  String? _refreshError;
  DateTime? _tokenExpiresAt;

  bool get _cloudNeedsAttention =>
      _refreshError != null ||
      (_tokenExpiresAt != null && !_tokenExpiresAt!.isAfter(DateTime.now()));

  @override
  void initState() {
    super.initState();
    _refreshError = widget.root.cloudTokenRefreshError;
    _tokenExpiresAt = widget.root.cloudTokenExpiresAt;
    if (widget.root.isPrivateCloud) {
      widget.vaulton
          .root(widget.root.id)
          .then((fresh) {
            if (mounted) {
              setState(() {
                _refreshError = fresh.cloudTokenRefreshError;
                _tokenExpiresAt = fresh.cloudTokenExpiresAt;
              });
            }
          })
          .catchError((_) {});
    }
    if (widget.root.isShareable) {
      widget.vaulton
          .shares(widget.root.id)
          .then((v) {
            if (mounted) setState(() => _shares = v);
          })
          .catchError((_) {
            if (mounted) setState(() => _failed = true);
          });
    }
  }

  Widget _row(IconData icon, String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Icon(icon, size: 20, color: Theme.of(context).colorScheme.outline),
        const SizedBox(width: 12),
        Text(label, style: Theme.of(context).textTheme.bodyMedium),
        const Spacer(),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final r = widget.root;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final allocated = r.allocatedBytes;
    final rawScheme = '${r.source?['scheme'] ?? ''}';
    final scheme = _sourceLabel(rawScheme);
    final holds = [
      if (r.isDataAllowed) 'Data Folders',
      if (r.isRepoAllowed) 'Backup Vaults',
    ];
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: cs.secondaryContainer,
                child: Icon(Icons.dns_outlined, color: cs.onSecondaryContainer),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.name,
                      style: t.titleLarge,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      r.isPersonal
                          ? 'Personal · Owned by You'
                          : (r.isOwner
                                ? 'Owned by You'
                                : 'Shared by ${r.userName}'),
                      style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (r.isOwner) ...[
            UsageBar(used: allocated, max: r.maxBytes),
            const SizedBox(height: 6),
            Text(
              '${fmtBytes(allocated)} allocated · ${fmtBytes(r.freeBytes)} available of ${fmtBytes(r.maxBytes)}',
              style: t.bodySmall,
            ),
          ] else ...[
            UsageBar(used: r.freeBytes, max: r.maxBytes),
            const SizedBox(height: 6),
            Text(
              'Available to you: ${fmtBytes(r.freeBytes)}',
              style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
          const SizedBox(height: 8),
          if (scheme.isNotEmpty)
            _row(Icons.cable_outlined, 'Connection Type', scheme),
          if (r.isOwner && _cloudNeedsAttention) ...[
            const Divider(height: 28),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.warning_amber_rounded, color: cs.error),
              title: const Text('Cloud Connection Needs Attention'),
              subtitle: Text(
                _refreshError ?? 'The access token has expired. Reconnect this location to restore access.',
              ),
              trailing: TextButton(
                onPressed: widget.onReconnect,
                child: const Text('Reconnect'),
              ),
            ),
          ],
          _row(
            Icons.inventory_2_outlined,
            'Can Hold',
            holds.isEmpty ? 'Nothing Yet' : holds.join(' and '),
          ),
          const Divider(height: 28),
          Text('Who Can Use It', style: t.titleSmall),
          const SizedBox(height: 8),
          if (r.isPersonal)
            Text(
              'This personal location is private. Only you can use it, and it cannot be shared.',
              style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            )
          else if (r.isPrivateCloud)
            Text(
              'This cloud connection is private. Only you can use it, and it cannot be shared.',
              style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            )
          else if (!r.isOwner)
            Text(
              'Only the owner can manage access.',
              style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            )
          else if (_failed)
            Text(
              'Couldn’t load sharing.',
              style: t.bodyMedium?.copyWith(color: cs.error),
            )
          else if (_shares == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: LinearProgressIndicator(),
            )
          else if (_shares!.isEmpty)
            Text(
              'Not shared. Only you can use this location.',
              style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            )
          else
            for (final s in _shares!)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: CircleAvatar(
                  radius: 16,
                  child: Text(
                    '${s['userName']}'.isEmpty
                        ? '?'
                        : '${s['userName']}'[0].toUpperCase(),
                  ),
                ),
                title: Text('${s['userName']}'),
                trailing: Text(
                  'Up to ${fmtBytes(toInt(s['maxBytes']))}',
                  style: t.bodySmall,
                ),
              ),
          if (r.isOwner) ...[
            if (r.isShareable) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: widget.onShare,
                  icon: const Icon(Icons.group_add_outlined),
                  label: Text(
                    _shares != null && _shares!.isNotEmpty
                        ? 'Manage Sharing'
                        : 'Share This Location',
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: widget.onEdit,
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Edit Location'),
                ),
                TextButton.icon(
                  onPressed: widget.onDelete,
                  style: TextButton.styleFrom(foregroundColor: cs.error),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Delete'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
