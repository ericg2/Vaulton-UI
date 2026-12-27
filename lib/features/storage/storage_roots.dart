part of 'storage_page.dart';

class RootsTab extends ConsumerStatefulWidget {
  const RootsTab({super.key});
  @override
  ConsumerState<RootsTab> createState() => _RootsTabState();
}

class _RootsTabState extends ConsumerState<RootsTab> {
  final _key = GlobalKey<CursorListState<Root>>();
  Vaulton get _v => ref.read(vaultonProvider);

  /// Folders and vaults grouped by their location, so one screen can show the
  /// whole storage hierarchy without sending the user to separate tab pages.
  Map<String, List<Point>> _dataByRoot = const {};
  Map<String, List<Point>> _repoByRoot = const {};
  Json? _personalOptions;

  bool get _personalEnabled => toBool(_personalOptions?['enabled']);

  @override
  void initState() {
    super.initState();
    _loadPoints();
    _loadPersonalOptions();
  }

  Future<void> _loadPersonalOptions() async {
    try {
      final options = await _v.personalRootOptions();
      if (!mounted) return;
      setState(() => _personalOptions = options);
    } catch (_) {
      // Older servers do not expose personal locations; keep cloud and admin flows working.
      if (mounted) setState(() => _personalOptions = null);
    }
  }

  Future<void> _loadPoints() async {
    try {
      final data = await _v.datas(limit: 500);
      final repos = await _v.repos(limit: 500);
      if (!mounted) return;
      setState(() {
        _dataByRoot = _group(data.items);
        _repoByRoot = _group(repos.items);
      });
    } catch (_) {
      // The location list still works; points appear on the next refresh.
    }
  }

  static Map<String, List<Point>> _group(List<Point> points) {
    final grouped = <String, List<Point>>{};
    for (final point in points) {
      grouped.putIfAbsent(point.rootId, () => []).add(point);
    }
    return grouped;
  }

  /// Creates a folder or vault directly on [root] without changing screens.
  Future<void> _createPoint(Root root, {required bool repo}) async {
    if (repo ? !root.isRepoAllowed : !root.isDataAllowed) return;
    var encryptionEnabled = false;
    if (!repo) {
      try {
        encryptionEnabled = await _v.dataFolderEncryptionEnabled();
      } catch (_) {}
    }
    if (!mounted) return;
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => NewDataPointSheet(
        repo: repo,
        roots: [root],
        vaulton: _v,
        encryptionEnabled: encryptionEnabled,
        accountPassword: ref.read(authProvider.notifier).accountPassword,
      ),
    );
    if (created == true && mounted) {
      await _loadPoints();
      _key.currentState?.silentRefresh(force: true);
      notifyPointsChanged(ref);
    }
  }

  Future<String?> _pickLocalPath(String? initialPath) async {
    Json? current;
    var loading = true;
    var started = false;
    String? error;
    bool allowedPath(String path) =>
        (path == '/mnt' || path.startsWith('/mnt/')) &&
        !path.split('/').contains('..');
    final requestedPath = initialPath?.trim() ?? '';
    final startPath = allowedPath(requestedPath) ? requestedPath : '/mnt';

    Future<void> load(
      String? path,
      void Function(void Function()) update,
    ) async {
      if (path != null && !allowedPath(path)) return;
      update(() {
        loading = true;
        error = null;
      });
      try {
        final result = await _v.browseLocal(path);
        update(() {
          current = result;
          loading = false;
        });
      } catch (e) {
        update(() {
          error = e.toString();
          loading = false;
        });
      }
    }

    return showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, update) {
          if (current == null && loading && !started) {
            started = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (ctx.mounted && current == null && loading) {
                load(startPath.isEmpty ? null : startPath, update);
              }
            });
          }
          final dirs = (current?['directories'] as List? ?? const [])
              .map(toJson)
              .where((d) => allowedPath('${d['path'] ?? ''}'))
              .toList();
          final path = '${current?['currentPath'] ?? ''}';
          final parent = toStr(current?['parentPath']);
          final available = toInt(current?['availableBytes']);
          final total = toInt(current?['capacityBytes']);
          return AlertDialog(
            insetPadding: const EdgeInsets.all(16),
            title: const Text('Choose Server Directory'),
            content: SizedBox(
              width: double.maxFinite,
              height:
                  (MediaQuery.sizeOf(ctx).height -
                          MediaQuery.viewInsetsOf(ctx).bottom -
                          200)
                      .clamp(120.0, 420.0)
                      .toDouble(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Choose a folder under /mnt. System directories are excluded.',
                    style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                      color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Theme.of(ctx).colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.folder_open_outlined),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            path.isEmpty ? '/mnt' : path,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(ctx).textTheme.titleSmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (available > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 8),
                      child: Text(
                        '${fmtBytes(available)} available of ${fmtBytes(total)}',
                        style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                          color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  const Divider(),
                  Expanded(
                    child: loading
                        ? const Center(child: CircularProgressIndicator())
                        : error != null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.folder_off_outlined,
                                    size: 32,
                                    color: Theme.of(ctx).colorScheme.error,
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Could not load this directory.',
                                    style: Theme.of(ctx).textTheme.titleSmall,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    error!,
                                    textAlign: TextAlign.center,
                                    style: Theme.of(ctx).textTheme.bodySmall
                                        ?.copyWith(
                                          color: Theme.of(ctx)
                                              .colorScheme
                                              .onSurfaceVariant,
                                        ),
                                  ),
                                  const SizedBox(height: 8),
                                  OutlinedButton.icon(
                                    onPressed: () => load(
                                      path.isEmpty ? null : path,
                                      update,
                                    ),
                                    icon: const Icon(Icons.refresh),
                                    label: const Text('Try Again'),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : dirs.isEmpty
                        ? const Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.folder_open_outlined, size: 32),
                                SizedBox(height: 8),
                                Text('No subdirectories in this folder.'),
                              ],
                            ),
                          )
                        : ListView.builder(
                            itemCount: dirs.length,
                            itemBuilder: (_, i) {
                              final d = dirs[i];
                              return ListTile(
                                dense: true,
                                leading: const Icon(Icons.folder_outlined),
                                title: Text(
                                  '${d['name']}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onTap: () => load('${d['path']}', update),
                              );
                            },
                          ),
                  ),
                  if (!loading && error == null)
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton.icon(
                          onPressed:
                              path == '/mnt' ||
                                  parent == null ||
                                  parent.isEmpty ||
                                  !allowedPath(parent)
                              ? null
                              : () => load(parent, update),
                          icon: const Icon(Icons.arrow_upward),
                          label: const Text('Parent Folder'),
                        ),
                        TextButton.icon(
                          onPressed: path.isEmpty
                              ? null
                              : () async {
                                  final name = await promptText(
                                    ctx,
                                    'New Folder',
                                    'Folder Name',
                                    ok: 'Create Folder',
                                    intro: 'Create a directory inside the selected server folder.',
                                  );
                                  if (name == null ||
                                      name.trim().isEmpty ||
                                      !ctx.mounted) {
                                    return;
                                  }
                                  try {
                                    await _v.createLocalDirectory(
                                      path,
                                      name.trim(),
                                    );
                                    await load(path, update);
                                  } catch (_) {
                                    if (ctx.mounted) {
                                      toast(
                                        ctx,
                                        'Could not create folder. Check the path and permissions.',
                                        error: true,
                                      );
                                    }
                                  }
                                },
                          icon: const Icon(Icons.create_new_folder_outlined),
                          label: const Text('New Folder'),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton.icon(
                onPressed: !allowedPath(path)
                    ? null
                    : () => Navigator.pop(dialogContext, path),
                icon: const Icon(Icons.check),
                label: const Text('Select Folder'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<Map<String, dynamic>?> _sourceForm(
    String scheme,
    Map<String, dynamic>? existing,
  ) async {
    final fields = kSourceSchemas[scheme]!;
    final r = await formDialog(
      context,
      '${_sourceLabel(scheme)} Connection',
      [
        for (final f in fields)
          FieldSpec(
            f.key,
            pretty(f.key),
            kind: scheme == 'fs' && f.key == 'root'
                ? 'path'
                : (f.kind == 'b'
                      ? 'bool'
                      : (f.kind == 'k' ? 'secret' : 'text')),
            required:
                f.required && f.kind != 'k' || (f.required && existing == null),
            initial: existing?[f.key] == null || f.kind == 'k'
                ? ''
                : '${existing![f.key]}',
          ),
      ],
      ok: existing != null ? 'Save Connection' : 'Continue',
      intro:
          '${_sourceDescription(scheme)} ${existing != null ? 'Leave secret fields blank to keep saved credentials.' : 'Enter the connection details below.'}',
      pick: scheme == 'fs' ? (values) => _pickLocalPath(values['root']) : null,
    );
    if (r == null) return null;
    if (scheme == 'fs') {
      final root = r['root']?.trim() ?? '';
      final valid =
          (root == '/mnt' || root.startsWith('/mnt/')) &&
          !root.split('/').contains('..');
      if (!valid) {
        toast(context, 'Choose a directory under /mnt.', error: true);
        return null;
      }
    }
    final src = <String, dynamic>{'scheme': scheme};
    for (final f in fields) {
      final val = r[f.key]!;
      if (f.kind == 'b') {
        src[f.key] = val == 'true';
      } else if (val.isNotEmpty) {
        src[f.key] = val;
      }
    }
    return src;
  }

  static int _personalCapacityCap(Json options, {int currentBytes = 0}) {
    final maxAllowed = toInt(options['maxAllowedBytes']);
    final defaultMax = toInt(options['defaultMaxBytes']);
    var cap = maxAllowed > 0
        ? maxAllowed
        : (defaultMax > 0
              ? (currentBytes > defaultMax ? currentBytes : defaultMax)
              : (currentBytes > 0 ? currentBytes : 10 * 1024 * 1024 * 1024));
    final remainingRaw = options['remainingBytes'];
    if (remainingRaw != null) {
      final available = toInt(remainingRaw) + currentBytes;
      if (available <= 0) return 0;
      if (available < cap) cap = available;
    }
    return cap;
  }

  Future<Map<String, dynamic>?> _personalLocationDialog({
    required Json options,
    Root? root,
  }) async {
    const minBytes = 4096;
    final cap = _personalCapacityCap(
      options,
      currentBytes: root?.maxBytes ?? 0,
    );
    if (cap < minBytes) {
      toast(
        context,
        'No personal storage capacity remains under the current policy.',
        error: true,
      );
      return null;
    }
    final allowData = toBool(options['allowDataPoints']);
    final allowRepo = toBool(options['allowRepoPoints']);
    final defaultMax = toInt(options['defaultMaxBytes']);
    var bytes = root != null
        ? root.maxBytes.clamp(minBytes, cap)
        : (defaultMax > 0 ? defaultMax.clamp(minBytes, cap) : cap);
    var data = root != null ? root.isDataAllowed : allowData;
    var repo = root != null ? root.isRepoAllowed : (!allowData && allowRepo);
    if (!allowData) data = false;
    if (!allowRepo) repo = false;
    if (!data && !repo) {
      if (allowData) {
        data = true;
      } else if (allowRepo) {
        repo = true;
      }
    }
    final name = TextEditingController(text: root?.name ?? '');
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (sheetContext) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final cs = Theme.of(ctx).colorScheme;
          final tt = Theme.of(ctx).textTheme;
          final valid =
              name.text.trim().isNotEmpty &&
              bytes >= minBytes &&
              (data || repo);
          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              4,
              20,
              MediaQuery.viewInsetsOf(ctx).bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 25,
                        backgroundColor: cs.primaryContainer,
                        child: Icon(
                          Icons.lock_outline,
                          color: cs.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              root == null
                                  ? 'Create Personal Location'
                                  : 'Edit Personal Location',
                              style: tt.headlineSmall,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Private to you. Only you can use this location, and it cannot be shared. Vaulton chooses the server folder.',
                              style: tt.bodyMedium?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Text('Location Name', style: tt.titleSmall),
                  const SizedBox(height: 8),
                  TextField(
                    controller: name,
                    textCapitalization: TextCapitalization.words,
                    onChanged: (_) => setSheetState(() {}),
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      hintText: 'e.g. My Private Storage',
                      prefixIcon: Icon(Icons.drive_file_rename_outline),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(child: Text('Capacity', style: tt.titleSmall)),
                      Text(
                        fmtBytes(bytes),
                        style: tt.titleSmall?.copyWith(color: cs.primary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Up to ${fmtBytes(cap)} available for this location under your allowance.',
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  if (cap > minBytes)
                    Slider(
                      value: bytes.toDouble().clamp(
                        minBytes.toDouble(),
                        cap.toDouble(),
                      ),
                      min: minBytes.toDouble(),
                      max: cap.toDouble(),
                      divisions: 64,
                      label: fmtBytes(bytes),
                      onChanged: (value) =>
                          setSheetState(() => bytes = value.round()),
                    ),
                  const SizedBox(height: 12),
                  Text('Use This Location For', style: tt.titleSmall),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.folder_outlined),
                    title: const Text('Data Folders'),
                    subtitle: allowData
                        ? null
                        : const Text('Not allowed by your administrator'),
                    value: data,
                    onChanged: allowData
                        ? (value) => setSheetState(() => data = value)
                        : null,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.inventory_2_outlined),
                    title: const Text('Backup Vaults'),
                    subtitle: allowRepo
                        ? null
                        : const Text('Not allowed by your administrator'),
                    value: repo,
                    onChanged: allowRepo
                        ? (value) => setSheetState(() => repo = value)
                        : null,
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(sheetContext),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: valid
                              ? () => Navigator.pop(sheetContext, {
                                  'name': name.text.trim(),
                                  'bytes': bytes,
                                  'data': data,
                                  'repo': repo,
                                })
                              : null,
                          icon: const Icon(Icons.check),
                          label: Text(
                            root == null ? 'Create Location' : 'Save Changes',
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 400), name.dispose);
    return result;
  }

  Future<void> _createPersonal() async {
    final options = await guarded(context, () => _v.personalRootOptions());
    if (options == null || !mounted) return;
    if (!toBool(options['enabled'])) {
      toast(
        context,
        'Personal local storage is not enabled by the administrator.',
        error: true,
      );
      return;
    }
    if (toInt(options['remainingLocations']) <= 0) {
      toast(
        context,
        'You have reached the personal location limit.',
        error: true,
      );
      return;
    }
    final details = await _personalLocationDialog(options: options);
    if (details == null || !mounted) return;
    final created = await guarded(
      context,
      () => _v.createPersonalRoot({
        'name': details['name'],
        'maxBytes': details['bytes'],
        'isDataAllowed': details['data'],
        'isRepoAllowed': details['repo'],
      }),
    );
    if (created != null && mounted) {
      _key.currentState?.refresh();
      _loadPersonalOptions();
      toast(context, 'Personal location created.');
    }
  }

  Future<void> _editPersonal(Root root) async {
    final options = await guarded(context, () => _v.personalRootOptions());
    if (options == null || !mounted) return;
    final details = await _personalLocationDialog(options: options, root: root);
    if (details == null || !mounted) return;
    final response = await guarded(
      context,
      () => _v.patchRootRaw(root.id, {
        'name': details['name'],
        'maxBytes': details['bytes'],
        'isDataAllowed': details['data'],
        'isRepoAllowed': details['repo'],
      }),
    );
    if (!mounted || response == null) return;
    final warnings = [
      for (final warning in response['warnings'] ?? const []) '$warning',
    ];
    if (warnings.isNotEmpty) toast(context, warnings.join('\n'));
    _key.currentState?.refresh();
    _loadPersonalOptions();
  }

  Future<void> _create({required bool canManageLocal}) async {
    final name = TextEditingController();
    final cloudSchemes =
        typeLabels.keys
            .where(
              (s) =>
                  s != 'fs' &&
                  (canManageLocal ||
                      const ['gdrive', 'onedrive', 'dropbox'].contains(s)),
            )
            .toList()
          ..sort();
    var scheme = canManageLocal ? 'fs' : cloudSchemes.first;
    var allowData = true;
    var allowRepo = true;
    final details = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (sheetContext) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final schemes = [...cloudSchemes];
          if (canManageLocal) schemes.insert(0, 'fs');
          final cs = Theme.of(ctx).colorScheme;
          final tt = Theme.of(ctx).textTheme;
          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              4,
              20,
              MediaQuery.viewInsetsOf(ctx).bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 25,
                        backgroundColor: cs.primaryContainer,
                        child: Icon(
                          Icons.dns_outlined,
                          color: cs.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('New Location', style: tt.headlineSmall),
                            const SizedBox(height: 2),
                            Text(
                              'Connect storage for your data folders and backup vaults.',
                              style: tt.bodyMedium?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Text('Location Name', style: tt.titleSmall),
                  const SizedBox(height: 8),
                  TextField(
                    controller: name,
                    textCapitalization: TextCapitalization.words,
                    onChanged: (_) => setSheetState(() {}),
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      hintText: 'e.g. Home Storage',
                      prefixIcon: Icon(Icons.drive_file_rename_outline),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text('Where to Store Files', style: tt.titleSmall),
                  const SizedBox(height: 4),
                  Text(
                    'Choose the kind of storage you want to use.',
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 300),
                    decoration: BoxDecoration(
                      border: Border.all(color: cs.outlineVariant),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: RadioGroup<String>(
                      groupValue: scheme,
                      onChanged: (value) {
                        if (value != null) setSheetState(() => scheme = value);
                      },
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final item in schemes)
                            RadioListTile<String>(
                              value: item,
                              title: Text(_sourceLabel(item)),
                              subtitle: Text(
                                _sourceDescription(item),
                                style: tt.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text('Use This Location For', style: tt.titleSmall),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.folder_outlined),
                    title: const Text('Data Folders'),
                    value: allowData,
                    onChanged: (value) =>
                        setSheetState(() => allowData = value),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.inventory_2_outlined),
                    title: const Text('Backup Vaults'),
                    value: allowRepo,
                    onChanged: (value) =>
                        setSheetState(() => allowRepo = value),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(sheetContext),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: name.text.trim().isEmpty
                              ? null
                              : () => Navigator.pop(sheetContext, {
                                  'name': name.text.trim(),
                                  'scheme': scheme,
                                  'data': allowData,
                                  'repo': allowRepo,
                                }),
                          icon: const Icon(Icons.arrow_forward),
                          label: const Text('Continue'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    name.dispose();
    if (details == null || !mounted) return;

    final selectedScheme = details['scheme'] as String;
    final requiresOAuth = const [
      'gdrive',
      'onedrive',
      'dropbox',
    ].contains(selectedScheme);
    final src = requiresOAuth ? null : await _sourceForm(selectedScheme, null);
    if (!requiresOAuth && (src == null || !mounted)) return;

    Json? detected;
    if (selectedScheme == 'fs') {
      detected = await guarded(
        context,
        () => _v.browseLocal(src!['root'] as String?),
      );
      if (detected == null || !mounted) return;
    }

    final available = toInt(detected?['availableBytes']);
    int? maxBytes;
    if (selectedScheme == 'fs' && available > 0) {
      final selection = await _capacityDialog(
        currentBytes: available,
        detected: detected,
        isLocal: true,
      );
      maxBytes = selection?.bytes;
    } else {
      final capacity = await formDialog(
        context,
        'Location Capacity',
        [
          FieldSpec(
            'capacity',
            'Location Capacity',
            kind: 'capacity',
            initial: '',
            required: true,
            initialUnit: 'GiB',
          ),
        ],
        ok: 'Create Location',
        intro: selectedScheme == 'fs'
            ? 'Vaulton could not detect available disk space. Set the maximum capacity it may allocate.'
            : 'Set the maximum capacity Vaulton may allocate to this remote location. Provider capacity cannot be detected reliably.',
      );
      if (capacity != null) maxBytes = int.tryParse(capacity['capacity'] ?? '');
    }
    if (maxBytes == null || maxBytes <= 0 || !mounted) return;

    if (requiresOAuth) {
      final authorization = await guarded(
        context,
        () => _v.beginCloudOAuth(selectedScheme, {
          'name': details['name'],
          'maxBytes': maxBytes,
          'isDataAllowed': details['data'],
          'isRepoAllowed': details['repo'],
        }),
      );
      if (authorization == null || !mounted) return;
      await _finishCloudOAuth(
        selectedScheme,
        authorization,
        'Location created.',
      );
      return;
    }

    final created = await guarded(
      context,
      () => _v.createRoot({
        'name': details['name'],
        'source': src,
        'maxBytes': maxBytes,
        'isDataAllowed': details['data'],
        'isRepoAllowed': details['repo'],
      }),
    );
    if (created != null) {
      _key.currentState?.refresh();
      if (mounted) toast(context, 'Location created.');
    }
  }

  Future<bool> _finishCloudOAuth(
    String provider,
    Json authorization,
    String successMessage,
  ) async {
    final url = toStr(authorization['authorizationUrl']) ?? '';
    final state = toStr(authorization['state']) ?? '';
    if (url.isEmpty || state.isEmpty) {
      toast(
        context,
        'The authorization link could not be created. Try again.',
        error: true,
      );
      return false;
    }

    // Open the provider in the browser. The callback records the code on the
    // server, so the app can finish the connection without a copy/paste step.
    final launched = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!mounted) return false;
    if (!launched) {
      return _manualCloudOAuth(provider, url, state, successMessage);
    }

    final progress = ValueNotifier<String>('Waiting for your browser…');
    var cancelled = false;
    var manual = false;
    final dialogClosed = showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text('Authorize ${_sourceLabel(provider)}'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Finish signing in with your provider in the browser. This window updates on its own, and Vaulton completes the connection for you.',
              ),
              const SizedBox(height: 16),
              ValueListenableBuilder<String>(
                valueListenable: progress,
                builder: (_, text, _) => Row(
                  children: [
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(text)),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              manual = true;
              Navigator.pop(ctx);
            },
            child: const Text('Enter Code Manually'),
          ),
          TextButton(
            onPressed: () {
              cancelled = true;
              Navigator.pop(ctx);
            },
            child: const Text('Cancel'),
          ),
        ],
      ),
    );

    var completedOk = false;
    final deadline = DateTime.now().add(const Duration(minutes: 10));
    while (DateTime.now().isBefore(deadline) &&
        mounted &&
        !cancelled &&
        !manual) {
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted || cancelled || manual) break;
      try {
        final result = await _v.cloudOAuthStatus(provider, state);
        if (toBool(result['ready'])) {
          final created = await guarded(
            context,
            () => _v.completeCloudOAuth(provider, state),
          );
          completedOk = created != null;
          break;
        }
        final error = toStr(result['error']);
        if (error != null && error.isNotEmpty) {
          progress.value = error;
        } else if (toBool(result['expired'])) {
          progress.value = 'The link expired. Start the connection again.';
        } else {
          progress.value = 'Still waiting for your browser…';
        }
      } catch (_) {
        progress.value = 'Checking again…';
      }
    }
    if (!cancelled && !manual && mounted) Navigator.of(context).pop();
    await dialogClosed;
    progress.dispose();
    if (!mounted) return false;
    if (manual) return _manualCloudOAuth(provider, url, state, successMessage);
    if (cancelled) return false;
    if (completedOk) {
      _key.currentState?.refresh();
      toast(context, successMessage);
    } else {
      toast(context, 'Authorization did not finish. Try again.', error: true);
    }
    return completedOk;
  }

  /// Fallback for devices that cannot open the browser or for manual code entry.
  Future<bool> _manualCloudOAuth(
    String provider,
    String url,
    String state,
    String successMessage,
  ) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return false;
    final codeController = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text('Authorize ${_sourceLabel(provider)}'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'The authorization link has been copied. Open it in your browser, sign in with your provider, and approve Vaulton. Paste the one-time code below. Do not share it. Only complete this request in the Vaulton account that started it. The link expires in 10 minutes.',
              ),
              const SizedBox(height: 12),
              SelectableText(url),
              const SizedBox(height: 16),
              TextField(
                controller: codeController,
                autofocus: false,
                autocorrect: false,
                enableSuggestions: false,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'One-time Authorization Code',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Clipboard.setData(ClipboardData(text: url)),
            child: const Text('Copy Link'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final value = codeController.text.trim();
              if (value.isNotEmpty) Navigator.pop(dialogContext, value);
            },
            child: const Text('Complete Connection'),
          ),
        ],
      ),
    );
    codeController.dispose();
    if (code == null || !mounted) return false;
    final completed = await guarded(
      context,
      () => _v.completeCloudOAuth(provider, state, code),
    );
    if (completed == null) return false;
    _key.currentState?.refresh();
    if (mounted) toast(context, successMessage);
    return true;
  }

  Future<({int bytes, bool force})?> _capacityDialog({
    required int currentBytes,
    Json? detected,
    required bool isLocal,
    bool allowForce = false,
  }) async {
    final available = toInt(detected?['availableBytes']);
    final total = toInt(detected?['capacityBytes']);
    if (!isLocal || available <= 0) {
      final result = await formDialog(
        context,
        'Location Capacity',
        [
          FieldSpec(
            'capacity',
            'Capacity (GiB)',
            kind: 'capacity',
            initial: bytesToCapacity(currentBytes, 'GiB'),
            required: true,
            initialBytes: currentBytes,
            initialUnit: 'GiB',
          ),
        ],
        ok: 'Save Capacity',
        intro: 'Remote storage capacity is a manual allocation limit. Vaulton cannot reliably detect the provider’s total capacity.',
      );
      if (result == null) return null;
      final parsed = int.tryParse(result['capacity'] ?? '');
      if (parsed == null) return null;
      return (bytes: parsed, force: false);
    }
    var override = currentBytes > available;
    var force = false;
    // Keep the current allocation as the starting point; free disk space is only a
    // ceiling for new allocations, so existing points and shares are not resized.
    final sliderMax = available > currentBytes ? available : currentBytes;
    var value = currentBytes.clamp(1, sliderMax).toDouble();
    final custom = TextEditingController(text: bytesToGb(currentBytes));
    final result = await showDialog<int>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Storage Space'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Detected free space: ${fmtBytes(available)} of ${fmtBytes(total)}.',
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Expanded(child: Text('Space Allocated')),
                      Text(
                        fmtBytes(
                          override
                              ? (capacityToBytes(custom.text, 'GiB') ?? 0)
                              : value.round(),
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: value,
                    min: 1,
                    max: sliderMax
                        .toDouble()
                        .clamp(2, double.maxFinite)
                        .toDouble(),
                    onChanged: override
                        ? null
                        : (v) => setDialogState(() => value = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Set a Custom Space Limit'),
                    subtitle: const Text(
                      'This limit can be higher than the free space currently available.',
                    ),
                    value: override,
                    onChanged: (v) => setDialogState(() => override = v),
                  ),
                  if (override)
                    TextField(
                      controller: custom,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Space Limit',
                        suffixText: 'GiB',
                      ),
                    ),
                  if (override)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'This may allocate more space than the drive currently has free.',
                        style: TextStyle(
                          color: Theme.of(ctx).colorScheme.error,
                        ),
                      ),
                    ),
                  if (allowForce)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Allow Reducing Allocated Shares'),
                      subtitle: const Text(
                        'Trims share limits that back allocated space. Stored data is never removed.',
                      ),
                      value: force,
                      onChanged: (v) => setDialogState(() => force = v),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final bytes = override
                    ? (capacityToBytes(custom.text, 'GiB') ?? 0)
                    : value.round();
                if (bytes <= 0) return;
                Navigator.pop(dialogContext, (bytes: bytes, force: force));
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    custom.dispose();
    if (result == null) return null;
    return (bytes: result, force: force);
  }

  Future<void> _edit(Root root) async {
    if (root.isPersonal) return _editPersonal(root);
    final scheme = '${root.source?['scheme'] ?? ''}';
    if (!kSourceSchemas.containsKey(scheme)) {
      return toast(context, 'Unknown connection type.', error: true);
    }
    final src = scheme == 'fs' ? await _sourceForm(scheme, root.source) : null;
    if (scheme == 'fs' && (src == null || !mounted)) return;
    Json? detected;
    if (scheme == 'fs') {
      detected = await guarded(
        context,
        () => _v.browseLocal(src!['root'] as String?),
      );
      if (detected == null || !mounted) return;
    }
    final r = await formDialog(
      context,
      'Edit ${root.name}',
      [
        FieldSpec('name', 'Name', initial: root.name, required: true),
        FieldSpec(
          'data',
          'Allow Data Folders',
          kind: 'bool',
          initial: '${root.isDataAllowed}',
        ),
        FieldSpec(
          'repo',
          'Allow Backup Vaults',
          kind: 'bool',
          initial: '${root.isRepoAllowed}',
        ),
      ],
      ok: 'Save Location',
      intro: scheme == 'fs'
          ? 'Update the local location and allocation settings.'
          : 'Update the location settings. Provider credentials are protected and cannot be viewed or changed here.',
    );
    if (r == null || !mounted) return;
    final selection = await _capacityDialog(
      currentBytes: root.maxBytes,
      detected: detected,
      isLocal: scheme == 'fs',
      allowForce: true,
    );
    if (selection == null || selection.bytes <= 0 || !mounted) return;
    final response = await guarded(
      context,
      () => _v.patchRootRaw(root.id, {
        'name': r['name'],
        'source': src,
        'maxBytes': selection.bytes,
        'force': selection.force,
        'isDataAllowed': r['data'] == 'true',
        'isRepoAllowed': r['repo'] == 'true',
      }),
    );
    if (!mounted || response == null) return;
    final warnings = [
      for (final warning in response['warnings'] ?? const []) '$warning',
    ];
    if (warnings.isNotEmpty) toast(context, warnings.join('\n'));
    _key.currentState?.refresh();
  }

  Future<void> _shares(Root root) async {
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => RootSharesPage(root: root)),
    );
    _key.currentState?.silentRefresh(force: true);
  }

  Future<void> _reconnect(Root root) async {
    final provider = toStr(root.source?['scheme']) ?? '';
    if (!const ['gdrive', 'onedrive', 'dropbox'].contains(provider)) return;
    final authorization = await guarded(
      context,
      () => _v.beginCloudReconnect(provider, root.id),
    );
    if (authorization == null || !mounted) return;
    await _finishCloudOAuth(
      provider,
      authorization,
      'Cloud connection restored.',
    );
  }

  /// Tapping a location shows what it is, who can use it, and what you can do with it.
  void _openRoot(Root root) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (sheetCtx) {
        void then(VoidCallback run) {
          Navigator.pop(sheetCtx);
          run();
        }

        return _RootSheet(
          root: root,
          vaulton: _v,
          onShare: () => then(() => _shares(root)),
          onEdit: () => then(() => _edit(root)),
          onDelete: () => then(() => _delete(root)),
          onReconnect: () => then(() => _reconnect(root)),
        );
      },
    );
  }

  Future<void> _delete(Root root) async {
    if (!await confirm(
      context,
      root.isPersonal
          ? 'Delete Personal Location “${root.name}”?'
          : 'Delete Location “${root.name}”?',
      root.isPersonal
          ? 'Delete all Data Folders and Backup Vaults in this personal location first. Once none remain, you can delete the location and its empty server folder.'
          : 'Delete all Data Folders and Backup Vaults in this Location first. Once none remain, you can delete the Location. The underlying storage folder and unrelated files will be kept.',
      ok: 'Delete',
      danger: true,
    )) {
      return;
    }
    await guarded(context, () => _v.deleteRoot(root.id));
    _key.currentState?.refresh();
    _loadPersonalOptions();
  }

  Widget _groupHeader(
    BuildContext ctx,
    String label,
    VoidCallback? onAdd,
  ) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 2),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(ctx).textTheme.labelLarge
                ?.copyWith(color: Theme.of(ctx).colorScheme.primary),
          ),
        ),
        if (onAdd != null)
          InkWell(
            onTap: onAdd,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.add, size: 16),
                  const SizedBox(width: 2),
                  Text(
                    'New',
                    style: Theme.of(ctx).textTheme.labelMedium
                        ?.copyWith(color: Theme.of(ctx).colorScheme.primary),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );

  Widget _pointRow(
    BuildContext ctx,
    Point point, {
    required bool repo,
  }) => ListTile(
    dense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
    leading: Icon(
      repo ? Icons.inventory_2_outlined : Icons.folder_outlined,
      size: 20,
    ),
    title: Text(point.name, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Text(
      '${fmtBytes(point.usedBytes)} of ${fmtBytes(point.maxBytes)} · ${point.healthLabel}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    trailing: const Icon(Icons.chevron_right, size: 18),
    onTap: () => openPointFromStorage(ctx, ref, point, repo: repo),
  );

  Widget _pointGroups(BuildContext ctx, Root root) {
    final data = _dataByRoot[root.id] ?? const <Point>[];
    final vaults = _repoByRoot[root.id] ?? const <Point>[];
    if (data.isEmpty && vaults.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(34, 6, 12, 0),
        child: Text(
          'No folders or vaults on this location yet.',
          style: Theme.of(ctx).textTheme.bodySmall
              ?.copyWith(color: Theme.of(ctx).colorScheme.onSurfaceVariant),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(34, 2, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (data.isNotEmpty) ...[
            _groupHeader(
              ctx,
              'Data Folders',
              root.isDataAllowed ? () => _createPoint(root, repo: false) : null,
            ),
            for (final point in data) _pointRow(ctx, point, repo: false),
          ],
          if (vaults.isNotEmpty) ...[
            _groupHeader(
              ctx,
              'Backup Vaults',
              root.isRepoAllowed ? () => _createPoint(root, repo: true) : null,
            ),
            for (final point in vaults) _pointRow(ctx, point, repo: true),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      epochProvider,
      (_, _) => _key.currentState?.silentRefresh(force: true),
    );
    final u = ref.watch(userProvider)!;
    final canManageLocal = u.has(Scopes.rootsManage);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Storage'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              _loadPoints();
              _loadPersonalOptions();
              _key.currentState?.refresh();
            },
          ),
        ],
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (_personalEnabled &&
              toInt(_personalOptions?['remainingLocations']) > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: FloatingActionButton.extended(
                heroTag: 'personal-location',
                onPressed: _createPersonal,
                icon: const Icon(Icons.lock_outline),
                label: const Text('Create Personal Location'),
              ),
            ),
          FloatingActionButton.extended(
            heroTag: 'new-location',
            onPressed: () => _create(canManageLocal: canManageLocal),
            icon: const Icon(Icons.add),
            label: const Text('New Location'),
          ),
        ],
      ),
      body: CursorList<Root>(
        key: _key,
        empty: 'No locations yet.',
        emptyHint: _personalEnabled
            ? 'Create a private personal location, connect your own cloud account, or ask an administrator to allocate local storage.'
            : 'Connect your own cloud account or ask an administrator to allocate local storage.',
        emptyIcon: Icons.storage_outlined,
        autoRefresh: const Duration(seconds: 30),
        fetch: (c) => _v.roots(cursor: c),
        isSame: (a, b) =>
            a.id == b.id &&
            a.name == b.name &&
            a.isPersonal == b.isPersonal &&
            a.allocatedBytes == b.allocatedBytes &&
            a.freeBytes == b.freeBytes,
        itemBuilder: (ctx, r, i) {
          final allocated = r.allocatedBytes;
          final scheme = '${r.source?['scheme'] ?? ''}';
          return Card(
            child: InkWell(
              onTap: () => _openRoot(r),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 4, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.dns_outlined,
                          color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Text(
                            r.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(ctx).textTheme.titleMedium,
                          ),
                        ),
                        if (r.isOwner)
                          RowMenuButton(
                            onSelected: (a) {
                              switch (a) {
                                case 'edit':
                                  _edit(r);
                                case 'share':
                                  if (r.isShareable) _shares(r);
                                case 'del':
                                  _delete(r);
                              }
                            },
                            items: [
                              const PopupMenuItem(
                                value: 'edit',
                                child: Text('Edit'),
                              ),
                              if (r.isShareable)
                                const PopupMenuItem(
                                  value: 'share',
                                  child: Text('Share'),
                                ),
                              const PopupMenuDivider(),
                              const PopupMenuItem(
                                value: 'del',
                                child: Text('Delete'),
                              ),
                            ],
                          ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: Wrap(
                        children: [
                          if (scheme.isNotEmpty)
                            chip(ctx, _sourceLabel(scheme)),
                          if (r.isPersonal)
                            chip(ctx, 'Personal', icon: Icons.lock_outline),
                          chip(
                            ctx,
                            r.isOwner ? 'Owner' : 'Shared by ${r.userName}',
                          ),
                          if (r.isDataAllowed) chip(ctx, 'Data Folders'),
                          if (r.isRepoAllowed) chip(ctx, 'Backup Vaults'),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (r.isOwner) ...[
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: UsageBar(used: allocated, max: r.maxBytes),
                      ),
                      const SizedBox(height: 6),
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: Text(
                          '${fmtBytes(allocated)} allocated · ${fmtBytes(r.freeBytes)} available of ${fmtBytes(r.maxBytes)}',
                          style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                            color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ] else ...[
                      // Non-owners only see their own share: the bar shows the
                      // consumed portion (max minus free), not the free space.
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: UsageBar(
                          used: (r.maxBytes - r.freeBytes).clamp(0, r.maxBytes),
                          max: r.maxBytes,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Padding(
                        padding: const EdgeInsets.only(left: 34, right: 12),
                        child: Text(
                          'Available to you: ${fmtBytes(r.freeBytes)}',
                          style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
                            color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    _pointGroups(ctx, r),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ================================================================= POINTS
