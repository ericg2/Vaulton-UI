part of 'admin_page.dart';

class _UsersTab extends ConsumerStatefulWidget {
  const _UsersTab();
  @override
  ConsumerState<_UsersTab> createState() => _UsersTabState();
}

class _UsersTabState extends ConsumerState<_UsersTab> {
  final _key = GlobalKey<CursorListState<UserAccount>>();
  String _search = '';
  Vaulton get _v => ref.read(vaultonProvider);
  bool get _manage => ref.read(userProvider)!.has(Scopes.usersManage);

  Future<void> _create() async {
    final draft = await showDialog<_NewUserDraft>(
      context: context,
      builder: (_) => const _NewUserDialog(),
    );
    if (draft == null || !mounted) return;
    final r = await guarded(
      context,
      () => _v.addUser({
        'username': draft.username,
        if (draft.firstName.isNotEmpty) 'firstName': draft.firstName,
        if (draft.lastName.isNotEmpty) 'lastName': draft.lastName,
        if (draft.email.isNotEmpty) 'email': draft.email,
        'sendWelcomeEmail': draft.sendWelcomeEmail,
      }),
    );
    if (r == null || !mounted) return;
    _key.currentState?.refresh();
    _showPassword(
      'Temporary password for ${r['userName']}',
      '${r['temporaryPassword']}',
    );
  }

  void _showPassword(String title, String pw) => showDialog(
    context: context,
    builder: (ctx) {
      final colors = Theme.of(ctx).colorScheme;
      return AlertDialog(
        insetPadding: const EdgeInsets.all(16),
        title: Text(title),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.secondaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'This temporary password is shown only once. The user must change it at first sign-in.',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: SelectableText(
                  pw,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 18),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => copyText(ctx, pw),
            child: const Text('Copy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Done'),
          ),
        ],
      );
    },
  );

  Future<void> _scopes(UserAccount u) async {
    final all = await guarded(context, _v.scopes);
    if (all == null || !mounted) return;
    final available = all.where((s) => s.name != 'Users.List').toList();
    final chosen = {...u.scopes};
    var search = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final q = search.toLowerCase();
          final visible = available
              .where(
                (scope) =>
                    scope.name.toLowerCase().contains(q) ||
                    scope.description.toLowerCase().contains(q),
              )
              .toList();
          return AlertDialog(
            title: Text('Permissions for ${u.userName}'),
            insetPadding: const EdgeInsets.all(16),
            content: SizedBox(
              width: 520,
              height:
                  (MediaQuery.sizeOf(ctx).height -
                          MediaQuery.viewInsetsOf(ctx).bottom -
                          200)
                      .clamp(140.0, 560.0)
                      .toDouble(),
              child: Column(
                children: [
                  TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Find a permission',
                    ),
                    onChanged: (value) => set(() => search = value),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${chosen.length} of ${available.length} permissions selected',
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                      ),
                      TextButton(
                        onPressed: () => set(chosen.clear),
                        child: const Text('Clear all'),
                      ),
                    ],
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: visible.isEmpty
                        ? const Center(child: Text('No matching permissions.'))
                        : ListView.builder(
                            itemCount: visible.length,
                            itemBuilder: (context, index) {
                              final scope = visible[index];
                              return CheckboxListTile(
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                title: Text(scope.name),
                                subtitle: Text(scope.description),
                                value: chosen.contains(scope.name),
                                onChanged: (value) => set(
                                  () => value == true
                                      ? chosen.add(scope.name)
                                      : chosen.remove(scope.name),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton.icon(
                onPressed: () => Navigator.pop(ctx, true),
                icon: const Icon(Icons.save_outlined),
                label: const Text('Save Permissions'),
              ),
            ],
          );
        },
      ),
    );
    if (ok != true) return;
    final saved = await guarded(
      context,
      () => _v.setScopes(u.userName, chosen.toList()),
    );
    if (saved == null || !mounted) return;
    _key.currentState?.refresh();
    toast(context, 'Permissions updated.');
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(userProvider)!;
    return Scaffold(
      floatingActionButton: _manage
          ? FloatingActionButton.extended(
              onPressed: _create,
              icon: const Icon(Icons.person_add_alt),
              label: const Text('New User'),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search users',
              ),
              onSubmitted: (v) => setState(() => _search = v.trim()),
            ),
          ),
          Expanded(
            child: CursorList<UserAccount>(
              key: ValueKey(_search),
              empty: 'No users.',
              emptyIcon: Icons.people_outline,
              fetch: (c) => _v.users(search: _search, cursor: c),
              itemBuilder: (ctx, u, i) => Card(
                child: ListTile(
                  leading: CircleAvatar(
                    child: Text(
                      u.userName.isEmpty ? '?' : u.userName[0].toUpperCase(),
                    ),
                  ),
                  title: Text(u.displayName),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${u.userName}${u.email != null ? ' · ${u.email}' : ''}\nLast sign-in ${fmtDate(u.lastLogin)}',
                      ),
                      Wrap(
                        children: [
                          if (u.isLockedOut)
                            chip(
                              ctx,
                              'Locked',
                              color: Theme.of(ctx).colorScheme.errorContainer,
                            ),
                          if (u.mustChangePassword)
                            chip(ctx, 'Temporary Password'),
                          for (final s in u.scopes) chip(ctx, s),
                        ],
                      ),
                    ],
                  ),
                  isThreeLine: true,
                  trailing: _manage
                      ? RowMenuButton(
                          onSelected: (a) async {
                            switch (a) {
                              case 'scopes':
                                _scopes(u);
                              case 'lock':
                                await guarded(
                                  context,
                                  () => u.isLockedOut
                                      ? _v.unlockUser(u.userName)
                                      : _v.lockUser(u.userName),
                                );
                                _key.currentState?.refresh();
                              case 'reset':
                                if (await confirm(
                                  context,
                                  'Reset Password?',
                                  'A new temporary password is created and all sessions of ${u.userName} end.',
                                  ok: 'Reset Password',
                                  danger: true,
                                )) {
                                  final r = await guarded(
                                    context,
                                    () => _v.resetPassword(u.userName),
                                  );
                                  if (r != null && context.mounted) {
                                    _showPassword(
                                      'New password for ${u.userName}',
                                      '${r['temporaryPassword']}',
                                    );
                                  }
                                }
                              case 'revoke':
                                await guarded(
                                  context,
                                  () => _v.revokeSessions(u.userName),
                                );
                                if (context.mounted) {
                                  toast(context, 'Sessions ended.');
                                }
                              case 'del':
                                if (await confirm(
                                  context,
                                  'Delete ${u.userName}?',
                                  'Deletes the user and everything they own.',
                                  ok: 'Delete',
                                  danger: true,
                                )) {
                                  await guarded(
                                    context,
                                    () => _v.deleteUser(u.userName),
                                  );
                                  _key.currentState?.refresh();
                                }
                            }
                          },
                          items: [
                            const PopupMenuItem(
                              value: 'scopes',
                              child: Text('Edit Permissions'),
                            ),
                            PopupMenuItem(
                              value: 'lock',
                              child: Text(u.isLockedOut ? 'Unlock' : 'Lock'),
                            ),
                            const PopupMenuItem(
                              value: 'reset',
                              child: Text('Reset Password'),
                            ),
                            const PopupMenuItem(
                              value: 'revoke',
                              child: Text('Revoke Sessions'),
                            ),
                            if (u.userName != me.userName)
                              const PopupMenuItem(
                                value: 'del',
                                child: Text('Delete'),
                              ),
                          ],
                        )
                      : null,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------------------- vfs
