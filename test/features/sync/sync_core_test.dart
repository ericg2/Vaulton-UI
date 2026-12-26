import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vaulton/features/sync/sync_core.dart';
import 'package:vaulton/features/sync/sync_models.dart';
import 'package:vaulton/features/sync/sync_source.dart';

SyncSourceEntry entry(
  String path, {
  int size = 10,
  int modified = 100000,
  bool isDir = false,
  String? hash,
}) => SyncSourceEntry(
  relative: path,
  size: size,
  modified: DateTime.fromMillisecondsSinceEpoch(modified),
  isDir: isDir,
  location: '/src/$path',
  hash: hash,
);

void main() {
  group('excludes', () {
    test('skips default noise files and temporary Office files', () {
      expect(isExcludedSyncPath('.DS_Store'), isTrue);
      expect(isExcludedSyncPath('sub/Thumbs.db'), isTrue);
      expect(isExcludedSyncPath(r'~$report.docx'), isTrue);
      expect(isExcludedSyncPath('draft.tmp'), isTrue);
      expect(isExcludedSyncPath('notes.txt'), isFalse);
    });

    test('supports configurable globs on basename and path', () {
      const patterns = ['*.log', 'cache/*'];
      expect(isExcludedSyncPath('a/b.log', patterns: patterns), isTrue);
      expect(isExcludedSyncPath('cache/data.bin', patterns: patterns), isTrue);
      expect(isExcludedSyncPath('other/data.bin', patterns: patterns), isFalse);
    });
  });

  group('planner', () {
    test(
      're-uploads when the remote size disagrees even if metadata is unchanged',
      () {
        final plan = planSyncChanges(
          local: [entry('a.bin', size: 100)],
          remote: [entry('a.bin', size: 40)],
          manifest: {
            'a.bin': const SyncManifestEntry(size: 100, modified: 100000),
          },
          deleteExtras: false,
        );
        expect(plan.uploads.single.kind, SyncChangeKind.update);
      },
    );

    test(
      'zero mtime uses stored and local hashes to detect same-size edits',
      () {
        final same = planSyncChanges(
          local: [entry('a.bin', modified: 0, hash: 'abc')],
          remote: [entry('a.bin', modified: 0)],
          manifest: {
            'a.bin': const SyncManifestEntry(
              size: 10,
              modified: 0,
              hash: 'abc',
            ),
          },
          deleteExtras: false,
          localHashes: {'a.bin': 'abc'},
        );
        expect(same.changes, isEmpty);

        final changed = planSyncChanges(
          local: [entry('a.bin', modified: 0, hash: 'def')],
          remote: [entry('a.bin', modified: 0)],
          manifest: {
            'a.bin': const SyncManifestEntry(
              size: 10,
              modified: 0,
              hash: 'abc',
            ),
          },
          deleteExtras: false,
          localHashes: {'a.bin': 'def'},
        );
        expect(changed.uploads.single.kind, SyncChangeKind.update);
      },
    );

    test('coarse mtime without a hash triggers verification instead of trusting metadata', () {
      final plan = planSyncChanges(
        local: [entry('a.bin', modified: 100000)],
        remote: [entry('a.bin', modified: 100500)],
        manifest: {
          'a.bin': const SyncManifestEntry(size: 10, modified: 100000),
        },
        deleteExtras: false,
      );
      expect(plan.uploads.single.path, 'a.bin');
    });

    test('corrupt manifest forces full verification and re-upload', () {
      final plan = planSyncChanges(
        local: [entry('a.bin', modified: 100000)],
        remote: [entry('a.bin', modified: 100000)],
        manifest: const {},
        deleteExtras: false,
        forceFullVerify: true,
      );
      expect(plan.uploads.single.kind, SyncChangeKind.update);
    });

    test('delete extras cascades directories and ignores excluded files', () {
      final plan = planSyncChanges(
        local: [entry('keep.bin'), entry('.DS_Store')],
        remote: [
          entry('keep.bin'),
          entry('old', isDir: true),
          entry('old/child.txt'),
          entry('stray.tmp'),
        ],
        manifest: const {},
        deleteExtras: true,
      );
      expect(plan.deletes.map((x) => x.path), ['old']);
    });

    test('replace file over directory does not also delete its children', () {
      final plan = planSyncChanges(
        local: [entry('node', size: 5)],
        remote: [entry('node', isDir: true), entry('node/child', size: 3)],
        manifest: const {},
        deleteExtras: true,
      );
      expect(plan.uploads.single.kind, SyncChangeKind.replace);
      expect(plan.deletes, isEmpty);
    });

    test('mkdir for new directories', () {
      final plan = planSyncChanges(
        local: [entry('docs', isDir: true)],
        remote: const [],
        manifest: const {},
        deleteExtras: false,
      );
      expect(plan.changes.single.kind, SyncChangeKind.mkdir);
    });
  });

  group('manifest document', () {
    test('round-trips entries with generation and checksum', () {
      final manifest = {
        'a.bin': const SyncManifestEntry(size: 10, modified: 5, hash: 'abc'),
      };
      final encoded = encodeSyncManifestDocument(manifest, 4);
      final decoded = decodeSyncManifestDocument(encoded);
      expect(decoded.corrupt, isFalse);
      expect(decoded.generation, 4);
      expect(decoded.entries['a.bin']!.size, 10);
      expect(decoded.entries['a.bin']!.hash, 'abc');
    });

    test('detects tampered entries', () {
      final encoded = encodeSyncManifestDocument({
        'a.bin': const SyncManifestEntry(size: 10, modified: 5),
      }, 1);
      final tampered = encoded.replaceFirst('"size":10', '"size":11');
      expect(decodeSyncManifestDocument(tampered).corrupt, isTrue);
      expect(decodeSyncManifestDocument('not json').corrupt, isTrue);
    });
  });

  group('lease', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('prevents overlap and releases cleanly', () async {
      final prefs = await SharedPreferences.getInstance();
      final first = await SyncLeaseManager.acquire(
        prefs,
        'profile-1',
        nowMs: 1000,
      );
      expect(first, isNotNull);
      expect(
        await SyncLeaseManager.acquire(prefs, 'profile-1', nowMs: 2000),
        isNull,
      );
      await SyncLeaseManager.release(prefs, 'profile-1', first!);
      final second = await SyncLeaseManager.acquire(
        prefs,
        'profile-1',
        nowMs: 3000,
      );
      expect(second, isNotNull);
      await SyncLeaseManager.release(prefs, 'profile-1', second!);
    });

    test('expired persisted lease allows another runner', () async {
      final prefs = await SharedPreferences.getInstance();
      final lease = await SyncLeaseManager.acquire(
        prefs,
        'profile-2',
        nowMs: 1000,
        ttlMs: 100,
      );
      expect(lease, isNotNull);
      await SyncLeaseManager.release(prefs, 'profile-2', lease!);
      // Simulate a crashed process: a persisted lease with no in-process owner.
      final stale = SyncLease(
        owner: 'dead-runner',
        heartbeatAt: 1000,
        expiresAt: 1100,
      );
      await prefs.setString(
        '${kSyncLeasePrefix}profile-2',
        '{"owner":"dead-runner","heartbeatAt":1000,"expiresAt":1100}',
      );
      expect(stale.activeAt(1000), isTrue);
      expect(stale.activeAt(1100), isFalse);
      final next = await SyncLeaseManager.acquire(
        prefs,
        'profile-2',
        nowMs: 2000,
      );
      expect(next, isNotNull);
      await SyncLeaseManager.release(prefs, 'profile-2', next!);
    });

    test('heartbeat extends expiry', () async {
      final prefs = await SharedPreferences.getInstance();
      final lease = await SyncLeaseManager.acquire(
        prefs,
        'profile-3',
        nowMs: 1000,
        ttlMs: 100,
      );
      await SyncLeaseManager.heartbeat(
        prefs,
        'profile-3',
        lease!,
        nowMs: 1050,
        ttlMs: 100,
      );
      final renewed = SyncLease.load(prefs, 'profile-3');
      expect(renewed!.expiresAt, 1150);
      await SyncLeaseManager.release(prefs, 'profile-3', lease);
    });
  });
}
