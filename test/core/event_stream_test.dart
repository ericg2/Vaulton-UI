import 'package:flutter_test/flutter_test.dart';
import 'package:vaulton/core/event_stream.dart';

void main() {
  group('SSE parser', () {
    test('parses named refresh event with JSON data', () {
      SseParser parser = SseParser();

      expect(parser.addLine('event: refresh'), isEmpty);
      expect(
        parser.addLine('data: {"type":"refresh","scopes":["jobs"]}'),
        isEmpty,
      );
      List<SseFrame> frames = parser.addLine('');

      expect(frames, hasLength(1));
      expect(frames.single.event, 'refresh');
      expect(frames.single.data, '{"type":"refresh","scopes":["jobs"]}');
    });

    test('ignores comments and handles multi-line data', () {
      SseParser parser = SseParser();

      expect(parser.addLine(': connected'), isEmpty);
      expect(parser.addLine('data: first'), isEmpty);
      expect(parser.addLine('data: second'), isEmpty);
      List<SseFrame> frames = parser.addLine('');

      expect(frames.single.event, isNull);
      expect(frames.single.data, 'first\nsecond');
    });

    test('handles CRLF lines and blank separators without dropping data', () {
      SseParser parser = SseParser();

      parser.addLine('event: refresh\r');
      parser.addLine('data: x\r');
      List<SseFrame> frames = parser.addLine('\r');

      expect(frames.single.event, 'refresh');
      expect(frames.single.data, 'x');
      expect(parser.addLine(''), isEmpty);
    });
  });

  test('scoped invalidation exposes its scopes', () {
    const invalidation = UiInvalidation('refresh', {'jobs', 'dashboard'});
    expect(invalidation.hasScope('jobs'), isTrue);
    expect(invalidation.hasScope('storage'), isFalse);
  });
}
