import 'package:dio/dio.dart';

import 'sync_errors.dart';

class SyncSourceInfo {
  const SyncSourceInfo({
    required this.kind,
    required this.location,
    required this.label,
  });
  final String kind, location, label;
}

class SyncSourceEntry {
  const SyncSourceEntry({
    required this.relative,
    required this.size,
    required this.modified,
    required this.isDir,
    required this.location,
    this.hash,
  });
  final String relative, location;
  final int size;
  final DateTime modified;
  final bool isDir;
  final String? hash;
}

abstract class SyncSource {
  Future<List<SyncSourceEntry>> scan({
    CancelToken? cancel,
    void Function(SyncSourceEntry)? onEntry,
    void Function(String relative)? onDirectory,
  });
  Future<Stream<List<int>>> openRead(SyncSourceEntry entry);
  Future<void> delete(SyncSourceEntry entry);
  Future<String?> hash(SyncSourceEntry entry) => Future.value(null);
  bool get supportsWrite => false;
  String locationFor(String relative) => relative;
  Future<void> write(String relative, Stream<List<int>> data) =>
      throw const SyncSourceUnavailableException(
        'Local folders are unavailable in the browser.',
      );
}

Future<SyncSourceInfo?> pickSyncSource() async => null;
SyncSource openSyncSource(SyncSourceInfo info) =>
    throw UnsupportedError('Local folders are unavailable in the browser.');
