import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vaulton/features/sync/sync_agent.dart';

void main() {
  test(
    'agent lifecycle runs reconcile once per trigger and coalesces overlap',
    () async {
      final gate = Completer<void>();
      var calls = 0;
      final agent = SyncAgent(
        reconcile: () async {
          calls++;
          await gate.future;
        },
      );
      final first = agent.trigger();
      final second = agent.trigger();
      expect(agent.isReconciling, isTrue);
      gate.complete();
      await Future.wait([first, second]);
      expect(calls, 1);
      expect(agent.isReconciling, isFalse);

      var periodic = 0;
      final ticking = SyncAgent(
        reconcile: () async => periodic++,
        interval: const Duration(milliseconds: 10),
      )..start();
      await Future<void>.delayed(const Duration(milliseconds: 35));
      await ticking.stop();
      expect(ticking.isStarted, isFalse);
      expect(periodic, greaterThan(0));
    },
  );

  test('watcher debounces directory changes and stops cleanly', () async {
    final dir = await Directory.systemTemp.createTemp('vaulton-watch-');
    addTearDown(() => dir.delete(recursive: true));
    var changes = 0;
    final agent = SyncAgent(
      reconcile: () async => changes++,
      watchDebounce: const Duration(milliseconds: 20),
    );
    agent.syncWatches([dir.path]);
    expect(agent.watchedPaths, 1);
    await File('${dir.path}/a.txt').writeAsString('one');
    await File('${dir.path}/b.txt').writeAsString('two');
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(changes, 1);
    await agent.stop();
    expect(agent.watchedPaths, 0);
  });
}
