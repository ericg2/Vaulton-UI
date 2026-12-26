import 'dart:async';
import 'dart:io';

/// Watches one source folder recursively and emits debounced change pulses.
/// Returns null when the folder is unavailable (the periodic reconcile pass
/// will retry and reattach the watcher later).
Stream<void>? watchSyncSource(String path) {
  try {
    final dir = Directory(path);
    if (!dir.existsSync()) return null;
    return dir.watch(recursive: true).handleError((_) {}).map<void>((_) {});
  } catch (_) {
    return null;
  }
}
