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
    expect(IntronTimeoutException('safe'), isA<IntronApiException>());
    expect(IntronTransportException('safe'), isA<IntronApiException>());
    expect(IntronRequestCancelledException('safe'), isA<IntronApiException>());
  });

  test('empty credentials are rejected without exposing credential values', () {
    expect(
      () => IntronClientConfig(apiKey: '   '),
      throwsA(
        isA<IntronAuthenticationException>().having(
          (error) => error.toString(),
          'message',
          isNot(contains('   ')),
        ),
      ),
    );
  });

  test('base URLs are normalized without trailing slashes', () {
    final config = IntronClientConfig(
      apiKey: 'test-development-key',
      apiBaseUrl: Uri.parse('https://infer.voice.intron.io///'),
      websocketBaseUrl: Uri.parse('wss://infer.voice.intron.io/streaming///'),
    );

    expect(config.apiBaseUrl.toString(), 'https://infer.voice.intron.io');
    expect(
      config.websocketBaseUrl.toString(),
      'wss://infer.voice.intron.io/streaming',
    );
  });

  test('configuration string never exposes static credentials', () {
    final config = IntronClientConfig(apiKey: 'test-development-key');

    expect(config.toString(), isNot(contains('test-development-key')));
    expect(config.toString(), contains('authMode: apiKey'));
  });

  test('bearer authentication header is exact for static keys', () async {
    final client = IntronClient(
      config: IntronClientConfig(apiKey: ' test-development-key '),
    );

    await expectLater(
      client.resolveAuthorizationHeaders(),
      completion(
          <String, String>{'Authorization': 'Bearer test-development-key'}),
    );
  });

  test('token provider is called for each authorization resolution', () async {
    final tokenProvider = _CountingTokenProvider();
    final client = IntronClient(
      config: IntronClientConfig(tokenProvider: tokenProvider),
    );

    await expectLater(
      client.resolveAuthorizationHeaders(),
      completion(<String, String>{'Authorization': 'Bearer token-1'}),
    );
    await expectLater(
      client.resolveAuthorizationHeaders(),
      completion(<String, String>{'Authorization': 'Bearer token-2'}),
    );
    expect(tokenProvider.callCount, 2);
  });

  test('empty token provider result is rejected safely', () async {
    final client = IntronClient(
      config: IntronClientConfig(tokenProvider: _StaticTokenProvider('   ')),
    );

    await expectLater(
      client.resolveAuthorizationHeaders(),
      throwsA(isA<IntronAuthenticationException>()),
    );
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

  test('authorization headers never appear in logs', () async {
    final logger = _CollectingLogger();
    final client = IntronClient(
      config: IntronClientConfig(apiKey: 'test-development-key'),
      logger: logger,
    );
    final headers = await client.resolveAuthorizationHeaders();

    client.logger?.log(
      IntronLogRecord(
        level: IntronLogLevel.debug,
        message: 'request headers: $headers',
        context: <String, Object?>{'Authorization': headers['Authorization']},
      ),
    );

    final record = logger.records.single;
    expect(record.message, isNot(contains('test-development-key')));
    expect(record.context['Authorization'], IntronLogSanitizer.redactedValue);
  });

  test('retry-after seconds are parsed into rate-limit errors', () {
    final error = IntronApiException.fromHttpResponse(
      statusCode: 429,
      headers: const <String, String>{
        'Retry-After': '7',
        'X-Request-Id': 'request-123',
      },
      body: '{"message":"Too many requests","code":"rate_limited"}',
    );

    expect(error, isA<IntronRateLimitException>());
    expect(error.statusCode, 429);
    expect(error.retryAfter, const Duration(seconds: 7));
    expect(error.requestId, 'request-123');
    expect(error.serverErrorCode, 'rate_limited');
    expect(error.isRetryable, isTrue);
  });

  test('HTTP errors map to the correct exception types', () {
    final cases = <int, Type>{
      400: IntronProtocolException,
      401: IntronAuthenticationException,
      403: IntronAuthenticationException,
      408: IntronTimeoutException,
      429: IntronRateLimitException,
      500: IntronTransportException,
      502: IntronTransportException,
      503: IntronTransportException,
      504: IntronTransportException,
    };

    for (final entry in cases.entries) {
      expect(
        IntronApiException.fromHttpResponse(
          statusCode: entry.key,
          headers: const <String, String>{},
          body: '{"message":"Request failed","code":"example"}',
        ),
        isA<IntronApiException>().having(
          (error) => error.runtimeType,
          'type',
          entry.value,
        ),
      );
    }
  });

  test('malformed JSON maps to protocol errors', () {
    final error = IntronApiException.fromHttpResponse(
      statusCode: 500,
      headers: const <String, String>{},
      body: '{not-json',
    );

    expect(error, isA<IntronProtocolException>());
    expect(error.message, 'Malformed server error response.');
  });

  test('socket failures map to transport errors', () {
    final error = IntronApiException.fromTransportError(
      const SocketException('connection reset'),
    );

    expect(error, isA<IntronTransportException>());
    expect(error.isRetryable, isTrue);
    expect(error.cause, isA<SocketException>());
  });

  test('error messages do not expose credentials', () {
    final error = IntronApiException.fromHttpResponse(
      statusCode: 400,
      headers: const <String, String>{},
      body:
          '{"message":"Authorization: Bearer test-development-key api_key=also-private"}',
    );

    expect(error.message, contains(IntronLogSanitizer.redactedValue));
    expect(error.toString(), isNot(contains('test-development-key')));
    expect(error.toString(), isNot(contains('also-private')));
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

final class _CountingTokenProvider implements IntronTokenProvider {
  int callCount = 0;

  @override
  Future<String> resolveToken() async {
    callCount += 1;
    return 'token-$callCount';
  }
}

final class _StaticTokenProvider implements IntronTokenProvider {
  _StaticTokenProvider(this.token);

  final String token;

  @override
  Future<String> resolveToken() async => token;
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
