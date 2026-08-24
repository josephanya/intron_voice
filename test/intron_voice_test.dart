import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';

import 'package:intron_voice/intron_voice.dart';

void main() {
  test('package imports and public barrel exports compile', () {
    final config = IntronClientConfig(apiKey: 'test-development-key');
    final client = IntronClient(config: config);

    expect(client.config, same(config));
    expect(client.clock, isA<IntronClock>());
    expect(IntronApiException('safe'), isA<Exception>());
    expect(IntronAuthenticationException('safe'), isA<IntronApiException>());
    expect(IntronRateLimitException('safe'), isA<IntronApiException>());
    expect(IntronProtocolException('safe'), isA<IntronApiException>());
    expect(IntronTransportException('safe'), isA<IntronApiException>());
    expect(IntronRequestCancelledException('safe'), isA<IntronApiException>());
  });

  test('client can be constructed with injectable dependencies', () {
    final httpTransport = _FakeHttpTransport();
    final webSocketTransport = _FakeWebSocketTransport();
    final logger = _CollectingLogger();

    final client = IntronClient(
      config: IntronClientConfig(apiKey: 'test-development-key'),
      httpTransport: httpTransport,
      webSocketTransport: webSocketTransport,
      clock: _FakeClock(DateTime.utc(2026, 1, 1)),
      logger: logger,
    );

    expect(client.httpTransport, same(httpTransport));
    expect(client.webSocketTransport, same(webSocketTransport));
    expect(client.logger, isA<RedactingIntronLogger>());
  });

  test('logger redacts authorization and api key values', () {
    final logger = _CollectingLogger();
    final redactingLogger = RedactingIntronLogger(logger);

    redactingLogger.log(
      IntronLogRecord(
        level: IntronLogLevel.info,
        message: 'Authorization: Bearer secret-token api_key=secret-api-key',
        context: const <String, Object?>{
          'Authorization': 'Bearer another-secret',
          'api_key': 'secret-api-key',
          'note': 'Bearer embedded-secret',
        },
      ),
    );

    final record = logger.records.single;
    expect(record.message, contains(IntronLogSanitizer.redactedValue));
    expect(record.message, isNot(contains('secret-token')));
    expect(record.message, isNot(contains('secret-api-key')));
    expect(record.context['Authorization'], IntronLogSanitizer.redactedValue);
    expect(record.context['api_key'], IntronLogSanitizer.redactedValue);
    expect(
      record.context['note'],
      'Bearer ${IntronLogSanitizer.redactedValue}',
    );
  });

  test('test fixtures do not contain obvious real secrets', () {
    final testDirectory = Directory('test');
    final forbiddenFragments = <String>[
      'INTRON_' 'API_KEY=',
      'Bearer ' 'intron_',
      'sk' '_live_',
      'pk' '_live_',
    ];
    final generatedSecretPattern = RegExp(
      'secret_' r'[A-Za-z0-9]{12,}',
      caseSensitive: false,
    );

    final files = testDirectory
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('_test.dart'));

    for (final file in files) {
      expect(
        forbiddenFragments.any(file.readAsStringSync().contains),
        isFalse,
        reason: '${file.path} appears to contain a real secret fixture.',
      );
      expect(
        file.readAsStringSync(),
        isNot(matches(generatedSecretPattern)),
        reason: '${file.path} appears to contain a real secret fixture.',
      );
    }
  });
}

final class _CollectingLogger implements IntronLogger {
  final List<IntronLogRecord> records = <IntronLogRecord>[];

  @override
  void log(IntronLogRecord record) {
    records.add(record);
  }
}

final class _FakeClock implements IntronClock {
  _FakeClock(this.currentTime);

  DateTime currentTime;

  @override
  Future<void> delay(Duration duration) async {
    currentTime = currentTime.add(duration);
  }

  @override
  DateTime now() => currentTime;
}

final class _FakeHttpTransport implements IntronHttpTransport {
  @override
  Future<void> close() async {}

  @override
  Future<IntronHttpResponse> send(IntronHttpRequest request) async {
    return IntronHttpResponse(
      statusCode: 200,
      headers: const <String, String>{},
      body: Uint8List(0),
    );
  }
}

final class _FakeWebSocketTransport implements IntronWebSocketTransport {
  @override
  Future<IntronWebSocketConnection> connect(
    IntronWebSocketRequest request,
  ) async {
    return _FakeWebSocketConnection();
  }
}

final class _FakeWebSocketConnection implements IntronWebSocketConnection {
  @override
  Stream<Object> get messages => const Stream<Object>.empty();

  @override
  void addBytes(Uint8List bytes) {}

  @override
  void addText(String message) {}

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {}
}
