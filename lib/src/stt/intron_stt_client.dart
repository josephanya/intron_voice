import 'dart:convert';

import '../errors/intron_exceptions.dart';
import '../transport/intron_http_client.dart';
import '../transport/intron_http_transport.dart';
import '../utilities/intron_cancellation_token.dart';
import '../utilities/intron_clock.dart';
import 'stt_file_models.dart';

/// Progress callback for asynchronous STT polling.
typedef SttStatusCallback = void Function(SttJobStatus status);

/// Client for STT API operations.
class IntronSttClient {
  /// Creates an STT client.
  const IntronSttClient({required this.httpClient, required this.clock});

  /// Shared HTTP client used by this STT client.
  final IntronHttpClient httpClient;

  /// Clock used for polling delays.
  final IntronClock clock;

  /// Uploads an audio file for asynchronous transcription.
  Future<SttJob> uploadAudioFile({
    required SttAudioFile audioFile,
    SttUploadOptions options = const SttUploadOptions(),
    IntronCancellationToken? cancellationToken,
  }) async {
    final fields = <IntronMultipartField>[
      IntronMultipartField(
        name: 'audio_file_name',
        value: audioFile.source.fileName,
      ),
      ..._optionFields(options),
    ];

    final response = await httpClient.sendMultipart(
      path: '/file/v1/upload',
      fields: fields,
      files: <IntronMultipartFile>[
        IntronMultipartFile(
          name: 'audio_file_blob',
          source: audioFile.source,
        ),
      ],
      cancellationToken: cancellationToken,
    );
    final body = _decodeObject(response.body);

    return SttJob(
      fileId: _requiredString(body, const <String>['file_id', 'fileId', 'id']),
      status: _statusValue(body),
      audioFileName: _optionalString(body, const <String>[
        'audio_file_name',
        'audioFileName',
        'file_name',
      ]),
      metadata: _metadata(response),
    );
  }

  /// Uploads an audio file for synchronous transcription.
  Future<SttResult> transcribeAudioFileSync({
    required SttAudioFile audioFile,
    SttUploadOptions options = const SttUploadOptions(),
    IntronCancellationToken? cancellationToken,
  }) async {
    SttAudioFile.validateDuration(audioFile.duration);

    final response = await httpClient.sendMultipart(
      path: '/file/v1/upload/sync',
      fields: <IntronMultipartField>[
        IntronMultipartField(
          name: 'audio_file_name',
          value: audioFile.source.fileName,
        ),
        ..._optionFields(options),
      ],
      files: <IntronMultipartFile>[
        IntronMultipartFile(
          name: 'audio_file_blob',
          source: audioFile.source,
        ),
      ],
      acceptedStatusCodes: const <int>{400, 503},
      cancellationToken: cancellationToken,
    );

    final body = _responseDataObject(response.body);
    if (response.statusCode == 400) {
      throw SttAudioDurationLimitException(
        _optionalString(body, const <String>['message', 'error', 'detail']) ??
            'Synchronous STT file transcription supports audio of 120 seconds or less.',
        duration: audioFile.duration,
        maxDuration: SttAudioFile.maxSyncDuration,
        statusCode: response.statusCode,
        requestId: _metadata(response).requestId,
      );
    }

    final fileId = _requiredString(body, const <String>[
      'file_id',
      'fileId',
      'id',
    ]);
    final status = _statusValue(body);
    final metadata = _metadata(response);

    if (response.statusCode == 503) {
      return SttResult(
        fileId: fileId,
        status: status,
        transcript: '',
        audioFileName: _audioFileName(body),
        processedDuration: _durationValue(body),
        structuredPostProcessing: _structuredPostProcessing(body),
        continuationFileId: fileId,
        metadata: metadata,
      );
    }

    return SttResult(
      fileId: fileId,
      status: status,
      transcript: _optionalString(body, const <String>[
            'audio_transcript',
            'transcript',
            'transcript_text',
            'text',
          ]) ??
          '',
      audioFileName: _audioFileName(body),
      processedDuration: _durationValue(body),
      structuredPostProcessing: _structuredPostProcessing(body),
      metadata: metadata,
    );
  }

  /// Gets the current status for an asynchronous STT file job.
  Future<SttJobStatus> getFileStatus(
    String fileId, {
    bool structuredPostProcessing = false,
    IntronCancellationToken? cancellationToken,
  }) async {
    _validateFileId(fileId);

    final response = await httpClient.sendJson(
      method: IntronHttpMethod.get,
      path: '/file/v1/status/${Uri.encodeComponent(fileId)}',
      queryParameters: <String, String>{
        if (structuredPostProcessing) 'get_structured_post_processing': 't',
      },
      cancellationToken: cancellationToken,
    );

    return _parseStatus(response, fallbackFileId: fileId);
  }

  /// Waits until asynchronous file transcription reaches a terminal state.
  Future<SttResult> waitForTranscription({
    required String fileId,
    Duration pollingInterval = const Duration(seconds: 2),
    Duration timeout = const Duration(minutes: 10),
    bool structuredPostProcessing = false,
    SttStatusCallback? onStatus,
    IntronCancellationToken? cancellationToken,
  }) async {
    _validateFileId(fileId);
    if (pollingInterval <= Duration.zero) {
      throw const IntronProtocolException('Polling interval must be positive.');
    }
    if (timeout <= Duration.zero) {
      throw const IntronTimeoutException('Polling timeout must be positive.');
    }

    final token = cancellationToken ?? IntronCancellationToken.none;
    final deadline = clock.now().add(timeout);

    while (true) {
      token.throwIfCancelled();
      final status = await getFileStatus(
        fileId,
        structuredPostProcessing: structuredPostProcessing,
        cancellationToken: token,
      );
      onStatus?.call(status);

      if (status.status == SttProcessingStatus.fileTranscribed) {
        return SttResult(
          fileId: status.fileId,
          status: status.status,
          transcript: status.transcript ?? '',
          audioFileName: status.audioFileName,
          processedDuration: status.processedDuration,
          structuredPostProcessing: status.structuredPostProcessing,
          continuationFileId: null,
          metadata: status.metadata,
        );
      }

      if (status.status == SttProcessingStatus.fileProcessingFailed) {
        throw SttProcessingFailedException(
          status.failureMessage ?? 'STT file processing failed.',
          fileId: status.fileId,
          requestId: status.metadata.requestId,
          retryAfter: status.metadata.retryAfter,
        );
      }

      final now = clock.now();
      if (!now.add(pollingInterval).isBefore(deadline)) {
        throw IntronTimeoutException(
          'Timed out waiting for STT file transcription.',
          requestId: status.metadata.requestId,
        );
      }

      await Future.any(<Future<void>>[
        clock.delay(status.metadata.retryAfter ?? pollingInterval),
        token.whenCancelled,
      ]);
    }
  }

  List<IntronMultipartField> _optionFields(SttUploadOptions options) {
    return <IntronMultipartField>[
      if (options.language != null)
        IntronMultipartField(
          name: 'use_language_asr_input',
          value: options.language!,
        ),
      if (options.enableDiarization != null)
        IntronMultipartField(
          name: 'use_diarization',
          value: options.enableDiarization! ? 'TRUE' : 'FALSE',
        ),
      if (options.templateId != null)
        IntronMultipartField(
            name: 'use_template_id', value: options.templateId!),
      if (options.category != null)
        IntronMultipartField(name: 'use_category', value: options.category!),
      for (final option in options.postProcessingOptions.entries)
        IntronMultipartField(name: option.key, value: option.value),
    ];
  }

  SttJobStatus _parseStatus(
    IntronHttpResponse response, {
    required String fallbackFileId,
  }) {
    final body = _decodeObject(response.body);
    return SttJobStatus(
      fileId:
          _optionalString(body, const <String>['file_id', 'fileId', 'id']) ??
              fallbackFileId,
      status: _statusValue(body),
      audioFileName: _audioFileName(body),
      transcript: _optionalString(body, const <String>[
        'audio_transcript',
        'transcript',
        'transcript_text',
        'text',
      ]),
      processedDuration: _durationValue(body),
      structuredPostProcessing: _structuredPostProcessing(body),
      failureMessage: _optionalString(body, const <String>[
        'failure_message',
        'failureMessage',
        'error',
        'message',
      ]),
      metadata: _metadata(response),
    );
  }

  SttRequestMetadata _metadata(IntronHttpResponse response) {
    return SttRequestMetadata(
      requestId: _header(response.headers, 'x-request-id') ??
          _header(response.headers, 'request-id') ??
          _header(response.headers, 'x-amzn-requestid'),
      retryAfter: _retryAfter(response.headers),
    );
  }
}

Map<String, Object?> _responseDataObject(List<int> body) {
  final decoded = _decodeObject(body);
  final data = decoded['data'];
  if (data is Map<String, Object?>) {
    return <String, Object?>{...decoded, ...data};
  }

  return decoded;
}

Map<String, Object?> _decodeObject(List<int> body) {
  Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(body));
  } on FormatException catch (error) {
    throw IntronProtocolException(
      'Malformed STT file response.',
      cause: error,
    );
  }

  if (decoded is! Map<String, Object?>) {
    throw const IntronProtocolException('Expected STT response object.');
  }

  return decoded;
}

String _requiredString(Map<String, Object?> body, List<String> keys) {
  final value = _optionalString(body, keys);
  if (value == null || value.isEmpty) {
    throw IntronProtocolException(
        'Missing required STT response field: $keys.');
  }

  return value;
}

String? _optionalString(Map<String, Object?> body, List<String> keys) {
  for (final key in keys) {
    final value = body[key];
    if (value is String) {
      return value;
    }
    if (value is num || value is bool) {
      return value.toString();
    }
  }

  return null;
}

SttProcessingStatus _statusValue(Map<String, Object?> body) {
  return SttProcessingStatus.parse(
    _requiredString(body, const <String>[
      'processing_status',
      'processingStatus',
      'status',
    ]),
  );
}

Duration? _durationValue(Map<String, Object?> body) {
  final value = body['processed_duration'] ??
      body['processedDuration'] ??
      body['processed_audio_duration_in_seconds'] ??
      body['processedAudioDurationInSeconds'] ??
      body['duration'] ??
      body['audio_duration'];
  if (value is int) {
    return Duration(seconds: value);
  }
  if (value is double) {
    return Duration(milliseconds: (value * 1000).round());
  }
  if (value is String) {
    final seconds = double.tryParse(value);
    if (seconds != null) {
      return Duration(milliseconds: (seconds * 1000).round());
    }
  }

  return null;
}

String? _audioFileName(Map<String, Object?> body) {
  return _optionalString(body, const <String>[
    'audio_file_name',
    'audioFileName',
    'file_name',
  ]);
}

Object? _structuredPostProcessing(Map<String, Object?> body) {
  return body['structured_post_processing'] ??
      body['structuredPostProcessing'] ??
      body['post_processing'] ??
      body['postProcessing'];
}

Duration? _retryAfter(Map<String, String> headers) {
  final value = _header(headers, 'retry-after');
  if (value == null) {
    return null;
  }
  final seconds = int.tryParse(value);
  return seconds == null ? null : Duration(seconds: seconds);
}

String? _header(Map<String, String> headers, String name) {
  final lowerName = name.toLowerCase();
  for (final entry in headers.entries) {
    if (entry.key.toLowerCase() == lowerName) {
      return entry.value;
    }
  }

  return null;
}

void _validateFileId(String fileId) {
  if (fileId.trim().isEmpty) {
    throw const IntronProtocolException('STT file id must not be empty.');
  }
}
