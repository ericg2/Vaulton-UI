import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../core/util.dart';
import '../../core/vaulton.dart';
import '../../core/wake.dart';
import '../transfers/transfer_engine.dart';
import 'sync_core.dart';
import 'sync_models.dart';
import 'sync_source.dart';

export 'sync_core.dart' show SyncChangeKind, SyncChange, SyncPlan;

class _SyncFailure {
  _SyncFailure(this.cancelled, this.sourceMissing, this.status);
  final bool cancelled, sourceMissing;
  final SyncRunStatus status;
}

_SyncFailure _classifySyncError(Object error) {
  final raw = error.toString();
  final cancelled =
      error is SyncCancelledException ||
      (error is DioException && CancelToken.isCancel(error)) ||
      (error is ApiException && error.isCancelled);
  final sourceMissing = error is SyncSourceUnavailableException;
  final destinationMissing =
      error is SyncDestinationUnavailableException ||
      (error is ApiException && error.isNotFound) ||
      (error is DioException && error.response?.statusCode == 404);
  final quota =
      error is SyncQuotaExceededException ||
      (error is ApiException && (error.status == 413 || error.status == 507));
  final insufficient =
      error is SyncInsufficientSpaceException ||
      (error is ApiException && error.status == 507);
  final status = SyncRunStatus(
    running: false,
    phase: cancelled
        ? 'Cancelled'
        : sourceMissing
        ? 'Paused'
        : 'Failed',
    error: cancelled
        ? null
        : sourceMissing
        ? 'Source folder is unavailable.'
        : quota
        ? 'Destination quota or free space is exhausted. $raw'
        : destinationMissing
        ? 'Destination folder or data folder is unavailable. $raw'
        : raw,
    message: cancelled
        ? 'Sync cancelled.'
        : sourceMissing
        ? 'Sync paused, source unavailable. It will retry automatically when the folder is available again.'
        : quota || insufficient
        ? 'Free space or choose a smaller source, then run sync again.'
        : destinationMissing
        ? 'Check the selected destination data folder and remote path, then run sync again.'
        : 'Sync failed. Review the error details and try again.',
    finishedAt: DateTime.now().millisecondsSinceEpoch,
  );
  return _SyncFailure(cancelled, sourceMissing, status);
}

Future<void> _recordSyncFailure(
  SharedPreferences prefs,
  SyncProfile profile,
  Object error, {
  void Function(SyncRunStatus)? onProgress,
}) async {
  final status = _classifySyncError(error).status;
  await status.save(prefs, profile.id);
  onProgress?.call(status);
}

// ---- Sync manifest storage -------------------------------------------------
// Kept in an atomic JSON file with checksum/generation and a backup rather
// than SharedPreferences: the manifest may hold one entry per source file,
// and preferences rewrite their whole store on every change.
final Map<String, Future<void>> _manifestWrites = {};
final Map<String, int> _manifestGenerations = {};

Future<File> _manifestFile(String id) async {
  final dir = await getApplicationSupportDirectory();
  return File(p.join(dir.path, 'sync_manifest_$id.json'));
}

File _manifestBackup(File file) => File('${file.path}.bak');

class _ManifestLoad {
  const _ManifestLoad(this.entries, {this.corrupt = false});
  final Map<String, SyncManifestEntry> entries;
  final bool corrupt;
}

Future<_ManifestLoad> _loadManifest(SharedPreferences prefs, String id) async {
  try {
    final file = await _manifestFile(id);
    final backup = _manifestBackup(file);
    if (await file.exists()) {
      final snapshot = decodeSyncManifestDocument(await file.readAsString());
      if (!snapshot.corrupt) {
        _manifestGenerations[id] = snapshot.generation;
        return _ManifestLoad(snapshot.entries);
      }
      // A corrupt primary is never silently replaced by stale preferences.
      // Try the backup only to preserve its generation counter; do not trust
      // its file set for delete decisions. Force a full verification pass.
      if (await backup.exists()) {
        final recovered = decodeSyncManifestDocument(
          await backup.readAsString(),
        );
        if (!recovered.corrupt) {
          _manifestGenerations[id] = recovered.generation;
        }
      }
      return const _ManifestLoad({}, corrupt: true);
    }
    if (await backup.exists()) {
      final recovered = decodeSyncManifestDocument(await backup.readAsString());
      if (!recovered.corrupt) {
        _manifestGenerations[id] = recovered.generation;
      }
      return const _ManifestLoad({}, corrupt: true);
    }
    // Older versions kept the manifest in preferences; migrate on first save.
    return _ManifestLoad(loadSyncManifest(prefs, id));
  } catch (_) {
    return const _ManifestLoad({}, corrupt: true);
  }
}

/// Removes a sync's stored file record (call when the sync is deleted).
Future<void> deleteSyncManifest(SharedPreferences prefs, String id) async {
  try {
    final file = await _manifestFile(id);
    for (final target in [
      file,
      _manifestBackup(file),
      File('${file.path}.tmp'),
    ]) {
      if (await target.exists()) await target.delete();
    }
  } catch (_) {}
  _manifestGenerations.remove(id);
  await prefs.remove('$kSyncManifestPrefix$id');
}

Future<void> _saveManifest(
  SharedPreferences prefs,
  String id,
  Map<String, SyncManifestEntry> manifest,
) {
  // A single writer queue per profile prevents older concurrent saves from
  // overwriting newer generations.
  final previous = _manifestWrites[id] ?? Future<void>.value();
  final next = previous
      .catchError((_) {})
      .then(
        (_) => _writeManifest(
          prefs,
          id,
          Map<String, SyncManifestEntry>.of(manifest),
        ),
      );
  _manifestWrites[id] = next;
  return next.whenComplete(() {
    if (identical(_manifestWrites[id], next)) _manifestWrites.remove(id);
  });
}

Future<void> _writeManifest(
  SharedPreferences prefs,
  String id,
  Map<String, SyncManifestEntry> manifest,
) async {
  try {
    final file = await _manifestFile(id);
    await file.parent.create(recursive: true);
    final generation = (_manifestGenerations[id] ?? 0) + 1;
    final tmp = File(
      '${file.path}.${pid}.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    await tmp.writeAsString(
      encodeSyncManifestDocument(manifest, generation),
      flush: true,
    );
    if (await file.exists()) {
      try {
        final current = decodeSyncManifestDocument(await file.readAsString());
        if (!current.corrupt) {
          await file.copy(_manifestBackup(file).path);
        }
      } catch (_) {}
    }
    await tmp.rename(file.path);
    _manifestGenerations[id] = generation;
    if (prefs.containsKey('$kSyncManifestPrefix$id')) {
      await prefs.remove('$kSyncManifestPrefix$id');
    }
  } catch (_) {
    // Storage failures are rare; preferences remain a last-resort mirror.
    await saveSyncManifest(prefs, id, manifest);
  }
}

Future<SyncPlan> buildSyncPlan(
  ApiClient api,
  SyncProfile profile,
  SharedPreferences prefs, {
  void Function(SyncRunStatus)? onProgress,
  CancelToken? cancel,
  Future<String?> Function(bool hasLocalChanges)? gate,
}) async {
  try {
    return await _buildSyncPlan(
      api,
      profile,
      prefs,
      onProgress: onProgress,
      cancel: cancel,
      gate: gate,
    );
  } catch (error) {
    await _recordSyncFailure(prefs, profile, error, onProgress: onProgress);
    rethrow;
  }
}

Future<SyncPlan> _buildSyncPlan(
  ApiClient api,
  SyncProfile profile,
  SharedPreferences prefs, {
  void Function(SyncRunStatus)? onProgress,
  CancelToken? cancel,
  Future<String?> Function(bool)? gate,
}) async {
  final source = openSyncSource(
    SyncSourceInfo(
      kind: profile.sourceKind,
      location: profile.sourceLocation,
      label: profile.sourceLabel,
    ),
  );
  final status = SyncRunStatus(
    running: true,
    phase: 'Scanning Source',
    startedAt: DateTime.now().millisecondsSinceEpoch,
  );
  await status.save(prefs, profile.id);
  onProgress?.call(status);

  final manifestLoad = await _loadManifest(prefs, profile.id);
  final manifest = manifestLoad.entries;
  final manifestCorrupt = manifestLoad.corrupt;
  var scanned = 0;
  var scannedDirectories = 0;
  var progressSave = Future<void>.value();
  final local = await source.scan(
    cancel: cancel,
    onDirectory: (relative) {
      scannedDirectories++;
      status.current = relative.isEmpty ? profile.sourceLabel : relative;
      if (scannedDirectories == 1 || scannedDirectories % 8 == 0) {
        onProgress?.call(status);
      }
    },
    onEntry: (entry) {
      scanned++;
      status.scannedSource = scanned;
      status.current = entry.relative;
      if (scanned == 1 || scanned % 8 == 0) {
        onProgress?.call(status);
        progressSave = progressSave.then((_) async {
          await status.save(prefs, profile.id);
        });
      }
    },
  );
  await progressSave;
  _throwIfCancelled(cancel);
  status.scannedSource = local.length;
  status.current = null;
  final sourceHashes = <String, String>{};
  final syncExcludes = [...kDefaultSyncExcludes];

  // Decide from local state alone whether anything could need syncing, so an
  // idle schedule never has to touch (or wake) the server.
  final localFiles = {
    for (final e in local)
      if (!e.isDir &&
          e.relative.isNotEmpty &&
          !isExcludedSyncPath(e.relative, patterns: syncExcludes))
        e.relative: e,
  };
  // Hash only files whose metadata is ambiguous (zero/coarse mtime) or that
  // already carry a stored hash. This catches same-size edits without hashing
  // every file on every run.
  for (final e in localFiles.values) {
    _throwIfCancelled(cancel);
    final prev = manifest[e.relative];
    if (prev == null || prev.size != e.size) continue;
    final modified = e.modified.millisecondsSinceEpoch;
    final ambiguous =
        prev.modified == 0 ||
        modified == 0 ||
        (prev.modified - modified).abs() < 2000;
    if (prev.hash != null || ambiguous) {
      try {
        final hash = await source.hash(e);
        if (hash != null) sourceHashes[e.relative] = hash;
      } on SyncException {
        rethrow;
      } catch (error) {
        throw SyncSourceUnavailableException(
          'Source file ${e.relative} could not be read while hashing. $error',
        );
      }
    }
  }
  final localChanged =
      manifestCorrupt ||
      localFiles.values.any((e) {
        final prev = manifest[e.relative];
        return prev == null || !_sameMeta(prev, e, sourceHashes[e.relative]);
      });
  final localRemoved =
      (profile.deleteExtras || profile.mode == SyncMode.twoway) &&
      manifest.keys.any(
        (k) =>
            !localFiles.containsKey(k) &&
            !isExcludedSyncPath(k, patterns: syncExcludes),
      );
  if (gate != null) {
    final skip = await gate(
      localChanged || localRemoved || profile.mode == SyncMode.twoway,
    );
    if (skip != null) {
      final done = SyncRunStatus(
        running: false,
        phase: 'Complete',
        message: skip,
        totalFiles: localFiles.length,
        unchangedFiles: localFiles.length,
        scannedSource: local.length,
        startedAt: status.startedAt,
        finishedAt: DateTime.now().millisecondsSinceEpoch,
      );
      await done.save(prefs, profile.id);
      onProgress?.call(done);
      return SyncPlan(
        const [],
        sourceFiles: local.length,
        destinationFiles: 0,
        sourceEntries: local,
        skipReason: skip,
      );
    }
  }
  _throwIfCancelled(cancel);
  status.scannedSource = local.length;
  status.current = null;
  status.phase = 'Scanning Destination';
  await status.save(prefs, profile.id);
  onProgress?.call(status);

  final remote = <SyncSourceEntry>[];
  final v = Vaulton(api);

  Future<bool> validateDestinationRoot() async {
    _throwIfCancelled(cancel);
    var current = '/';
    final parts = profile.remoteDir.split('/').where((part) => part.isNotEmpty);
    for (final part in parts) {
      String? cursor = '';
      var foundDirectory = false;
      var foundEntry = false;
      do {
        _throwIfCancelled(cancel);
        final page = await v.list(
          profile.pointId,
          current,
          cursor: cursor,
          limit: 200,
          order: 'Asc',
        );
        for (final node in page.items) {
          if (node.name == part) {
            foundEntry = true;
            foundDirectory = node.isDir;
            break;
          }
        }
        cursor = foundEntry || !page.hasMore ? null : page.nextCursor;
      } while (cursor != null);
      if (!foundDirectory) {
        if (foundEntry) {
          throw Exception(
            'Destination path "${joinPath(current, part)}" exists but is not a folder.',
          );
        }
        // The selected destination (or one of its parent folders) is new.
        // The apply phase creates it recursively before uploading any files.
        return false;
      }
      current = joinPath(current, part);
    }
    if (profile.remoteDir == '/') {
      await v.list(profile.pointId, '/', limit: 1, order: 'Asc');
    }
    return true;
  }

  // Lists one remote folder; returns its sub-folders so the walk can go level by
  // level with several folders in flight instead of strictly one at a time.
  Future<List<({String dir, String rel})>> listRemote(
    String dir,
    String relBase,
  ) async {
    final subs = <({String dir, String rel})>[];
    String? cursor;
    do {
      _throwIfCancelled(cancel);
      final page = await v.list(
        profile.pointId,
        dir,
        cursor: cursor,
        limit: 200,
        order: 'Asc',
      );
      for (final n in page.items) {
        final rel = relBase.isEmpty ? n.name : '$relBase/${n.name}';
        remote.add(
          SyncSourceEntry(
            relative: rel,
            size: n.bytes,
            modified: n.modified ?? DateTime.fromMillisecondsSinceEpoch(0),
            isDir: n.isDir,
            location: joinPath(dir, n.name),
          ),
        );
        if (n.isDir) subs.add((dir: joinPath(dir, n.name), rel: rel));
      }
      cursor = page.hasMore ? page.nextCursor : null;
    } while (cursor != null);
    return subs;
  }

  Future<void> walkRemote(String rootDir, String rootRel) async {
    var level = [(dir: rootDir, rel: rootRel)];
    while (level.isNotEmpty) {
      final next = <({String dir, String rel})>[];
      for (var i = 0; i < level.length; i += 4) {
        _throwIfCancelled(cancel);
        final chunk = level.skip(i).take(4);
        final results = await Future.wait(
          chunk.map((d) => listRemote(d.dir, d.rel)),
        );
        for (final r in results) {
          next.addAll(r);
        }
        status.scannedDestination = remote.length;
        onProgress?.call(status);
      }
      level = next;
    }
  }

  final destinationExists = await validateDestinationRoot();
  if (destinationExists) {
    await walkRemote(profile.remoteDir, '');
  }
  _throwIfCancelled(cancel);
  status.scannedDestination = remote.length;
  status.phase = 'Comparing';
  await status.save(prefs, profile.id);
  onProgress?.call(status);

  final plan = planSyncChanges(
    local: local,
    remote: remote,
    manifest: manifest,
    deleteExtras: profile.deleteExtras,
    mode: profile.mode,
    excludes: syncExcludes,
    localHashes: sourceHashes,
    forceFullVerify: manifestCorrupt,
    conflictSuffix: DateTime.now().toUtc().toIso8601String().replaceAll(
      RegExp(r'[^0-9A-Za-z]+'),
      '-',
    ),
  );
  final changes = plan.changes;
  final sourceFileCount = local.where((e) => !e.isDir).length;
  final plannedFileChanges = plan.uploads.length;

  status
    ..totalFiles = sourceFileCount
    ..totalBytes = local.where((e) => !e.isDir).fold(0, (a, e) => a + e.size)
    ..newFiles = changes.where((x) => x.kind == SyncChangeKind.add).length
    ..updatedFiles = changes
        .where(
          (x) =>
              x.kind == SyncChangeKind.update ||
              (x.kind == SyncChangeKind.replace && x.source?.isDir == false),
        )
        .length
    ..deletedFiles = changes
        .where((x) => x.kind == SyncChangeKind.delete)
        .length
    ..unchangedFiles = sourceFileCount - plannedFileChanges
    ..bytesTotal = changes
        .where(
          (x) =>
              x.kind != SyncChangeKind.delete && x.kind != SyncChangeKind.mkdir,
        )
        .fold(0, (a, x) => a + x.bytes)
    ..phase = 'Ready'
    ..running = false;

  await status.save(prefs, profile.id);
  onProgress?.call(status);
  return SyncPlan(
    changes,
    sourceFiles: local.length,
    destinationFiles: remote.length,
    sourceEntries: local,
    sourceHashes: sourceHashes,
  );
}

Future<void> applySyncPlan(
  ApiClient api,
  SyncProfile profile,
  SyncPlan plan,
  SharedPreferences prefs, {
  void Function(SyncRunStatus)? onProgress,
  CancelToken? cancel,
}) async {
  try {
    await _applySyncPlan(
      api,
      profile,
      plan,
      prefs,
      onProgress: onProgress,
      cancel: cancel,
    );
  } catch (error) {
    await _recordSyncFailure(prefs, profile, error, onProgress: onProgress);
    rethrow;
  }
}

Future<void> _applySyncPlan(
  ApiClient api,
  SyncProfile profile,
  SyncPlan plan,
  SharedPreferences prefs, {
  void Function(SyncRunStatus)? onProgress,
  CancelToken? cancel,
}) async {
  final source = openSyncSource(
    SyncSourceInfo(
      kind: profile.sourceKind,
      location: profile.sourceLocation,
      label: profile.sourceLabel,
    ),
  );
  final v = Vaulton(api);
  final status = SyncRunStatus(
    running: true,
    phase: 'Preparing',
    startedAt: DateTime.now().millisecondsSinceEpoch,
    totalFiles: plan.sourceFiles,
    totalBytes: plan.uploadBytes,
    bytesTotal: plan.uploadBytes + plan.downloadBytes,
    newFiles: plan.newFiles,
    updatedFiles: plan.updatedFiles,
    deletedFiles: plan.deletedFiles,
  );
  await status.save(prefs, profile.id);
  onProgress?.call(status);

  // Always create the configured destination root, even when the source is empty.
  if (profile.remoteDir != '/') {
    await v.mkdir(profile.pointId, profile.remoteDir);
  }

  final dirs = plan.directories.toList()
    ..sort(
      (a, b) => a.path.split('/').length.compareTo(b.path.split('/').length),
    );

  for (final x in dirs) {
    _throwIfCancelled(cancel);
    status.phase = 'Creating Folders';
    status.current = x.path;
    final remote = joinPath(profile.remoteDir, x.path);
    if (x.kind == SyncChangeKind.replace)
      await v.deleteEntry(profile.pointId, remote);
    await v.mkdir(profile.pointId, remote);
    status.completed++;
    await status.save(prefs, profile.id);
    onProgress?.call(status);
  }

  final manifestLoad = await _loadManifest(prefs, profile.id);
  final manifest = manifestLoad.entries;
  final changedPaths = {for (final x in plan.changes) x.path};
  final remoteByPath = {
    for (final e in plan.remoteEntries)
      if (e.relative.isNotEmpty) e.relative: e,
  };
  // Files verified unchanged are recorded up front so an interrupted run
  // never has to re-check them.
  for (final entry in plan.sourceEntries.where(
    (e) =>
        !e.isDir &&
        !changedPaths.contains(e.relative) &&
        !isExcludedSyncPath(e.relative),
  )) {
    final remote = remoteByPath[entry.relative];
    manifest[entry.relative] = SyncManifestEntry(
      size: entry.size,
      modified: entry.modified.millisecondsSinceEpoch,
      hash: plan.sourceHashes[entry.relative] ?? entry.hash,
      remoteSize: remote?.size,
      remoteModified: remote?.modified.millisecondsSinceEpoch,
    );
  }
  var lastManifestSave = DateTime.now();
  var lastStatusSave = DateTime.fromMillisecondsSinceEpoch(0);
  Future<void> flushManifest({bool force = false}) async {
    if (!force &&
        DateTime.now().difference(lastManifestSave) <
            const Duration(seconds: 3))
      return;
    lastManifestSave = DateTime.now();
    await _saveManifest(prefs, profile.id, manifest);
  }

  Future<void> flushStatus({bool force = false}) async {
    onProgress?.call(status);
    if (!force &&
        DateTime.now().difference(lastStatusSave) <
            const Duration(milliseconds: 750))
      return;
    lastStatusSave = DateTime.now();
    await status.save(prefs, profile.id);
  }

  await _saveManifest(prefs, profile.id, manifest);

  final actions = plan.changes
      .where(
        (x) =>
            x.kind == SyncChangeKind.add ||
            x.kind == SyncChangeKind.update ||
            (x.kind == SyncChangeKind.replace && x.source?.isDir == false),
      )
      .toList();
  final transfer = TransferEngine(api);

  try {
    var next = 0;
    Object? failure;
    Future<void> worker() async {
      while (failure == null) {
        _throwIfCancelled(cancel);
        final i = next++;
        if (i >= actions.length) return;
        final x = actions[i];
        try {
          final src = x.source!;
          status.phase = x.kind == SyncChangeKind.add
              ? 'Uploading New Files'
              : 'Updating Files';
          status.current = x.path;
          final remote = joinPath(profile.remoteDir, x.path);
          if (x.kind == SyncChangeKind.replace)
            await v.deleteEntry(profile.pointId, remote);
          var verified = false;
          Node? verifiedNode;
          for (var attempt = 0; attempt < 2 && !verified; attempt++) {
            _throwIfCancelled(cancel);
            final stream = await source.openRead(src);
            var sentSoFar = 0;
            void report(int sent) {
              // Retries can report a lower count; keep each file monotonic.
              if (sent > sentSoFar) {
                status.bytesDone += sent - sentSoFar;
                sentSoFar = sent;
              }
              onProgress?.call(status);
            }

            if (src.size >= 4 * 1024 * 1024) {
              await transfer.uploadStreamResumable(
                pointId: profile.pointId,
                remotePath: remote,
                stream: stream,
                size: src.size,
                overwrite: true,
                onProgress: (sent, _) => report(sent),
                cancel: cancel,
              );
            } else {
              await transfer.uploadStream(
                pointId: profile.pointId,
                remotePath: remote,
                stream: stream,
                size: src.size,
                overwrite: true,
                onProgress: (sent, _) => report(sent),
                cancel: cancel,
              );
            }
            if (attempt == 0 && src.size > sentSoFar) {
              status.bytesDone += src.size - sentSoFar;
            }
            // Verify the stored object size immediately: a truncated upload or
            // proxy-side failure must be retried, not recorded as complete.
            final remoteNode = await v.metadata(profile.pointId, remote);
            verified = !remoteNode.isDir && remoteNode.bytes == src.size;
            if (verified) verifiedNode = remoteNode;
          }
          if (!verified) {
            throw SyncException(
              SyncErrorKind.destinationUnavailable,
              'Uploaded file size did not match ${src.size} bytes for ${x.path}.',
            );
          }
          final digest = await source.hash(src);
          manifest[x.path] = SyncManifestEntry(
            size: src.size,
            modified: src.modified.millisecondsSinceEpoch,
            hash: digest ?? src.hash,
            remoteSize: verifiedNode?.bytes ?? src.size,
            remoteModified: verifiedNode?.modified?.millisecondsSinceEpoch,
          );
          status.completed++;
          await flushManifest();
          await flushStatus();
        } catch (e) {
          failure ??= e;
          rethrow;
        }
      }
    }

    await Future.wait(
      List.generate(actions.length < 3 ? actions.length : 3, (_) => worker()),
    );
    if (failure != null) throw failure!;
  } finally {
    // Persist whatever finished, even on failure or cancel.
    await _saveManifest(prefs, profile.id, manifest);
  }

  // Two-way: download remote changes and apply local deletions.
  for (final x in plan.localDeletes) {
    _throwIfCancelled(cancel);
    final entries = plan.sourceEntries.where((e) => e.relative == x.path);
    if (entries.isEmpty) continue;
    status.phase = 'Removing Local Deleted Files';
    status.current = x.path;
    await source.delete(entries.first);
    manifest.remove(x.path);
    status.completed++;
    await flushManifest(force: true);
    await flushStatus(force: true);
  }

  for (final x in plan.downloads) {
    _throwIfCancelled(cancel);
    if (!source.supportsWrite) {
      throw const SyncSourceUnavailableException(
        'Downloading remote changes into this source folder is not supported.',
      );
    }
    final remoteEntry = x.remote!;
    status.phase = 'Downloading Remote Changes';
    status.current = x.path;
    final response = await api.dio.get<ResponseBody>(
      '/files/${profile.pointId}/content',
      queryParameters: {'path': remoteEntry.location},
      options: Options(responseType: ResponseType.stream),
      cancelToken: cancel,
    );
    await source.write(x.path, response.data!.stream);
    final writtenMeta = await v.metadata(profile.pointId, remoteEntry.location);
    if (writtenMeta.bytes != remoteEntry.size) {
      throw const SyncException(
        SyncErrorKind.destinationUnavailable,
        'Downloaded remote file size changed during transfer.',
      );
    }
    final localEntry = SyncSourceEntry(
      relative: x.path,
      size: remoteEntry.size,
      modified: remoteEntry.modified,
      isDir: false,
      location: source.locationFor(x.path),
    );
    final localHash = await source.hash(localEntry);
    final sameRemotePath =
        remoteEntry.location == joinPath(profile.remoteDir, x.path);
    if (sameRemotePath) {
      manifest[x.path] = SyncManifestEntry(
        size: remoteEntry.size,
        modified: remoteEntry.modified.millisecondsSinceEpoch,
        hash: localHash,
        remoteSize: remoteEntry.size,
        remoteModified: remoteEntry.modified.millisecondsSinceEpoch,
      );
    }
    status.bytesDone += remoteEntry.size;
    status.completed++;
    await flushManifest(force: true);
    await flushStatus(force: true);
  }

  final deletes = plan.deletes.toList()
    ..sort(
      (a, b) => b.path.split('/').length.compareTo(a.path.split('/').length),
    );

  for (final x in deletes) {
    _throwIfCancelled(cancel);
    status.phase = 'Removing Destination Extras';
    status.current = x.path;
    await v.deleteEntry(profile.pointId, joinPath(profile.remoteDir, x.path));
    status.completed++;
    await status.save(prefs, profile.id);
    onProgress?.call(status);
  }

  final downloadedPaths = {
    for (final x in plan.downloads)
      if (x.remote!.location == joinPath(profile.remoteDir, x.path)) x.path,
  };
  final deletedLocalPaths = {for (final x in plan.localDeletes) x.path};
  manifest.removeWhere(
    (k, _) =>
        deletedLocalPaths.contains(k) ||
        !(plan.sourceEntries.any((e) => e.relative == k && !e.isDir) ||
            downloadedPaths.contains(k)),
  );
  await _saveManifest(prefs, profile.id, manifest);

  status
    ..running = false
    ..phase = 'Complete'
    ..current = null
    ..message = 'Destination now matches the source.'
    ..finishedAt = DateTime.now().millisecondsSinceEpoch;
  await status.save(prefs, profile.id);
  onProgress?.call(status);
}

bool _sameMeta(SyncManifestEntry prev, SyncSourceEntry e, [String? localHash]) {
  if (prev.size != e.size) return false;
  if (prev.hash != null && localHash != null) return prev.hash == localHash;
  final m = e.modified.millisecondsSinceEpoch;
  // Some SAF providers report 0 or second-truncated times; without a stored
  // content hash these cannot prove equality, so re-check/upload the file.
  if (prev.modified == 0 || m == 0) return false;
  if ((prev.modified - m).abs() < 2000) return false;
  return true;
}

void _throwIfCancelled(CancelToken? cancel) {
  if (cancel?.isCancelled == true) {
    throw const SyncCancelledException();
  }
}

Future<int> calculateNextSyncRun(
  ApiClient api,
  SyncProfile profile, {
  int fallbackDelayMs = 3600000,
}) async {
  try {
    final occurrences = await Vaulton(api)
        .previewCron(profile.cron, tz: profile.timeZone, count: 1);
    if (occurrences.isNotEmpty) return occurrences.first.millisecondsSinceEpoch;
  } catch (_) {}
  return DateTime.now().millisecondsSinceEpoch + fallbackDelayMs;
}

Future<void> runScheduledSync(
  ApiClient api,
  SharedPreferences prefs,
  SyncProfile profile, {
  void Function(SyncRunStatus)? onProgress,
  bool force = false,
}) async {
  if (!profile.enabled && !force) return;
  final now = DateTime.now().millisecondsSinceEpoch;
  if (!force && profile.nextRun > 0 && now < profile.nextRun) return;

  // Syncs for one profile must never overlap, even across isolates or the
  // background worker. The persisted lease renews via heartbeat and expires
  // quickly if the process dies, replacing the old fixed three-hour lock.
  final lease = await SyncLeaseManager.acquire(prefs, profile.id);
  if (lease == null) {
    profile.nextRun = profile.skipIfRunning
        ? await calculateNextSyncRun(api, profile)
        : now + const Duration(minutes: 1).inMilliseconds;
    final profiles = SyncProfile.loadAll(prefs);
    final index = profiles.indexWhere((item) => item.id == profile.id);
    if (index >= 0) {
      profiles[index].nextRun = profile.nextRun;
      await SyncProfile.saveAll(prefs, profiles);
    }
    return;
  }
  final heartbeat = Timer.periodic(const Duration(seconds: 30), (_) {
    SyncLeaseManager.heartbeat(prefs, profile.id, lease).catchError((_) {});
  });

  try {
    final plan = await buildSyncPlan(
      api,
      profile,
      prefs,
      onProgress: onProgress,
      gate: (hasChanges) async {
        if (!hasChanges) return 'No changes since last sync.';
        if (await WakeService.ensureReady(api, allowWake: false)) return null;
        if (!profile.wakeServer) {
          return 'Server is asleep and waking is turned off for this sync. Skipped.';
        }
        if (await WakeService.ensureReady(api)) return null;
        throw ApiException('Vaulton server could not be reached or woken.');
      },
    );
    if (plan.skipReason == null) {
      await applySyncPlan(api, profile, plan, prefs, onProgress: onProgress);
      profile.lastRun = DateTime.now().millisecondsSinceEpoch;
    } else if (plan.skipReason == 'No changes since last sync.') {
      profile.lastRun = DateTime.now().millisecondsSinceEpoch;
    }
    profile.nextRun = await calculateNextSyncRun(api, profile);
  } catch (e) {
    final failure = _classifySyncError(e);
    await failure.status.save(prefs, profile.id);
    // Source unavailability is temporary: pause/retry, never permanently
    // disable the profile. The status message already explains the pause.
    profile.nextRun = await calculateNextSyncRun(api, profile);
  } finally {
    heartbeat.cancel();
    await SyncLeaseManager.release(prefs, profile.id, lease);
  }

  final profiles = SyncProfile.loadAll(prefs);
  final i = profiles.indexWhere((x) => x.id == profile.id);
  if (i >= 0) {
    profiles[i]
      ..enabled = profile.enabled
      ..lastRun = profile.lastRun
      ..nextRun = profile.nextRun;
  }
  await SyncProfile.saveAll(prefs, profiles);
}
