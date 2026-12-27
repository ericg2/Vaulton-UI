import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import 'api_client.dart';

/// A non-sensitive invalidation pushed by the API's `/events/stream` SSE endpoint.
class UiInvalidation {
  const UiInvalidation(this.type, this.scopes);

  /// Event name, for example `refresh` or the local synthetic `connected`.
  final String type;

  /// UI areas whose cached data should be reloaded.
  final Set<String> scopes;

  bool hasScope(String scope) => scopes.contains(scope);
}

/// One parsed Server-Sent Events frame.
class SseFrame {
  const SseFrame({this.event, required this.data});
  final String? event;
  final String data;
}

/// Incremental SSE line parser shared by the event stream service and tests.
class SseParser {
  String? _event;
  final List<String> _data = [];

  /// Consumes one line (without its line ending) and returns any completed frames.
  List<SseFrame> addLine(String line) {
    if (line.endsWith('\r')) line = line.substring(0, line.length - 1);
    if (line.isEmpty) return _dispatch();
    if (line.startsWith(':')) return const [];

    int colon = line.indexOf(':');
    String field;
    String value;
    if (colon < 0) {
      field = line;
      value = '';
    } else {
      field = line.substring(0, colon);
      value = line.substring(colon + 1);
      if (value.startsWith(' ')) value = value.substring(1);
    }

    switch (field) {
      case 'event':
        _event = value;
      case 'data':
        _data.add(value);
      // `id`, `retry` and unknown fields are intentionally ignored.
    }
    return const [];
  }

  List<SseFrame> _dispatch() {
    if (_event == null && _data.isEmpty) return const [];
    SseFrame frame = SseFrame(event: _event, data: _data.join('\n'));
    _event = null;
    _data.clear();
    return [frame];
  }
}

/// Opens the authenticated API event stream, reconnects with bounded backoff,
/// and exposes scoped invalidations as a broadcast stream.
class EventStreamService {
  EventStreamService(this._api);

  final ApiClient _api;
  final StreamController<UiInvalidation> _controller =
      StreamController<UiInvalidation>.broadcast();

  StreamSubscription<String>? _lines;
  CancelToken? _cancel;
  Timer? _retry;
  bool _started = false;
  bool _closed = false;
  bool _connecting = false;
  int _attempt = 0;

  /// Invalidations from the server plus a synthetic `connected` event after
  /// every successful (re)connect so pages can catch up on missed updates.
  Stream<UiInvalidation> get events => _controller.stream;

  /// Starts the single shared connection if the user is signed in.
  void start() {
    if (_started || _closed) return;
    _started = true;
    if (_api.session.isSignedIn) unawaited(_connect());
  }

  Future<void> _connect() async {
    if (_closed || _connecting || !_api.session.isSignedIn) return;
    _connecting = true;
    CancelToken cancel = CancelToken();
    _cancel = cancel;
    try {
      final response = await _api.dio.get<ResponseBody>(
        '/events/stream',
        cancelToken: cancel,
        options: Options(
          responseType: ResponseType.stream,
          headers: const {'Accept': 'text/event-stream'},
        ),
      );
      if (_closed || cancel.isCancelled) {
        cancel.cancel('Event stream closed');
        return;
      }
      final body = response.data;
      if (body == null) throw StateError('The event stream returned no body.');

      _attempt = 0;
      final parser = SseParser();
      _lines = utf8.decoder
          .bind(body.stream)
          .transform(const LineSplitter())
          .listen(
            (line) {
              for (final frame in parser.addLine(line)) {
                _emit(frame);
              }
            },
            onError: (Object _, StackTrace __) => _disconnected(),
            onDone: _disconnected,
            cancelOnError: true,
          );
      if (!_closed) {
        _controller.add(const UiInvalidation('connected', <String>{}));
      }
    } catch (_) {
      _disconnected();
    } finally {
      _connecting = false;
    }
  }

  void _disconnected() {
    if (_closed) return;
    _lines?.cancel();
    _lines = null;
    if (_retry != null || !_api.session.isSignedIn) return;
    int seconds = 1 << (_attempt < 5 ? _attempt : 5);
    if (seconds > 30) seconds = 30;
    _attempt++;
    _retry = Timer(Duration(seconds: seconds), () {
      _retry = null;
      unawaited(_connect());
    });
  }

  void _emit(SseFrame frame) {
    String type = frame.event ?? 'message';
    Set<String> scopes = <String>{};
    if (frame.data.isNotEmpty) {
      try {
        Object? decoded = jsonDecode(frame.data);
        if (decoded is Map && decoded['scopes'] is List) {
          scopes = (decoded['scopes'] as List)
              .whereType<String>()
              .where((s) => s.isNotEmpty)
              .toSet();
        }
        if (decoded is Map &&
            decoded['type'] is String &&
            frame.event == null) {
          type = decoded['type'] as String;
        }
      } catch (_) {
        // Ignore malformed frames; the next valid event still triggers reloads.
      }
    }
    if (!_controller.isClosed) {
      _controller.add(UiInvalidation(type, scopes));
    }
  }

  /// Closes the stream and cancels reconnect timers. Safe to call more than once.
  void dispose() {
    if (_closed) return;
    _closed = true;
    _retry?.cancel();
    _retry = null;
    _cancel?.cancel('Event stream closed');
    _cancel = null;
    _lines?.cancel();
    _lines = null;
    _controller.close();
  }
}
