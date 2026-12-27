part of 'admin_page.dart';

class _AuditTab extends ConsumerStatefulWidget {
  const _AuditTab();
  @override
  ConsumerState<_AuditTab> createState() => _AuditTabState();
}

class _AuditTabState extends ConsumerState<_AuditTab> {
  final _key = GlobalKey<CursorListState<Json>>();
  final _user = TextEditingController();
  final _path = TextEditingController();
  String _userFilter = '';
  String _pathFilter = '';

  Vaulton get _v => ref.read(vaultonProvider);

  @override
  void dispose() {
    _user.dispose();
    _path.dispose();
    super.dispose();
  }

  void _apply() {
    setState(() {
      _userFilter = _user.text.trim();
      _pathFilter = _path.text.trim();
    });
    _key.currentState?.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _user,
                  decoration: const InputDecoration(
                    labelText: 'User',
                    prefixIcon: Icon(Icons.person_outline),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _apply(),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _path,
                  decoration: const InputDecoration(
                    labelText: 'Path contains',
                    prefixIcon: Icon(Icons.route_outlined),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _apply(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'Apply filters',
                onPressed: _apply,
                icon: const Icon(Icons.filter_alt_outlined),
              ),
            ],
          ),
        ),
        Expanded(
          child: CursorList<Json>(
            key: _key,
            empty: 'No Audit Entries',
            emptyHint:
                'Mutating requests and sign-in attempts are recorded here.',
            fetch: (c) => _v.auditPage(
              cursor: c,
              user: _userFilter.isEmpty ? null : _userFilter,
              path: _pathFilter.isEmpty ? null : _pathFilter,
            ),
            itemBuilder: (ctx, e, i) {
              final status = toInt(e['statusCode']);
              final bad = status >= 400;
              final method = '${e['method'] ?? ''}';
              return ListTile(
                dense: true,
                leading: Icon(switch (method) {
                  'GET' => Icons.visibility_outlined,
                  'POST' => Icons.add_circle_outline,
                  'PUT' || 'PATCH' => Icons.edit_outlined,
                  'DELETE' => Icons.delete_outline,
                  _ => Icons.bolt_outlined,
                }, color: bad ? cs.error : cs.primary),
                title: Text(
                  '$method ${e['path']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                ),
                subtitle: Text(
                  '${e['userName'] ?? 'anonymous'} · ${e['remoteIp'] ?? '—'} · '
                  '${fmtDate(toDate(e['at']))} · ${toInt(e['durationMs'])} ms'
                  '${e['detail'] != null ? '\n${e['detail']}' : ''}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                isThreeLine: e['detail'] != null,
                trailing: Text(
                  '$status',
                  style: TextStyle(
                    color: bad ? cs.error : cs.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ maintenance
