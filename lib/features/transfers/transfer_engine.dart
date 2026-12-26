import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../core/api_client.dart';
import '../../core/util.dart';
import '../../platform/local_files.dart';
import 'transfer_models.dart';

class TransferEngine {
  TransferEngine(this.api);
  final ApiClient api;
  final Set<String> _knownDirs = {};

  Future<void> ensureDirs(String pointId, String dir) async {
    if (dir == '/' || dir.isEmpty) return;
    var cur = '';
    for (final seg in dir.split('/').where((s) => s.isNotEmpty)) {
      cur = '$cur/$seg';
      final key = '$pointId|$cur';
      if (_knownDirs.contains(key)) continue;
      try {
        await api.dio.post('/files/$pointId/directories', data: {'path': cur});
      } on DioException catch (e) {
        // 409 means the folder already exists. Anything else (auth, network,
        // server error) must fail the transfer instead of being cached as done.
        if (e.response?.statusCode != 409) rethrow;
      }
      _knownDirs.add(key);
    }
  }

  Future<void> upload(
    TransferTask t, {
    Uint8List? bytes,
    required void Function(int sent, int total) onProgress,
    CancelToken? cancel,
  }) async {
    try {
      await ensureDirs(t.pointId, parentPath(t.remotePath));
      final q = {'path': t.remotePath, 'overwrite': t.overwrite};
      if (bytes != null) {
        await api.dio.put(
          '/files/${t.pointId}/content',
          queryParameters: q,
          data: bytes,
          options: Options(contentType: 'application/octet-stream'),
          onSendProgress: onProgress,
          cancelToken: cancel,
        );
      } else {
        final len = await localFiles.length(t.localPath!);
        if (len < 0) throw ApiException('Local file no longer exists');
        await api.dio.put(
          '/files/${t.pointId}/content',
          queryParameters: q,
          data: localFiles.openRead(t.localPath!),
          options: Options(
            contentType: 'application/octet-stream',
            headers: {Headers.contentLengthHeader: len},
          ),
          onSendProgress: onProgress,
          cancelToken: cancel,
        );
      }
    } catch (e) {
      throw ApiException.from(e);
    }
  }

  Future<void> uploadStream({
    required String pointId,
    required String remotePath,
    required Stream<List<int>> stream,
    required int size,
    bool overwrite = true,
    void Function(int sent, int total)? onProgress,
    CancelToken? cancel,
  }) async {
    try {
      await ensureDirs(pointId, parentPath(remotePath));
      await api.dio.put(
        '/files/$pointId/content',
        queryParameters: {'path': remotePath, 'overwrite': overwrite},
        data: stream,
        options: Options(
          contentType: 'application/octet-stream',
          headers: {Headers.contentLengthHeader: size},
        ),
        onSendProgress: onProgress,
        cancelToken: cancel,
      );
    } catch (e) {
      throw ApiException.from(e);
    }
  }

  /// Uploads [stream] in bounded chunks through a server-side resumable
  /// session. Each chunk retries from the server's acknowledged offset, so a
  /// dropped connection or lost response does not restart the whole file.
  Future<void> uploadStreamResumable({
    required String pointId,
    required String remotePath,
    required Stream<List<int>> stream,
    required int size,
    bool overwrite = true,
    int chunkSize = 4 * 1024 * 1024,
    void Function(int sent, int total)? onProgress,
    CancelToken? cancel,
  }) async {
    Future<void> throwIfCancelled() async {
      if (cancel?.isCancelled == true) {
        throw DioException(
          requestOptions: RequestOptions(path: ''),
          type: DioExceptionType.cancel,
        );
      }
    }

    String? uploadId;
    try {
      await ensureDirs(pointId, parentPath(remotePath));
      await throwIfCancelled();
      final begin = await api.dio.post<Map<String, dynamic>>(
        '/files/$pointId/uploads',
        data: {'path': remotePath, 'overwrite': overwrite, 'size': size},
        cancelToken: cancel,
      );
      uploadId = begin.data!['uploadId'] as String;
      var acknowledged = (begin.data!['offset'] as num?)?.toInt() ?? 0;
      onProgress?.call(acknowledged, size);

      final iterator = StreamIterator<List<int>>(stream);
      var streamDone = false;
      // Simple exact-chunk reader that keeps leftover bytes across iterations.
      var tail = <int>[];
      while (true) {
        final builder = BytesBuilder(copy: false);
        if (tail.isNotEmpty) {
          final take = tail.length <= chunkSize ? tail.length : chunkSize;
          builder.add(tail.sublist(0, take));
          tail = take == tail.length ? <int>[] : tail.sublist(take);
        }
        while (builder.length < chunkSize && !streamDone) {
          await throwIfCancelled();
          if (!await iterator.moveNext()) {
            streamDone = true;
            break;
          }
          final data = iterator.current;
          final room = chunkSize - builder.length;
          if (data.length <= room) {
            builder.add(data);
          } else {
            builder.add(data.sublist(0, room));
            tail = data.sublist(room);
            break;
          }
        }
        final chunk = builder.takeBytes();
        if (chunk.isEmpty) break;
        final chunkStart = acknowledged;
        final chunkEnd = chunkStart + chunk.length;
        var serverOffset = chunkStart;
        var attempt = 0;
        while (serverOffset < chunkEnd) {
          await throwIfCancelled();
          try {
            final response = await api.dio.put<Map<String, dynamic>>(
              '/files/$pointId/uploads/$uploadId',
              queryParameters: {'offset': serverOffset},
              data: chunk.sublist(serverOffset - chunkStart),
              options: Options(
                contentType: 'application/octet-stream',
                headers: {Headers.contentLengthHeader: chunkEnd - serverOffset},
              ),
              onSendProgress: (sent, _) {
                if (serverOffset + sent > acknowledged) {
                  onProgress?.call(serverOffset + sent, size);
                }
              },
              cancelToken: cancel,
            );
            serverOffset =
                (response.data!['offset'] as num?)?.toInt() ?? chunkEnd;
            acknowledged = serverOffset;
            onProgress?.call(acknowledged, size);
            attempt = 0;
          } catch (error) {
            if (cancel?.isCancelled == true ||
                (error is DioException && CancelToken.isCancel(error))) {
              rethrow;
            }
            attempt++;
            if (attempt > 5) rethrow;
            await Future<void>.delayed(Duration(milliseconds: 250 * attempt));
            try {
              final status = await api.dio.get<Map<String, dynamic>>(
                '/files/$pointId/uploads/$uploadId',
                cancelToken: cancel,
              );
              final remoteOffset =
                  (status.data!['offset'] as num?)?.toInt() ?? serverOffset;
              if (remoteOffset >= chunkStart && remoteOffset <= chunkEnd) {
                serverOffset = remoteOffset;
                acknowledged = remoteOffset;
              }
            } catch (_) {
              // Keep retrying this in-memory chunk from the last offset.
            }
          }
        }
      }
      await throwIfCancelled();
      await api.dio.post<void>(
        '/files/$pointId/uploads/$uploadId/complete',
        cancelToken: cancel,
      );
      uploadId = null;
    } catch (e) {
      final id = uploadId;
      if (id != null) {
        try {
          await api.dio.delete<void>('/files/$pointId/uploads/$id');
        } catch (_) {}
      }
      throw ApiException.from(e);
    }
  }

  String _contentUrl(TransferTask t) => t.snapshotId != null
      ? '/repos/${t.pointId}/snapshots/${Uri.encodeComponent(t.snapshotId!)}/content'
      : '/files/${t.pointId}/content';

  Future<void> download(
    TransferTask t, {
    required void Function(int received, int total) onProgress,
    CancelToken? cancel,
  }) async {
    try {
      if (!localFiles.supportsFilesystem) {
        final r = await api.dio.get<List<int>>(
          _contentUrl(t),
          queryParameters: {'path': t.remotePath},
          options: Options(responseType: ResponseType.bytes),
          onReceiveProgress: onProgress,
          cancelToken: cancel,
        );
        await localFiles.saveBytes(t.name, Uint8List.fromList(r.data!));
        return;
      }
      final path = t.localPath!;
      await localFiles.ensureParent(path);
      var have = await localFiles.length(path);
      if (have < 0) have = 0;
      if (t.total > 0 && have > t.total) {
        await localFiles.delete(path);
        have = 0;
      }
      if (t.total > 0 && have == t.total) {
        onProgress(have, t.total);
        return;
      }
      final r = await api.dio.get<ResponseBody>(
        _contentUrl(t),
        queryParameters: {'path': t.remotePath},
        options: Options(
          responseType: ResponseType.stream,
          headers: have > 0 ? {'Range': 'bytes=$have-'} : null,
          validateStatus: (s) => s == 200 || s == 206 || s == 416,
        ),
        cancelToken: cancel,
      );
      if (r.statusCode == 416) return;
      final append = r.statusCode == 206 && have > 0;
      var received = append ? have : 0;
      final len = int.tryParse(r.headers.value('content-length') ?? '') ?? 0;
      final total = t.total > 0 ? t.total : len + (append ? have : 0);
      final sink = localFiles.openWrite(path, append: append);
      try {
        await for (final chunk in r.data!.stream) {
          sink.add(chunk);
          received += chunk.length;
          onProgress(received, total);
        }
      } finally {
        await sink.close();
      }
    } catch (e) {
      throw ApiException.from(e);
    }
  }
}
