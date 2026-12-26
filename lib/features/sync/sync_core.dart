import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sync_models.dart';
import 'sync_source.dart';

export 'sync_errors.dart';

enum SyncChangeKind {
  add,
  update,
  delete,
  deleteLocal,
  download,
  mkdir,
  replace,
}

enum SyncConflictPolicy { keepBoth, newerWins }

class SyncChange {
  const SyncChange({
    required this.kind,
    required this.path,
    required this.bytes,
    this.source,
    this.remote,
  });
  final SyncChangeKind kind;
  final String path;
  final int bytes;
  final SyncSourceEntry? source;
  final SyncSourceEntry? remote;
}

class SyncPlan {
  SyncPlan(
    this.changes, {
    required this.sourceFiles,
    required this.destinationFiles,
    required this.sourceEntries,
    this.sourceHashes = const {},
    this.remoteEntries = const [],
    this.skipReason,
  });

  final List<SyncChange> changes;
  final int sourceFiles, destinationFiles;
  final List<SyncSourceEntry> sourceEntries;
  final List<SyncSourceEntry> remoteEntries;
  final Map<String, String> sourceHashes;
  final String? skipReason;

  Iterable<SyncChange> get uploads => changes.where(
    (x) =>
        x.kind == SyncChangeKind.add ||
        x.kind == SyncChangeKind.update ||
        x.kind == SyncChangeKind.replace,
  );
  Iterable<SyncChange> get deletes =>
      changes.where((x) => x.kind == SyncChangeKind.delete);
  Iterable<SyncChange> get localDeletes =>
      changes.where((x) => x.kind == SyncChangeKind.deleteLocal);
  Iterable<SyncChange> get downloads =>
      changes.where((x) => x.kind == SyncChangeKind.download);
  Iterable<SyncChange> get directories => changes.where(
    (x) =>
        x.kind == SyncChangeKind.mkdir ||
        (x.kind == SyncChangeKind.replace && x.source?.isDir == true),
  );
  int get newFiles => changes.where((x) => x.kind == SyncChangeKind.add).length;
  int get updatedFiles => changes
      .where(
        (x) =>
            x.kind == SyncChangeKind.update ||
            (x.kind == SyncChangeKind.replace && x.source?.isDir == false),
      )
      .length;
  int get deletedFiles => deletes.length + localDeletes.length;
  int get uploadBytes => uploads.fold(0, (a, x) => a + x.bytes);
  int get deleteBytes => deletes.fold(0, (a, x) => a + x.bytes);
  int get downloadBytes => downloads.fold(0, (a, x) => a + x.bytes);
}

/// Built-in noise patterns skipped in both directions unless overridden.
const List<String> kDefaultSyncExcludes = [
  '.DS_Store',
  'Thumbs.db',
  'desktop.ini',
  r'~$*',
  '*.tmp',
  '*.swp',
  '.Trashes',
  '.Spotlight-V100',
  '.fseventsd',
];

final Map<String, RegExp> _globCache = {};

RegExp _globPattern(String pattern) {
  return _globCache.putIfAbsent(pattern, () {
    final escaped = RegExp.escape(pattern)
        .replaceAll(r'\*', '.*')
        .replaceAll(r'\?', '.');
    return RegExp('^$escaped\$', caseSensitive: false);
  });
}

/// Returns true when [path] (relative, forward slashes) matches any exclude
/// pattern. Patterns without `/` match the basename; patterns with `/` match
/// the full relative path.
bool isExcludedSyncPath(
  String path, {
  List<String> patterns = kDefaultSyncExcludes,
}) {
  final normalized = path.replaceAll('\\', '/');
  final base = normalized.split('/').last;
  for (final raw in patterns) {
    final pattern = raw.trim().replaceAll('\\', '/');
    if (pattern.isEmpty) continue;
    final candidate = pattern.contains('/') ? normalized : base;
    if (_globPattern(pattern).hasMatch(candidate)) return true;
  }
  return false;
}

bool _metadataAmbiguous(int a, int b) =>
    a == 0 || b == 0 || (a - b).abs() < 2000;

/// Decides whether the local copy must be uploaded. Remote existence is checked
/// first so a truncated/partial remote file heals even when the manifest says
/// the local file is unchanged. Content hashes break ties for coarse/zero mtimes.
bool syncLocalFileChanged(
  SyncManifestEntry? previous,
  SyncSourceEntry local,
  String? localHash, {
  bool forceFullVerify = false,
}) {
  if (previous == null) return true;
  if (previous.size != local.size) return true;
  if (previous.hash != null && localHash != null) {
    return previous.hash != localHash;
  }
  if (forceFullVerify) return true;
  final modified = local.modified.millisecondsSinceEpoch;
  if (_metadataAmbiguous(previous.modified, modified)) {
    // Coarse/zero mtimes without a stored hash cannot prove equality.
    return true;
  }
  return false;
}

bool syncFileNeedsUpload({
  required SyncManifestEntry? previous,
  required SyncSourceEntry local,
  required SyncSourceEntry? remote,
  String? localHash,
  String? remoteHash,
  bool forceFullVerify = false,
}) {
  if (remote == null) return true;
  if (remote.isDir) return true;
  if (remote.size != local.size) return true;

  if (remoteHash != null && localHash != null && remoteHash != localHash) {
    return true;
  }

  if (previous != null) {
    if (previous.hash != null &&
        remoteHash != null &&
        previous.hash != remoteHash) {
      return true;
    }
    return syncLocalFileChanged(
      previous,
      local,
      localHash,
      forceFullVerify: forceFullVerify,
    );
  }

  if (forceFullVerify) return true;
  // No prior manifest: adopt an existing remote file only when size agrees and
  // hashes (when both are available) agree.
  if (localHash != null && remoteHash != null && localHash != remoteHash) {
    return true;
  }
  return false;
}

/// Generates a non-clobbering conflict path next to [path].
String syncConflictPath(
  String path, {
  required String suffix,
  Set<String> existing = const {},
}) {
  final slash = path.lastIndexOf('/');
  final dir = slash >= 0 ? path.substring(0, slash + 1) : '';
  final name = slash >= 0 ? path.substring(slash + 1) : path;
  final dot = name.lastIndexOf('.');
  final stem = dot > 0 ? name.substring(0, dot) : name;
  final ext = dot > 0 ? name.substring(dot) : '';
  var candidate = '$dir$stem (conflict $suffix)$ext';
  var index = 2;
  while (existing.contains(candidate)) {
    candidate = '$dir$stem (conflict $suffix $index)$ext';
    index++;
  }
  return candidate;
}

bool _remoteChanged(
  SyncManifestEntry? previous,
  SyncSourceEntry remote,
  String? remoteHash,
) {
  if (previous == null) return true;
  if (previous.remoteSize != null && previous.remoteSize != remote.size)
    return true;
  if (previous.remoteModified != null &&
      previous.remoteModified != remote.modified.millisecondsSinceEpoch) {
    return true;
  }
  if (previous.remoteHash != null &&
      remoteHash != null &&
      previous.remoteHash != remoteHash) {
    return true;
  }
  // Older manifests lack remote metadata: assume the remote did not change so
  // upgrades do not trigger a mass download.
  return false;
}

/// Pure planner used by the UI review dialog, tests, and the apply engine.
SyncPlan planSyncChanges({
  required List<SyncSourceEntry> local,
  required List<SyncSourceEntry> remote,
  required Map<String, SyncManifestEntry> manifest,
  required bool deleteExtras,
  SyncMode mode = SyncMode.mirror,
  SyncConflictPolicy conflictPolicy = SyncConflictPolicy.keepBoth,
  List<String> excludes = kDefaultSyncExcludes,
  Map<String, String> localHashes = const {},
  Map<String, String> remoteHashes = const {},
  bool forceFullVerify = false,
  String conflictSuffix = '',
}) {
  final localBy = {
    for (final e in local)
      if (e.relative.isNotEmpty &&
          !isExcludedSyncPath(e.relative, patterns: excludes))
        e.relative: e,
  };
  final remoteBy = {
    for (final e in remote)
      if (e.relative.isNotEmpty &&
          !isExcludedSyncPath(e.relative, patterns: excludes))
        e.relative: e,
  };
  final effectiveMode = mode;
  final changes = <SyncChange>[];
  final reserved = <String>{...localBy.keys, ...remoteBy.keys};

  bool localChanged(SyncSourceEntry e) {
    return syncLocalFileChanged(
      manifest[e.relative],
      e,
      localHashes[e.relative],
      forceFullVerify: forceFullVerify,
    );
  }

  for (final e in localBy.values) {
    final r = remoteBy[e.relative];
    if (e.isDir) {
      if (r == null) {
        changes.add(
          SyncChange(
            kind: SyncChangeKind.mkdir,
            path: e.relative,
            bytes: 0,
            source: e,
          ),
        );
      } else if (!r.isDir) {
        changes.add(
          SyncChange(
            kind: SyncChangeKind.replace,
            path: e.relative,
            bytes: 0,
            source: e,
          ),
        );
      }
      continue;
    }
    final prev = manifest[e.relative];
    if (r == null) {
      if (effectiveMode == SyncMode.twoway && prev != null) {
        final changed = localChanged(e);
        if (!changed) {
          // Local file was deleted; propagate deletion to the remote.
          changes.add(
            SyncChange(kind: SyncChangeKind.delete, path: e.relative, bytes: 0),
          );
        } else {
          // Remote vanished while the local file changed: keep the local edit.
          changes.add(
            SyncChange(
              kind: SyncChangeKind.update,
              path: e.relative,
              bytes: e.size,
              source: e,
            ),
          );
        }
      } else {
        changes.add(
          SyncChange(
            kind: SyncChangeKind.add,
            path: e.relative,
            bytes: e.size,
            source: e,
          ),
        );
      }
      continue;
    }
    if (r.isDir) {
      changes.add(
        SyncChange(
          kind: SyncChangeKind.replace,
          path: e.relative,
          bytes: e.size,
          source: e,
        ),
      );
      continue;
    }

    if (effectiveMode != SyncMode.twoway || prev == null) {
      if (mode == SyncMode.twoway &&
          prev == null &&
          r.size == e.size &&
          !forceFullVerify) {
        // Initial two-way adoption: both sides already agree by size.
        continue;
      }
      if (syncFileNeedsUpload(
        previous: prev,
        local: e,
        remote: r,
        localHash: localHashes[e.relative],
        remoteHash: remoteHashes[e.relative],
        forceFullVerify: forceFullVerify,
      )) {
        changes.add(
          SyncChange(
            kind: SyncChangeKind.update,
            path: e.relative,
            bytes: e.size,
            source: e,
          ),
        );
      }
      continue;
    }

    final lChanged = localChanged(e);
    final rChanged = _remoteChanged(prev, r, remoteHashes[e.relative]);
    if (!lChanged && !rChanged) {
      if (r.size != e.size) {
        changes.add(
          SyncChange(
            kind: SyncChangeKind.download,
            path: e.relative,
            bytes: r.size,
            remote: r,
          ),
        );
      }
      continue;
    }
    if (lChanged && !rChanged) {
      changes.add(
        SyncChange(
          kind: SyncChangeKind.update,
          path: e.relative,
          bytes: e.size,
          source: e,
        ),
      );
      continue;
    }
    if (!lChanged && rChanged) {
      changes.add(
        SyncChange(
          kind: SyncChangeKind.download,
          path: e.relative,
          bytes: r.size,
          remote: r,
        ),
      );
      continue;
    }
    // Both changed.
    if (conflictPolicy == SyncConflictPolicy.newerWins) {
      if (r.modified.millisecondsSinceEpoch >
          e.modified.millisecondsSinceEpoch) {
        changes.add(
          SyncChange(
            kind: SyncChangeKind.download,
            path: e.relative,
            bytes: r.size,
            remote: r,
          ),
        );
      } else {
        changes.add(
          SyncChange(
            kind: SyncChangeKind.update,
            path: e.relative,
            bytes: e.size,
            source: e,
          ),
        );
      }
    } else {
      final suffix = conflictSuffix.isEmpty
          ? DateTime.fromMillisecondsSinceEpoch(
              0,
              isUtc: true,
            ).toIso8601String().replaceAll(RegExp(r'[^0-9A-Za-z]+'), '-')
          : conflictSuffix;
      final conflict = syncConflictPath(
        e.relative,
        suffix: suffix,
        existing: reserved,
      );
      reserved.add(conflict);
      changes.add(
        SyncChange(
          kind: SyncChangeKind.download,
          path: conflict,
          bytes: r.size,
          remote: r,
        ),
      );
      changes.add(
        SyncChange(
          kind: SyncChangeKind.update,
          path: e.relative,
          bytes: e.size,
          source: e,
        ),
      );
    }
  }

  if (effectiveMode == SyncMode.twoway) {
    for (final r in remoteBy.values) {
      if (localBy.containsKey(r.relative)) continue;
      final prev = manifest[r.relative];
      if (r.isDir) {
        if (prev == null) {
          changes.add(
            SyncChange(kind: SyncChangeKind.mkdir, path: r.relative, bytes: 0),
          );
        }
        continue;
      }
      if (prev == null) {
        changes.add(
          SyncChange(
            kind: SyncChangeKind.download,
            path: r.relative,
            bytes: r.size,
            remote: r,
          ),
        );
      } else if (_remoteChanged(prev, r, remoteHashes[r.relative])) {
        // Remote changed while the local copy was deleted; preserve the remote.
        changes.add(
          SyncChange(
            kind: SyncChangeKind.download,
            path: r.relative,
            bytes: r.size,
            remote: r,
          ),
        );
      } else {
        // Local deletion propagates to the remote.
        changes.add(
          SyncChange(
            kind: SyncChangeKind.delete,
            path: r.relative,
            bytes: r.size,
          ),
        );
      }
    }
  } else if (deleteExtras) {
    final sourcePaths = localBy.keys.toSet();
    final replaceRoots = {
      for (final e in localBy.values)
        if (!e.isDir && remoteBy[e.relative]?.isDir == true) e.relative,
    };
    final deleteRoots = <String>{};
    for (final r in remoteBy.values) {
      if (sourcePaths.contains(r.relative)) continue;
      final parts = r.relative.split('/');
      var prefix = '';
      var covered = false;
      for (var i = 0; i < parts.length - 1; i++) {
        prefix = prefix.isEmpty ? parts[i] : '$prefix/${parts[i]}';
        if (deleteRoots.contains(prefix) || replaceRoots.contains(prefix)) {
          covered = true;
          break;
        }
      }
      if (covered) continue;
      if (r.isDir) deleteRoots.add(r.relative);
      changes.add(
        SyncChange(
          kind: SyncChangeKind.delete,
          path: r.relative,
          bytes: r.size,
        ),
      );
    }
  }

  return SyncPlan(
    changes,
    sourceFiles: local.length,
    destinationFiles: remote.length,
    sourceEntries: local,
    remoteEntries: remote,
    sourceHashes: localHashes,
  );
}

// ---- Manifest persistence envelope ----------------------------------------
// Files carry a generation and SHA-256 checksum over the entries payload so a
// torn or stale write is detected and the backup copy can be used instead.

class SyncManifestSnapshot {
  const SyncManifestSnapshot({
    required this.entries,
    required this.generation,
    this.corrupt = false,
  });
  final Map<String, SyncManifestEntry> entries;
  final int generation;
  final bool corrupt;
}

String _canonicalEntries(Map<String, SyncManifestEntry> entries) {
  final keys = entries.keys.toList()..sort();
  return jsonEncode({for (final k in keys) k: entries[k]!.toJson()});
}

String encodeSyncManifestDocument(
  Map<String, SyncManifestEntry> entries,
  int generation,
) {
  final payload = _canonicalEntries(entries);
  return jsonEncode({
    'version': 1,
    'generation': generation,
    'entries': jsonDecode(payload),
    'checksum': sha256.convert(utf8.encode(payload)).toString(),
  });
}

SyncManifestSnapshot decodeSyncManifestDocument(String raw) {
  try {
    final data = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    final generation = (data['generation'] as num?)?.toInt() ?? 0;
    final entriesRaw = data['entries'];
    if (entriesRaw is! Map) {
      return const SyncManifestSnapshot(
        entries: {},
        generation: 0,
        corrupt: true,
      );
    }
    final entries = <String, SyncManifestEntry>{
      for (final e in entriesRaw.entries)
        '${e.key}': SyncManifestEntry.fromJson(
          Map<String, dynamic>.from(e.value as Map),
        ),
    };
    final payload = _canonicalEntries(entries);
    final expected = data['checksum']?.toString();
    if (expected != null &&
        expected != sha256.convert(utf8.encode(payload)).toString()) {
      return SyncManifestSnapshot(
        entries: const {},
        generation: generation,
        corrupt: true,
      );
    }
    return SyncManifestSnapshot(entries: entries, generation: generation);
  } catch (_) {
    return const SyncManifestSnapshot(
      entries: {},
      generation: 0,
      corrupt: true,
    );
  }
}

// ---- Cross-isolate/run lease -------------------------------------------------

const String kSyncLeasePrefix = 'sync_lease_v1_';
const int kSyncLeaseTtlMs = 5 * 60 * 1000;
int _leaseSequence = 0;

class SyncLease {
  const SyncLease({
    required this.owner,
    required this.heartbeatAt,
    required this.expiresAt,
  });
  final String owner;
  final int heartbeatAt;
  final int expiresAt;

  bool activeAt(int now) => expiresAt > now;

  Map<String, dynamic> toJson() => {
    'owner': owner,
    'heartbeatAt': heartbeatAt,
    'expiresAt': expiresAt,
  };

  factory SyncLease.fromJson(Map<String, dynamic> j) => SyncLease(
    owner: '${j['owner'] ?? ''}',
    heartbeatAt: (j['heartbeatAt'] as num?)?.toInt() ?? 0,
    expiresAt: (j['expiresAt'] as num?)?.toInt() ?? 0,
  );

  static SyncLease? load(SharedPreferences prefs, String profileId) {
    final raw = prefs.getString('$kSyncLeasePrefix$profileId');
    if (raw == null) return null;
    try {
      return SyncLease.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Acquires an in-process + persisted lease. Returns null when another run owns
/// a non-expired lease. The old fixed three-hour lock is replaced by heartbeat
/// expiry so a killed process recovers quickly.
class SyncLeaseManager {
  static final Set<String> _active = {};

  static String _newOwner() =>
      '${DateTime.now().microsecondsSinceEpoch}-${_leaseSequence++}-${identityHashCode(Object())}';

  static Future<SyncLease?> acquire(
    SharedPreferences prefs,
    String profileId, {
    int? nowMs,
    int ttlMs = kSyncLeaseTtlMs,
  }) async {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    if (_active.contains(profileId)) return null;
    final existing = SyncLease.load(prefs, profileId);
    if (existing != null && existing.activeAt(now)) return null;
    final lease = SyncLease(
      owner: _newOwner(),
      heartbeatAt: now,
      expiresAt: now + ttlMs,
    );
    _active.add(profileId);
    await prefs.setString(
      '$kSyncLeasePrefix$profileId',
      jsonEncode(lease.toJson()),
    );
    return lease;
  }

  static Future<void> heartbeat(
    SharedPreferences prefs,
    String profileId,
    SyncLease lease, {
    int? nowMs,
    int ttlMs = kSyncLeaseTtlMs,
  }) async {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final renewed = SyncLease(
      owner: lease.owner,
      heartbeatAt: now,
      expiresAt: now + ttlMs,
    );
    await prefs.setString(
      '$kSyncLeasePrefix$profileId',
      jsonEncode(renewed.toJson()),
    );
  }

  static Future<void> release(
    SharedPreferences prefs,
    String profileId,
    SyncLease lease,
  ) async {
    _active.remove(profileId);
    final existing = SyncLease.load(prefs, profileId);
    if (existing == null || existing.owner == lease.owner) {
      await prefs.remove('$kSyncLeasePrefix$profileId');
    }
  }
}

/// Formats a UTC timestamp for stable status messages and test assertions.
String formatSyncUtc(int millisecondsSinceEpoch) =>
    DateTime.fromMillisecondsSinceEpoch(
      millisecondsSinceEpoch,
      isUtc: true,
    ).toIso8601String();
