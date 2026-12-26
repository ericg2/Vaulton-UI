import 'dart:async';
import 'dart:io';

import 'sync_watcher.dart';

/// Testable lifecycle for a background sync agent: periodic reconcile plus a
/// debounced source watcher. The desktop app host drives it while the window
/// is minimized or the Sync page is closed; mobile keeps WorkManager.
class SyncAgent {
  SyncAgent({
    required this.reconcile,
    Duration interval = const Duration(seconds: 30),
    Duration watchDebounce = const Duration(seconds: 4),
  }) : _interval = interval,
       _watchDebounce = watchDebounce;

  final Future<void> Function() reconcile;
  final Duration _interval;
  final Duration _watchDebounce;
  Timer? _timer;
  Timer? _debounce;
  final Map<String, StreamSubscription<void>> _watchers = {};
  bool _running = false;
  bool _started = false;

  bool get isStarted => _started;
  bool get isReconciling => _running;
  int get watchedPaths => _watchers.length;

  void start() {
    if (_started) return;
    _started = true;
    _timer = Timer.periodic(_interval, (_) => trigger());
  }

  Future<void> stop() async {
    _started = false;
    _timer?.cancel();
    _timer = null;
    _debounce?.cancel();
    _debounce = null;
    for (final sub in _watchers.values) {
      await sub.cancel();
    }
    _watchers.clear();
  }

  /// Triggers a reconcile now unless one is already running.
  Future<void> trigger() async {
    if (_running) return;
    _running = true;
    try {
      await reconcile();
    } finally {
      _running = false;
    }
  }

  /// Attaches watchers for available path sources and removes stale ones.
  void syncWatches(Iterable<String> paths) {
    final desired = {
      for (final p in paths)
        if (p.isNotEmpty && Directory(p).existsSync()) p,
    };
    for (final existing in _watchers.keys.toList()) {
      if (!desired.contains(existing)) {
        _watchers.remove(existing)?.cancel();
      }
    }
    for (final path in desired) {
      if (_watchers.containsKey(path)) continue;
      final stream = watchSyncSource(path);
      if (stream == null) continue;
      _watchers[path] = stream.listen((_) {
        _debounce?.cancel();
        _debounce = Timer(_watchDebounce, trigger);
      });
    }
  }
}
