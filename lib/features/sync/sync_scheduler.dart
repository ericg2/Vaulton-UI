import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../platform/desktop_window.dart';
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
  Timer? _timer;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    if (isDesktop) {
      _timer = Timer.periodic(const Duration(seconds: 30), (_) => _runDue());
      Future<void>.delayed(const Duration(seconds: 3), _runDue);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _runDue() async {
    if (_running || !mounted) return;
    final auth = ref.read(authProvider);
    if (auth.status != AuthStatus.signedIn) return;
    _running = true;
    try {
      final prefs = ref.read(prefsProvider);
      final api = ref.read(apiClientProvider);
      final profiles = SyncProfile.loadAll(prefs);
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final p in profiles) {
        if (!p.enabled) continue;
        if (p.nextRun > 0 && now < p.nextRun) continue;
        try {
          await runScheduledSync(api, prefs, p);
        } catch (_) {}
      }
    } finally {
      _running = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
