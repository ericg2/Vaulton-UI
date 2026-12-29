part of 'files_page.dart';

class _FilesPageState extends ConsumerState<FilesPage> {
  List<Point>? _points;
  Object? _pointsError;
  Point? _point;
  List<String> _segs = [];
  String _search = '';
  bool _searching = false, _desc = false, _drag = false;
  final Set<String> _sel = {};
  List<Node> _loaded = [];
  final _listKey = GlobalKey<CursorListState<Node>>();
  final _searchCtl = TextEditingController();
  StreamSubscription<UiInvalidation>? _events;
  Timer? _reloadDebounce;
  int _doneUploads = -1;
  DateTime _panelSince = DateTime.now();
  bool _initialPointResolved = false;
  List<SyncProfile> _profiles = const <SyncProfile>[];
  final Map<String, String?> _syncErrors = {};

  String get _path => _segs.isEmpty ? '/' : '/${_segs.join('/')}';
  Vaulton get _v => ref.read(vaultonProvider);
  TransferManager get _mgr => ref.read(transferProvider.notifier);

  SyncProfile? _syncForPath(String path, String pointId) => _profiles
      .where(
        (p) =>
            p.pointId == pointId &&
            _normalizeSyncPath(p.remoteDir) == _normalizeSyncPath(path),
      )
      .firstOrNull;

  /// Re-reads the sync profiles and their last error once, instead of once per
  /// row while the file list is drawn.
  void _reloadSyncProfiles() {
    final prefs = ref.read(prefsProvider);
    _profiles = SyncProfile.loadAll(prefs);
    _syncErrors
      ..clear()
      ..addEntries([
        for (final p in _profiles)
          MapEntry(p.id, SyncRunStatus.load(prefs, p.id).error),
      ]);
  }

  static String _normalizeSyncPath(String path) {
    if (path.isEmpty) return '/';
    final value = path.replaceAll('\\\\', '/');
    if (value == '/') return '/';
    var trimmed = value;
    while (trimmed.startsWith('/')) {
      trimmed = trimmed.substring(1);
    }
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed.isEmpty ? '/' : '/$trimmed';
  }

  @override
  void initState() {
    super.initState();
    _reloadSyncProfiles();
    _initPoints();
    // Refresh quiet background changes when the server pushes a storage event,
    // coalescing bursts (for example multi-chunk uploads) into one silent reload.
    _events = ref.read(eventStreamProvider).events.listen((event) {
      if (!mounted || !TickerMode.valuesOf(context).enabled) return;
      if (event.type != 'connected' &&
          !event.hasScope('storage') &&
          !event.hasScope('jobs'))
        return;
      _reloadDebounce?.cancel();
      _reloadDebounce = Timer(const Duration(milliseconds: 500), () {
        if (!mounted || !TickerMode.valuesOf(context).enabled) return;
        if (_point == null) {
          unawaited(_initPoints());
        } else if (_point!.isEncrypted && !_point!.isUnlocked) {
          unawaited(_refreshUsage());
        } else {
          _silent();
        }
      });
    });
  }

  @override
  void dispose() {
    _events?.cancel();
    _reloadDebounce?.cancel();
    _searchCtl.dispose();
    super.dispose();
  }

  Future<void> _unlockSelectedPoint(Point point) async {
    final unlocked = await unlockDataFolderWithPrompt(
      context,
      vaulton: _v,
      point: point,
      accountPassword: ref.read(authProvider.notifier).accountPassword,
    );
    if (!unlocked) return;
    await _initPoints();
    // The folder is now open on every screen, not just this one.
    notifyPointsChanged(ref);
  }

  Future<void> _initPoints() async {
    if (!mounted) return;
    _reloadSyncProfiles();
    setState(() => _pointsError = null);
    try {
      // Wait for startup unlock attempts before loading the visible folder list.
      // The shared in-flight map prevents duplicate requests with HomeShell.
      await autoUnlockAllDataFolders(
        _v,
        ref.read(authProvider.notifier).accountPassword,
      );
      final pts = await loadAllPoints(ref);
      final settings = ref.read(settingsProvider);
      final initial = _initialPointResolved
          ? null
          : pts.where((x) => x.id == widget.initialPointId).firstOrNull;
      _initialPointResolved = true;
      final saved = pts.where((x) => x.id == settings.lastPointId).firstOrNull;
      final selected = initial ?? saved ?? pts.firstOrNull;
      if (!mounted) return;
      final changed = _point?.id != selected?.id;
      setState(() {
        _points = pts;
        _point = selected;
        if (changed) {
          _segs = [];
          _sel.clear();
          _loaded = [];
          _search = '';
          _searching = false;
          _searchCtl.clear();
        }
      });
      if (selected == null) {
        ref.read(settingsProvider.notifier).clearLastPoint();
      } else if (settings.lastPointId != selected.id) {
        ref.read(settingsProvider.notifier).setLastPoint(selected.id);
      }
      if (changed && selected != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _refresh();
        });
      }
    } catch (e) {
      if (mounted) setState(() => _pointsError = e);
    }
  }

  /// Reloads the folder list and the open folder after a change made
  /// elsewhere, so a rename, a lock or a delete is picked up right away.
  Future<void> _reloadPoints() async {
    if (!mounted || _point == null) return;
    try {
      final pts = await loadAllPoints(ref);
      if (!mounted) return;
      final current = pts.where((p) => p.id == _point!.id).firstOrNull;
      if (current == null) {
        // The open folder is gone: fall back to another one.
        await _initPoints();
        return;
      }
      setState(() {
        _points = pts;
        _point = current;
      });
    } catch (_) {
      // Keep the current view when the reload fails.
    }
  }

  /// The actions available for one file or folder.
  static const _rowMenuItems = <PopupMenuEntry<String>>[
    PopupMenuItem(value: 'open', child: Text('Open')),
    PopupMenuItem(value: 'download', child: Text('Download')),
    PopupMenuItem(value: 'rename', child: Text('Rename')),
    PopupMenuItem(value: 'move', child: Text('Move To…')),
    PopupMenuItem(value: 'copy', child: Text('Copy To…')),
    PopupMenuItem(value: 'select', child: Text('Select')),
    PopupMenuItem(value: 'info', child: Text('Details')),
    PopupMenuDivider(),
    PopupMenuItem(value: 'delete', child: Text('Delete')),
  ];

  /// Opens the row menu at the pointer, used for a right click.
  Future<void> _showRowMenu(
    BuildContext context,
    Node n,
    Offset position,
  ) async {
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        MediaQuery.sizeOf(context).width - position.dx,
        MediaQuery.sizeOf(context).height - position.dy,
      ),
      items: _rowMenuItems,
    );
    if (!mounted || action == null) return;
    _runRowAction(action, n);
  }

  void _runRowAction(String action, Node n) {
    switch (action) {
      case 'open':
        _open(n);
      case 'download':
        _download([n]);
      case 'rename':
        _rename(n);
      case 'move':
        _moveCopy([n], false);
      case 'copy':
        _moveCopy([n], true);
      case 'select':
        _toggle(n);
      case 'info':
        _info(n);
      case 'delete':
        _delete([n]);
    }
  }

  void _go(List<String> segs) {
    setState(() {
      _segs = segs;
      _sel.clear();
      _search = '';
      _searching = false;
      _searchCtl.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  void _refresh() {
    _listKey.currentState?.refresh();
    _refreshUsage();
  }

  /// Refresh without clearing the list (used after uploads and by the poller).
  void _silent() {
    _listKey.currentState?.silentRefresh();
    _refreshUsage();
  }

  Future<void> _refreshUsage() async {
    final pt = _point;
    if (pt == null) return;
    try {
      final fresh = await _v.data(pt.id);
      if (mounted && _point?.id == pt.id) setState(() => _point = fresh);
    } on ApiException catch (error) {
      if (error.isNotFound && mounted && _point?.id == pt.id) {
        await _initPoints();
      }
    } catch (_) {}
  }

  Future<void> _selectPoint(String id) async {
    final selected = _points!.firstWhere((x) => x.id == id);
    ref.read(settingsProvider.notifier).setLastPoint(id);
    setState(() => _point = selected);
    _go([]);

    final password = ref.read(authProvider.notifier).accountPassword;
    if (!selected.isEncrypted || selected.isUnlocked || password == null) {
      return;
    }
    final unlocked = await tryAutoUnlockDataFolder(_v, selected, password);
    if (mounted && _point?.id == id && unlocked.isUnlocked) {
      setState(() => _point = unlocked);
      _refresh();
      // The folder is now open on every screen, not just this one.
      notifyPointsChanged(ref);
    }
  }

  Widget _pointMenu(Point point) => DropdownButtonHideUnderline(
    child: DropdownButton<String>(
      value: point.id,
      isExpanded: true,
      borderRadius: BorderRadius.circular(12),
      items: [
        for (final x in _points!)
          DropdownMenuItem(value: x.id, child: Text(x.name)),
      ],
      onChanged: (id) {
        if (id != null) unawaited(_selectPoint(id));
      },
    ),
  );

  void _toggle(Node n) => setState(() {
    if (!_sel.remove(n.name)) _sel.add(n.name);
  });

  List<Node> get _selected =>
      _loaded.where((n) => _sel.contains(n.name)).toList();

  // --------------------------------------------------------------- actions
  Future<void> _open(Node n) async {
    if (n.isDir) return _go([..._segs, n.name]);
    if (canPreview(n.name, n.bytes)) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PreviewPage(
            pointId: _point!.id,
            path: joinPath(_path, n.name),
            name: n.name,
            onDownload: () => _download([n]),
          ),
        ),
      );
    } else {
      _info(n);
    }
  }

  Future<void> _globalSearch() async {
    final q = await formDialog(context, 'Global Search', [
      FieldSpec(
        'q',
        'Search',
        hint: 'Search files, folders, data points, snapshots',
      ),
    ], ok: 'Search');
    if (q == null || !mounted) return;
    final query = (q['q'] ?? '').trim();
    if (query.length < 2) {
      toast(context, 'Enter at least 2 characters.', error: true);
      return;
    }
    final results = await guarded(context, () => _v.search(query));
    if (results == null || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Results for "$query"'),
        content: SizedBox(
          width: 620,
          height: 420,
          child: results.isEmpty
              ? const Text('No results found.')
              : ListView.separated(
                  itemCount: results.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final r = results[i];
                    final kind = '${r['kind'] ?? ''}';
                    final name = '${r['name'] ?? ''}';
                    final path = '${r['path'] ?? ''}';
                    final pointName =
                        '${r['pointName'] ?? r['repoName'] ?? ''}';
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        kind == 'folder'
                            ? Icons.folder_outlined
                            : kind == 'snapshot'
                            ? Icons.photo_camera_back_outlined
                            : kind == 'repo' || kind == 'dataPoint'
                            ? Icons.storage_outlined
                            : Icons.insert_drive_file_outlined,
                      ),
                      title: Text(name),
                      subtitle: Text(
                        [
                          if (pointName.isNotEmpty) pointName,
                          if (path.isNotEmpty) path,
                        ].join(' • '),
                      ),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _restoreFromSnapshot(Node? n) async {
    if (_point == null) return;
    final repos = await guarded(context, () => _v.repos());
    if (repos == null || !mounted) return;
    if (repos.items.isEmpty) {
      toast(context, 'No repository is available for restore.', error: true);
      return;
    }
    Point? repo = repos.items.length == 1 ? repos.items.first : null;
    if (repo == null) {
      repo = await showDialog<Point>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Choose Repository'),
          children: repos.items
              .map(
                (r) => SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, r),
                  child: Text(r.name),
                ),
              )
              .toList(),
        ),
      );
    }
    if (repo == null || !mounted) return;
    final snaps = await guarded(
      context,
      () => _v.snapshots(repo!.id, limit: 20),
    );
    if (snaps == null || !mounted) return;
    if (snaps.items.isEmpty) {
      toast(context, 'No snapshots found in ${repo.name}.', error: true);
      return;
    }
    final snap = await showDialog<Snapshot>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Choose Snapshot'),
        children: snaps.items
            .map(
              (s) => SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, s),
                child: Text(
                  '${s.id}  ${s.time ?? ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            )
            .toList(),
      ),
    );
    if (snap == null || !mounted) return;
    final targetPath = n == null ? _path : joinPath(_path, n.name);
    final f = await formDialog(context, 'Restore from snapshot', [
      FieldSpec(
        'snapPath',
        'Snapshot path',
        initial: '/',
        hint: 'Path inside snapshot to restore',
      ),
      FieldSpec(
        'outPath',
        'Destination path',
        initial: targetPath,
        hint: 'Path in this data point',
      ),
    ], ok: 'Restore');
    if (f == null || !mounted) return;
    final job = await guarded(
      context,
      () => _v.restore(repo!.id, {
        'dataId': _point!.id,
        'snapshotId': snap.id,
        'snapshotPath': (f['snapPath'] ?? '/').trim().isEmpty
            ? '/'
            : (f['snapPath'] ?? '/').trim(),
        'outputPath': (f['outPath'] ?? '/').trim().isEmpty
            ? '/'
            : (f['outPath'] ?? '/').trim(),
        'delete': false,
        'dryRun': false,
      }),
    );
    if (job == null || !mounted) return;
    toast(context, 'Restore queued.');
    if (mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => JobDetailPage(jobId: job.id)),
      );
    }
  }

  Future<void> _manageShares() async {
    final shares = await guarded(context, () => _v.listShares());
    if (shares == null || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          var items = List<Json>.from(shares);
          return AlertDialog(
            title: const Text('Share Links'),
            content: SizedBox(
              width: 560,
              child: items.isEmpty
                  ? const Text('No active share links.')
                  : SizedBox(
                      height: 360,
                      child: ListView.separated(
                        itemCount: items.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final s = items[i];
                          final path = '${s['path'] ?? '/'}';
                          final expires = s['expiresAt']?.toString();
                          final hasPassword = s['hasPassword'] == true;
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              path,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              [
                                if (hasPassword) 'password',
                                if (expires != null) 'expires $expires',
                                'uses ${s['accessCount'] ?? 0}',
                              ].join(' • '),
                            ),
                            trailing: IconButton(
                              tooltip: 'Revoke',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () async {
                                final ok = await confirm(
                                  ctx,
                                  'Revoke this share link?',
                                  'The link will stop working immediately.',
                                  ok: 'Revoke',
                                  danger: true,
                                );
                                if (!ok) return;
                                await _v.revokeShare('${s['id']}');
                                setD(() => items.removeAt(i));
                                toast(context, 'Share link revoked.');
                              },
                            ),
                          );
                        },
                      ),
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _shareNode(Node n) async {
    if (n.isDir) {
      toast(
        context,
        'Folder sharing is not supported yet. Share a file instead.',
        error: true,
      );
      return;
    }
    final res = await guarded(
      context,
      () => _v.createShare(pointId: _point!.id, path: joinPath(_path, n.name)),
    );
    if (res == null || !mounted) return;
    final secret = '${res['secret'] ?? ''}';
    final link = '${_v.api.session.baseUrl}/shares/public/$secret/content';
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Share Link Created'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'This secret link is shown once. Anyone with it can download the file until it expires or is revoked.',
              ),
              const SizedBox(height: 12),
              SelectableText(link),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: link));
              if (ctx.mounted) toast(ctx, 'Share link copied.');
            },
            icon: const Icon(Icons.copy),
            label: const Text('Copy Link'),
          ),
        ],
      ),
    );
  }

  Future<void> _download(List<Node> nodes) async {
    final pt = _point!;
    try {
      final root = await chooseDownloadBase(context, ref);
      if (root == null || !mounted) return;
      final base = p.join(root, pt.name, p.joinAll(_segs));
      final ids = <String>[];
      for (final n in nodes) {
        if (!n.isDir) {
          final t = _mgr.addDownload(
            pointId: pt.id,
            remotePath: joinPath(_path, n.name),
            name: n.name,
            localPath: p.join(base, n.name),
            size: n.bytes,
          );
          if (t != null) ids.add(t.id);
        } else {
          if (mounted) toast(context, 'Reading folder “${n.name}”…');
          final files = await collectFiles(
            _v,
            pt.id,
            joinPath(_path, n.name),
            n.name,
          );
          for (final f in files) {
            final t = _mgr.addDownload(
              pointId: pt.id,
              remotePath: f.path,
              name: baseName(f.path),
              localPath: p.join(base, p.joinAll(f.relative.split('/'))),
              size: f.size,
            );
            if (t != null) ids.add(t.id);
          }
        }
      }
      if (!mounted) return;
      setState(_sel.clear);
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      if (ids.isEmpty) {
        toast(context, 'Already queued.');
      } else {
        showDownloadSheet(
          context,
          ids,
          onOpenTransfers: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const TransfersPage()),
          ),
        );
      }
    } catch (e) {
      if (mounted) toastError(context, e);
    }
  }

  Future<void> _pickFiles() async {
    final files = await FilePicker.pickFiles(); // empty list when cancelled
    if (files.isEmpty) return;

    final requests = <UploadRequest>[];
    for (final f in files) {
      final remote = joinPath(_path, f.name);
      if (kIsWeb) {
        final size = f.lengthSync() ?? await f.length() ?? 0;
        requests.add(
          UploadRequest(
            pointId: _point!.id,
            remotePath: remote,
            size: size,
            loadBytes: () => f.readAsBytes(),
          ),
        );
      } else if (f.path != null) {
        final size = f.lengthSync() ?? await f.length() ?? 0;
        requests.add(
          UploadRequest(
            pointId: _point!.id,
            remotePath: remote,
            localPath: f.path,
            size: size,
          ),
        );
      }
    }

    final results = _mgr.addUploads(requests);
    final n = results.whereType<TransferTask>().length;
    final dup = results.length - n;
    if (!mounted) return;
    if (n == 0 && dup > 0) {
      toast(
        context,
        'Already uploading ${dup == 1 ? 'that file' : 'those files'}.',
      );
    } else if (dup > 0) {
      toast(
        context,
        'Queued $n file${n == 1 ? '' : 's'} ($dup already in progress).',
      );
    } else if (n >= 25) {
      toast(context, 'Queued $n uploads.');
    }
  }

  Future<void> _pickFolder() async {
    final dir = await FilePicker.getDirectoryPath();
    if (dir != null) await _uploadDir(dir);
  }

  Future<void> _uploadDir(String dir) async {
    final entries = await localFiles.listRecursive(dir);
    final root = p.basename(dir);
    final requests = <UploadRequest>[
      for (final e in entries)
        UploadRequest(
          pointId: _point!.id,
          remotePath: joinPath(joinPath(_path, root), e.relative),
          localPath: e.path,
          size: e.size,
        ),
    ];
    final results = _mgr.addUploads(requests);
    final queued = results.whereType<TransferTask>().length;
    if (!mounted) return;
    if (entries.isEmpty) {
      toast(context, '“$root” has no files to upload.');
    } else if (queued >= 25) {
      toast(context, 'Queued $queued files from “$root”.');
    }
  }

  Future<void> _newFolder() async {
    final name = await promptText(
      context,
      'New Folder',
      'Folder Name',
      ok: 'Create',
      intro:
          'Create a new folder inside the directory you are currently viewing.',
    );
    if (name == null) return;
    await guarded(context, () => _v.mkdir(_point!.id, joinPath(_path, name)));
    _refresh();
  }

  Future<void> _rename(Node n) async {
    final name = await promptText(
      context,
      'Rename',
      'New Name',
      initial: n.name,
      ok: 'Rename',
      intro: 'Choose a new name for this file or folder.',
    );
    if (name == null || name == n.name) return;
    await _runTransfers([n], _point!.id, _path, copy: false, rename: name);
  }

  Future<void> _moveCopy(List<Node> nodes, bool copy) async {
    final dest = await pickFolder(
      context,
      initialPointId: _point!.id,
      initialPath: _path,
      title: copy ? 'Copy to…' : 'Move to…',
    );
    if (dest == null) return;
    await _runTransfers(nodes, dest.point.id, dest.path, copy: copy);
  }

  Future<void> _runTransfers(
    List<Node> nodes,
    String dstPoint,
    String dstDir, {
    required bool copy,
    String? rename,
  }) async {
    if (nodes.isEmpty) return;
    final pt = _point!;
    String? err;
    var cancelled = false;
    var i = 0;
    final progress = ValueNotifier<(String, int, int)>((
      nodes.first.name,
      0,
      0,
    ));
    final cancelRequested = ValueNotifier<bool>(false);
    final navigator = Navigator.of(context, rootNavigator: true);
    var dialogClosed = false;
    final dialog = showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          insetPadding: const EdgeInsets.all(16),
          title: Text(
            rename != null
                ? 'Renaming File'
                : (copy ? 'Copying Files' : 'Moving Files'),
          ),
          content: SizedBox(
            width: 420,
            child: ValueListenableBuilder<(String, int, int)>(
              valueListenable: progress,
              builder: (ctx, value, _) {
                final name = value.$1;
                final done = value.$2;
                final total = value.$3;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 12),
                    LinearProgressIndicator(
                      value: total > 0
                          ? (done / total).clamp(0.0, 1.0).toDouble()
                          : null,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      total > 0
                          ? '$done / $total bytes'
                          : 'Preparing transfer…',
                    ),
                  ],
                );
              },
            ),
          ),
          actions: [
            ValueListenableBuilder<bool>(
              valueListenable: cancelRequested,
              builder: (ctx, requested, _) => TextButton(
                onPressed: requested
                    ? null
                    : () => cancelRequested.value = true,
                child: Text(requested ? 'Cancelling…' : 'Cancel'),
              ),
            ),
          ],
        ),
      ),
    ).whenComplete(() => dialogClosed = true);

    for (final n in nodes) {
      if (cancelRequested.value) {
        cancelled = true;
        break;
      }
      i++;
      final currentName = '$i of ${nodes.length}: ${n.name}';
      progress.value = (currentName, 0, 0);
      try {
        final id = await _v.transfer(
          pt.id,
          joinPath(_path, n.name),
          dstPoint,
          joinPath(dstDir, rename ?? n.name),
          copy: copy,
        );
        final result = await _v.awaitTransfer(
          id,
          timeout: null,
          shouldCancel: () => cancelRequested.value,
          onProgress: (done, total) =>
              progress.value = (currentName, done, total),
        );
        if (result == 'cancelled') {
          cancelled = true;
          break;
        }
        if (result != null) {
          err = result;
          break;
        }
      } catch (e) {
        err = ApiException.from(e).message;
        break;
      }
    }

    if (!dialogClosed && navigator.mounted && navigator.canPop()) {
      navigator.pop();
    }
    if (mounted) {
      setState(_sel.clear);
      _refresh();
    }
    await dialog;
    progress.dispose();
    cancelRequested.dispose();

    if (!mounted) return;
    ref.read(epochProvider.notifier).bump();
    if (cancelled) {
      toast(context, 'Transfer cancelled.');
    } else if (err != null) {
      toast(context, err, error: true);
    } else {
      toast(context, rename != null ? 'Renamed' : (copy ? 'Copied' : 'Moved'));
    }
  }

  Future<void> _delete(List<Node> nodes) async {
    final dirs = nodes.where((n) => n.isDir).length;
    final ok = await confirm(
      context,
      'Delete ${nodes.length} item${nodes.length == 1 ? '' : 's'}?',
      dirs > 0
          ? 'Folders are deleted together with everything inside them. This cannot be undone.'
          : 'This cannot be undone.',
      ok: 'Delete',
      danger: true,
    );
    if (!ok || !mounted) return;
    var cancelled = false;
    final progress = ValueNotifier<int>(0);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        insetPadding: const EdgeInsets.all(16),
        title: const Text('Deleting Items'),
        content: SizedBox(
          width: 420,
          child: ValueListenableBuilder<int>(
            valueListenable: progress,
            builder: (ctx, n, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(ctx).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.delete_outline,
                        color: Theme.of(ctx).colorScheme.onErrorContainer,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Deleted files cannot be recovered from this location.',
                          style: TextStyle(
                            color: Theme.of(ctx).colorScheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const LinearProgressIndicator(),
                const SizedBox(height: 12),
                Text(
                  '$n item${n == 1 ? '' : 's'} deleted',
                  style: Theme.of(ctx).textTheme.titleSmall,
                ),
                const SizedBox(height: 4),
                Text(
                  'Use Stop to request cancellation. Vaulton will finish the current file operation first.',
                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => cancelled = true,
            child: const Text('Stop'),
          ),
        ],
      ),
    );
    String? err;
    var done = 0;
    try {
      for (final n in nodes) {
        final base = done;
        done += await deleteRecursive(
          _v,
          _point!.id,
          joinPath(_path, n.name),
          n.isDir,
          onProgress: (c) => progress.value = base + c,
          cancelled: () => cancelled,
        );
      }
    } catch (e) {
      err = ApiException.from(e).message;
    }
    ref.read(epochProvider.notifier).bump();
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    setState(_sel.clear);
    _refresh();
    if (err != null && !cancelled) toast(context, err, error: true);
  }

  void _info(Node n) {
    showDialog(
      context: context,
      builder: (ctx) {
        final path = joinPath(_path, n.name);
        final theme = Theme.of(ctx);
        Widget detail(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 2),
              SelectableText(value),
            ],
          ),
        );
        return AlertDialog(
          title: Text(n.name, overflow: TextOverflow.ellipsis),
          insetPadding: const EdgeInsets.all(16),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(n.isDir ? Icons.folder_outlined : iconFor(n)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          n.isDir ? 'Folder details' : 'File details',
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                detail('Path', path),
                if (!n.isDir) detail('Size', fmtBytes(n.bytes)),
                detail('Modified', fmtDate(n.modified)),
                detail('Created', fmtDate(n.created)),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () => copyText(ctx, path, 'Path copied.'),
                    icon: const Icon(Icons.copy_outlined),
                    label: const Text('Copy Path'),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
            if (!n.isDir)
              TextButton.icon(
                icon: const Icon(Icons.link),
                label: const Text('Share'),
                onPressed: () {
                  Navigator.pop(ctx);
                  _shareNode(n);
                },
              ),
            FilledButton.icon(
              icon: const Icon(Icons.download),
              label: const Text('Download'),
              onPressed: () {
                Navigator.pop(ctx);
                _download([n]);
              },
            ),
          ],
        );
      },
    );
  }

  void _addMenu() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final colors = theme.colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Add to This Folder', style: theme.textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(
                  'Choose what you want to add to the current location.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    backgroundColor: colors.secondaryContainer,
                    child: Icon(
                      Icons.upload_file,
                      color: colors.onSecondaryContainer,
                    ),
                  ),
                  title: const Text('Upload Files'),
                  subtitle: const Text(
                    'Choose one or more files from this device.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.pop(ctx);
                    _pickFiles();
                  },
                ),
                if (isDesktop)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: colors.secondaryContainer,
                      child: Icon(
                        Icons.drive_folder_upload_outlined,
                        color: colors.onSecondaryContainer,
                      ),
                    ),
                    title: const Text('Upload Folder'),
                    subtitle: const Text('Upload a folder and its contents.'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      Navigator.pop(ctx);
                      _pickFolder();
                    },
                  ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    backgroundColor: colors.secondaryContainer,
                    child: Icon(
                      Icons.create_new_folder_outlined,
                      color: colors.onSecondaryContainer,
                    ),
                  ),
                  title: const Text('New Folder'),
                  subtitle: const Text('Create an empty folder here.'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.pop(ctx);
                    _newFolder();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ------------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    ref.watch(eventStreamProvider);
    ref.listen(pointListEpochProvider, (_, _) {
      if (_point == null) {
        unawaited(_initPoints());
      } else {
        unawaited(_reloadPoints());
      }
    });
    if (_pointsError != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Files')),
        body: ErrorView(_pointsError!, onRetry: _initPoints),
      );
    }
    if (_points == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Files')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_point == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Files')),
        body: const EmptyView(
          'No data folders yet.\nCreate one under Storage to start storing files.',
          icon: Icons.folder_off_outlined,
        ),
      );
    }
    final pt = _point!;
    if (pt.isEncrypted && !pt.isUnlocked) {
      return Scaffold(
        // Keep the folder selector visible even while this folder is locked.
        appBar: AppBar(title: _pointMenu(pt)),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_outline, size: 48),
                  const SizedBox(height: 16),
                  Text(
                    'Folder Locked',
                    style: Theme.of(context).textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Unlock this folder with your Vaulton account password or recovery key to browse its files.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: () => _unlockSelectedPoint(pt),
                    icon: const Icon(Icons.lock_open_outlined),
                    label: const Text('Unlock Folder'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    final currentSync = _syncForPath(_path, pt.id);
    final selecting = _sel.isNotEmpty;
    // An upload to this data folder just finished -> refresh the list in place (no spinner).
    final doneUploads = ref.watch(
      transferProvider.select(
        (l) => l
            .where(
              (t) =>
                  t.kind == TKind.upload &&
                  t.state == TState.done &&
                  t.pointId == pt.id,
            )
            .length,
      ),
    );
    if (_doneUploads >= 0 && doneUploads != _doneUploads) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _silent();
      });
    }
    _doneUploads = doneUploads;
    // Only the count is watched here, so progress ticks do not rebuild the whole page.
    final upActive = ref.watch(
      transferProvider.select(
        (l) => l
            .where(
              (t) => t.kind == TKind.upload && t.pointId == pt.id && t.active,
            )
            .length,
      ),
    );

    final appBar = selecting
        ? AppBar(
            leading: IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => setState(_sel.clear),
            ),
            title: Text('${_sel.length} Selected'),
            actions: [
              if (_sel.length == 1 &&
                  _selected.isNotEmpty &&
                  !_selected.first.isDir)
                IconButton(
                  tooltip: 'Share Link',
                  icon: const Icon(Icons.link),
                  onPressed: () => _shareNode(_selected.first),
                ),
              IconButton(
                tooltip: 'Download',
                icon: const Icon(Icons.download),
                onPressed: () => _download(_selected),
              ),
              IconButton(
                tooltip: 'Delete',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _delete(_selected),
              ),
              PopupMenuButton<String>(
                tooltip: 'More Actions',
                onSelected: (v) {
                  if (v == 'select') {
                    setState(() {
                      if (_sel.length == _loaded.length && _loaded.isNotEmpty) {
                        _sel.clear();
                      } else {
                        _sel.addAll(_loaded.map((n) => n.name));
                      }
                    });
                  } else if (v == 'move') {
                    _moveCopy(_selected, false);
                  } else if (v == 'copy') {
                    _moveCopy(_selected, true);
                  } else if (v == 'restore') {
                    _restoreFromSnapshot(
                      _selected.length == 1 ? _selected.first : null,
                    );
                  }
                },
                itemBuilder: (c) => [
                  PopupMenuItem(
                    value: 'select',
                    child: Text(
                      _sel.length == _loaded.length && _loaded.isNotEmpty
                          ? 'Deselect All'
                          : 'Select All',
                    ),
                  ),
                  const PopupMenuItem(value: 'move', child: Text('Move To…')),
                  const PopupMenuItem(value: 'copy', child: Text('Copy To…')),
                  const PopupMenuItem(
                    value: 'restore',
                    child: Text('Restore From Backup…'),
                  ),
                ],
              ),
            ],
          )
        : AppBar(
            title: _searching
                ? TextField(
                    controller: _searchCtl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'Search this folder',
                      border: InputBorder.none,
                    ),
                    onSubmitted: (v) {
                      setState(() => _search = v.trim());
                      _refresh();
                    },
                  )
                : _pointMenu(pt),
            actions: [
              IconButton(
                tooltip: 'Select All',
                icon: const Icon(Icons.select_all),
                onPressed: _loaded.isEmpty
                    ? null
                    : () => setState(
                        () => _sel.addAll(_loaded.map((n) => n.name)),
                      ),
              ),
              IconButton(
                tooltip: 'Share Links',
                icon: const Icon(Icons.link),
                onPressed: _manageShares,
              ),
              IconButton(
                tooltip: 'Global Search',
                icon: const Icon(Icons.travel_explore),
                onPressed: _globalSearch,
              ),
              IconButton(
                tooltip: 'Search',
                icon: Icon(_searching ? Icons.search_off : Icons.search),
                onPressed: () => setState(() {
                  _searching = !_searching;
                  if (!_searching) {
                    _search = '';
                    _searchCtl.clear();
                  }
                }),
              ),
              IconButton(
                tooltip: _desc ? 'Descending' : 'Ascending',
                icon: Icon(_desc ? Icons.arrow_downward : Icons.arrow_upward),
                onPressed: () {
                  setState(() => _desc = !_desc);
                  _refresh();
                },
              ),
              if (upActive > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Tooltip(
                    message:
                        'Uploading $upActive file${upActive == 1 ? '' : 's'}…',
                    child: const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    ),
                  ),
                ),
              IconButton(
                tooltip: 'Refresh',
                icon: const Icon(Icons.refresh),
                onPressed: _refresh,
              ),
            ],
          );

    return PopScope(
      canPop: _segs.isEmpty && !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (selecting) {
          setState(_sel.clear);
        } else {
          _go(_segs.sublist(0, _segs.length - 1));
        }
      },
      child: Scaffold(
        appBar: appBar,
        floatingActionButton: selecting
            ? null
            : FloatingActionButton.extended(
                onPressed: _addMenu,
                icon: const Icon(Icons.add),
                label: const Text('Add'),
              ),
        body: DropTarget(
          acceptedKinds: const {DropItemKind.file, DropItemKind.directory},
          onEnter: (_) => setState(() => _drag = true),
          onLeave: () => setState(() => _drag = false),
          onDrop: (d) async {
            setState(() => _drag = false);
            final requests = <UploadRequest>[];

            Future<void> addDirectory(
              XDirectory directory,
              String remotePath,
            ) async {
              await for (final entry in directory.list()) {
                final uri = Uri.parse(entry.uri);
                final childName = entry is XFile
                    ? (await entry.name() ?? uri.pathSegments.last)
                    : uri.pathSegments.last;
                final childPath = joinPath(remotePath, childName);
                if (entry is XDirectory) {
                  await addDirectory(entry, childPath);
                } else if (entry is XFile) {
                  final bytes = await entry.readAsBytes();
                  requests.add(
                    UploadRequest(
                      pointId: pt.id,
                      remotePath: childPath,
                      size: bytes.length,
                      loadBytes: () async => bytes,
                    ),
                  );
                }
              }
            }

            for (final item in d.items.whereType<DropFileItem>()) {
              final file = item.file;
              final remotePath = joinPath(_path, item.name);
              if (kIsWeb || item.localPath == null) {
                final bytes = await file.readAsBytes();
                requests.add(
                  UploadRequest(
                    pointId: pt.id,
                    remotePath: remotePath,
                    size: bytes.length,
                    loadBytes: () async => bytes,
                  ),
                );
              } else {
                requests.add(
                  UploadRequest(
                    pointId: pt.id,
                    remotePath: remotePath,
                    localPath: item.localPath,
                    size: (await file.length()) ?? 0,
                  ),
                );
              }
            }

            for (final item in d.items.whereType<DropDirectoryItem>()) {
              final localPath = item.localPath;
              if (!kIsWeb && localPath != null) {
                await _uploadDir(localPath);
              } else {
                await addDirectory(item.directory, joinPath(_path, item.name));
              }
            }

            final results = _mgr.addUploads(requests);
            final queued = results.whereType<TransferTask>().length;
            if (mounted && queued >= 25) {
              toast(context, 'Queued $queued uploads');
            }
          },
          child: Stack(
            children: [
              Column(
                children: [
                  _Breadcrumbs(
                    point: pt,
                    segs: _segs,
                    onTap: (i) => _go(_segs.sublist(0, i)),
                  ),
                  if (!kIsWeb && !isDesktop)
                    const HintBanner(
                      id: 'files_select',
                      text: 'Long-press to select several files. Tap ⋮ for more actions.',
                    ),
                  Expanded(
                    child: Column(
                      children: [
                        if (currentSync != null)
                          Builder(
                            builder: (context) {
                              final sync = currentSync;
                              final status = SyncRunStatus.load(
                                ref.read(prefsProvider),
                                sync.id,
                              );
                              final error = status.error;
                              final cs = Theme.of(context).colorScheme;
                              return InkWell(
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        SyncPage(settingsSyncId: sync.id),
                                  ),
                                ),
                                borderRadius: BorderRadius.circular(10),
                                child: Container(
                                  width: double.infinity,
                                  margin: const EdgeInsets.fromLTRB(
                                    16,
                                    0,
                                    16,
                                    8,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: error != null
                                        ? cs.errorContainer
                                        : cs.primaryContainer.withValues(
                                            alpha: 0.65,
                                          ),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        error != null
                                            ? Icons.warning_amber_rounded
                                            : Icons.sync,
                                        size: 18,
                                        color: error != null
                                            ? cs.onErrorContainer
                                            : cs.onPrimaryContainer,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Text(
                                          error != null
                                              ? 'Sync Error: $error'
                                              : 'Sync Folder · ${sync.name}',
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall
                                              ?.copyWith(
                                                color: error != null
                                                    ? cs.onErrorContainer
                                                    : cs.onPrimaryContainer,
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        Expanded(
                          child: CursorList<Node>(
                            key: _listKey,
                            empty: _search.isEmpty
                                ? 'This folder is empty.'
                                : 'No matches.',
                            emptyHint: _search.isEmpty
                                ? (isDesktop || kIsWeb
                                      ? 'Tap Add or drag and drop files here.'
                                      : 'Tap Add to upload files or create a folder.')
                                : 'Try a different search.',
                            emptyIcon: Icons.folder_open,
                            header: _PendingUploads(
                              pointId: pt.id,
                              dir: _path,
                              since: _panelSince,
                              onDismiss: () =>
                                  setState(() => _panelSince = DateTime.now()),
                            ),
                            fetch: (c) => _v.list(
                              pt.id,
                              _path,
                              search: _search,
                              cursor: c,
                              order: _desc ? 'Desc' : 'Asc',
                            ),
                            onChanged: (l) => _loaded = l,
                            isSame: (a, b) =>
                                a.name == b.name &&
                                a.bytes == b.bytes &&
                                a.modified == b.modified &&
                                a.isDir == b.isDir,
                            itemBuilder: (c, n, i) {
                              final sel = _sel.contains(n.name);
                              final sync = n.isDir
                                  ? _syncForPath(joinPath(_path, n.name), pt.id)
                                  : null;
                              final syncError = sync == null
                                  ? null
                                  : _syncErrors[sync.id];
                              final syncColor = syncError != null
                                  ? Theme.of(context).colorScheme.error
                                  : Theme.of(context).colorScheme.primary;
                              // Right-clicking only happens with a mouse, so the
                              // extra gesture detector stays off touch screens.
                              final supportsSecondaryTap = kIsWeb || isDesktop;
                              final row = ListTile(
                                key: ValueKey(
                                  '${pt.id}:$_path:${n.isDir ? "d" : "f"}:${n.name}',
                                ),
                                selected: sel,
                                leading: selecting
                                    ? SizedBox(
                                        width: 56,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: Checkbox(
                                                value: sel,
                                                onChanged: (_) => _toggle(n),
                                                visualDensity:
                                                    VisualDensity.compact,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Icon(
                                              sync != null
                                                  ? Icons.sync
                                                  : iconFor(n),
                                              size: 24,
                                              color: sync != null
                                                  ? syncColor
                                                  : (n.isDir
                                                        ? Colors.orange
                                                        : null),
                                            ),
                                          ],
                                        ),
                                      )
                                    : sync != null
                                    ? Icon(Icons.sync, color: syncColor)
                                    : Icon(
                                        iconFor(n),
                                        color: n.isDir ? Colors.orange : null,
                                      ),
                                title: Text(
                                  n.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  sync != null
                                      ? (syncError != null
                                            ? 'Sync Error'
                                            : 'Sync Folder')
                                      : (n.isDir
                                            ? 'Folder · ${fmtShort(n.modified)}'
                                            : '${fmtBytes(n.bytes)} · ${fmtShort(n.modified)}'),
                                ),
                                trailing: selecting
                                    ? null
                                    : RowMenuButton(
                                        onSelected: (a) => _runRowAction(a, n),
                                        items: _rowMenuItems,
                                      ),
                                onTap: () => (kIsWeb || isDesktop)
                                    ? _open(n)
                                    : (selecting ? _toggle(n) : _open(n)),
                                onLongPress: () => _toggle(n),
                              );
                              if (!supportsSecondaryTap) return row;
                              return GestureDetector(
                                onSecondaryTapUp: (details) => _showRowMenu(
                                  context,
                                  n,
                                  details.globalPosition,
                                ),
                                child: row,
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (_drag)
                Positioned.fill(
                  child: Container(
                    color: Theme.of(context).colorScheme.primary
                        .withValues(alpha: 0.12),
                    child: const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.upload_file, size: 56),
                          SizedBox(height: 8),
                          Text('Drop to Upload Here'),
                        ],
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
