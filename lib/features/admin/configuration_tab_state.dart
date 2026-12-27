part of 'configuration_page.dart';

class _ConfigurationTabState extends ConsumerState<ConfigurationTab> {
  bool _enabled = false;
  String _brokerUrl = '';
  int _wakeBeforeMinutes = 5;
  bool _hasAdminToken = false;
  bool _hasWakeToken = false;
  bool _loaded = false;
  bool _powerEnabled = false;
  String _powerAction = 'Sleep';
  int _powerIdleMinutes = 30;
  int _powerScheduleProtectionMinutes = 120;
  bool _hasPowerAgentKey = false;
  Json? _powerAgentStatus;
  Object? _loadError;
  Json _email = {};
  Json _rateLimits = {};
  Json _limits = {};
  Json _startup = {};
  Json _notifications = {};
  Json _encryption = {};
  Json _cloudRegistration = {};
  Json _personalLocalStorage = {};
  Json _qos = {};

  Vaulton get _v => ref.read(vaultonProvider);

  Future<void> _load() async {
    try {
      final data = await _v.wolSettings();
      final power = await _v.powerSettings();
      final email = await _v.emailSettings();
      final rateLimits = await _v.rateLimitSettings();
      final limits = await _v.operationalLimits();
      final startup = await _v.startupSettings();
      final notifications = await _v.notificationSettings();
      final encryption = await _v.encryptionSettings();
      final cloudRegistration = await _v.cloudRegistrationSettings();
      final personalLocalStorage = await _v.personalLocalStorageSettings();
      final qos = await _v.qosSettings();
      if (!mounted) return;
      setState(() {
        _enabled = toBool(data['enabled']);
        _brokerUrl = toStr(data['brokerUrl']) ?? '';
        _wakeBeforeMinutes = toInt(data['wakeBeforeMinutes']);
        _hasAdminToken = toBool(data['hasAdminToken']);
        _hasWakeToken = toBool(data['hasWakeToken']);
        _powerEnabled = toBool(power['enabled']);
        _powerAction = toStr(power['action']) ?? 'Sleep';
        _powerIdleMinutes = toInt(power['idleMinutes']);
        _powerScheduleProtectionMinutes = toInt(
          power['scheduleProtectionMinutes'],
        );
        _hasPowerAgentKey = toBool(power['hasAgentKey']);
        _email = email;
        _rateLimits = rateLimits;
        _limits = limits;
        _startup = startup;
        _notifications = notifications;
        _encryption = encryption;
        _cloudRegistration = cloudRegistration;
        _personalLocalStorage = personalLocalStorage;
        _qos = qos;
        _loaded = true;
        _loadError = null;
      });
      try {
        final status = await _v.powerAgentStatus();
        if (mounted) setState(() => _powerAgentStatus = status);
      } catch (_) {
        // Best-effort: the page explains an unreachable agent inline.
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadError = e);
      toastError(context, e);
    }
  }

  void _retry() {
    setState(() => _loadError = null);
    _load();
  }

  Future<void> _editEncryption() async {
    final currentlyEnabled = _encryption['enabled'] == true;
    final repo = await confirm(
      context,
      currentlyEnabled
          ? 'Disable Data Folder Encryption?'
          : 'Enable Data Folder Encryption?',
      currentlyEnabled
          ? 'New Data Folders can no longer be password-protected. Folders already protected will stay protected and can still be unlocked.'
          : 'New Data Folders can be protected with a password. Existing folders will not be changed. You can turn this off later, and folders already protected will remain protected.',
      ok: currentlyEnabled ? 'Disable' : 'Enable',
    );
    if (repo != true || !mounted) return;
    final saved = await guarded(
      context,
      () => _v.saveEncryptionSettings({'enabled': !currentlyEnabled}),
    );
    if (saved == null || !mounted) return;
    setState(() => _encryption = saved);
    toast(
      context,
      currentlyEnabled
          ? 'Folder protection disabled for new folders.'
          : 'Folder protection enabled for new folders.',
    );
  }

  /// Explains and edits the policy for cloud connections users add themselves.
  /// Capacity uses preset tiers so an administrator never types raw byte counts.
  Future<void> _editCloudRegistration() async {
    const presets = <String, int>{
      '10 GiB': 10737418240,
      '25 GiB': 26843545600,
      '50 GiB': 53687091200,
      '100 GiB': 107374182400,
      '250 GiB': 268435456000,
      '500 GiB': 536870912000,
      '1 TiB': 1099511627776,
    };
    const providerNames = <String, String>{
      'gdrive': 'Google Drive',
      'onedrive': 'Microsoft OneDrive',
      'dropbox': 'Dropbox',
    };
    String nearestPreset(int bytes) {
      var best = presets.entries.first;
      for (final entry in presets.entries) {
        if ((entry.value - bytes).abs() < (best.value - bytes).abs()) {
          best = entry;
        }
      }
      return best.key;
    }

    var allow = toBool(_cloudRegistration['allowUserRegistration']);
    final allowed = <String>{
      ...((_cloudRegistration['allowedProviders'] as List?) ?? const []).map(
        (e) => '$e',
      ),
    };
    var defaultTier = nearestPreset(
      toInt(_cloudRegistration['defaultMaxBytes']) == 0
          ? presets['100 GiB']!
          : toInt(_cloudRegistration['defaultMaxBytes']),
    );
    final capBytes = toInt(_cloudRegistration['maxAllowedBytes']);
    var capTier = capBytes == 0 ? 'No limit' : nearestPreset(capBytes);
    String? error;
    void Function(void Function())? updateDialog;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: const EdgeInsets.all(16),
        title: const Text('Cloud Connections'),
        content: SizedBox(
          width: 480,
          child: StatefulBuilder(
            builder: (ctx, setDialog) {
              updateDialog = setDialog;
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(ctx).colorScheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.info_outline, size: 18),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'These rules apply to every regular account. They decide which cloud providers people may connect themselves and how much space each connection may allocate. Local and custom storage stays administrator-only.',
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Allow Users To Add Cloud Connections'),
                      subtitle: const Text(
                        'Turn this off to stop new personal cloud connections. Existing connections keep working and can still be reconnected.',
                      ),
                      value: allow,
                      onChanged: (value) => setDialog(() => allow = value),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Allowed Providers',
                      style: Theme.of(ctx).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Pick the services people may connect. A provider must also be configured on the server before it can be used.',
                    ),
                    for (final entry in providerNames.entries)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(entry.value),
                        value: allowed.contains(entry.key),
                        onChanged: allow
                            ? (checked) => setDialog(() {
                                if (checked == true) {
                                  allowed.add(entry.key);
                                } else {
                                  allowed.remove(entry.key);
                                }
                              })
                            : null,
                      ),
                    const SizedBox(height: 4),
                    DropdownButtonFormField<String>(
                      initialValue: defaultTier,
                      decoration: const InputDecoration(
                        labelText: 'Suggested Space For New Connections',
                        helperText: 'A starting limit users can see before they connect.',
                      ),
                      items: [
                        for (final entry in presets.entries)
                          DropdownMenuItem(
                            value: entry.key,
                            child: Text(entry.key),
                          ),
                      ],
                      onChanged: (value) =>
                          setDialog(() => defaultTier = value ?? defaultTier),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: capTier,
                      decoration: const InputDecoration(
                        labelText: 'Maximum Space Per Connection',
                        helperText:
                            'No limit lets users choose any space they need.',
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: 'No limit',
                          child: Text('No limit'),
                        ),
                        for (final entry in presets.entries)
                          DropdownMenuItem(
                            value: entry.key,
                            child: Text(entry.key),
                          ),
                      ],
                      onChanged: (value) =>
                          setDialog(() => capTier = value ?? capTier),
                    ),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          error!,
                          style: TextStyle(
                            color: Theme.of(ctx).colorScheme.error,
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final cap = capTier == 'No limit' ? 0 : presets[capTier]!;
              if (cap != 0 && presets[defaultTier]! > cap) {
                updateDialog?.call(
                  () => error =
                      'Choose a suggested space no larger than the maximum.',
                );
                return;
              }
              if (allow && allowed.isEmpty) {
                updateDialog?.call(
                  () => error =
                      'Allow at least one provider when connections are on.',
                );
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved != true || !mounted) return;
    final cap = capTier == 'No limit' ? 0 : presets[capTier]!;
    final response = await guarded(
      context,
      () => _v.saveCloudRegistrationSettings({
        'allowUserRegistration': allow,
        'allowedProviders': allowed.toList()..sort(),
        'defaultMaxBytes': presets[defaultTier],
        'maxAllowedBytes': cap,
      }),
    );
    if (response == null || !mounted) return;
    setState(() => _cloudRegistration = response);
    toast(context, 'Cloud connection rules saved.');
  }

  /// Edits the admin policy for user-created private personal local locations.
  Future<void> _editPersonalLocalStorage() async {
    const presets = <String, int>{
      '1 GiB': 1073741824,
      '10 GiB': 10737418240,
      '25 GiB': 26843545600,
      '50 GiB': 53687091200,
      '100 GiB': 107374182400,
      '250 GiB': 268435456000,
      '500 GiB': 536870912000,
      '1 TiB': 1099511627776,
    };
    String nearestPreset(int bytes) {
      if (bytes <= 0) return '10 GiB';
      var best = presets.entries.first;
      for (final entry in presets.entries) {
        if ((entry.value - bytes).abs() < (best.value - bytes).abs()) {
          best = entry;
        }
      }
      return best.key;
    }

    var enabled = toBool(_personalLocalStorage['enabled']);
    final basePath = TextEditingController(
      text: toStr(_personalLocalStorage['basePath']) ?? '',
    );
    var defaultTier = nearestPreset(
      toInt(_personalLocalStorage['defaultMaxBytes']),
    );
    final maxBytes = toInt(_personalLocalStorage['maxAllowedBytes']);
    var maxTier = maxBytes > 0 ? nearestPreset(maxBytes) : 'No limit';
    final totalBytes = toInt(_personalLocalStorage['userTotalMaxBytes']);
    var totalTier = totalBytes > 0 ? nearestPreset(totalBytes) : 'No limit';
    final locations = TextEditingController(
      text:
          '${toInt(_personalLocalStorage['maxLocationsPerUser']) > 0 ? toInt(_personalLocalStorage['maxLocationsPerUser']) : 3}',
    );
    var allowData = _personalLocalStorage.containsKey('allowDataPoints')
        ? toBool(_personalLocalStorage['allowDataPoints'])
        : true;
    var allowRepo = toBool(_personalLocalStorage['allowRepoPoints']);
    String? error;
    void Function(void Function())? updateDialog;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: const EdgeInsets.all(16),
        title: const Text('Personal Local Storage'),
        content: SizedBox(
          width: 500,
          child: StatefulBuilder(
            builder: (ctx, setDialog) {
              updateDialog = setDialog;
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(ctx).colorScheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.info_outline, size: 18),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'When enabled, regular users can create private local locations. Vaulton chooses each folder under the base path; users never see or pick server paths. Personal locations cannot be shared.',
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Allow Users To Create Personal Locations',
                      ),
                      subtitle: const Text(
                        'Turn this off to stop new personal locations. Existing ones remain visible to their owners.',
                      ),
                      value: enabled,
                      onChanged: (value) => setDialog(() => enabled = value),
                    ),
                    TextField(
                      controller: basePath,
                      decoration: const InputDecoration(
                        labelText: 'Server Base Directory',
                        helperText: 'Existing writable directory on the API server. It must not use symlinks. Never shown to users.',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: defaultTier,
                      decoration: const InputDecoration(
                        labelText: 'Default Capacity Per Location',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final entry in presets.entries)
                          DropdownMenuItem(
                            value: entry.key,
                            child: Text(entry.key),
                          ),
                      ],
                      onChanged: (value) =>
                          setDialog(() => defaultTier = value ?? defaultTier),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: maxTier,
                      decoration: const InputDecoration(
                        labelText: 'Maximum Capacity Per Location',
                        helperText: 'No limit lets users request any space up to the aggregate cap and host free space.',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: 'No limit',
                          child: Text('No limit'),
                        ),
                        for (final entry in presets.entries)
                          DropdownMenuItem(
                            value: entry.key,
                            child: Text(entry.key),
                          ),
                      ],
                      onChanged: (value) =>
                          setDialog(() => maxTier = value ?? maxTier),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: totalTier,
                      decoration: const InputDecoration(
                        labelText: 'Total Capacity Per User',
                        helperText: 'Aggregate limit across all personal locations owned by one user.',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: 'No limit',
                          child: Text('No limit'),
                        ),
                        for (final entry in presets.entries)
                          DropdownMenuItem(
                            value: entry.key,
                            child: Text(entry.key),
                          ),
                      ],
                      onChanged: (value) =>
                          setDialog(() => totalTier = value ?? totalTier),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: locations,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Maximum Locations Per User',
                        helperText: 'Enter a whole number from 1 to 100.',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Allow Data Folders'),
                      value: allowData,
                      onChanged: (value) =>
                          setDialog(() => allowData = value ?? false),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Allow Backup Vaults'),
                      value: allowRepo,
                      onChanged: (value) =>
                          setDialog(() => allowRepo = value ?? false),
                    ),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          error!,
                          style: TextStyle(
                            color: Theme.of(ctx).colorScheme.error,
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final path = basePath.text.trim();
              final max = maxTier == 'No limit' ? null : presets[maxTier]!;
              final total = totalTier == 'No limit'
                  ? null
                  : presets[totalTier]!;
              final count = int.tryParse(locations.text.trim());
              String? validation;
              if (enabled && path.isEmpty) {
                validation = 'Enter the server base directory.';
              } else if (count == null || count < 1 || count > 100) {
                validation =
                    'Maximum locations per user must be between 1 and 100.';
              } else if (!allowData && !allowRepo) {
                validation = 'Allow Data Folders or Backup Vaults, or both.';
              } else if (max != null && presets[defaultTier]! > max) {
                validation =
                    'Choose a default capacity no larger than the maximum.';
              } else if (max != null && total != null && max > total) {
                validation = 'Choose a maximum capacity no larger than the total per user.';
              }
              if (validation != null) {
                updateDialog?.call(() => error = validation);
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    final path = basePath.text.trim();
    final locationCount = int.tryParse(locations.text.trim()) ?? 3;
    Future<void>.delayed(const Duration(milliseconds: 400), () {
      basePath.dispose();
      locations.dispose();
    });
    if (saved != true || !mounted) return;
    final response = await guarded(
      context,
      () => _v.savePersonalLocalStorageSettings({
        'enabled': enabled,
        'basePath': path.isEmpty ? null : path,
        'defaultMaxBytes': presets[defaultTier],
        'maxAllowedBytes': maxTier == 'No limit' ? null : presets[maxTier],
        'userTotalMaxBytes': totalTier == 'No limit'
            ? null
            : presets[totalTier],
        'maxLocationsPerUser': locationCount,
        'allowDataPoints': allowData,
        'allowRepoPoints': allowRepo,
      }),
    );
    if (response == null || !mounted) return;
    setState(() => _personalLocalStorage = response);
    toast(context, 'Personal local storage rules saved.');
  }

  /// Explains and edits application-level transfer QoS. Capacities use preset
  /// tiers so the dialog never asks an administrator for a raw byte count.
  Future<void> _editQos() async {
    const floorTiers = <String, int>{
      'None': 0,
      '256 KiB/s': 262144,
      '1 MiB/s': 1048576,
      '5 MiB/s': 5242880,
    };
    const profiles = <String, String>{
      'Balanced': 'Share the global budget evenly between active transfers.',
      'Strict': 'Keep extra headroom so new transfers can start quickly.',
    };

    var enabled = toBool(_qos['enabled']);
    var profile = toStr(_qos['profile']) ?? 'Balanced';
    final currentFloor = toInt(_qos['minPerFlowBytesPerSecond']);
    var floorTier = '1 MiB/s';
    for (final entry in floorTiers.entries) {
      if (entry.value == currentFloor) floorTier = entry.key;
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        insetPadding: const EdgeInsets.all(16),
        title: const Text('Transfer Quality'),
        content: SizedBox(
          width: 480,
          child: StatefulBuilder(
            builder: (ctx, setDialog) => SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(ctx).colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline, size: 18),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'With QoS on, the server splits the global transfer budget between the file uploads and downloads that are active right now. A new transfer gets its fair share automatically. This is application-level shaping: it does not change host networking, and background backup jobs keep their own limits.',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Enable Adaptive Sharing'),
                    subtitle: const Text(
                      'Turn this off to give each transfer the full configured limit.',
                    ),
                    value: enabled,
                    onChanged: (value) => setDialog(() => enabled = value),
                  ),
                  const SizedBox(height: 4),
                  DropdownButtonFormField<String>(
                    initialValue: profile,
                    decoration: const InputDecoration(
                      labelText: 'Sharing Style',
                    ),
                    items: [
                      for (final entry in profiles.entries)
                        DropdownMenuItem(
                          value: entry.key,
                          child: Text(entry.value),
                        ),
                    ],
                    onChanged: (value) =>
                        setDialog(() => profile = value ?? profile),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: floorTier,
                    decoration: const InputDecoration(
                      labelText: 'Minimum Speed Per Transfer',
                      helperText: 'Keeps small transfers from stalling.',
                    ),
                    items: [
                      for (final tier in floorTiers.keys)
                        DropdownMenuItem(value: tier, child: Text(tier)),
                    ],
                    onChanged: (value) =>
                        setDialog(() => floorTier = value ?? floorTier),
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved != true || !mounted) return;
    final response = await guarded(
      context,
      () => _v.saveQosSettings({
        'enabled': enabled,
        'profile': profile,
        'minPerFlowBytesPerSecond': floorTiers[floorTier],
      }),
    );
    if (response == null || !mounted) return;
    setState(() => _qos = response);
    toast(context, 'Transfer quality settings saved.');
  }

  Future<void> _editEmail() async {
    final f = await formDialog(
      context,
      'Outgoing Email',
      [
        FieldSpec(
          'enabled',
          'Enable Email',
          kind: 'bool',
          initial: '${_email['enabled'] == true}',
        ),
        FieldSpec('host', 'SMTP Host', initial: '${_email['host'] ?? ''}'),
        FieldSpec(
          'port',
          'SMTP Port',
          initial: '${_email['port'] ?? 587}',
          hint: 'STARTTLS is supported (usually port 587). Implicit TLS on port 465 is not supported.',
        ),
        FieldSpec(
          'ssl',
          'Use STARTTLS',
          kind: 'bool',
          initial: '${_email['enableSsl'] != false}',
        ),
        FieldSpec(
          'username',
          'SMTP Username',
          initial: '${_email['username'] ?? ''}',
        ),
        FieldSpec(
          'password',
          'SMTP Password',
          kind: 'secret',
          hint: _email['hasPassword'] == true
              ? 'Leave blank to keep the saved password.'
              : 'Stored encrypted.',
        ),
        FieldSpec(
          'fromEmail',
          'Sender Email',
          initial: '${_email['fromEmail'] ?? ''}',
        ),
        FieldSpec(
          'fromName',
          'Sender Name',
          initial: '${_email['fromName'] ?? 'Vaulton Alerts'}',
        ),
        FieldSpec(
          'timeout',
          'Timeout (Seconds)',
          initial: '${_email['timeoutSeconds'] ?? 30}',
        ),
        FieldSpec(
          'attempts',
          'Maximum Attempts',
          initial: '${_email['maxAttempts'] ?? 3}',
        ),
      ],
      ok: 'Save Email Settings',
      intro: 'Configure SMTP for welcome emails, password resets, and notifications.',
    );
    if (f == null || !mounted) return;
    final port = int.tryParse(f['port'] ?? '');
    final timeout = int.tryParse(f['timeout'] ?? '');
    final attempts = int.tryParse(f['attempts'] ?? '');
    if (port == null || timeout == null || attempts == null) {
      toast(context, 'Enter valid numeric SMTP settings.', error: true);
      return;
    }
    final saved = await guarded(
      context,
      () => _v.saveEmailSettings({
        'enabled': f['enabled'] == 'true',
        'host': f['host'],
        'port': port,
        'enableSsl': f['ssl'] == 'true',
        'username': f['username'],
        'password': f['password'],
        'fromEmail': f['fromEmail'],
        'fromName': f['fromName'],
        'timeoutSeconds': timeout,
        'maxAttempts': attempts,
      }),
    );
    if (saved == null || !mounted) return;
    setState(() => _email = saved);
    toast(context, 'Email settings saved.');
  }

  Future<void> _testEmail() async {
    final ok = await guarded(context, () async {
      await _v.testEmail();
      return true;
    });
    if (ok == true && mounted) toast(context, 'Test email sent.');
  }

  Future<void> _editRateLimits() async {
    final f = await formDialog(
      context,
      'API Rate Limits',
      [
        FieldSpec(
          'authRequests',
          'Authentication Requests',
          initial: '${_rateLimits['authRequests'] ?? 10}',
          kind: 'stepper',
          min: 1,
          max: 1000,
          step: 1,
        ),
        FieldSpec(
          'authWindow',
          'Authentication Window (Seconds)',
          initial: '${_rateLimits['authWindowSeconds'] ?? 60}',
          kind: 'stepper',
          min: 10,
          max: 3600,
          step: 10,
        ),
        FieldSpec(
          'messageRequests',
          'Message Requests',
          initial: '${_rateLimits['messageRequests'] ?? 30}',
          kind: 'stepper',
          min: 1,
          max: 500,
          step: 5,
        ),
        FieldSpec(
          'messageWindow',
          'Message Window (Seconds)',
          initial: '${_rateLimits['messageWindowSeconds'] ?? 60}',
          kind: 'stepper',
          min: 10,
          max: 3600,
          step: 10,
        ),
        FieldSpec(
          'apiRequests',
          'General API Requests Per Account',
          initial: '${_rateLimits['apiRequests'] ?? 1200}',
          kind: 'stepper',
          min: 10,
          max: 100000,
          step: 100,
        ),
        FieldSpec(
          'apiWindow',
          'General API Window (Seconds)',
          initial: '${_rateLimits['apiWindowSeconds'] ?? 60}',
          kind: 'stepper',
          min: 10,
          max: 3600,
          step: 10,
        ),
      ],
      ok: 'Save Rate Limits',
      intro: 'Authentication is limited per client IP, messages per signed-in user, and general API requests per account (or IP before sign-in). The general limit protects storage and file endpoints, but it limits request frequency rather than bytes transferred. Changes apply immediately.',
    );
    if (f == null || !mounted) return;
    final auth = int.tryParse(f['authRequests'] ?? '');
    final authWindow = int.tryParse(f['authWindow'] ?? '');
    final messages = int.tryParse(f['messageRequests'] ?? '');
    final messageWindow = int.tryParse(f['messageWindow'] ?? '');
    final api = int.tryParse(f['apiRequests'] ?? '');
    final apiWindow = int.tryParse(f['apiWindow'] ?? '');
    if (auth == null ||
        authWindow == null ||
        messages == null ||
        messageWindow == null ||
        api == null ||
        apiWindow == null) {
      toast(context, 'Enter valid rate-limit values.', error: true);
      return;
    }
    final saved = await guarded(
      context,
      () => _v.saveRateLimitSettings({
        'authRequests': auth,
        'authWindowSeconds': authWindow,
        'messageRequests': messages,
        'messageWindowSeconds': messageWindow,
        'apiRequests': api,
        'apiWindowSeconds': apiWindow,
      }),
    );
    if (saved == null || !mounted) return;
    setState(() => _rateLimits = saved);
    toast(context, 'Rate limits saved.');
  }

  Future<void> _editLimits() async {
    final fields = <(String, String, int, int, int, int, bool)>[
      ('maxSchedulesPerUser', 'Schedules Per User', 50, 0, 1000, 5, false),
      (
        'minScheduleIntervalMinutes',
        'Minimum Schedule Interval (Minutes)',
        5,
        1,
        1440,
        5,
        false,
      ),
      (
        'maxPendingJobsPerUser',
        'Unfinished Jobs Per User',
        200,
        0,
        10000,
        50,
        true,
      ),
      (
        'maxPendingJobs',
        'Unfinished Jobs Across Server',
        1000,
        0,
        100000,
        500,
        true,
      ),
      ('maxConcurrentJobs', 'Concurrent Server Jobs', 8, 0, 128, 1, true),
      (
        'maxConcurrentJobsPerUser',
        'Concurrent Jobs Per User',
        2,
        0,
        32,
        1,
        true,
      ),
      (
        'maxConcurrentTransfers',
        'Concurrent File Transfers Across Server',
        8,
        0,
        128,
        1,
        true,
      ),
      (
        'maxConcurrentTransfersPerUser',
        'Concurrent File Transfers Per User',
        2,
        0,
        32,
        1,
        true,
      ),
      (
        'maxTransferBytesPerSecond',
        'Bandwidth Per Transfer Path Across Server',
        0,
        0,
        1099511627776,
        1048576,
        true,
      ),
      (
        'maxTransferBytesPerSecondPerUser',
        'Bandwidth Per User, Per Transfer Path',
        0,
        0,
        1099511627776,
        1048576,
        true,
      ),
      ('maxMessageRecipients', 'Message Recipients', 25, 1, 1000, 5, false),
      (
        'maxBroadcastRecipients',
        'Broadcast Recipients',
        5000,
        1,
        100000,
        500,
        false,
      ),
      ('jobRetentionDays', 'Job Retention (Days)', 90, 0, 3650, 30, true),
      (
        'messageRetentionDays',
        'Message Retention (Days)',
        0,
        0,
        3650,
        30,
        true,
      ),
      ('logBufferCapacity', 'Log Event Buffer', 5000, 100, 100000, 1000, false),
      (
        'pointEventBufferCapacity',
        'Point Event Buffer',
        2000,
        100,
        100000,
        1000,
        false,
      ),
    ];
    const bandwidthKeys = {
      'maxTransferBytesPerSecond',
      'maxTransferBytesPerSecondPerUser',
    };
    final f = await formDialog(
      context,
      'Operational Limits',
      [
        for (final field in fields)
          FieldSpec(
            field.$1,
            field.$2,
            initial: '${_limits[field.$1] ?? field.$3}',
            kind: 'stepper',
            min: field.$4,
            max: field.$5,
            step: field.$6,
            allowUnlimited: field.$7,
            unit: bandwidthKeys.contains(field.$1) ? 'MiB/s' : null,
            divisor: bandwidthKeys.contains(field.$1) ? 1048576 : 1,
          ),
      ],
      ok: 'Save Limits',
      intro: 'Control queue limits, job concurrency, simultaneous file transfers, streaming and VFS copy/move bandwidth, retention, and in-memory event history. Bandwidth limits apply separately to API streams and Rust VFS copy/move. Rust VFS concurrency also has environment-configured safety ceilings. Use 0 for unlimited limits or to keep records indefinitely.',
    );
    if (f == null || !mounted) return;
    final values = <String, int>{};
    for (final field in fields) {
      final value = int.tryParse(f[field.$1] ?? '');
      if (value == null) {
        toast(context, 'Enter valid numbers for every limit.', error: true);
        return;
      }
      values[field.$1] = value;
    }
    final saved = await guarded(
      context,
      () => _v.saveOperationalLimits(values),
    );
    if (saved == null || !mounted) return;
    setState(() => _limits = saved);
    toast(context, 'Operational limits saved.');
  }

  Future<void> _editUserLimits() async {
    final users = <UserAccount>[];
    String? cursor;
    do {
      final page = await guarded(
        context,
        () => _v.users(cursor: cursor, limit: 200),
      );
      if (page == null) return;
      users.addAll(page.items);
      cursor = page.nextCursor;
    } while (cursor != null);
    if (!mounted) return;
    if (users.isEmpty) {
      return toast(context, 'There are no user accounts to configure.');
    }

    final selection = await formDialog(
      context,
      'Choose a User',
      [
        FieldSpec(
          'userName',
          'User',
          kind: 'choice',
          initial: users.first.userName,
          options: users.map((user) => user.userName).toList(),
        ),
      ],
      ok: 'Continue',
      intro: 'Choose the account whose job queue, job concurrency, file-transfer concurrency, and transfer bandwidth you want to override.',
    );
    if (selection == null || !mounted) return;
    final userName = selection['userName'] ?? '';
    final current = await guarded(
      context,
      () => _v.userResourceLimits(userName),
    );
    if (current == null || !mounted) return;
    final concurrencyOverride = current['concurrencyOverride'];
    final pendingOverride = current['pendingOverride'];
    final transferOverride = current['transferOverride'];
    final bandwidthOverride = current['bandwidthOverride'];
    final f = await formDialog(
      context,
      'Resource Limits · $userName',
      [
        FieldSpec(
          'concurrency',
          'Maximum Concurrent Jobs',
          initial: concurrencyOverride == null ? '-1' : '$concurrencyOverride',
          kind: 'stepper',
          min: 0,
          max: 1000,
          step: 1,
          allowInherit: true,
        ),
        FieldSpec(
          'pending',
          'Maximum Unfinished Jobs',
          initial: pendingOverride == null ? '-1' : '$pendingOverride',
          kind: 'stepper',
          min: 0,
          max: 100000,
          step: 50,
          allowInherit: true,
        ),
        FieldSpec(
          'transfers',
          'Maximum Concurrent File Transfers',
          initial: transferOverride == null ? '-1' : '$transferOverride',
          kind: 'stepper',
          min: 0,
          max: 1000,
          step: 1,
          allowInherit: true,
        ),
        FieldSpec(
          'bandwidth',
          'Maximum Transfer Bandwidth',
          initial: bandwidthOverride == null ? '-1' : '$bandwidthOverride',
          kind: 'stepper',
          min: 0,
          max: 1099511627776,
          step: 1048576,
          allowInherit: true,
          allowUnlimited: true,
          unit: 'MiB/s',
          divisor: 1048576,
        ),
      ],
      ok: 'Save Limits',
      intro:
          'Effective defaults: ${current['effectiveConcurrencyLimit']} concurrent jobs, ${current['effectivePendingLimit']} unfinished jobs, ${current['effectiveTransferLimit']} concurrent file transfers, and ${current['effectiveBandwidthLimit']} bytes/sec. Turn on “Use Server Default” to clear an override.',
    );
    if (f == null || !mounted) return;
    final concurrency = int.tryParse(f['concurrency'] ?? '');
    final pending = int.tryParse(f['pending'] ?? '');
    final transfers = int.tryParse(f['transfers'] ?? '');
    final bandwidth = int.tryParse(f['bandwidth'] ?? '');
    int? optional(int? value) => value == null || value < 0 ? null : value;
    await guarded(
      context,
      () => _v.saveUserResourceLimits(
        userName,
        optional(concurrency),
        optional(pending),
        optional(transfers),
        optional(bandwidth),
      ),
    );
    if (mounted) toast(context, 'Resource limits updated.');
  }

  Future<void> _viewResourceUsage() async {
    final rows = await guarded(context, _v.adminResourceUsage);
    if (rows == null || !mounted) return;
    final totalRunning = rows.fold<int>(
      0,
      (sum, row) => sum + (row['runningJobs'] as num? ?? 0).toInt(),
    );
    final totalQueued = rows.fold<int>(
      0,
      (sum, row) => sum + (row['queuedJobs'] as num? ?? 0).toInt(),
    );
    final totalTransfers = rows.fold<int>(
      0,
      (sum, row) => sum + (row['activeTransfers'] as num? ?? 0).toInt(),
    );
    String rate(dynamic value) {
      final bytes = (value as num? ?? 0).toInt();
      if (bytes == 0) return 'Unlimited';
      if (bytes >= 1048576) {
        return '${(bytes / 1048576).toStringAsFixed(1)} MiB/s';
      }
      if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(1)} KiB/s';
      return '$bytes B/s';
    }

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Resource Usage'),
        content: SizedBox(
          width: 520,
          child: rows.isEmpty
              ? const Text('No user accounts found.')
              : ListView(
                  shrinkWrap: true,
                  children: [
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Server Total'),
                      subtitle: Text(
                        '$totalRunning running · $totalQueued queued · $totalTransfers active transfers',
                      ),
                      trailing: Text(
                        '${(_limits['maxConcurrentJobs'] ?? 8) == 0 ? '∞' : (_limits['maxConcurrentJobs'] ?? 8)} concurrent\n${(_limits['maxPendingJobs'] ?? 1000) == 0 ? '∞' : (_limits['maxPendingJobs'] ?? 1000)} pending\n${(_limits['maxConcurrentTransfers'] ?? 8) == 0 ? '∞' : (_limits['maxConcurrentTransfers'] ?? 8)} transfers\n${rate(_limits['maxTransferBytesPerSecond'])} bandwidth',
                        textAlign: TextAlign.end,
                      ),
                    ),
                    const Divider(height: 12),
                    for (final row in rows)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text('${row['userName']}'),
                        subtitle: Text(
                          '${row['runningJobs']} running · ${row['queuedJobs']} queued · ${row['activeTransfers']} active transfers',
                        ),
                        trailing: Text(
                          '${row['maxConcurrentJobs'] == 0 ? '∞' : row['maxConcurrentJobs']} concurrent\n${row['maxPendingJobs'] == 0 ? '∞' : row['maxPendingJobs']} pending\n${row['maxConcurrentTransfers'] == 0 ? '∞' : row['maxConcurrentTransfers']} transfers\n${rate(row['maxTransferBytesPerSecond'])} bandwidth',
                        ),
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _editNotifications() async {
    final f = await formDialog(
      context,
      'Notifications',
      [
        FieldSpec(
          'url',
          'Webhook URL',
          initial: '${_notifications['webhookUrl'] ?? ''}',
          hint: 'HTTP or HTTPS endpoint. Leave blank to disable webhooks.',
        ),
        FieldSpec(
          'secret',
          'Webhook Signing Secret',
          kind: 'secret',
          hint: _notifications['hasWebhookSecret'] == true
              ? 'Leave blank to keep the saved secret.'
              : 'Optional. Requests are signed with HMAC-SHA256.',
        ),
        FieldSpec(
          'ntfyUrl',
          'Ntfy Topic URL',
          initial: '${_notifications['ntfyUrl'] ?? ''}',
          hint: 'Optional ntfy topic URL, for example https://ntfy.sh/vaulton-alerts.',
        ),
        FieldSpec(
          'ntfyToken',
          'Ntfy Token',
          kind: 'secret',
          hint: _notifications['hasNtfyToken'] == true
              ? 'Leave blank to keep the saved token.'
              : 'Optional bearer/access token for ntfy.',
        ),
        FieldSpec(
          'jobs',
          'Notify on Job Failures',
          kind: 'bool',
          initial: '${_notifications['notifyJobFailures'] != false}',
        ),
        FieldSpec(
          'backups',
          'Notify on Self-Backup Failures',
          kind: 'bool',
          initial: '${_notifications['notifySelfBackupFailures'] != false}',
        ),
        FieldSpec(
          'timeout',
          'Request Timeout (Seconds)',
          initial: '${_notifications['timeoutSeconds'] ?? 10}',
        ),
        FieldSpec(
          'attempts',
          'Maximum Attempts',
          initial: '${_notifications['maxAttempts'] ?? 3}',
        ),
      ],
      ok: 'Save Notifications',
      intro: 'Vaulton can send JSON webhooks and/or ntfy notifications for configured failure events. Secrets are encrypted at rest.',
    );
    if (f == null || !mounted) return;
    final timeout = int.tryParse(f['timeout'] ?? '');
    final attempts = int.tryParse(f['attempts'] ?? '');
    if (timeout == null || attempts == null) {
      toast(context, 'Enter valid timeout and retry values.', error: true);
      return;
    }
    final saved = await guarded(
      context,
      () => _v.saveNotificationSettings({
        'webhookUrl': f['url'],
        'webhookSecret': f['secret'],
        'ntfyUrl': f['ntfyUrl'],
        'ntfyToken': f['ntfyToken'],
        'notifyJobFailures': f['jobs'] == 'true',
        'notifySelfBackupFailures': f['backups'] == 'true',
        'timeoutSeconds': timeout,
        'maxAttempts': attempts,
      }),
    );
    if (saved == null || !mounted) return;
    setState(() => _notifications = saved);
    toast(context, 'Notification settings saved.');
  }

  Future<void> _editStartupSettings() async {
    final paths = (_startup['monitorPaths'] as List? ?? const []).join(', ');
    final f = await formDialog(
      context,
      'Advanced Server Settings',
      [
        FieldSpec(
          'receive',
          'gRPC Receive Limit (Bytes)',
          initial: '${_startup['maxReceiveMessageSizeBytes'] ?? 33554432}',
        ),
        FieldSpec(
          'send',
          'gRPC Send Limit (Bytes)',
          initial: '${_startup['maxSendMessageSizeBytes'] ?? 33554432}',
        ),
        FieldSpec(
          'chunk',
          'Upload Chunk Size (Bytes)',
          initial: '${_startup['chunkSizeBytes'] ?? 1048576}',
        ),
        FieldSpec(
          'poll',
          'Backend Poll Interval (Milliseconds)',
          initial: '${_startup['pollIntervalMs'] ?? 1000}',
        ),
        FieldSpec(
          'sync',
          'VFS Sync Interval (Milliseconds)',
          initial: '${_startup['vfsSyncIntervalMs'] ?? 30000}',
        ),
        FieldSpec(
          'timeout',
          'gRPC Call Timeout (Seconds)',
          initial: '${_startup['callTimeoutSeconds'] ?? 30}',
        ),
        FieldSpec(
          'paths',
          'Storage Monitor Paths (comma separated)',
          initial: paths,
        ),
        FieldSpec(
          'freePercent',
          'Minimum Free Space (Percent)',
          initial: '${_startup['minimumFreePercent'] ?? 5}',
        ),
        FieldSpec(
          'freeBytes',
          'Minimum Free Space (Bytes)',
          initial: '${_startup['minimumFreeBytes'] ?? 1073741824}',
        ),
        FieldSpec(
          'alertInterval',
          'Storage Alert Interval (Minutes)',
          initial: '${_startup['alertIntervalMinutes'] ?? 15}',
        ),
        FieldSpec(
          'backupEnabled',
          'Enable Automatic Self-Backups',
          kind: 'bool',
          initial: '${_startup['selfBackupEnabled'] != false}',
        ),
        FieldSpec(
          'backupInterval',
          'Self-Backup Interval (Hours)',
          initial: '${_startup['selfBackupIntervalHours'] ?? 24}',
        ),
        FieldSpec(
          'backupRetain',
          'Self-Backup Copies to Keep',
          initial: '${_startup['selfBackupRetain'] ?? 7}',
        ),
        FieldSpec(
          'backupDirectory',
          'Self-Backup Directory',
          initial: '${_startup['selfBackupDirectory'] ?? 'App_Data/backups'}',
        ),
        FieldSpec(
          'backupDelay',
          'Self-Backup Startup Delay (Seconds)',
          initial: '${_startup['selfBackupStartupDelaySeconds'] ?? 60}',
        ),
        FieldSpec(
          'auditEnabled',
          'Enable Audit Logging',
          kind: 'bool',
          initial: '${_startup['auditEnabled'] != false}',
        ),
        FieldSpec(
          'auditRetention',
          'Audit Retention (Days, 0 = Forever)',
          initial: '${_startup['auditRetentionDays'] ?? 180}',
        ),
        FieldSpec(
          'auditReads',
          'Include Successful Read Requests',
          kind: 'bool',
          initial: '${_startup['auditIncludeReads'] == true}',
        ),
        FieldSpec(
          'metricsEnabled',
          'Enable Metrics Endpoint',
          kind: 'bool',
          initial: '${_startup['metricsEnabled'] == true}',
        ),
        FieldSpec(
          'metricsPaths',
          'Include Route Labels in Metrics',
          kind: 'bool',
          initial: '${_startup['metricsIncludePaths'] == true}',
        ),
        FieldSpec(
          'logLevel',
          'Minimum Log Level',
          kind: 'choice',
          initial: '${_startup['logLevel'] ?? 'Information'}',
          options: const [
            'Verbose',
            'Debug',
            'Information',
            'Warning',
            'Error',
            'Fatal',
          ],
        ),
        FieldSpec(
          'corsOrigins',
          'Allowed Browser Origins (comma separated)',
          initial: ((_startup['corsOrigins'] as List?) ?? const []).join(', '),
        ),
        FieldSpec(
          'forwardedHeaders',
          'Trust Reverse Proxy Headers',
          kind: 'bool',
          initial: '${_startup['useForwardedHeaders'] == true}',
        ),
        FieldSpec(
          'knownProxies',
          'Trusted Proxy IP Addresses (comma separated)',
          initial: ((_startup['knownProxies'] as List?) ?? const []).join(', '),
        ),
        FieldSpec(
          'exposeOpenApi',
          'Expose OpenAPI Documentation',
          kind: 'bool',
          initial: '${_startup['exposeOpenApi'] == true}',
        ),
        FieldSpec(
          'smbEnabled',
          'Enable SMB File Sharing',
          kind: 'bool',
          initial: '${_startup['smbEnabled'] != false}',
        ),
        FieldSpec(
          'smbBindAddress',
          'SMB Bind Address',
          initial: '${_startup['smbBindAddress'] ?? '0.0.0.0'}',
        ),
        FieldSpec(
          'accessTokenMinutes',
          'Access Token Lifetime (Minutes)',
          initial: '${_startup['accessTokenMinutes'] ?? 30}',
        ),
        FieldSpec(
          'refreshTokenDays',
          'Refresh Token Lifetime (Days)',
          initial: '${_startup['refreshTokenDays'] ?? 14}',
        ),
      ],
      ok: 'Save Server Settings',
      intro: 'These settings control backend performance, storage alerts, self-backups, audit, metrics, logging, browser access, reverse proxies, SMB, and token lifetimes. Changes require an API restart. Deployment environment variables override saved values. The metrics and OpenAPI endpoints can expose operational details; use them only on trusted networks. A wildcard CORS origin allows every website. Only trust proxy IPs you control.',
    );
    if (f == null || !mounted) return;
    int? number(String key) => int.tryParse(f[key] ?? '');
    final receive = number('receive'),
        send = number('send'),
        chunk = number('chunk');
    final poll = number('poll'),
        sync = number('sync'),
        timeout = number('timeout');
    final freeBytes = number('freeBytes'), alert = number('alertInterval');
    final backupInterval = number('backupInterval'),
        backupRetain = number('backupRetain');
    final backupDelay = number('backupDelay'),
        auditRetention = number('auditRetention');
    final accessTokenMinutes = number('accessTokenMinutes'),
        refreshTokenDays = number('refreshTokenDays');
    final freePercent = double.tryParse(f['freePercent'] ?? '');
    if ([
          receive,
          send,
          chunk,
          poll,
          sync,
          timeout,
          freeBytes,
          alert,
          backupInterval,
          backupRetain,
          backupDelay,
          auditRetention,
          accessTokenMinutes,
          refreshTokenDays,
        ].any((v) => v == null) ||
        freePercent == null) {
      toast(
        context,
        'Enter valid numeric values for all server settings.',
        error: true,
      );
      return;
    }
    final saved = await guarded(
      context,
      () => _v.saveStartupSettings({
        'maxReceiveMessageSizeBytes': receive!,
        'maxSendMessageSizeBytes': send!,
        'chunkSizeBytes': chunk!,
        'pollIntervalMs': poll!,
        'vfsSyncIntervalMs': sync!,
        'callTimeoutSeconds': timeout!,
        'monitorPaths': (f['paths'] ?? '')
            .split(',')
            .map((x) => x.trim())
            .where((x) => x.isNotEmpty)
            .toList(),
        'minimumFreePercent': freePercent,
        'minimumFreeBytes': freeBytes!,
        'alertIntervalMinutes': alert!,
        'selfBackupEnabled': f['backupEnabled'] == 'true',
        'selfBackupIntervalHours': backupInterval!,
        'selfBackupRetain': backupRetain!,
        'selfBackupDirectory': f['backupDirectory'],
        'selfBackupStartupDelaySeconds': backupDelay!,
        'auditEnabled': f['auditEnabled'] == 'true',
        'auditRetentionDays': auditRetention!,
        'auditIncludeReads': f['auditReads'] == 'true',
        'metricsEnabled': f['metricsEnabled'] == 'true',
        'metricsIncludePaths': f['metricsPaths'] == 'true',
        'logLevel': f['logLevel'],
        'corsOrigins': (f['corsOrigins'] ?? '')
            .split(',')
            .map((x) => x.trim())
            .where((x) => x.isNotEmpty)
            .toList(),
        'useForwardedHeaders': f['forwardedHeaders'] == 'true',
        'knownProxies': (f['knownProxies'] ?? '')
            .split(',')
            .map((x) => x.trim())
            .where((x) => x.isNotEmpty)
            .toList(),
        'exposeOpenApi': f['exposeOpenApi'] == 'true',
        'smbEnabled': f['smbEnabled'] == 'true',
        'smbBindAddress': f['smbBindAddress'],
        'accessTokenMinutes': accessTokenMinutes!,
        'refreshTokenDays': refreshTokenDays!,
      }),
    );
    if (saved == null || !mounted) return;
    setState(() => _startup = saved);
    toast(context, 'Server settings saved. Restart the API to apply them.');
  }

  Future<void> _editWake() async {
    final f = await formDialog(
      context,
      'Wake-on-LAN',
      [
        FieldSpec(
          'enabled',
          'Enable Wake-on-LAN',
          kind: 'bool',
          initial: '$_enabled',
        ),
        FieldSpec('url', 'Cloudflare Worker URL', initial: _brokerUrl),
        FieldSpec(
          'admin',
          'Worker admin token',
          kind: 'secret',
          hint: 'Leave blank to keep the current token. Tokens are encrypted.',
        ),
        FieldSpec(
          'wake',
          'Worker wake token',
          kind: 'secret',
          hint: 'Leave blank to keep the current token. Tokens are encrypted.',
        ),
        FieldSpec(
          'minutes',
          'Wake Before Job (Minutes)',
          initial: '$_wakeBeforeMinutes',
        ),
      ],
      ok: 'Save Settings',
      intro: 'Configure the Cloudflare Worker connection and how early Vaulton should wake the server before scheduled jobs.',
    );

    if (f == null || !mounted) return;
    final minutes = int.tryParse(f['minutes'] ?? '');
    if (minutes == null || minutes < 0 || minutes > 1440) {
      toast(
        context,
        'Wake-before time must be between 0 and 1440 minutes.',
        error: true,
      );
      return;
    }

    final result = await guarded(
      context,
      () => _v.saveWolSettings({
        'enabled': f['enabled'] == 'true',
        'brokerUrl': f['url'],
        'adminToken': f['admin'],
        'wakeToken': f['wake'],
        'wakeBeforeMinutes': minutes,
      }),
    );
    if (result == null || !mounted) return;
    await _load();
    if (mounted) toast(context, 'Wake-on-LAN settings saved.');
  }

  Future<void> _editPower() async {
    final key = TextEditingController();
    final idle = TextEditingController(text: '$_powerIdleMinutes');
    final protection = TextEditingController(
      text: '$_powerScheduleProtectionMinutes',
    );
    String action = _powerAction;
    bool powerEnabled = _powerEnabled;

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Automatic Power Management'),
          content: SizedBox(
            width: 440,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight:
                    (MediaQuery.sizeOf(context).height -
                            MediaQuery.viewInsetsOf(context).bottom -
                            180)
                        .clamp(140.0, 560.0)
                        .toDouble(),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Text(
                        'Vaulton powers down the host only when it is idle and no scheduled job is about to start. The host agent performs the action.',
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Power Action',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Enable Automatic Power Management'),
                      value: powerEnabled,
                      onChanged: (v) => setDialogState(() => powerEnabled = v),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: action,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Action'),
                      items: const [
                        DropdownMenuItem(value: 'Sleep', child: Text('Sleep')),
                        DropdownMenuItem(
                          value: 'Hibernate',
                          child: Text('Hibernate'),
                        ),
                        DropdownMenuItem(
                          value: 'Shutdown',
                          child: Text('Shutdown'),
                        ),
                      ],
                      onChanged: (v) =>
                          setDialogState(() => action = v ?? 'Sleep'),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Idle & Schedule Protection',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: idle,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Idle Time',
                        suffixText: 'minutes',
                        helperText: 'No active or pending jobs for this long.',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: protection,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Schedule Protection',
                        suffixText: 'minutes',
                        helperText: 'A scheduled job inside this window prevents power down.',
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Host Agent Security',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    LayoutBuilder(
                      builder: (context, c) {
                        final narrow = c.maxWidth < 360;
                        final keyField = Expanded(
                          child: TextField(
                            controller: key,
                            obscureText: true,
                            decoration: InputDecoration(
                              labelText: 'Host Agent Key',
                              helperText: _hasPowerAgentKey
                                  ? 'Leave blank to keep the existing key.'
                                  : 'Use at least 32 random characters.',
                            ),
                          ),
                        );
                        final generateButton = Padding(
                          padding: EdgeInsets.only(top: narrow ? 0 : 8),
                          child: OutlinedButton(
                            onPressed: () {
                              final bytes = List<int>.generate(
                                32,
                                (_) => Random.secure().nextInt(256),
                              );
                              key.text = base64UrlEncode(bytes);
                            },
                            child: const Text('Generate'),
                          ),
                        );
                        if (narrow) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TextField(
                                controller: key,
                                obscureText: true,
                                decoration: InputDecoration(
                                  labelText: 'Host Agent Key',
                                  helperText: _hasPowerAgentKey
                                      ? 'Leave blank to keep the existing key.'
                                      : 'Use at least 32 random characters.',
                                ),
                              ),
                              const SizedBox(height: 8),
                              SizedBox(
                                width: double.infinity,
                                child: generateButton,
                              ),
                            ],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            keyField,
                            const SizedBox(width: 8),
                            generateButton,
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'The host agent runs outside Docker and performs the actual power action. Keep the agent key secret.',
                    ),
                  ],
                ),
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
                final i = int.tryParse(idle.text);
                final p = int.tryParse(protection.text);
                if (i == null ||
                    i < 5 ||
                    i > 10080 ||
                    p == null ||
                    p < 0 ||
                    p > 10080) {
                  toast(
                    context,
                    'Idle time must be 5–10080 minutes. Schedule protection must be 0–10080.',
                    error: true,
                  );
                  return;
                }
                if (powerEnabled &&
                    !_hasPowerAgentKey &&
                    key.text.trim().length < 32) {
                  toast(
                    context,
                    'Enter a host agent key with at least 32 characters.',
                    error: true,
                  );
                  return;
                }
                Navigator.pop(dialogContext, {
                  'enabled': powerEnabled,
                  'action': action,
                  'idleMinutes': i,
                  'scheduleProtectionMinutes': p,
                  'agentKey': key.text.trim(),
                });
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    key.dispose();
    idle.dispose();
    protection.dispose();

    if (result == null || !mounted) return;
    final saved = await guarded(context, () => _v.savePowerSettings(result));
    if (saved == null || !mounted) return;
    await _load();
    if (mounted) toast(context, 'Automatic power settings saved.');
  }

  String _lastPowerActionLabel() {
    final action = toStr(_powerAgentStatus?['lastAction']);
    if (action == null || action.isEmpty) return 'No power action recorded';
    final rawTimestamp = toStr(_powerAgentStatus?['lastActionAt']);
    final timestamp = rawTimestamp == null
        ? null
        : DateTime.tryParse(rawTimestamp)?.toLocal();
    return '${pretty(action)} · ${fmtDate(timestamp)}';
  }

  Future<void> _refreshPowerStatus() async {
    final status = await guarded(context, _v.powerAgentStatus);
    if (!mounted) return;
    setState(() => _powerAgentStatus = status);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  Widget build(BuildContext context) {
    final loadError = _loadError;
    if (loadError != null) {
      return Center(child: ErrorView(loadError, onRetry: _retry));
    }
    if (!_loaded) return const Center(child: CircularProgressIndicator());
    final cs = Theme.of(context).colorScheme;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 24),
        children: [
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: Icon(
                    _enabled ? Icons.wifi_tethering : Icons.wifi_tethering_off,
                    color: _enabled ? cs.primary : null,
                  ),
                  title: const Text('Wake-on-LAN'),
                  subtitle: Text(
                    _enabled
                        ? 'Enabled · ${_brokerUrl.isEmpty ? 'Worker URL not set' : _brokerUrl}'
                        : 'Disabled',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.tonalIcon(
                      onPressed: _editWake,
                      icon: const Icon(Icons.settings_outlined),
                      label: const Text('Configure'),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: Icon(
                    _powerEnabled
                        ? Icons.power_settings_new
                        : Icons.power_off_outlined,
                    color: _powerEnabled ? cs.primary : null,
                  ),
                  title: const Text('Power Management'),
                  subtitle: Text(
                    _powerEnabled
                        ? '$_powerAction after $_powerIdleMinutes minutes idle'
                        : 'Disabled',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: _editPower,
                          icon: const Icon(Icons.settings_outlined),
                          label: const Text('Configure'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: Icon(
                    _email['enabled'] == true
                        ? Icons.mark_email_read_outlined
                        : Icons.mail_outline,
                  ),
                  title: const Text('Outgoing Email'),
                  subtitle: Text(
                    _email['enabled'] == true
                        ? '${_email['host'] ?? 'SMTP configured'} · ${_email['fromEmail'] ?? ''}'
                        : 'Disabled',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _email['enabled'] == true
                              ? _testEmail
                              : null,
                          icon: const Icon(Icons.send_outlined),
                          label: const Text('Send Test'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: _editEmail,
                          icon: const Icon(Icons.settings_outlined),
                          label: const Text('Configure'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.cloud_outlined),
                  title: const Text('Cloud Connections'),
                  subtitle: Text(
                    toBool(_cloudRegistration['allowUserRegistration'])
                        ? 'Users may connect ${(_cloudRegistration['allowedProviders'] as List?)?.join(', ').replaceAll('gdrive', 'Google Drive').replaceAll('onedrive', 'OneDrive').replaceAll('dropbox', 'Dropbox') ?? 'approved providers'}.'
                        : 'Users cannot add new cloud connections.',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.tonalIcon(
                      onPressed: _editCloudRegistration,
                      icon: const Icon(Icons.tune),
                      label: const Text('Configure'),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.lock_outline),
                  title: const Text('Personal Local Storage'),
                  subtitle: Text(
                    toBool(_personalLocalStorage['enabled'])
                        ? 'Users can create private local locations · up to ${_personalLocalStorage['maxLocationsPerUser'] ?? 3} per user'
                        : 'Users cannot create personal local locations.',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.tonalIcon(
                      onPressed: _editPersonalLocalStorage,
                      icon: const Icon(Icons.tune),
                      label: const Text('Configure'),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Card(
            child: Column(
              children: [
                const ListTile(
                  leading: Icon(Icons.network_check_outlined),
                  title: Text('Transfer Quality'),
                  subtitle: Text(
                    'Shares the global transfer budget between active uploads and downloads.',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.tonalIcon(
                      onPressed: _editQos,
                      icon: const Icon(Icons.tune),
                      label: const Text('Configure'),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.speed_outlined),
                  title: const Text('API Rate Limits'),
                  subtitle: Text(
                    'Auth: ${_rateLimits['authRequests'] ?? 10} / ${_rateLimits['authWindowSeconds'] ?? 60}s · Messages: ${_rateLimits['messageRequests'] ?? 30} / ${_rateLimits['messageWindowSeconds'] ?? 60}s',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.tonalIcon(
                      onPressed: _editRateLimits,
                      icon: const Icon(Icons.tune),
                      label: const Text('Configure'),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.tune_outlined),
                  title: const Text('Operational Limits'),
                  subtitle: Text(
                    '${_limits['maxSchedulesPerUser'] ?? 50} schedules/user · ${_limits['maxPendingJobsPerUser'] ?? 200} pending jobs/user · Job retention: ${_limits['jobRetentionDays'] ?? 90} days',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.tonalIcon(
                      onPressed: _editLimits,
                      icon: const Icon(Icons.settings_outlined),
                      label: const Text('Configure'),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.speed_outlined),
                  title: const Text('Resource Governance'),
                  subtitle: Text(
                    '${_limits['maxPendingJobs'] ?? 1000} unfinished jobs · ${_limits['maxPendingJobsPerUser'] ?? 200} per user · ${_limits['maxConcurrentJobs'] ?? 8} active globally · ${_limits['maxConcurrentJobsPerUser'] ?? 2} per user',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _viewResourceUsage,
                          icon: const Icon(Icons.analytics_outlined),
                          label: const Text('View Usage'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: _editUserLimits,
                          icon: const Icon(Icons.tune),
                          label: const Text('User Overrides'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.notifications_active_outlined),
                  title: const Text('Notifications'),
                  subtitle: Text(() {
                    final webhook = (_notifications['webhookUrl'] ?? '')
                        .toString()
                        .trim();
                    final ntfy = (_notifications['ntfyUrl'] ?? '')
                        .toString()
                        .trim();
                    if (webhook.isEmpty && ntfy.isEmpty) return 'Disabled';
                    if (webhook.isNotEmpty && ntfy.isNotEmpty)
                      return 'Webhook + ntfy configured';
                    return webhook.isNotEmpty ? webhook : ntfy;
                  }()),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.tonalIcon(
                      onPressed: _editNotifications,
                      icon: const Icon(Icons.settings_outlined),
                      label: const Text('Configure'),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: Icon(
                    _encryption['enabled'] == true
                        ? Icons.lock_outlined
                        : Icons.lock_open_outlined,
                    color: _encryption['enabled'] == true ? cs.primary : null,
                  ),
                  title: const Text('Folder Protection'),
                  subtitle: Text(
                    _encryption['enabled'] == true
                        ? 'On · New folders can be protected with a password.'
                        : 'Off · New folders will not be password-protected.',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.tonalIcon(
                      onPressed: _editEncryption,
                      icon: const Icon(Icons.settings_outlined),
                      label: const Text('Configure'),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Card(
            child: Column(
              children: [
                const ListTile(
                  leading: Icon(Icons.tune_outlined),
                  title: Text('Advanced Server Settings'),
                  subtitle: Text(
                    'gRPC, storage alerts, self-backups, audit, metrics, logging, security, SMB, and token lifetimes. Requires an API restart.',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.tonalIcon(
                      onPressed: _editStartupSettings,
                      icon: const Icon(Icons.settings_outlined),
                      label: const Text('Configure'),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Section(
            'Wake-on-LAN',
            children: [
              ListTile(
                leading: const Icon(Icons.schedule),
                title: const Text('Automatic Wake'),
                subtitle: Text(
                  _enabled
                      ? (_wakeBeforeMinutes == 0
                            ? 'Wakes when a scheduled job needs it.'
                            : 'Wakes $_wakeBeforeMinutes minutes before a scheduled job.')
                      : 'Enable Wake-on-LAN to wake the server for jobs.',
                ),
              ),
              ListTile(
                leading: Icon(
                  _hasAdminToken
                      ? Icons.check_circle_outline
                      : Icons.warning_amber_outlined,
                ),
                title: const Text('Broker Admin Token'),
                subtitle: Text(
                  _hasAdminToken ? 'Configured' : 'Not configured',
                ),
              ),
              ListTile(
                leading: Icon(
                  _hasWakeToken
                      ? Icons.check_circle_outline
                      : Icons.warning_amber_outlined,
                ),
                title: const Text('Broker Wake Token'),
                subtitle: Text(_hasWakeToken ? 'Configured' : 'Not configured'),
              ),
            ],
          ),
          if (_powerEnabled)
            Card(
              child: ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('Scheduled Jobs'),
                subtitle: Text(
                  _enabled ? 'Wake-on-LAN is set up for scheduled jobs.' : 'Set up Wake-on-LAN so the server can wake for scheduled jobs.',
                ),
              ),
            ),
          Section(
            'Automatic Power Management',
            children: [
              ListTile(
                leading: const Icon(Icons.schedule),
                title: const Text('Schedule Protection'),
                subtitle: Text(
                  _powerEnabled
                      ? 'Blocks power down when a job is due within $_powerScheduleProtectionMinutes minutes.'
                      : 'Enable to power down an idle server.',
                ),
              ),
              ListTile(
                leading: Icon(
                  _hasPowerAgentKey
                      ? Icons.check_circle_outline
                      : Icons.warning_amber_outlined,
                ),
                title: const Text('Host Agent Key'),
                subtitle: Text(
                  _hasPowerAgentKey ? 'Configured' : 'Not configured',
                ),
              ),
              ListTile(
                leading: Icon(
                  _powerAgentStatus != null
                      ? Icons.check_circle_outline
                      : Icons.warning_amber_outlined,
                  color: _powerAgentStatus != null ? cs.primary : cs.error,
                ),
                title: const Text('Host Agent'),
                subtitle: Text(
                  _powerAgentStatus != null
                      ? 'Reachable · ${toStr(_powerAgentStatus?['platform']) ?? 'Unknown'} · Version ${toStr(_powerAgentStatus?['version']) ?? 'Unknown'}'
                      : 'Not responding · Check the agent service, URL, firewall, and shared key',
                ),
                trailing: IconButton(
                  tooltip: 'Refresh Agent Status',
                  onPressed: _refreshPowerStatus,
                  icon: const Icon(Icons.refresh),
                ),
              ),
              if (_powerAgentStatus != null) ...[
                ListTile(
                  leading: const Icon(Icons.history),
                  title: const Text('Last Power Action'),
                  subtitle: Text(_lastPowerActionLabel()),
                ),
                if ((toStr(_powerAgentStatus?['lastError']) ?? '').isNotEmpty)
                  ListTile(
                    leading: Icon(Icons.error_outline, color: cs.error),
                    title: const Text('Last Agent Error'),
                    subtitle: Text(
                      toStr(_powerAgentStatus?['lastError'])!,
                      style: TextStyle(color: cs.error),
                    ),
                    isThreeLine: true,
                  ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Full-screen server settings destination, reached from Settings.
