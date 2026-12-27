import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../platform/desktop_window.dart';
import 'sync_agent.dart';
import 'sync_models.dart';
import 'sync_service.dart';

/// App-level scheduler that runs due desktop syncs even when the Sync page is
/// closed. The page only renders persisted status; it no longer owns a timer.
/// Mobile uses WorkManager via `configureSyncSchedules` instead.
class SyncSchedulerHost extends ConsumerStatefulWidget {
  const SyncSchedulerHost({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<SyncSchedulerHost> createState() => _SyncSchedulerHostState();
}

class _SyncSchedulerHostState extends ConsumerState<SyncSchedulerHost> {
  SyncAgent? _agent;
  Timer? _startup;

  @override
  void initState() {
    super.initState();
    if (isDesktop) {
      _agent = SyncAgent(reconcile: _runDue)..start();
      _startup = Timer(const Duration(seconds: 3), _runDue);
    }
  }

  @override
  void dispose() {
    _startup?.cancel();
    _agent?.stop();
    super.dispose();
  }

  Future<void> _runDue() async {
    if (!mounted) return;
    final auth = ref.read(authProvider);
    if (auth.status != AuthStatus.signedIn) return;
    try {
      final prefs = ref.read(prefsProvider);
      final api = ref.read(apiClientProvider);
      final profiles = SyncProfile.loadAll(prefs);
      // Watcher reattachment is cheap and keeps folder changes responsive
      // without scanning the remote on every periodic tick.
      _agent?.syncWatches(
        profiles
            .where((p) => p.enabled && p.sourceKind == 'path')
            .map((p) => p.sourceLocation),
      );
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final p in profiles) {
        if (!p.enabled) continue;
        if (p.nextRun > 0 && now < p.nextRun) continue;
        try {
          await runScheduledSync(api, prefs, p);
        } catch (_) {}
      }
    } finally {}
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
