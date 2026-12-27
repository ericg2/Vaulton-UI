part of 'storage_page.dart';

class PointsTab extends ConsumerStatefulWidget {
  const PointsTab({super.key, required this.repo});
  final bool repo;
  @override
  ConsumerState<PointsTab> createState() => _PointsTabState();
}

class _PointsTabState extends ConsumerState<PointsTab> {
  final _key = GlobalKey<CursorListState<Point>>();
  Vaulton get _v => ref.read(vaultonProvider);
  List<Root> _roots = const [];

  @override
  void initState() {
    super.initState();
    _loadRoots();
  }

  Future<void> _loadRoots() async {
    try {
      final roots = await _v.roots(limit: 200);
      if (mounted) setState(() => _roots = roots.items);
    } catch (_) {}
  }

  Future<void> _create() async {
    final roots = await guarded(context, () => _v.roots(limit: 200));
    if (roots == null || !mounted) return;
    final usable = roots.items
        .where((r) => widget.repo ? r.isRepoAllowed : r.isDataAllowed)
        .toList();
    if (usable.isEmpty) {
      return toast(
        context,
        'There is no storage location available for ${widget.repo ? 'backup vaults' : 'data folders'}. Add a location or ask its owner to share one.',
        error: true,
      );
    }
    var encryptionEnabled = false;
    if (!widget.repo) {
      try {
        encryptionEnabled = await _v.dataFolderEncryptionEnabled();
      } catch (_) {}
    }
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => NewDataPointSheet(
        repo: widget.repo,
        roots: usable,
        vaulton: _v,
        encryptionEnabled: encryptionEnabled,
        accountPassword: ref.read(authProvider.notifier).accountPassword,
      ),
    );
    if (created == true && mounted) {
      _key.currentState?.refresh();
      notifyPointsChanged(ref);
    }
  }

  Future<void> _edit(Point p) async {
    final root = await guarded(context, () => _v.root(p.rootId));
    if (root == null || !mounted) return;
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => _EditPointSheet(point: p, root: root, repo: widget.repo),
    );
    if (result == null || !mounted) return;
    final saved = await guarded(
      context,
      () =>
          widget.repo ? _v.patchRepo(p.id, result) : _v.patchData(p.id, result),
    );
    if (saved != null && mounted) {
      _key.currentState?.refresh();
      notifyPointsChanged(ref);
      toast(
        context,
        '${widget.repo ? 'Backup vault' : 'Data folder'} updated.',
      );
    }
  }

  Future<void> _delete(Point p) async {
    if (!await confirm(
      context,
      'Delete “${p.name}”?',
      widget.repo
          ? 'Its schedules and job history are removed. Stored backups are kept.'
          : p.isEncrypted
          ? 'Permanently deletes all files in this Data Folder and its encryption metadata. This cannot be undone. Independent storage backups may still contain copies.'
          : 'Permanently deletes all files and folders stored in this Data Folder. This cannot be undone.',
      ok: widget.repo ? 'Delete' : 'Delete Permanently',
      danger: true,
    )) {
      return;
    }
    final deleted = await guarded<bool>(context, () async {
      if (widget.repo) {
        await _v.deleteRepo(p.id);
      } else {
        await _v.deleteData(p.id, confirmEncryptedKeyRemoval: p.isEncrypted);
      }
      return true;
    });
    if (deleted != true || !mounted) return;
    if (!widget.repo) {
      ref.read(transferProvider.notifier).clearForPoint(p.id);
      ref.read(settingsProvider.notifier).clearLastPoint(ifMatches: p.id);
    }
    _key.currentState?.refresh();
    notifyPointsChanged(ref);
  }

  @override
  Widget build(BuildContext context) {
    // Upload / delete / move finished somewhere else: refresh usage numbers in place.
    ref.listen(epochProvider, (_, _) {
      _key.currentState?.silentRefresh(force: true);
      _loadRoots();
    });
    // A folder was created, renamed, locked or unlocked elsewhere.
    ref.listen(pointListEpochProvider, (_, _) {
      _key.currentState?.silentRefresh(force: true);
    });
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _create,
        icon: const Icon(Icons.add),
        label: Text('New ${widget.repo ? 'Backup Vault' : 'Data Folder'}'),
      ),
      body: CursorList<Point>(
        key: _key,
        empty: 'No ${widget.repo ? 'backup vaults' : 'data folders'} yet.',
        emptyHint: widget.repo
            ? 'Create a backup vault in a storage location. You can choose it when you back up a data folder.'
            : 'Create a data folder in a storage location. You can upload files to it and choose it as the source for backups.',
        emptyIcon: widget.repo
            ? Icons.inventory_2_outlined
            : Icons.folder_outlined,
        autoRefresh: const Duration(seconds: 30),
        fetch: (c) async {
          final page = widget.repo
              ? await _v.repos(cursor: c)
              : await _v.datas(cursor: c);
          if (widget.repo) return page;
          final accountPassword = ref
              .read(authProvider.notifier)
              .accountPassword;
          final items = <Point>[];
          for (final point in page.items) {
            items.add(
              await tryAutoUnlockDataFolder(_v, point, accountPassword),
            );
          }
          return Paged(items, page.nextCursor, page.hasMore);
        },
        isSame: (a, b) =>
            a.id == b.id &&
            a.name == b.name &&
            a.usedBytes == b.usedBytes &&
            a.health == b.health &&
            a.isError == b.isError &&
            a.isUnlocked == b.isUnlocked,
        itemBuilder: (ctx, p, i) => _pointCard(ctx, p),
      ),
    );
  }

  void _openRepo(Point p, {int tab = 0}) => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => RepoPage(repoId: p.id, repo: p, initialTab: tab),
    ),
  );

  Future<void> _unlockDataFolder(BuildContext ctx, Point point) async {
    final unlocked = await unlockDataFolderWithPrompt(
      ctx,
      vaulton: _v,
      point: point,
      accountPassword: ref.read(authProvider.notifier).accountPassword,
    );
    if (unlocked && mounted) {
      _key.currentState?.refresh();
      // The folder is now open everywhere, not just on this screen.
      notifyPointsChanged(ref);
    }
  }

  Future<void> _changeDataPassword(BuildContext ctx, Point point) async {
    final currentPassword = TextEditingController();
    final newPassword = TextEditingController();
    final confirmPassword = TextEditingController();
    var busy = false;
    var error = '';
    var syncPending = false;

    final changed = await showDialog<bool>(
      context: ctx,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          Future<void> submit() async {
            if (busy) return;
            if (currentPassword.text.trim().isEmpty) {
              setDialogState(() => error = 'Enter the current password.');
              return;
            }
            final passwordError = validateDataFolderEncryptionPassword(
              newPassword.text,
              emptyMessage: 'Enter a new password.',
            );
            if (passwordError != null) {
              setDialogState(() => error = passwordError);
              return;
            }
            if (newPassword.text != confirmPassword.text) {
              setDialogState(() => error = 'The new passwords do not match.');
              return;
            }
            setDialogState(() {
              busy = true;
              error = '';
            });
            try {
              final updated = await _v.changeDataPassword(
                point.id,
                currentPassword.text,
                newPassword.text,
              );
              syncPending = updated.encryptionSyncPending;
              currentPassword.clear();
              newPassword.clear();
              confirmPassword.clear();
              if (dialogContext.mounted) Navigator.pop(dialogContext, true);
            } catch (e) {
              currentPassword.clear();
              newPassword.clear();
              confirmPassword.clear();
              setDialogState(() {
                busy = false;
                error = e.toString();
              });
            }
          }

          return PopScope(
            canPop: !busy,
            child: AlertDialog(
              title: const Text('Change Data Folder Password'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: currentPassword,
                      obscureText: true,
                      maxLength: 1024,
                      autofocus: true,
                      decoration: const InputDecoration(
                        labelText: 'Current Password',
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: newPassword,
                      obscureText: true,
                      maxLength: 1024,
                      decoration: const InputDecoration(
                        labelText: 'New Password',
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: confirmPassword,
                      obscureText: true,
                      maxLength: 1024,
                      decoration: const InputDecoration(
                        labelText: 'Confirm New Password',
                        counterText: '',
                      ),
                      onSubmitted: (_) => submit(),
                    ),
                    if (error.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          error,
                          style: TextStyle(
                            color: Theme.of(dialogContext).colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Your files are not re-encrypted. Your existing recovery key remains valid.',
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: busy
                      ? null
                      : () => Navigator.pop(dialogContext, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: busy ? null : submit,
                  child: Text(busy ? 'Changing…' : 'Change Password'),
                ),
              ],
            ),
          );
        },
      ),
    );

    currentPassword.clear();
    newPassword.clear();
    confirmPassword.clear();
    currentPassword.dispose();
    newPassword.dispose();
    confirmPassword.dispose();
    if (changed == true && ctx.mounted) {
      _key.currentState?.refresh();
      notifyPointsChanged(ref);
      toast(
        ctx,
        syncPending
            ? 'Password changed. Vaulton is finishing the update; keep the folder unlocked until it is done.'
            : 'Data Folder password changed.',
      );
    }
  }

  Future<void> _rotateRecoveryKey(BuildContext ctx, Point point) async {
    final password = TextEditingController();
    var busy = false;
    var error = '';
    var recoveryKey = '';
    var syncPending = false;

    try {
      final saved = await showDialog<bool>(
        context: ctx,
        barrierDismissible: false,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            Future<void> rotate() async {
              if (busy || recoveryKey.isNotEmpty) return;
              final validation = validateDataFolderEncryptionPassword(
                password.text,
              );
              if (validation != null) {
                setDialogState(() => error = validation);
                return;
              }
              setDialogState(() {
                busy = true;
                error = '';
              });
              try {
                final updated = await _v.rotateDataRecoveryKey(
                  point.id,
                  password.text,
                );
                if (updated.recoveryKey == null ||
                    updated.recoveryKey!.isEmpty) {
                  throw Exception(
                    'The server did not return a new recovery key.',
                  );
                }
                password.clear();
                if (!dialogContext.mounted) return;
                setDialogState(() {
                  recoveryKey = updated.recoveryKey!;
                  syncPending = updated.encryptionSyncPending;
                  busy = false;
                });
              } catch (e) {
                password.clear();
                if (dialogContext.mounted) {
                  setDialogState(() {
                    busy = false;
                    error = e.toString();
                  });
                }
              }
            }

            final showingKey = recoveryKey.isNotEmpty;
            return PopScope(
              canPop: !busy && !showingKey,
              child: AlertDialog(
                title: Text(
                  showingKey
                      ? 'Save Your New Recovery Key'
                      : 'Create New Recovery Key',
                ),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (showingKey) ...[
                        if (syncPending) ...[
                          Text(
                            'The new key is saved, but Vaulton is still finishing the update. Keep this folder unlocked until it is done.',
                            style: Theme.of(dialogContext).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(dialogContext)
                                      .colorScheme
                                      .error,
                                ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        const Text(
                          'Your old recovery key will stop working. Save this new key somewhere safe; it will only be shown once.',
                        ),
                        const SizedBox(height: 12),
                        SelectableText(recoveryKey),
                      ] else ...[
                        const Text(
                          'Enter the folder password. Your current recovery key will stop working, and a new one will be shown once.',
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: password,
                          obscureText: true,
                          autofocus: true,
                          maxLength: 1024,
                          decoration: const InputDecoration(
                            labelText: 'Data Folder Password',
                            counterText: '',
                          ),
                          onSubmitted: (_) => rotate(),
                        ),
                        if (error.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            error,
                            style: TextStyle(
                              color: Theme.of(dialogContext).colorScheme.error,
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
                actions: [
                  if (!showingKey)
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => Navigator.pop(dialogContext, false),
                      child: const Text('Cancel'),
                    ),
                  FilledButton(
                    onPressed: busy
                        ? null
                        : showingKey
                        ? () => Navigator.pop(dialogContext, true)
                        : rotate,
                    child: Text(
                      busy
                          ? 'Regenerating…'
                          : showingKey
                          ? 'I Have Saved It'
                          : 'Regenerate Key',
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      );
      recoveryKey = '';
      if (saved == true && mounted) {
        _key.currentState?.refresh();
        notifyPointsChanged(ref);
        toast(
          ctx,
          syncPending
              ? 'New recovery key created. Keep the folder unlocked until the update is complete.'
              : 'New recovery key created.',
        );
      }
    } finally {
      password.clear();
      password.dispose();
    }
  }

  Future<void> _manageDataEncryption(BuildContext ctx, Point point) async {
    if (!point.isEncrypted) return;
    if (point.isUnlocked) {
      final confirmed = await showDialog<bool>(
        context: ctx,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Lock Data Folder?'),
          content: const Text(
            'You will not be able to open or change files until the folder is unlocked again. An operation already running may finish.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Lock Folder'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      try {
        await _v.lockData(point.id);
        markDataFolderManuallyLocked(point.id);
        if (mounted) {
          _key.currentState?.refresh();
          // The folder is closed everywhere, not just on this screen.
          notifyPointsChanged(ref);
        }
      } catch (e) {
        if (mounted) toast(context, e.toString(), error: true);
      }
    } else {
      await _unlockDataFolder(ctx, point);
    }
  }

  Widget _pointCard(BuildContext ctx, Point p) {
    final cs = Theme.of(ctx).colorScheme;
    final tt = Theme.of(ctx).textTheme;
    final locationName =
        _roots.where((r) => r.id == p.rootId).map((r) => r.name).firstOrNull ??
        (p.rootId.length > 8 ? p.rootId.substring(0, 8) : p.rootId);
    final canOpenData = widget.repo || !p.isEncrypted || p.isUnlocked;
    final actions = widget.repo
        ? <Widget>[
            FilledButton.tonalIcon(
              onPressed: () => Navigator.push(
                ctx,
                MaterialPageRoute(builder: (_) => SnapshotBrowserPage(repo: p)),
              ),
              icon: const Icon(Icons.folder_open_outlined),
              label: const Text('Browse'),
            ),
            FilledButton.icon(
              onPressed: () => startBackup(ctx, ref, repo: p),
              icon: const Icon(Icons.backup_outlined),
              label: const Text('Backup'),
            ),
          ]
        : <Widget>[
            FilledButton.tonalIcon(
              onPressed: canOpenData
                  ? () => Navigator.push(
                      ctx,
                      MaterialPageRoute(
                        builder: (_) => FilesPage(initialPointId: p.id),
                      ),
                    )
                  : () => _unlockDataFolder(ctx, p),
              icon: Icon(
                canOpenData
                    ? Icons.folder_open_outlined
                    : Icons.lock_open_outlined,
              ),
              label: Text(canOpenData ? 'Open' : 'Unlock'),
            ),
            FilledButton.icon(
              onPressed: canOpenData
                  ? () => startBackup(ctx, ref, data: p)
                  : null,
              icon: const Icon(Icons.backup_outlined),
              label: const Text('Backup'),
            ),
          ];
    return Card(
      child: InkWell(
        onTap: () {
          if (widget.repo) {
            _openRepo(p);
          } else if (canOpenData) {
            Navigator.push(
              ctx,
              MaterialPageRoute(
                builder: (_) => FilesPage(initialPointId: p.id),
              ),
            );
          } else {
            _unlockDataFolder(ctx, p);
          }
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    widget.repo
                        ? Icons.inventory_2_outlined
                        : Icons.folder_outlined,
                    color: cs.onSurfaceVariant,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.titleMedium,
                        ),
                        Text(
                          locationName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        if (!widget.repo && p.isEncrypted)
                          Text(
                            p.isUnlocked
                                ? 'Protected · Ready'
                                : 'Protected · Locked',
                            style: tt.bodySmall?.copyWith(
                              color: p.isUnlocked ? cs.primary : cs.error,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ),
                  chip(
                    ctx,
                    p.healthLabel,
                    color: p.isError ? cs.errorContainer : null,
                    inline: true,
                  ),
                  RowMenuButton(
                    onSelected: (a) {
                      switch (a) {
                        case 'edit':
                          _edit(p);
                        case 'security':
                          _manageDataEncryption(ctx, p);
                        case 'recovery':
                          _rotateRecoveryKey(ctx, p);
                        case 'password':
                          _changeDataPassword(ctx, p);
                        case 'jobs':
                          if (widget.repo) {
                            _openRepo(p, tab: 1);
                          } else {
                            Navigator.push(
                              ctx,
                              MaterialPageRoute(
                                builder: (_) => DataJobsPage(data: p),
                              ),
                            );
                          }
                        case 'snaps':
                          _openRepo(p, tab: 0);
                        case 'sched':
                          _openRepo(p, tab: 2);
                        case 'del':
                          _delete(p);
                      }
                    },
                    items: [
                      const PopupMenuItem(value: 'edit', child: Text('Edit')),
                      if (!widget.repo && p.isEncrypted) ...[
                        PopupMenuItem(
                          value: 'security',
                          child: Text(
                            p.isUnlocked ? 'Lock Folder' : 'Unlock Folder',
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'password',
                          child: Text('Change Password'),
                        ),
                        const PopupMenuItem(
                          value: 'recovery',
                          child: Text('Regenerate Recovery Key'),
                        ),
                      ],
                      if (widget.repo)
                        const PopupMenuItem(
                          value: 'snaps',
                          child: Text('Snapshots'),
                        ),
                      const PopupMenuItem(value: 'jobs', child: Text('Jobs')),
                      if (widget.repo)
                        const PopupMenuItem(
                          value: 'sched',
                          child: Text('Schedules'),
                        ),
                      const PopupMenuDivider(),
                      const PopupMenuItem(value: 'del', child: Text('Delete')),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    UsageBar(used: p.usedBytes, max: p.maxBytes),
                    const SizedBox(height: 6),
                    Text(
                      '${fmtBytes(p.usedBytes)} of ${fmtBytes(p.maxBytes)}',
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                    if (p.error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          p.error!,
                          style: TextStyle(color: cs.error, fontSize: 12),
                        ),
                      ),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, box) {
                        if (box.maxWidth < 320) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              actions[0],
                              const SizedBox(height: 8),
                              actions[1],
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: actions[0]),
                            const SizedBox(width: 8),
                            Expanded(child: actions[1]),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditPointSheet extends StatefulWidget {
  const _EditPointSheet({
    required this.point,
    required this.root,
    required this.repo,
  });
  final Point point;
  final Root root;
  final bool repo;

  @override
  State<_EditPointSheet> createState() => _EditPointSheetState();
}

class _EditPointSheetState extends State<_EditPointSheet> {
  late final TextEditingController _name;
  late final TextEditingController _capacity;
  late final int _availableBytes;
  String _unit = 'GiB';
  final bool _saving = false;
  int? _exactBytes;
  String? _exactText, _exactUnit;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.point.name);
    _availableBytes = widget.root.freeBytes + widget.point.maxBytes;
    _capacity = TextEditingController(
      text: bytesToCapacity(widget.point.maxBytes, _unit),
    );
    _rememberExact(widget.point.maxBytes);
  }

  @override
  void dispose() {
    _name.dispose();
    _capacity.dispose();
    super.dispose();
  }

  int get _bytes {
    if (_exactBytes != null &&
        _capacity.text.trim() == _exactText &&
        _unit == _exactUnit) {
      return _exactBytes!;
    }
    final n = double.tryParse(_capacity.text.trim().replaceAll(',', '.'));
    if (n == null || !n.isFinite || n < 0) return 0;
    return (n * (capacityFactors[_unit] ?? capacityFactors['GiB']!)).round();
  }

  void _rememberExact(int bytes) {
    _exactBytes = bytes;
    _exactText = _capacity.text.trim();
    _exactUnit = _unit;
  }

  void _setBytes(int bytes) {
    _capacity.text = bytesToCapacity(bytes, _unit);
    _rememberExact(bytes);
  }

  String get _error {
    if (_name.text.trim().isEmpty) return 'Enter a name.';
    if (_capacity.text.trim().isEmpty || _bytes < 4096) {
      return 'Enter a valid space limit.';
    }
    if (_bytes > _availableBytes) {
      return 'Limit exceeds the capacity available to you.';
    }
    return '';
  }

  void _save() {
    if (_error.isNotEmpty) {
      toast(context, _error, error: true);
      return;
    }
    Navigator.pop(context, {'name': _name.text.trim(), 'maxBytes': _bytes});
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final max = _availableBytes > 0 ? _availableBytes : widget.point.maxBytes;
    final fraction = (_bytes / max).clamp(0.0, 1.0).toDouble();
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Edit ${widget.repo ? 'Backup Vault' : 'Data Folder'}',
              style: t.headlineSmall,
            ),
            const SizedBox(height: 4),
            Text(
              'Change the name or space limit.',
              style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _name,
              enabled: !_saving,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Name',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 18),
            Text('Storage Space', style: t.titleSmall),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, box) {
                final amount = Expanded(
                  child: TextField(
                    controller: _capacity,
                    enabled: !_saving,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Amount',
                      border: const OutlineInputBorder(),
                      errorText:
                          _capacity.text.isNotEmpty &&
                              (_bytes < 4096 || _bytes > max)
                          ? 'Outside available capacity'
                          : null,
                      helperText: null,
                    ),
                    onChanged: (_) => setState(() {
                      _exactBytes = null;
                      _exactText = null;
                      _exactUnit = null;
                    }),
                  ),
                );
                final unit = SizedBox(
                  width: 96,
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _unit,
                    decoration: const InputDecoration(
                      labelText: 'Unit',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'B', child: Text('B')),
                      DropdownMenuItem(value: 'GiB', child: Text('GiB')),
                      DropdownMenuItem(value: 'TiB', child: Text('TiB')),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) {
                            if (value == null) return;
                            final bytes = _bytes;
                            setState(() {
                              _unit = value;
                              _setBytes(bytes);
                            });
                          },
                  ),
                );
                if (box.maxWidth < 360) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [amount, const SizedBox(height: 10), unit],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [amount, const SizedBox(width: 10), unit],
                );
              },
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Allocation',
                    style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
                Text('${(fraction * 100).round()}%', style: t.titleSmall),
              ],
            ),
            Slider(
              value: fraction,
              min: 0,
              max: 1,
              divisions: 100,
              label: '${(fraction * 100).round()}%',
              onChanged: _saving || max <= 0
                  ? null
                  : (value) => setState(() => _setBytes((value * max).round())),
            ),
            Text(
              'Maximum available: ${fmtBytes(max)}.',
              style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: const Icon(Icons.check),
                    label: const Text('Save Changes'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Form for creating a Data Folder or backup vault.
class NewDataPointSheet extends StatefulWidget {
  const NewDataPointSheet({
    super.key,
    required this.repo,
    required this.roots,
    required this.vaulton,
    required this.encryptionEnabled,
    required this.accountPassword,
  });
  final bool repo, encryptionEnabled;
  final String? accountPassword;
  final List<Root> roots;
  final Vaulton vaulton;
  @override
  State<NewDataPointSheet> createState() => _NewDataPointSheetState();
}

class _NewDataPointSheetState extends State<NewDataPointSheet> {
  late Root _root;
  final _name = TextEditingController(),
      _capacity = TextEditingController(),
      _password = TextEditingController(),
      _passwordConfirm = TextEditingController();
  String _unit = 'GiB';
  bool _showPassword = false,
      _encryptData = false,
      _saving = false,
      _recoveryPending = false,
      _capacityTouched = false,
      _passwordTouched = false;
  int? _exactCapacityBytes;
  String? _exactCapacityText, _exactCapacityUnit;

  @override
  void initState() {
    super.initState();
    _root = widget.roots.first;
  }

  @override
  void dispose() {
    _name.dispose();
    _capacity.dispose();
    _password.clear();
    _passwordConfirm.clear();
    _password.dispose();
    _passwordConfirm.dispose();
    super.dispose();
  }

  int get _capacityBytesValue {
    if (_exactCapacityBytes != null &&
        _capacity.text.trim() == _exactCapacityText &&
        _unit == _exactCapacityUnit) {
      return _exactCapacityBytes!;
    }
    final n = double.tryParse(_capacity.text.trim().replaceAll(',', '.'));
    if (n == null || !n.isFinite || n < 0) return 0;
    return (n * (capacityFactors[_unit] ?? capacityFactors['GiB']!)).round();
  }

  void _clearExactCapacity() {
    _exactCapacityBytes = null;
    _exactCapacityText = null;
    _exactCapacityUnit = null;
  }

  void _setExactCapacity(int bytes) {
    _capacity.text = bytesToCapacity(bytes, _unit);
    _exactCapacityBytes = bytes;
    _exactCapacityText = _capacity.text.trim();
    _exactCapacityUnit = _unit;
  }

  String get _capacityError {
    final raw = _capacity.text.trim();
    if (raw.isEmpty) return 'Enter a space limit.';
    final n = double.tryParse(raw.replaceAll(',', '.'));
    if (n == null || !n.isFinite || n < 0 || _capacityBytesValue < 4096) {
      return 'Enter a valid space limit.';
    }
    if (_root.freeBytes <= 0) {
      return 'No allocatable capacity remains for you on this location.';
    }
    if (_capacityBytesValue > _root.freeBytes) {
      return 'The limit exceeds the capacity available to you on this location.';
    }
    return '';
  }

  String get _passwordError {
    if (widget.repo) return validateBackupVaultPassword(_password.text) ?? '';
    if (!_encryptData) return '';
    if (widget.accountPassword == null || widget.accountPassword!.isEmpty) {
      return 'Sign in again to create an encrypted Data Folder.';
    }
    return validateDataFolderEncryptionPassword(widget.accountPassword!) ?? '';
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    setState(() {
      _capacityTouched = true;
      _passwordTouched = true;
    });
    if (name.isEmpty ||
        _capacityError.isNotEmpty ||
        _passwordError.isNotEmpty) {
      return;
    }
    final maxBytes = _capacityBytesValue;
    setState(() => _saving = true);
    try {
      final created = widget.repo
          ? await widget.vaulton.createRepo({
              'rootId': _root.id,
              'name': name,
              'maxBytes': maxBytes,
              'password': _password.text,
            })
          : await widget.vaulton.createData({
              'rootId': _root.id,
              'name': name,
              'maxBytes': maxBytes,
              if (_encryptData) 'encryptionPassword': widget.accountPassword,
            });
      final recoveryKey = created.recoveryKey;
      if (!widget.repo &&
          _encryptData &&
          (recoveryKey == null || recoveryKey.isEmpty)) {
        _password.clear();
        _passwordConfirm.clear();
        setState(() {
          _saving = false;
          _recoveryPending = true;
        });
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Recovery Key Unavailable'),
            content: const Text(
              'The folder was created, but Vaulton could not provide a recovery key. Keep the folder and unlock it with your password. Then create and save a new recovery key before relying on recovery.',
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('I Understand'),
              ),
            ],
          ),
        );
        if (mounted) {
          setState(() => _recoveryPending = false);
          Navigator.pop(context, true);
        }
        return;
      }
      _password.clear();
      _passwordConfirm.clear();
      if (mounted) {
        if (recoveryKey != null && recoveryKey.isNotEmpty) {
          setState(() {
            _saving = false;
            _recoveryPending = true;
          });
          await showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (dialogContext) {
              var canDismiss = false;
              return StatefulBuilder(
                builder: (dialogContext, setDialogState) => PopScope(
                  canPop: canDismiss,
                  child: AlertDialog(
                    title: const Text('Save Your Recovery Key'),
                    content: SingleChildScrollView(
                      child: SelectableText(
                        'This key is shown only once. Store it somewhere safe. Anyone with this key can unlock this Data Folder.\n\n$recoveryKey',
                      ),
                    ),
                    actions: [
                      FilledButton(
                        onPressed: () {
                          setDialogState(() => canDismiss = true);
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (dialogContext.mounted) {
                              Navigator.pop(dialogContext);
                            }
                          });
                        },
                        child: const Text('I Have Saved It'),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        }
        if (mounted) {
          setState(() => _recoveryPending = false);
          Navigator.pop(context, true);
        }
      }
    } catch (e) {
      _password.clear();
      _passwordConfirm.clear();
      if (mounted) {
        setState(() => _saving = false);
        toast(context, e.toString(), error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme, t = Theme.of(context).textTheme;
    return PopScope(
      canPop: !_saving && !_recoveryPending,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 25,
                    backgroundColor: widget.repo
                        ? cs.secondaryContainer
                        : cs.primaryContainer,
                    child: Icon(
                      widget.repo
                          ? Icons.inventory_2_outlined
                          : Icons.folder_outlined,
                      color: widget.repo
                          ? cs.onSecondaryContainer
                          : cs.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.repo ? 'New Backup Vault' : 'New Data Folder',
                          style: t.headlineSmall,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.repo
                              ? 'An encrypted place for your backups.'
                              : 'A dedicated space for your files.',
                          style: t.bodyMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Text('Location', style: t.titleSmall),
              const SizedBox(height: 8),
              DropdownButtonFormField<Root>(
                initialValue: _root,
                isExpanded: true,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.dns_outlined),
                ),
                items: [
                  for (final r in widget.roots)
                    DropdownMenuItem(
                      value: r,
                      child: Text(r.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: _saving ? null : (r) => setState(() => _root = r!),
              ),
              const SizedBox(height: 6),
              Text(
                _root.isOwner
                    ? '${fmtBytes(_root.freeBytes)} available to allocate of ${fmtBytes(_root.maxBytes)}.'
                    : '${fmtBytes(_root.freeBytes)} available to you on this shared location.',
                style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
              if (!_root.isOwner) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: cs.outlineVariant),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.shield_outlined, color: cs.onSurfaceVariant),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _encryptData
                              ? 'This folder is encrypted at rest. The server administrator can still access files while it is unlocked.'
                              : 'Files in this Data Folder are not independently encrypted. The location owner or server administrator may be able to access them outside Vaulton.',
                          style: t.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (!widget.repo && widget.encryptionEnabled) ...[
                const SizedBox(height: 16),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: _encryptData,
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _encryptData = value),
                  title: const Text('Use Encryption'),
                ),
                if (_encryptData && _passwordError.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _passwordError,
                      style: t.bodySmall?.copyWith(color: cs.error),
                    ),
                  ),
              ],
              const SizedBox(height: 18),
              TextField(
                controller: _name,
                enabled: !_saving,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Name',
                  hintText: 'e.g. Documents',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Text('Storage Space', style: t.titleSmall),
              const SizedBox(height: 8),
              LayoutBuilder(
                builder: (context, box) {
                  final amount = Expanded(
                    child: TextField(
                      controller: _capacity,
                      enabled: !_saving,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) => setState(() {
                        _clearExactCapacity();
                        _capacityTouched = true;
                      }),
                      decoration: InputDecoration(
                        labelText: 'Amount',
                        border: const OutlineInputBorder(),
                        errorText: (!_capacityTouched || _capacityError.isEmpty)
                            ? null
                            : _capacityError,
                        helperText: null,
                      ),
                    ),
                  );
                  final unit = SizedBox(
                    width: 96,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _unit,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        labelText: 'Unit',
                      ),
                      items: const [
                        DropdownMenuItem(value: 'B', child: Text('B')),
                        DropdownMenuItem(value: 'GiB', child: Text('GiB')),
                        DropdownMenuItem(value: 'TiB', child: Text('TiB')),
                      ],
                      onChanged: _saving
                          ? null
                          : (v) {
                              if (v == null) return;
                              final raw = double.tryParse(
                                _capacity.text.trim().replaceAll(',', '.'),
                              );
                              final valid =
                                  _capacity.text.trim().isEmpty ||
                                  (raw != null && raw.isFinite && raw >= 0);
                              final bytes = _capacityBytesValue;
                              setState(() {
                                _unit = v;
                                if (valid) {
                                  _setExactCapacity(bytes);
                                } else {
                                  _clearExactCapacity();
                                }
                              });
                            },
                    ),
                  );
                  if (box.maxWidth < 360) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [amount, const SizedBox(height: 10), unit],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [amount, const SizedBox(width: 10), unit],
                  );
                },
              ),
              if (_root.freeBytes > 0) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text(
                      'Allocation',
                      style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                    const Spacer(),
                    Text(
                      '${((_capacityBytesValue / _root.freeBytes) * 100).clamp(0, 100).round()}%',
                      style: t.titleSmall,
                    ),
                  ],
                ),
                Slider(
                  value: (_capacityBytesValue / _root.freeBytes)
                      .clamp(0, 1)
                      .toDouble(),
                  min: 0,
                  max: 1,
                  divisions: 100,
                  label:
                      '${((_capacityBytesValue / _root.freeBytes) * 100).clamp(0, 100).round()}%',
                  onChanged: _saving
                      ? null
                      : (v) {
                          final bytes = (v * _root.freeBytes).round();
                          setState(() {
                            _capacityTouched = true;
                            _setExactCapacity(bytes);
                          });
                        },
                ),
                Text(
                  'Available to allocate: ${fmtBytes(_root.freeBytes)}.',
                  style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
              if (widget.repo) ...[
                const SizedBox(height: 18),
                TextField(
                  controller: _password,
                  enabled: !_saving,
                  obscureText: !_showPassword,
                  onChanged: (_) => setState(() {
                    _passwordTouched = true;
                  }),
                  decoration: InputDecoration(
                    labelText: 'Vault Password',
                    hintText: 'At least 8 characters.',
                    border: const OutlineInputBorder(),
                    errorText: (!_passwordTouched || _passwordError.isEmpty)
                        ? null
                        : _passwordError,
                    suffixIcon: IconButton(
                      tooltip: _showPassword
                          ? 'Hide Password'
                          : 'Show Password',
                      icon: Icon(
                        _showPassword
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                      ),
                      onPressed: _saving
                          ? null
                          : () =>
                                setState(() => _showPassword = !_showPassword),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'This password is required to open the backup vault.',
                  style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.check),
                      label: Text(_saving ? 'Creating…' : 'Create'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Everything that has touched one data folder, with a one-tap backup button.
