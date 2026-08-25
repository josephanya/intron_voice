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
    expect(request.multipartFields, hasLength(1));
    expect(request.multipartFields.single.name, 'audio_file_name');
    expect(request.multipartFields.single.value, 'visit.wav');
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
