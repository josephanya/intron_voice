import 'dart:async';
import 'dart:collection';
import 'dart:convert';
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

  test('language and voice catalog helpers expose documented values', () {
    expect(IntronLanguage.tryParse(' SW '), same(IntronLanguage.swahili));
    expect(IntronLanguage.swahili.code, 'sw');
    expect(IntronLanguage.swahili.supportsStt, isTrue);
    expect(IntronLanguage.swahili.supportsTts, isTrue);
    expect(IntronLanguage.swahili.isCodeSwitched, isTrue);
    expect(IntronLanguage.ttsLanguages, contains(IntronLanguage.english));

    final uploadOptions = SttUploadOptions.forLanguage(IntronLanguage.english);
    expect(uploadOptions.language, 'en');

    final streamingOptions =
        SttStreamingOptions.forLanguage(IntronLanguage.swahili);
    expect(streamingOptions.language, 'sw');

    final voice = TtsVoiceConfig.fromCatalog(
      language: IntronLanguage.english,
      accent: TtsVoiceAccent.swahili,
      gender: TtsVoiceGender.female,
      outputFormat: TtsOutputAudioFormat.opus,
    );
    expect(voice.toJson(), <String, Object?>{
      'voice_language': 'en',
      'voice_accent': 'swahili',
      'voice_gender': 'female',
      'output_audio_format': 'opus',
    });
  });

  group('documented protocol contract', () {
    test('STT streaming wire messages use documented fields', () async {
      final connection = _FakeWebSocketConnection();
      final transport = _FakeWebSocketTransport(connection: connection);
      final audioController = StreamController<Uint8List>();
      final firstChunk = Uint8List.fromList(List<int>.filled(1024, 1));
      final secondChunk = Uint8List.fromList(List<int>.filled(1024, 2));

      final session =
          await _streamingClient(transport).startStreamingTranscription(
        audioStream: audioController.stream,
        options: const SttStreamingOptions(language: 'en'),
      );
      connection.addServerMessage(
        jsonEncode(<String, Object?>{'message_type': 'SESSION_CREATED'}),
      );
      audioController
        ..add(firstChunk)
        ..add(secondChunk);
      await audioController.close();
      await _flushMicrotasks();

      final messages = connection.sentText
          .map((message) => jsonDecode(message) as Map<String, Object?>)
          .toList();
      expect(messages, hasLength(3));
      expect(messages[0], <String, Object?>{
        'message_type': 'INPUT_AUDIO_CHUNK',
        'audio_base_64': base64Encode(firstChunk),
        'ack_id': 1,
      });
      expect(messages[1], <String, Object?>{
        'message_type': 'INPUT_AUDIO_CHUNK',
        'audio_base_64': base64Encode(secondChunk),
        'ack_id': 2,
      });
      expect(messages[2], <String, Object?>{'message_type': 'COMMIT'});

      await session.dispose();
    });

    test('TTS streaming wire messages use documented fields', () async {
      final connection = _FakeWebSocketConnection();
      final transport = _FakeWebSocketTransport(connection: connection);
      final textController = StreamController<String>();

      final session = await _streamingClient(transport).startStreamingSpeech(
        textStream: textController.stream,
        options: const TtsStreamingOptions(
          voice: TtsVoiceConfig(
            language: 'en',
            accent: 'swahili',
            gender: TtsVoiceGender.female,
          ),
        ),
      );
      connection.addServerMessage(
        jsonEncode(<String, Object?>{'message_type': 'SESSION_CREATED'}),
      );
      textController.add('hello world');
      await _flushMicrotasks();
      session.fetchAudioChunk(3);
      await textController.close();
      await _flushMicrotasks();

      final messages = connection.sentText
          .map((message) => jsonDecode(message) as Map<String, Object?>)
          .toList();
      expect(messages[0], <String, Object?>{
        'message_type': 'INPUT_TEXT_CHUNK',
        'text': 'hello world',
        'ack_id': 1,
      });
      expect(messages[1], <String, Object?>{
        'message_type': 'FETCH_AUDIO_CHUNK',
        'chunk_id': 3,
      });
      expect(messages[2], <String, Object?>{'message_type': 'COMMIT'});

      await session.dispose();
    });

    test('REST requests retain documented auth, multipart, and retry metadata',
        () async {
      final clock = _RecordingClock(DateTime.utc(2026, 1, 1));
      final uploadSource = _UnreadUploadSource(fileName: 'visit.wav');
      final transport = _RecordingHttpTransport(
        responses: <Object>[
          _jsonResponse(
            <String, Object?>{
              'file_id': 'file-123',
              'processing_status': 'FILE_QUEUED',
              'audio_file_name': 'visit.wav',
            },
            headers: const <String, String>{
              'Retry-After': '9',
              'X-Request-Id': 'request-123',
            },
          ),
          _jsonResponse(
            <String, Object?>{'message': 'Too many requests'},
            statusCode: 429,
            headers: const <String, String>{'Retry-After': '3'},
          ),
          _jsonResponse(<String, Object?>{'ok': true}),
        ],
      );
      final sdkClient = _sdkClient(transport, clock: clock);

      final job = await sdkClient.uploadAudioFile(
        audioFile: SttAudioFile(uploadSource),
        options: const SttUploadOptions(language: 'en'),
      );
      await _httpClient(transport, clock: clock).sendJson(
        method: IntronHttpMethod.get,
        path: '/contract/retry-after',
      );

      final uploadRequest = transport.requests.first;
      final uploadFields = <String, String>{
        for (final field in uploadRequest.multipartFields)
          field.name: field.value,
      };
      expect(uploadRequest.headers['Authorization'],
          'Bearer test-development-key');
      expect(uploadFields['audio_file_name'], 'visit.wav');
      expect(uploadRequest.multipartFiles.single.name, 'audio_file_blob');
      expect(job.metadata.requestId, 'request-123');
      expect(job.metadata.retryAfter, const Duration(seconds: 9));
      expect(clock.delays, const <Duration>[Duration(seconds: 3)]);
      expect(transport.requests, hasLength(3));
    });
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

  test('STT streaming connects to documented endpoint with auth headers',
      () async {
    final connection = _FakeWebSocketConnection();
    final transport = _FakeWebSocketTransport(connection: connection);
    final client = _streamingClient(transport);

    final session = await client.startStreamingTranscription(
      audioStream: const Stream<Uint8List>.empty(),
      options: const SttStreamingOptions(language: 'sw'),
    );

    final request = transport.requests.single;
    expect(
      request.url.toString(),
      'wss://infer.voice.intron.io/stt/v1/stream?sample_rate=16000&bit_rate=16&num_channels=1&use_language_asr_input=sw',
    );
    expect(request.headers['Authorization'], 'Bearer test-development-key');

    await session.dispose();
  });

  test('STT streaming waits for SESSION_CREATED before sending audio',
      () async {
    final connection = _FakeWebSocketConnection();
    final transport = _FakeWebSocketTransport(connection: connection);
    final client = _streamingClient(transport);
    final audioController = StreamController<Uint8List>();
    final chunk = Uint8List.fromList(List<int>.filled(1024, 7));

    final session = await client.startStreamingTranscription(
      audioStream: audioController.stream,
      options: const SttStreamingOptions(language: 'en'),
    );
    audioController.add(chunk);
    await _flushMicrotasks();

    expect(connection.sentText, isEmpty);

    connection.addServerMessage(
      jsonEncode(<String, Object?>{'message_type': 'SESSION_CREATED'}),
    );
    await _flushMicrotasks();

    final payload =
        jsonDecode(connection.sentText.single) as Map<String, Object?>;
    expect(payload['message_type'], 'INPUT_AUDIO_CHUNK');
    expect(payload['audio_base_64'], base64Encode(chunk));
    expect(payload['ack_id'], 1);

    await audioController.close();
    await session.dispose();
  });

  test('STT streaming sends sequential ack ids and commit after audio ends',
      () async {
    final connection = _FakeWebSocketConnection();
    final transport = _FakeWebSocketTransport(connection: connection);
    final client = _streamingClient(transport);
    final audioController = StreamController<Uint8List>();

    final session = await client.startStreamingTranscription(
      audioStream: audioController.stream,
      options: const SttStreamingOptions(language: 'en'),
    );
    connection.addServerMessage(
      jsonEncode(<String, Object?>{'message_type': 'SESSION_CREATED'}),
    );
    audioController
      ..add(Uint8List.fromList(List<int>.filled(1024, 1)))
      ..add(Uint8List.fromList(List<int>.filled(1024, 2)));
    await audioController.close();
    await _flushMicrotasks();

    final messages = connection.sentText
        .map((message) => jsonDecode(message) as Map<String, Object?>)
        .toList();
    expect(messages[0]['ack_id'], 1);
    expect(messages[1]['ack_id'], 2);
    expect(messages[2], <String, Object?>{'message_type': 'COMMIT'});

    await session.dispose();
  });

  test('STT streaming parses partial and committed transcript events',
      () async {
    final connection = _FakeWebSocketConnection();
    final transport = _FakeWebSocketTransport(connection: connection);
    final client = _streamingClient(transport);
    final session = await client.startStreamingTranscription(
      audioStream: const Stream<Uint8List>.empty(),
      options: const SttStreamingOptions(language: 'en'),
    );

    final transcriptExpectation = expectLater(
      session.transcriptEvents,
      emitsInOrder(<Matcher>[
        isA<SttTranscriptEvent>()
            .having((event) => event.text, 'text', 'hel')
            .having((event) => event.isFinal, 'isFinal', isFalse),
        isA<SttTranscriptEvent>()
            .having((event) => event.text, 'text', 'hello')
            .having((event) => event.isFinal, 'isFinal', isTrue),
      ]),
    );

    connection
      ..addServerMessage(
        jsonEncode(<String, Object?>{
          'message_type': 'PARTIAL_TRANSCRIPT',
          'transcript': 'hel',
        }),
      )
      ..addServerMessage(
        jsonEncode(<String, Object?>{
          'message_type': 'COMMITTED_TRANSCRIPT',
          'transcript': 'hello',
        }),
      );

    await transcriptExpectation;
    await session.dispose();
  });

  test('STT streaming maps server errors and invalid messages to events',
      () async {
    final connection = _FakeWebSocketConnection();
    final transport = _FakeWebSocketTransport(connection: connection);
    final client = _streamingClient(transport);
    final session = await client.startStreamingTranscription(
      audioStream: const Stream<Uint8List>.empty(),
      options: const SttStreamingOptions(language: 'en'),
    );

    final eventExpectation = expectLater(
      session.events,
      emitsInOrder(<Matcher>[
        isA<SttStreamingEvent>()
            .having((event) => event.type, 'type',
                SttStreamingEventType.quotaExceeded)
            .having((event) => event.message, 'message', 'quota exhausted'),
        isA<SttStreamingEvent>().having(
          (event) => event.type,
          'type',
          SttStreamingEventType.invalidMessage,
        ),
      ]),
    );

    connection
      ..addServerMessage(
        jsonEncode(<String, Object?>{
          'message_type': 'QUOTA_EXCEEDED',
          'message': 'quota exhausted',
        }),
      )
      ..addServerMessage('not-json');

    await eventExpectation;
    await session.dispose();
  });

  test('STT streaming closes socket on server closure and disposal', () async {
    final connection = _FakeWebSocketConnection();
    final transport = _FakeWebSocketTransport(connection: connection);
    final client = _streamingClient(transport);
    final session = await client.startStreamingTranscription(
      audioStream: const Stream<Uint8List>.empty(),
      options: const SttStreamingOptions(language: 'en'),
    );

    connection.finishServerMessages();
    await session.done;

    expect(connection.isClosed, isFalse);

    final secondConnection = _FakeWebSocketConnection();
    final secondSession = await _streamingClient(
      _FakeWebSocketTransport(connection: secondConnection),
    ).startStreamingTranscription(
      audioStream: const Stream<Uint8List>.empty(),
      options: const SttStreamingOptions(language: 'en'),
    );

    await secondSession.dispose();

    expect(secondConnection.isClosed, isTrue);
  });

  test('STT streaming cancellation closes socket', () async {
    final connection = _FakeWebSocketConnection();
    final transport = _FakeWebSocketTransport(connection: connection);
    final tokenSource = IntronCancellationTokenSource();
    final session =
        await _streamingClient(transport).startStreamingTranscription(
      audioStream: const Stream<Uint8List>.empty(),
      options: const SttStreamingOptions(language: 'en'),
      cancellationToken: tokenSource.token,
    );

    tokenSource.cancel();
    await session.done;

    expect(connection.isClosed, isTrue);
  });

  test('STT streaming rejects invalid chunks and uses one audio subscription',
      () async {
    final connection = _FakeWebSocketConnection();
    final transport = _FakeWebSocketTransport(connection: connection);
    final stream = _SingleListenAudioStream(
      Stream<Uint8List>.value(Uint8List.fromList(List<int>.filled(12, 1))),
    );

    final session =
        await _streamingClient(transport).startStreamingTranscription(
      audioStream: stream,
      options: const SttStreamingOptions(language: 'en'),
    );
    final eventExpectation = expectLater(
      session.events,
      emits(isA<SttStreamingEvent>().having(
        (event) => event.type,
        'type',
        SttStreamingEventType.invalidMessage,
      )),
    );

    await eventExpectation;

    expect(stream.listenCount, 1);
    expect(connection.sentText, isEmpty);
    expect(connection.isClosed, isTrue);
  });

  test('STT streaming rolls over before the documented session limit',
      () async {
    final firstConnection = _FakeWebSocketConnection();
    final secondConnection = _FakeWebSocketConnection();
    final transport = _FakeWebSocketTransport(
      connections: <Object>[firstConnection, secondConnection],
    );
    final clock = _ManualClock(DateTime.utc(2026, 1, 1));
    final audioController = StreamController<Uint8List>();
    final client = _streamingClient(transport, clock: clock);

    final session = await client.startStreamingTranscription(
      audioStream: audioController.stream,
      options: const SttStreamingOptions(language: 'en'),
    );
    firstConnection.addServerMessage(
      jsonEncode(<String, Object?>{'message_type': 'SESSION_CREATED'}),
    );
    await _flushMicrotasks();

    clock.elapse(const Duration(seconds: 270));
    await _flushMicrotasks();

    expect(transport.requests, hasLength(2));
    expect(
      jsonDecode(firstConnection.sentText.single),
      <String, Object?>{'message_type': 'COMMIT'},
    );
    expect(firstConnection.isClosed, isTrue);
    expect(session.sessionIndex, 1);
    expect(session.state, SttSessionState.reconnecting);

    await audioController.close();
    await session.dispose();
  });

  test('STT streaming preserves pending audio during rollover', () async {
    final firstConnection = _FakeWebSocketConnection();
    final secondConnection = _FakeWebSocketConnection();
    final transport = _FakeWebSocketTransport(
      connections: <Object>[firstConnection, secondConnection],
    );
    final clock = _ManualClock(DateTime.utc(2026, 1, 1));
    final audioController = StreamController<Uint8List>();
    final client = _streamingClient(transport, clock: clock);
    final pendingChunk = Uint8List.fromList(List<int>.filled(1024, 3));

    final session = await client.startStreamingTranscription(
      audioStream: audioController.stream,
      options: const SttStreamingOptions(language: 'en'),
    );
    firstConnection.addServerMessage(
      jsonEncode(<String, Object?>{'message_type': 'SESSION_CREATED'}),
    );
    await _flushMicrotasks();
    clock.elapse(const Duration(seconds: 270));
    await _flushMicrotasks();

    audioController.add(pendingChunk);
    await _flushMicrotasks();
    expect(secondConnection.sentText, isEmpty);

    secondConnection.addServerMessage(
      jsonEncode(<String, Object?>{'message_type': 'SESSION_CREATED'}),
    );
    await _flushMicrotasks();

    final payload =
        jsonDecode(secondConnection.sentText.single) as Map<String, Object?>;
    expect(payload['message_type'], 'INPUT_AUDIO_CHUNK');
    expect(payload['audio_base_64'], base64Encode(pendingChunk));
    expect(payload['ack_id'], 1);
    expect(session.state, SttSessionState.active);

    await audioController.close();
    await session.dispose();
  });

  test('STT streaming preserves transcript ordering across rollover', () async {
    final firstConnection = _FakeWebSocketConnection();
    final secondConnection = _FakeWebSocketConnection();
    final transport = _FakeWebSocketTransport(
      connections: <Object>[firstConnection, secondConnection],
    );
    final clock = _ManualClock(DateTime.utc(2026, 1, 1));
    final audioController = StreamController<Uint8List>();
    final session = await _streamingClient(
      transport,
      clock: clock,
    ).startStreamingTranscription(
      audioStream: audioController.stream,
      options: const SttStreamingOptions(language: 'en'),
    );

    final transcriptExpectation = expectLater(
      session.transcriptEvents,
      emitsInOrder(<Matcher>[
        isA<SttTranscriptEvent>()
            .having((event) => event.text, 'text', 'first')
            .having((event) => event.sessionIndex, 'sessionIndex', 0),
        isA<SttTranscriptEvent>()
            .having((event) => event.text, 'text', 'second')
            .having((event) => event.sessionIndex, 'sessionIndex', 1),
      ]),
    );

    firstConnection.addServerMessage(
      jsonEncode(<String, Object?>{
        'message_type': 'COMMITTED_TRANSCRIPT',
        'transcript': 'first',
      }),
    );
    clock.elapse(const Duration(seconds: 270));
    await _flushMicrotasks();
    secondConnection.addServerMessage(
      jsonEncode(<String, Object?>{'message_type': 'SESSION_CREATED'}),
    );
    secondConnection.addServerMessage(
      jsonEncode(<String, Object?>{
        'message_type': 'COMMITTED_TRANSCRIPT',
        'transcript': 'second',
      }),
    );

    await transcriptExpectation;
    await audioController.close();
    await session.dispose();
  });

  test('STT streaming maps reconnect failure to failed state', () async {
    final firstConnection = _FakeWebSocketConnection();
    final transport = _FakeWebSocketTransport(
      connections: <Object>[
        firstConnection,
        const SocketException('reconnect refused'),
      ],
    );
    final clock = _ManualClock(DateTime.utc(2026, 1, 1));
    final audioController = StreamController<Uint8List>();
    final session = await _streamingClient(
      transport,
      clock: clock,
    ).startStreamingTranscription(
      audioStream: audioController.stream,
      options: const SttStreamingOptions(language: 'en'),
    );

    final stateExpectation = expectLater(
      session.stateEvents,
      emitsThrough(
        isA<SttSessionStateEvent>()
            .having((event) => event.state, 'state', SttSessionState.failed)
            .having((event) => event.error, 'error',
                isA<IntronTransportException>()),
      ),
    );

    firstConnection.addServerMessage(
      jsonEncode(<String, Object?>{'message_type': 'SESSION_CREATED'}),
    );
    clock.elapse(const Duration(seconds: 270));

    await stateExpectation;
    expect(session.state, SttSessionState.failed);
    expect(session.done, completes);
    await audioController.close();
  });

  test('STT streaming treats unexpected idle closure as failed', () async {
    final connection = _FakeWebSocketConnection();
    final session = await _streamingClient(
      _FakeWebSocketTransport(connection: connection),
    ).startStreamingTranscription(
      audioStream: const Stream<Uint8List>.empty(),
      options: const SttStreamingOptions(language: 'en'),
    );

    connection.finishServerMessages();
    await session.done;

    expect(session.state, SttSessionState.failed);
  });

  test('TTS streaming connects to documented endpoint with auth headers',
      () async {
    final connection = _FakeWebSocketConnection();
    final transport = _FakeWebSocketTransport(connection: connection);
    final client = _streamingClient(transport);

    final session = await client.startStreamingSpeech(
      textStream: const Stream<String>.empty(),
      options: const TtsStreamingOptions(
        voice: TtsVoiceConfig(
          language: 'en',
          accent: 'swahili',
          gender: TtsVoiceGender.female,
          outputFormat: TtsOutputAudioFormat.opus,
        ),
      ),
    );

    final request = transport.requests.single;
    expect(
      request.url.toString(),
      'wss://infer.voice.intron.io/tts/v1/stream?voice_accent=swahili&voice_gender=female&voice_language=en&output_audio_format=opus',
    );
    expect(request.headers['Authorization'], 'Bearer test-development-key');

    await session.dispose();
  });

  test('TTS streaming waits for SESSION_CREATED before sending text', () async {
    final connection = _FakeWebSocketConnection();
    final transport = _FakeWebSocketTransport(connection: connection);
    final textController = StreamController<String>();

    final session = await _streamingClient(transport).startStreamingSpeech(
      textStream: textController.stream,
      options: const TtsStreamingOptions(
        voice: TtsVoiceConfig(
          language: 'en',
          accent: 'swahili',
          gender: TtsVoiceGender.female,
        ),
      ),
    );
    textController.add('hello world');
    await _flushMicrotasks();

    expect(connection.sentText, isEmpty);

    connection.addServerMessage(
      jsonEncode(<String, Object?>{'message_type': 'SESSION_CREATED'}),
    );
    await _flushMicrotasks();

    expect(
      jsonDecode(connection.sentText.single),
      <String, Object?>{
        'message_type': 'INPUT_TEXT_CHUNK',
        'text': 'hello world',
        'ack_id': 1,
      },
    );

    await textController.close();
    await session.dispose();
  });

  test('TTS streaming sends sequential ack ids and commit after text ends',
      () async {
    final connection = _FakeWebSocketConnection();
    final transport = _FakeWebSocketTransport(connection: connection);
    final textController = StreamController<String>();

    final session = await _streamingClient(transport).startStreamingSpeech(
      textStream: textController.stream,
      options: const TtsStreamingOptions(
        voice: TtsVoiceConfig(
          language: 'en',
          accent: 'swahili',
          gender: TtsVoiceGender.female,
        ),
      ),
    );
    connection.addServerMessage(
      jsonEncode(<String, Object?>{'message_type': 'SESSION_CREATED'}),
    );
    textController
      ..add('hello world')
      ..add('second text chunk');
    await textController.close();
    await _flushMicrotasks();

    final messages = connection.sentText
        .map((message) => jsonDecode(message) as Map<String, Object?>)
        .toList();
    expect(messages[0], <String, Object?>{
      'message_type': 'INPUT_TEXT_CHUNK',
      'text': 'hello world',
      'ack_id': 1,
    });
    expect(messages[1], <String, Object?>{
      'message_type': 'INPUT_TEXT_CHUNK',
      'text': 'second text chunk',
      'ack_id': 2,
    });
    expect(messages[2], <String, Object?>{'message_type': 'COMMIT'});

    await session.dispose();
  });

  test('TTS streaming sends fetch payload with chunk id', () async {
    final connection = _FakeWebSocketConnection();
    final transport = _FakeWebSocketTransport(connection: connection);
    final session = await _streamingClient(transport).startStreamingSpeech(
      textStream: const Stream<String>.empty(),
      options: const TtsStreamingOptions(
        voice: TtsVoiceConfig(
          language: 'en',
          accent: 'swahili',
          gender: TtsVoiceGender.female,
        ),
      ),
    );

    session.fetchAudioChunk(7);

    expect(
      jsonDecode(connection.sentText.single),
      <String, Object?>{'message_type': 'FETCH_AUDIO_CHUNK', 'chunk_id': 7},
    );
    expect(
      () => session.fetchAudioChunk(0),
      throwsA(isA<IntronProtocolException>()),
    );

    await session.dispose();
  });

  test('TTS streaming decodes fetched and committed audio chunks', () async {
    final connection = _FakeWebSocketConnection();
    final transport = _FakeWebSocketTransport(connection: connection);
    final session = await _streamingClient(transport).startStreamingSpeech(
      textStream: const Stream<String>.empty(),
      options: const TtsStreamingOptions(
        voice: TtsVoiceConfig(
          language: 'en',
          accent: 'swahili',
          gender: TtsVoiceGender.female,
        ),
      ),
    );
    final firstAudio = Uint8List.fromList(<int>[1, 2, 3]);
    final committedAudio = Uint8List.fromList(<int>[4, 5, 6]);

    final audioExpectation = expectLater(
      session.audioChunkEvents,
      emitsInOrder(<Matcher>[
        isA<TtsAudioChunkEvent>()
            .having((event) => event.chunkId, 'chunkId', 1)
            .having((event) => event.audioBytes, 'audioBytes', firstAudio)
            .having((event) => event.isCommitted, 'isCommitted', isFalse),
        isA<TtsAudioChunkEvent>()
            .having((event) => event.audioBytes, 'audioBytes', committedAudio)
            .having((event) => event.isCommitted, 'isCommitted', isTrue),
      ]),
    );

    connection
      ..addServerMessage(
        jsonEncode(<String, Object?>{
          'message_type': 'FETCH_AUDIO_CHUNK',
          'chunk_id': 1,
          'audio_base_64': base64Encode(firstAudio),
        }),
      )
      ..addServerMessage(
        jsonEncode(<String, Object?>{
          'message_type': 'COMMITTED_AUDIO',
          'audio_base_64': base64Encode(committedAudio),
        }),
      );

    await audioExpectation;
    expect(session.state, TtsSessionState.completed);
    await session.dispose();
  });

  test('TTS streaming maps server errors and invalid audio to events',
      () async {
    final connection = _FakeWebSocketConnection();
    final transport = _FakeWebSocketTransport(connection: connection);
    final session = await _streamingClient(transport).startStreamingSpeech(
      textStream: const Stream<String>.empty(),
      options: const TtsStreamingOptions(
        voice: TtsVoiceConfig(
          language: 'en',
          accent: 'swahili',
          gender: TtsVoiceGender.female,
        ),
      ),
    );

    final eventExpectation = expectLater(
      session.events,
      emitsInOrder(<Matcher>[
        isA<TtsStreamingEvent>()
            .having((event) => event.type, 'type',
                TtsStreamingEventType.quotaExceeded)
            .having((event) => event.message, 'message', 'quota exhausted'),
        isA<TtsStreamingEvent>().having(
          (event) => event.type,
          'type',
          TtsStreamingEventType.fetchAudioChunk,
        ),
        isA<TtsStreamingEvent>().having(
          (event) => event.type,
          'type',
          TtsStreamingEventType.invalidMessage,
        ),
      ]),
    );

    connection
      ..addServerMessage(
        jsonEncode(<String, Object?>{
          'message_type': 'QUOTA_EXCEEDED',
          'message': 'quota exhausted',
        }),
      )
      ..addServerMessage(
        jsonEncode(<String, Object?>{
          'message_type': 'FETCH_AUDIO_CHUNK',
          'audio_base_64': 'not-base64',
        }),
      );

    await eventExpectation;
    await session.dispose();
  });

  test('TTS streaming cancellation closes socket', () async {
    final connection = _FakeWebSocketConnection();
    final transport = _FakeWebSocketTransport(connection: connection);
    final tokenSource = IntronCancellationTokenSource();
    final session = await _streamingClient(transport).startStreamingSpeech(
      textStream: const Stream<String>.empty(),
      options: const TtsStreamingOptions(
        voice: TtsVoiceConfig(
          language: 'en',
          accent: 'swahili',
          gender: TtsVoiceGender.female,
        ),
      ),
      cancellationToken: tokenSource.token,
    );

    tokenSource.cancel();
    await session.done;

    expect(connection.isClosed, isTrue);
  });

  test('TTS streaming rejects invalid text and uses one subscription',
      () async {
    final connection = _FakeWebSocketConnection();
    final transport = _FakeWebSocketTransport(connection: connection);
    final stream = _SingleListenTextStream(Stream<String>.value('short'));

    final session = await _streamingClient(transport).startStreamingSpeech(
      textStream: stream,
      options: const TtsStreamingOptions(
        voice: TtsVoiceConfig(
          language: 'en',
          accent: 'swahili',
          gender: TtsVoiceGender.female,
        ),
      ),
    );
    final eventExpectation = expectLater(
      session.events,
      emits(isA<TtsStreamingEvent>().having(
        (event) => event.type,
        'type',
        TtsStreamingEventType.invalidMessage,
      )),
    );

    await eventExpectation;

    expect(stream.listenCount, 1);
    expect(connection.sentText, isEmpty);
    expect(connection.isClosed, isTrue);
  });

  test('TTS streaming rolls over and preserves pending text', () async {
    final firstConnection = _FakeWebSocketConnection();
    final secondConnection = _FakeWebSocketConnection();
    final transport = _FakeWebSocketTransport(
      connections: <Object>[firstConnection, secondConnection],
    );
    final clock = _ManualClock(DateTime.utc(2026, 1, 1));
    final textController = StreamController<String>();
    final session = await _streamingClient(
      transport,
      clock: clock,
    ).startStreamingSpeech(
      textStream: textController.stream,
      options: const TtsStreamingOptions(
        voice: TtsVoiceConfig(
          language: 'en',
          accent: 'swahili',
          gender: TtsVoiceGender.female,
        ),
      ),
    );
    firstConnection.addServerMessage(
      jsonEncode(<String, Object?>{'message_type': 'SESSION_CREATED'}),
    );
    await _flushMicrotasks();

    clock.elapse(const Duration(seconds: 270));
    await _flushMicrotasks();
    textController.add('pending chunk text');
    await _flushMicrotasks();
    expect(secondConnection.sentText, isEmpty);

    secondConnection.addServerMessage(
      jsonEncode(<String, Object?>{'message_type': 'SESSION_CREATED'}),
    );
    await _flushMicrotasks();

    expect(transport.requests, hasLength(2));
    expect(
      jsonDecode(firstConnection.sentText.single),
      <String, Object?>{'message_type': 'COMMIT'},
    );
    expect(firstConnection.isClosed, isTrue);
    expect(
      jsonDecode(secondConnection.sentText.single),
      <String, Object?>{
        'message_type': 'INPUT_TEXT_CHUNK',
        'text': 'pending chunk text',
        'ack_id': 1,
      },
    );
    expect(session.sessionIndex, 1);

    await textController.close();
    await session.dispose();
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

  test('shared HTTP client builds URLs, headers, and JSON bodies', () async {
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(<String, Object?>{'ok': true})
      ],
    );
    final client = _httpClient(transport);

    final response = await client.sendJson(
      method: IntronHttpMethod.post,
      path: '/v1/example',
      queryParameters: const <String, String>{'language': 'en'},
      headers: const <String, String>{'X-Test': 'yes'},
      jsonBody: const <String, Object?>{'text': 'hello'},
    );

    expect(response.statusCode, 200);
    final request = transport.requests.single;
    expect(request.method, IntronHttpMethod.post);
    expect(
      request.url.toString(),
      'https://infer.voice.intron.io/v1/example?language=en',
    );
    expect(request.headers['Authorization'], 'Bearer test-development-key');
    expect(request.headers['Accept'], 'application/json');
    expect(request.headers['Content-Type'], 'application/json');
    expect(request.headers['X-Test'], 'yes');
    expect(utf8.decode(request.body!), '{"text":"hello"}');
  });

  test('multipart fields and files are passed through correctly', () async {
    final uploadSource = _MemoryUploadSource(
      fileName: 'sample.wav',
      bytes: Uint8List.fromList(<int>[1, 2, 3]),
    );
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(<String, Object?>{'ok': true})
      ],
    );
    final client = _httpClient(transport);

    await client.sendMultipart(
      path: '/file/v1/upload',
      fields: const <IntronMultipartField>[
        IntronMultipartField(name: 'audio_file_name', value: 'sample.wav'),
      ],
      files: <IntronMultipartFile>[
        IntronMultipartFile(name: 'audio_file_blob', source: uploadSource),
      ],
    );

    final request = transport.requests.single;
    expect(request.method, IntronHttpMethod.post);
    expect(request.multipartFields.single.name, 'audio_file_name');
    expect(request.multipartFields.single.value, 'sample.wav');
    expect(request.multipartFiles.single.name, 'audio_file_blob');
    expect(request.multipartFiles.single.source, same(uploadSource));
    expect(request.headers['Authorization'], 'Bearer test-development-key');
  });

  test('STT upload builds multipart request and parses queued job', () async {
    final uploadSource = _UnreadUploadSource(fileName: 'visit.wav');
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(
          <String, Object?>{
            'file_id': 'file-123',
            'processing_status': 'FILE_QUEUED',
            'audio_file_name': 'visit.wav',
          },
          headers: const <String, String>{'X-Request-Id': 'request-123'},
        ),
      ],
    );
    final client = _sdkClient(transport);

    final job = await client.uploadAudioFile(
      audioFile: SttAudioFile(uploadSource),
      options: const SttUploadOptions(language: 'en'),
    );

    expect(job.fileId, 'file-123');
    expect(job.status, SttProcessingStatus.fileQueued);
    expect(job.audioFileName, 'visit.wav');
    expect(job.metadata.requestId, 'request-123');
    final request = transport.requests.single;
    expect(request.method, IntronHttpMethod.post);
    expect(
      request.url.toString(),
      'https://infer.voice.intron.io/file/v1/upload',
    );
    final fields = <String, String>{
      for (final field in request.multipartFields) field.name: field.value,
    };
    expect(fields['audio_file_name'], 'visit.wav');
    expect(fields['use_language_asr_input'], 'en');
    expect(request.multipartFiles.single.name, 'audio_file_blob');
    expect(request.multipartFiles.single.source, same(uploadSource));
    expect(uploadSource.openReadCount, 0);
  });

  test('STT upload passes documented optional fields only when requested',
      () async {
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(<String, Object?>{
          'id': 'file-123',
          'status': 'FILE_PENDING',
        }),
      ],
    );
    final client = _sdkClient(transport);

    await client.uploadAudioFile(
      audioFile: SttAudioFile(
        _MemoryUploadSource(
          fileName: 'visit.mp3',
          bytes: Uint8List.fromList(<int>[1]),
        ),
      ),
      options: const SttUploadOptions(
        language: 'en',
        enableDiarization: true,
        templateId: 'template-123',
        category: 'file_category_telehealth',
        postProcessingOptions: <String, String>{'get_summary': 'TRUE'},
      ),
    );

    final fields = <String, String>{
      for (final field in transport.requests.single.multipartFields)
        field.name: field.value,
    };
    expect(fields['audio_file_name'], 'visit.mp3');
    expect(fields['use_language_asr_input'], 'en');
    expect(fields['use_diarization'], 'TRUE');
    expect(fields['use_template_id'], 'template-123');
    expect(fields['use_category'], 'file_category_telehealth');
    expect(fields['get_summary'], 'TRUE');
  });

  test('STT sync upload parses successful transcription response', () async {
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(<String, Object?>{
          'data': <String, Object?>{
            'file_id': 'file-123',
            'processing_status': 'FILE_TRANSCRIBED',
            'audio_file_name': 'visit.wav',
            'audio_transcript': 'hello world',
            'processed_audio_duration_in_seconds': 20,
          },
          'message': 'file status found',
          'status': 'Ok',
        }),
      ],
    );
    final client = _sdkClient(transport);

    final result = await client.transcribeAudioFileSync(
      audioFile: SttAudioFile(
        _MemoryUploadSource(
          fileName: 'visit.wav',
          bytes: Uint8List.fromList(<int>[1, 2, 3]),
        ),
        duration: const Duration(seconds: 20),
      ),
      options: const SttUploadOptions(language: 'en'),
    );

    expect(result.fileId, 'file-123');
    expect(result.status, SttProcessingStatus.fileTranscribed);
    expect(result.transcript, 'hello world');
    expect(result.audioFileName, 'visit.wav');
    expect(result.processedDuration, const Duration(seconds: 20));
    expect(result.continuationFileId, isNull);
    expect(
      transport.requests.single.url.toString(),
      'https://infer.voice.intron.io/file/v1/upload/sync',
    );
  });

  test('STT sync upload preserves 503 timeout file id for async status',
      () async {
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(
          <String, Object?>{
            'data': <String, Object?>{
              'file_id': 'file-123',
              'processing_status': 'FILE_PROCESSING',
              'audio_file_name': 'visit.wav',
            },
            'message': 'processing time-out',
          },
          statusCode: 503,
        ),
      ],
    );
    final client = _sdkClient(transport);

    final result = await client.transcribeAudioFileSync(
      audioFile: SttAudioFile(
        _MemoryUploadSource(
          fileName: 'visit.wav',
          bytes: Uint8List.fromList(<int>[1]),
        ),
      ),
      options: const SttUploadOptions(language: 'en'),
    );

    expect(result.status, SttProcessingStatus.fileProcessing);
    expect(result.transcript, isEmpty);
    expect(result.continuationFileId, 'file-123');
  });

  test('STT sync upload rejects known audio longer than 120 seconds', () {
    final transport = _RecordingHttpTransport(responses: const <Object>[]);
    final client = _sdkClient(transport);

    expect(
      () => client.transcribeAudioFileSync(
        audioFile: SttAudioFile(
          _MemoryUploadSource(
            fileName: 'visit.wav',
            bytes: Uint8List.fromList(<int>[1]),
          ),
          duration: const Duration(seconds: 121),
        ),
        options: const SttUploadOptions(language: 'en'),
      ),
      throwsA(
        isA<SttAudioDurationLimitException>().having(
          (error) => error.maxDuration,
          'maxDuration',
          SttAudioFile.maxSyncDuration,
        ),
      ),
    );
    expect(transport.requests, isEmpty);
  });

  test('STT sync upload maps service duration-limit response', () async {
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(
          <String, Object?>{
            'message': 'max audio duration is 120 seconds',
            'status': 'Bad Request',
          },
          statusCode: 400,
        ),
      ],
    );
    final client = _sdkClient(transport);

    await expectLater(
      client.transcribeAudioFileSync(
        audioFile: SttAudioFile(
          _MemoryUploadSource(
            fileName: 'visit.wav',
            bytes: Uint8List.fromList(<int>[1]),
          ),
        ),
        options: const SttUploadOptions(language: 'en'),
      ),
      throwsA(
        isA<SttAudioDurationLimitException>()
            .having((error) => error.statusCode, 'statusCode', 400)
            .having(
              (error) => error.message,
              'message',
              'max audio duration is 120 seconds',
            ),
      ),
    );
  });

  test('STT sync upload encodes language diarization and multipart fields',
      () async {
    final uploadSource = _UnreadUploadSource(fileName: 'visit.m4a');
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(<String, Object?>{
          'data': <String, Object?>{
            'file_id': 'file-123',
            'processing_status': 'FILE_TRANSCRIBED',
            'audio_transcript': 'done',
          },
        }),
      ],
    );
    final client = _sdkClient(transport);

    await client.transcribeAudioFileSync(
      audioFile: SttAudioFile(uploadSource),
      options: const SttUploadOptions(language: 'sw', enableDiarization: false),
    );

    final request = transport.requests.single;
    final fields = <String, String>{
      for (final field in request.multipartFields) field.name: field.value,
    };
    expect(request.multipartFiles.single.name, 'audio_file_blob');
    expect(request.multipartFiles.single.source, same(uploadSource));
    expect(fields['audio_file_name'], 'visit.m4a');
    expect(fields['use_language_asr_input'], 'sw');
    expect(fields['use_diarization'], 'FALSE');
    expect(uploadSource.openReadCount, 0);
  });

  test('STT file status parses transcript results and structured query',
      () async {
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(
          <String, Object?>{
            'fileId': 'file-123',
            'status': 'FILE_TRANSCRIBED',
            'transcript_text': 'Patient is stable.',
            'processed_duration': 12.5,
            'structured_post_processing': <String, Object?>{
              'summary': 'Stable patient',
            },
          },
          headers: const <String, String>{'Retry-After': '4'},
        ),
      ],
    );
    final client = _sdkClient(transport);

    final status = await client.getFileStatus(
      'file-123',
      structuredPostProcessing: true,
    );

    expect(status.status, SttProcessingStatus.fileTranscribed);
    expect(status.transcript, 'Patient is stable.');
    expect(status.processedDuration, const Duration(milliseconds: 12500));
    expect(status.structuredPostProcessing, isA<Map<String, Object?>>());
    expect(status.metadata.retryAfter, const Duration(seconds: 4));
    expect(
      transport.requests.single.url.toString(),
      'https://infer.voice.intron.io/file/v1/status/file-123?get_structured_post_processing=t',
    );
  });

  test('STT polling returns completed transcription after transitions',
      () async {
    final clock = _RecordingClock(DateTime.utc(2026, 1, 1));
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(<String, Object?>{
          'file_id': 'file-123',
          'processing_status': 'FILE_QUEUED',
        }),
        _jsonResponse(<String, Object?>{
          'file_id': 'file-123',
          'processing_status': 'FILE_PROCESSING',
        }),
        _jsonResponse(<String, Object?>{
          'file_id': 'file-123',
          'processing_status': 'FILE_TRANSCRIBED',
          'transcript': 'Completed transcript.',
        }),
      ],
    );
    final client = _sdkClient(transport, clock: clock);
    final statuses = <SttProcessingStatus>[];

    final result = await client.waitForTranscription(
      fileId: 'file-123',
      pollingInterval: const Duration(seconds: 1),
      onStatus: (status) => statuses.add(status.status),
    );

    expect(result.transcript, 'Completed transcript.');
    expect(statuses, const <SttProcessingStatus>[
      SttProcessingStatus.fileQueued,
      SttProcessingStatus.fileProcessing,
      SttProcessingStatus.fileTranscribed,
    ]);
    expect(clock.delays, const <Duration>[
      Duration(seconds: 1),
      Duration(seconds: 1),
    ]);
  });

  test('STT polling timeout is typed', () async {
    final clock = _RecordingClock(DateTime.utc(2026, 1, 1));
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(<String, Object?>{
          'file_id': 'file-123',
          'processing_status': 'FILE_PROCESSING',
        }),
        _jsonResponse(<String, Object?>{
          'file_id': 'file-123',
          'processing_status': 'FILE_PENDING',
        }),
      ],
    );
    final client = _sdkClient(transport, clock: clock);

    await expectLater(
      client.waitForTranscription(
        fileId: 'file-123',
        pollingInterval: const Duration(seconds: 2),
        timeout: const Duration(seconds: 3),
      ),
      throwsA(isA<IntronTimeoutException>()),
    );
  });

  test('STT failed processing is typed', () async {
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(<String, Object?>{
          'file_id': 'file-123',
          'processing_status': 'FILE_PROCESSING_FAILED',
          'failure_message': 'Audio could not be processed.',
        }),
      ],
    );
    final client = _sdkClient(transport);

    await expectLater(
      client.waitForTranscription(fileId: 'file-123'),
      throwsA(
        isA<SttProcessingFailedException>()
            .having((error) => error.fileId, 'fileId', 'file-123')
            .having(
              (error) => error.message,
              'message',
              'Audio could not be processed.',
            ),
      ),
    );
  });

  test('STT status honors rate-limit retry-after through HTTP client',
      () async {
    final clock = _RecordingClock(DateTime.utc(2026, 1, 1));
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(
          <String, Object?>{'message': 'Too many requests'},
          statusCode: 429,
          headers: const <String, String>{'Retry-After': '5'},
        ),
        _jsonResponse(<String, Object?>{
          'file_id': 'file-123',
          'processing_status': 'FILE_TRANSCRIBED',
          'transcript': 'Done.',
        }),
      ],
    );
    final client = _sdkClient(transport, clock: clock);

    final status = await client.getFileStatus('file-123');

    expect(status.transcript, 'Done.');
    expect(transport.requests, hasLength(2));
    expect(clock.delays, const <Duration>[Duration(seconds: 5)]);
  });

  test('STT audio file validates supported formats', () {
    expect(
      () => SttAudioFile(
        _MemoryUploadSource(
          fileName: 'notes.txt',
          bytes: Uint8List.fromList(<int>[1]),
        ),
      ),
      throwsA(isA<IntronProtocolException>()),
    );
    expect(
      SttAudioFile(
        _MemoryUploadSource(
          fileName: 'VISIT.FLAC',
          bytes: Uint8List.fromList(<int>[1]),
        ),
      ).source.fileName,
      'VISIT.FLAC',
    );
  });

  test('TTS generate builds documented JSON body and parses audio path',
      () async {
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(<String, Object?>{
          'data': <String, Object?>{
            'processing_status': 'TTS_TEXT_AUDIO_GENERATED',
            'audio_path': 'https://example.test/audio.wav',
            'audio_duration_in_seconds': 3,
          },
          'message': 'text status found',
          'status': 'Ok',
        }),
      ],
    );
    final client = _sdkClient(transport);

    final result = await client.generateSpeech(
      request: const TtsRequest(
        text: 'hello world',
        voice: TtsVoiceConfig(
          language: 'en',
          accent: 'swahili',
          gender: TtsVoiceGender.female,
          outputFormat: TtsOutputAudioFormat.wav,
        ),
      ),
    );

    expect(result.status, TtsProcessingStatus.textAudioGenerated);
    expect(result.audioPath, 'https://example.test/audio.wav');
    expect(result.duration, const Duration(seconds: 3));
    final request = transport.requests.single;
    expect(request.method, IntronHttpMethod.post);
    expect(
      request.url.toString(),
      'https://infer.voice.intron.io/tts/v1/generate',
    );
    expect(request.headers['Authorization'], 'Bearer test-development-key');
    expect(
      jsonDecode(utf8.decode(request.body!)),
      <String, Object?>{
        'text': 'hello world',
        'voice_language': 'en',
        'voice_accent': 'swahili',
        'voice_gender': 'female',
        'output_audio_format': 'wav',
      },
    );
  });

  test('TTS generate can represent direct downloaded audio bytes', () async {
    final audioBytes = Uint8List.fromList(<int>[1, 2, 3, 4]);
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        IntronHttpResponse(
          statusCode: 200,
          headers: const <String, String>{'Content-Type': 'audio/wav'},
          body: audioBytes,
        ),
      ],
    );
    final client = _sdkClient(transport);

    final result = await client.generateSpeech(
      request: const TtsRequest(
        text: 'hello world',
        voice: TtsVoiceConfig(
          language: 'en',
          accent: 'swahili',
          gender: TtsVoiceGender.female,
        ),
      ),
    );

    expect(result.status, TtsProcessingStatus.textAudioGenerated);
    expect(result.audioBytes, audioBytes);
    expect(result.audioPath, isNull);
  });

  test('TTS generate preserves 503 text id for queued continuation', () async {
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(
          <String, Object?>{
            'data': <String, Object?>{'text_id': 'text-123'},
            'message': 'processing time-out',
          },
          statusCode: 503,
        ),
      ],
    );
    final client = _sdkClient(transport);

    final result = await client.generateSpeech(
      request: const TtsRequest(
        text: 'hello world',
        voice: TtsVoiceConfig(
          language: 'en',
          accent: 'swahili',
          gender: TtsVoiceGender.female,
        ),
      ),
    );

    expect(result.textId, 'text-123');
    expect(result.status, TtsProcessingStatus.textAudioProcessing);
  });

  test('TTS enqueue parses queued text id', () async {
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(<String, Object?>{
          'data': <String, Object?>{'text_id': 'text-123'},
          'message': 'tts text queued for processing',
          'status': 'Ok',
        }),
      ],
    );
    final client = _sdkClient(transport);

    final job = await client.enqueueSpeech(
      request: const TtsRequest(
        text: 'hello world',
        voice: TtsVoiceConfig(
          language: 'en',
          accent: 'swahili',
          gender: TtsVoiceGender.female,
          outputFormat: TtsOutputAudioFormat.opus,
        ),
      ),
    );

    expect(job.textId, 'text-123');
    final request = transport.requests.single;
    expect(
      request.url.toString(),
      'https://infer.voice.intron.io/tts/v1/enqueue',
    );
    expect(
      jsonDecode(utf8.decode(request.body!)),
      containsPair('output_audio_format', 'opus'),
    );
  });

  test('TTS status parses generated audio metadata', () async {
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(
          <String, Object?>{
            'data': <String, Object?>{
              'text_id': 'text-123',
              'processing_status': 'TTS_TEXT_AUDIO_GENERATED',
              'audio_path': 'https://example.test/audio.opus',
              'audio_duration_in_seconds': 2.5,
            },
          },
          headers: const <String, String>{'Retry-After': '4'},
        ),
      ],
    );
    final client = _sdkClient(transport);

    final status = await client.getTtsStatus('text-123');

    expect(status.textId, 'text-123');
    expect(status.status, TtsProcessingStatus.textAudioGenerated);
    expect(status.audioPath, 'https://example.test/audio.opus');
    expect(status.duration, const Duration(milliseconds: 2500));
    expect(status.metadata.retryAfter, const Duration(seconds: 4));
    expect(
      transport.requests.single.url.toString(),
      'https://infer.voice.intron.io/tts/v1/status/text-123',
    );
  });

  test('TTS polling returns generated audio after transitions', () async {
    final clock = _RecordingClock(DateTime.utc(2026, 1, 1));
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(<String, Object?>{
          'text_id': 'text-123',
          'processing_status': 'TTS_TEXT_AUDIO_QUEUED',
        }),
        _jsonResponse(<String, Object?>{
          'text_id': 'text-123',
          'processing_status': 'TTS_TEXT_AUDIO_PROCESSING',
        }),
        _jsonResponse(<String, Object?>{
          'text_id': 'text-123',
          'processing_status': 'TTS_TEXT_AUDIO_GENERATED',
          'audio_path': 'https://example.test/audio.wav',
        }),
      ],
    );
    final client = _sdkClient(transport, clock: clock);
    final statuses = <TtsProcessingStatus>[];

    final result = await client.waitForSpeech(
      textId: 'text-123',
      pollingInterval: const Duration(seconds: 1),
      timeout: const Duration(seconds: 5),
      onStatus: (status) => statuses.add(status.status),
    );

    expect(result.status, TtsProcessingStatus.textAudioGenerated);
    expect(result.audioPath, 'https://example.test/audio.wav');
    expect(statuses, const <TtsProcessingStatus>[
      TtsProcessingStatus.textAudioQueued,
      TtsProcessingStatus.textAudioProcessing,
      TtsProcessingStatus.textAudioGenerated,
    ]);
    expect(clock.delays, const <Duration>[
      Duration(seconds: 1),
      Duration(seconds: 1),
    ]);
  });

  test('TTS failed processing is typed', () async {
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(<String, Object?>{
          'text_id': 'text-123',
          'processing_status': 'TTS_TEXT_AUDIO_PROCESSING_FAILED',
          'failure_message': 'Voice could not be generated.',
        }),
      ],
    );
    final client = _sdkClient(transport);

    await expectLater(
      client.waitForSpeech(textId: 'text-123'),
      throwsA(
        isA<TtsProcessingFailedException>()
            .having((error) => error.textId, 'textId', 'text-123')
            .having(
              (error) => error.message,
              'message',
              'Voice could not be generated.',
            ),
      ),
    );
  });

  test('TTS validation rejects invalid text and voice fields', () {
    final transport = _RecordingHttpTransport(responses: const <Object>[]);
    final client = _sdkClient(transport);

    expect(
      () => client.generateSpeech(
        request: TtsRequest(
          text: 'a' * 4097,
          voice: const TtsVoiceConfig(
            language: 'en',
            accent: 'swahili',
            gender: TtsVoiceGender.female,
          ),
        ),
      ),
      throwsA(isA<IntronProtocolException>()),
    );
    expect(
      () => client.enqueueSpeech(
        request: const TtsRequest(
          text: 'hello',
          voice: TtsVoiceConfig(
            language: ' ',
            accent: 'swahili',
            gender: TtsVoiceGender.female,
          ),
        ),
      ),
      throwsA(isA<IntronProtocolException>()),
    );
    expect(
      () => client.enqueueSpeech(
        request: const TtsRequest(
          text: 'hello',
          voice: TtsVoiceConfig(
            language: 'en',
            accent: ' ',
            gender: TtsVoiceGender.female,
          ),
        ),
      ),
      throwsA(isA<IntronProtocolException>()),
    );
    expect(transport.requests, isEmpty);
  });

  test('TTS HTTP errors map through typed SDK errors', () async {
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(
          <String, Object?>{'message': 'Invalid text voice accent'},
          statusCode: 400,
        ),
      ],
    );
    final client = _sdkClient(transport);

    await expectLater(
      client.generateSpeech(
        request: const TtsRequest(
          text: 'hello',
          voice: TtsVoiceConfig(
            language: 'en',
            accent: 'unknown',
            gender: TtsVoiceGender.female,
          ),
        ),
      ),
      throwsA(
        isA<IntronProtocolException>().having(
          (error) => error.message,
          'message',
          'Invalid text voice accent',
        ),
      ),
    );
  });

  test('retry-after is honored for rate-limited requests', () async {
    final clock = _RecordingClock(DateTime.utc(2026, 1, 1));
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(
          <String, Object?>{'message': 'Too many requests'},
          statusCode: 429,
          headers: const <String, String>{'Retry-After': '3'},
        ),
        _jsonResponse(<String, Object?>{'ok': true}),
      ],
    );
    final client = _httpClient(transport, clock: clock);

    final response = await client.sendJson(
      method: IntronHttpMethod.get,
      path: '/v1/example',
    );

    expect(response.statusCode, 200);
    expect(transport.requests, hasLength(2));
    expect(clock.delays, const <Duration>[Duration(seconds: 3)]);
  });

  test('retry count is bounded for temporary transport failures', () async {
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        const SocketException('temporary'),
        const SocketException('temporary'),
        const SocketException('temporary'),
      ],
    );
    final client = _httpClient(
      transport,
      retryPolicy: const IntronRetryPolicy(
        maxRetries: 1,
        jitterFactor: 0,
        initialDelay: Duration(milliseconds: 1),
      ),
    );

    await expectLater(
      client.sendJson(method: IntronHttpMethod.get, path: '/v1/example'),
      throwsA(isA<IntronTransportException>()),
    );
    expect(transport.requests, hasLength(2));
  });

  test('cancellation stops retry waiting', () async {
    final clock = _BlockingClock(DateTime.utc(2026, 1, 1));
    final tokenSource = IntronCancellationTokenSource();
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(
          <String, Object?>{'message': 'Please retry'},
          statusCode: 503,
        ),
      ],
    );
    final client = _httpClient(transport, clock: clock);

    final future = client.sendJson(
      method: IntronHttpMethod.get,
      path: '/v1/example',
      cancellationToken: tokenSource.token,
    );
    await clock.started.future;
    tokenSource.cancel();

    await expectLater(future, throwsA(isA<IntronRequestCancelledException>()));
    expect(transport.requests, hasLength(1));
  });

  test('owned HTTP transport resources are disposed', () async {
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(<String, Object?>{'ok': true})
      ],
    );
    final client = _httpClient(transport, ownsTransport: true);

    await client.dispose();

    expect(transport.isClosed, isTrue);
  });

  test('non-retryable failures are not retried', () async {
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(
          <String, Object?>{'message': 'Invalid request'},
          statusCode: 400,
        ),
      ],
    );
    final client = _httpClient(transport);

    await expectLater(
      client.sendJson(method: IntronHttpMethod.get, path: '/v1/example'),
      throwsA(isA<IntronProtocolException>()),
    );
    expect(transport.requests, hasLength(1));
  });

  test('non-idempotent requests are not retried by default', () async {
    final transport = _RecordingHttpTransport(
      responses: <Object>[
        _jsonResponse(
          <String, Object?>{'message': 'Server unavailable'},
          statusCode: 503,
        ),
      ],
    );
    final client = _httpClient(transport);

    await expectLater(
      client.sendJson(
        method: IntronHttpMethod.post,
        path: '/v1/example',
        jsonBody: const <String, Object?>{'text': 'hello'},
        idempotent: false,
      ),
      throwsA(isA<IntronTransportException>()),
    );
    expect(transport.requests, hasLength(1));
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

IntronHttpClient _httpClient(
  _RecordingHttpTransport transport, {
  IntronClock? clock,
  IntronRetryPolicy retryPolicy = const IntronRetryPolicy(
    jitterFactor: 0,
    initialDelay: Duration(milliseconds: 1),
  ),
  bool ownsTransport = false,
}) {
  final config = IntronClientConfig(apiKey: 'test-development-key');
  final client = IntronClient(config: config);
  return IntronHttpClient(
    config: config,
    transport: transport,
    clock: clock ?? _RecordingClock(DateTime.utc(2026, 1, 1)),
    authorizationHeaders: client.resolveAuthorizationHeaders,
    retryPolicy: retryPolicy,
    ownsTransport: ownsTransport,
  );
}

IntronClient _sdkClient(
  _RecordingHttpTransport transport, {
  IntronClock? clock,
}) {
  return IntronClient(
    config: IntronClientConfig(apiKey: 'test-development-key'),
    httpTransport: transport,
    clock: clock ?? _RecordingClock(DateTime.utc(2026, 1, 1)),
  );
}

IntronClient _streamingClient(
  _FakeWebSocketTransport transport, {
  IntronClock? clock,
}) {
  return IntronClient(
    config: IntronClientConfig(apiKey: 'test-development-key'),
    webSocketTransport: transport,
    clock: clock,
  );
}

Future<void> _flushMicrotasks() async {
  await Future<void>.delayed(Duration.zero);
}

IntronHttpResponse _jsonResponse(
  Map<String, Object?> body, {
  int statusCode = 200,
  Map<String, String> headers = const <String, String>{},
}) {
  return IntronHttpResponse(
    statusCode: statusCode,
    headers: <String, String>{'Content-Type': 'application/json', ...headers},
    body: Uint8List.fromList(utf8.encode(jsonEncode(body))),
  );
}

final class _RecordingClock implements IntronClock {
  _RecordingClock(this.currentTime);

  DateTime currentTime;
  final List<Duration> delays = <Duration>[];

  @override
  Future<void> delay(Duration duration) async {
    delays.add(duration);
    currentTime = currentTime.add(duration);
  }

  @override
  DateTime now() => currentTime;
}

final class _BlockingClock implements IntronClock {
  _BlockingClock(this.currentTime);

  DateTime currentTime;
  final Completer<void> started = Completer<void>();

  @override
  Future<void> delay(Duration duration) {
    if (!started.isCompleted) {
      started.complete();
    }
    return Completer<void>().future;
  }

  @override
  DateTime now() => currentTime;
}

final class _ManualClock implements IntronClock {
  _ManualClock(this.currentTime);

  DateTime currentTime;
  final List<_PendingDelay> _pendingDelays = <_PendingDelay>[];

  @override
  Future<void> delay(Duration duration) {
    final completer = Completer<void>();
    _pendingDelays.add(_PendingDelay(currentTime.add(duration), completer));
    return completer.future;
  }

  @override
  DateTime now() => currentTime;

  void elapse(Duration duration) {
    currentTime = currentTime.add(duration);
    final readyDelays = _pendingDelays
        .where((delay) => !delay.dueAt.isAfter(currentTime))
        .toList();
    _pendingDelays.removeWhere((delay) => readyDelays.contains(delay));
    for (final delay in readyDelays) {
      delay.completer.complete();
    }
  }
}

final class _PendingDelay {
  _PendingDelay(this.dueAt, this.completer);

  final DateTime dueAt;
  final Completer<void> completer;
}

final class _MemoryUploadSource implements IntronFileUploadSource {
  _MemoryUploadSource({required this.fileName, required Uint8List bytes})
      : _bytes = bytes;

  final Uint8List _bytes;

  @override
  final String fileName;

  @override
  int? get length => _bytes.length;

  @override
  Stream<Uint8List> openRead() => Stream<Uint8List>.value(_bytes);
}

final class _UnreadUploadSource implements IntronFileUploadSource {
  _UnreadUploadSource({required this.fileName});

  int openReadCount = 0;

  @override
  final String fileName;

  @override
  int? get length => null;

  @override
  Stream<Uint8List> openRead() {
    openReadCount += 1;
    return const Stream<Uint8List>.empty();
  }
}

final class _RecordingHttpTransport implements IntronHttpTransport {
  _RecordingHttpTransport({required List<Object> responses})
      : _responses = Queue<Object>.of(responses);

  final Queue<Object> _responses;
  final List<IntronHttpRequest> requests = <IntronHttpRequest>[];
  bool isClosed = false;

  @override
  Future<void> close() async {
    isClosed = true;
  }

  @override
  Future<IntronHttpResponse> send(IntronHttpRequest request) async {
    requests.add(request);
    final response = _responses.removeFirst();
    if (response is IntronHttpResponse) {
      return response;
    }
    if (response is Exception) {
      throw response;
    }
    throw StateError('Unsupported fake response: $response');
  }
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
  _FakeWebSocketTransport({
    _FakeWebSocketConnection? connection,
    List<Object>? connections,
  })  : _connection = connection,
        _connections = Queue<Object>.of(connections ?? const <Object>[]);

  final _FakeWebSocketConnection? _connection;
  final Queue<Object> _connections;
  final List<IntronWebSocketRequest> requests = <IntronWebSocketRequest>[];

  @override
  Future<IntronWebSocketConnection> connect(
    IntronWebSocketRequest request,
  ) async {
    requests.add(request);
    if (_connections.isNotEmpty) {
      final connection = _connections.removeFirst();
      if (connection is IntronWebSocketConnection) {
        return connection;
      }
      if (connection is Exception) {
        throw connection;
      }
      throw StateError('Unsupported fake connection: $connection');
    }
    return _connection ?? _FakeWebSocketConnection();
  }
}

final class _FakeWebSocketConnection implements IntronWebSocketConnection {
  final StreamController<Object> _messages = StreamController<Object>();
  final List<String> sentText = <String>[];
  final List<Uint8List> sentBytes = <Uint8List>[];
  bool isClosed = false;

  @override
  Stream<Object> get messages => _messages.stream;

  @override
  void addBytes(Uint8List bytes) {
    sentBytes.add(bytes);
  }

  @override
  void addText(String message) {
    sentText.add(message);
  }

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    isClosed = true;
    await _messages.close();
  }

  void addServerMessage(Object message) {
    _messages.add(message);
  }

  void finishServerMessages() {
    _messages.close();
  }
}

final class _SingleListenAudioStream extends Stream<Uint8List> {
  _SingleListenAudioStream(this._inner);

  final Stream<Uint8List> _inner;
  int listenCount = 0;

  @override
  StreamSubscription<Uint8List> listen(
    void Function(Uint8List event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    listenCount += 1;
    if (listenCount > 1) {
      throw StateError('Audio stream listened to more than once.');
    }
    return _inner.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }
}

final class _SingleListenTextStream extends Stream<String> {
  _SingleListenTextStream(this._inner);

  final Stream<String> _inner;
  int listenCount = 0;

  @override
  StreamSubscription<String> listen(
    void Function(String event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    listenCount += 1;
    if (listenCount > 1) {
      throw StateError('Text stream listened to more than once.');
    }
    return _inner.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }
}
