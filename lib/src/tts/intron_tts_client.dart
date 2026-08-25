import 'dart:convert';
import 'dart:typed_data';

import '../errors/intron_exceptions.dart';
import '../transport/intron_http_client.dart';
import '../transport/intron_http_transport.dart';
import '../utilities/intron_cancellation_token.dart';
import '../utilities/intron_clock.dart';
import 'tts_models.dart';

/// Progress callback for queued TTS polling.
typedef TtsStatusCallback = void Function(TtsJobStatus status);

/// Client for TTS REST API operations.
class IntronTtsClient {
  /// Creates a TTS client.
  const IntronTtsClient({required this.httpClient, required this.clock});

  /// Shared HTTP client used by this TTS client.
  final IntronHttpClient httpClient;

  /// Clock used for polling delays.
  final IntronClock clock;

  /// Generates speech synchronously for [request].
  Future<TtsGenerationResult> generateSpeech({
    required TtsRequest request,
    IntronCancellationToken? cancellationToken,
  }) async {
    request.validate();
    final response = await httpClient.sendJson(
      method: IntronHttpMethod.post,
      path: '/tts/v1/generate',
      jsonBody: request.toJson(),
      acceptedStatusCodes: const <int>{503},
      idempotent: false,
      cancellationToken: cancellationToken,
    );

    final metadata = _metadata(response);
    if (!_isJsonResponse(response)) {
      return TtsGenerationResult(
        status: TtsProcessingStatus.textAudioGenerated,
        audioBytes: _audioBytes(response),
        metadata: metadata,
      );
    }

    final body = _responseDataObject(response.body);
    return TtsGenerationResult(
      textId: _optionalString(body, const <String>['text_id', 'textId', 'id']),
      status: _statusValue(
        body,
        fallback: response.statusCode == 503
            ? TtsProcessingStatus.textAudioProcessing
            : null,
      ),
      audioPath:
          _optionalString(body, const <String>['audio_path', 'audioPath']),
      audioBytes: _audioBytes(response),
      duration: _durationValue(body),
      failureMessage: _failureMessage(body),
      metadata: metadata,
    );
  }

  /// Queues speech generation for [request].
  Future<TtsJob> enqueueSpeech({
    required TtsRequest request,
    IntronCancellationToken? cancellationToken,
  }) async {
    request.validate();
    final response = await httpClient.sendJson(
      method: IntronHttpMethod.post,
      path: '/tts/v1/enqueue',
      jsonBody: request.toJson(),
      idempotent: false,
      cancellationToken: cancellationToken,
    );
    final body = _responseDataObject(response.body);

    return TtsJob(
      textId: _requiredString(body, const <String>['text_id', 'textId', 'id']),
      metadata: _metadata(response),
    );
  }

  /// Gets the current status for a queued TTS job.
  Future<TtsJobStatus> getTtsStatus(
    String textId, {
    IntronCancellationToken? cancellationToken,
  }) async {
    _validateTextId(textId);
    final response = await httpClient.sendJson(
      method: IntronHttpMethod.get,
      path: '/tts/v1/status/${Uri.encodeComponent(textId)}',
      cancellationToken: cancellationToken,
    );

    return _parseStatus(response, fallbackTextId: textId);
  }

  /// Waits until queued TTS generation reaches a terminal state.
  Future<TtsJobStatus> waitForSpeech({
    required String textId,
    Duration pollingInterval = const Duration(seconds: 2),
    Duration timeout = const Duration(minutes: 10),
    TtsStatusCallback? onStatus,
    IntronCancellationToken? cancellationToken,
  }) async {
    _validateTextId(textId);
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
      final status = await getTtsStatus(textId, cancellationToken: token);
      onStatus?.call(status);

      if (status.status == TtsProcessingStatus.textAudioGenerated) {
        return status;
      }

      if (status.status == TtsProcessingStatus.textAudioProcessingFailed) {
        throw TtsProcessingFailedException(
          status.failureMessage ?? 'TTS text audio generation failed.',
          textId: status.textId,
          requestId: status.metadata.requestId,
          retryAfter: status.metadata.retryAfter,
        );
      }

      final now = clock.now();
      if (!now.add(pollingInterval).isBefore(deadline)) {
        throw IntronTimeoutException(
          'Timed out waiting for TTS audio generation.',
          requestId: status.metadata.requestId,
        );
      }

      await Future.any(<Future<void>>[
        clock.delay(status.metadata.retryAfter ?? pollingInterval),
        token.whenCancelled,
      ]);
    }
  }

  TtsJobStatus _parseStatus(
    IntronHttpResponse response, {
    required String fallbackTextId,
  }) {
    final body = _responseDataObject(response.body);
    return TtsJobStatus(
      textId:
          _optionalString(body, const <String>['text_id', 'textId', 'id']) ??
              fallbackTextId,
      status: _statusValue(body),
      audioPath:
          _optionalString(body, const <String>['audio_path', 'audioPath']),
      audioBytes: _audioBytes(response),
      duration: _durationValue(body),
      failureMessage: _failureMessage(body),
      metadata: _metadata(response),
    );
  }

  TtsRequestMetadata _metadata(IntronHttpResponse response) {
    return TtsRequestMetadata(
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
      'Malformed TTS response.',
      cause: error,
    );
  }

  if (decoded is! Map<String, Object?>) {
    throw const IntronProtocolException('Expected TTS response object.');
  }

  return decoded;
}

String _requiredString(Map<String, Object?> body, List<String> keys) {
  final value = _optionalString(body, keys);
  if (value == null || value.isEmpty) {
    throw IntronProtocolException(
        'Missing required TTS response field: $keys.');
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

TtsProcessingStatus _statusValue(
  Map<String, Object?> body, {
  TtsProcessingStatus? fallback,
}) {
  final value = _optionalString(body, const <String>[
    'processing_status',
    'processingStatus',
    'status',
  ]);
  if (value == null || value.isEmpty) {
    if (fallback != null) {
      return fallback;
    }
    throw const IntronProtocolException(
      'Missing required TTS response field: processing_status.',
    );
  }

  return TtsProcessingStatus.parse(value);
}

Duration? _durationValue(Map<String, Object?> body) {
  final value = body['audio_duration_in_seconds'] ??
      body['audioDurationInSeconds'] ??
      body['duration'];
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

String? _failureMessage(Map<String, Object?> body) {
  return _optionalString(body, const <String>[
    'failure_message',
    'failureMessage',
    'error',
    'message',
  ]);
}

Uint8List? _audioBytes(IntronHttpResponse response) {
  final contentType = _header(response.headers, 'content-type');
  if (contentType != null && contentType.toLowerCase().contains('json')) {
    return null;
  }
  return response.body.isEmpty ? null : Uint8List.fromList(response.body);
}

bool _isJsonResponse(IntronHttpResponse response) {
  final contentType = _header(response.headers, 'content-type');
  if (contentType != null && contentType.toLowerCase().contains('json')) {
    return true;
  }

  final text = utf8.decode(response.body, allowMalformed: true).trimLeft();
  return text.startsWith('{') || text.startsWith('[');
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

void _validateTextId(String textId) {
  if (textId.trim().isEmpty) {
    throw const IntronProtocolException('TTS text id must not be empty.');
  }
}
