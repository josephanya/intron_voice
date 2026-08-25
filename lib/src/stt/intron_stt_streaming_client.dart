import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../client/intron_client_config.dart';
import '../errors/intron_exceptions.dart';
import '../transport/intron_web_socket_transport.dart';
import '../utilities/intron_cancellation_token.dart';
import 'stt_streaming_models.dart';

/// Client for WebSocket STT streaming operations.
class IntronSttStreamingClient {
  /// Creates a streaming STT client.
  const IntronSttStreamingClient({
    required this.config,
    required this.transport,
    required Future<Map<String, String>> Function() authorizationHeaders,
  }) : _authorizationHeaders = authorizationHeaders;

  /// Client configuration used to resolve the WebSocket endpoint.
  final IntronClientConfig config;

  /// Injectable WebSocket transport.
  final IntronWebSocketTransport transport;

  final Future<Map<String, String>> Function() _authorizationHeaders;

  /// Starts a WebSocket STT stream for [audioStream].
  Future<SttStreamingSession> startStreamingTranscription({
    required Stream<Uint8List> audioStream,
    SttStreamingOptions options = const SttStreamingOptions(),
    IntronCancellationToken? cancellationToken,
  }) async {
    options.validate();
    final token = cancellationToken ?? IntronCancellationToken.none;
    token.throwIfCancelled();

    final connection = await transport.connect(
      IntronWebSocketRequest(
        url: _streamingUrl(options),
        headers: await _authorizationHeaders(),
      ),
    );
    final session = SttStreamingSession._(
      connection: connection,
      cancellationToken: token,
    );
    session._start(audioStream);
    return session;
  }

  Uri _streamingUrl(SttStreamingOptions options) {
    return config.websocketBaseUrl.resolve('/stt/v1/stream').replace(
      queryParameters: <String, String>{
        'sample_rate': options.sampleRate.toString(),
        'bit_rate': options.bitDepth.toString(),
        'num_channels': options.channels.toString(),
        'use_language_asr_input': options.language,
      },
    );
  }
}

/// Active STT streaming WebSocket session.
class SttStreamingSession {
  SttStreamingSession._({
    required IntronWebSocketConnection connection,
    required IntronCancellationToken cancellationToken,
  })  : _connection = connection,
        _cancellationToken = cancellationToken;

  final IntronWebSocketConnection _connection;
  final IntronCancellationToken _cancellationToken;
  final StreamController<SttStreamingEvent> _events =
      StreamController<SttStreamingEvent>.broadcast();
  final StreamController<SttTranscriptEvent> _transcriptEvents =
      StreamController<SttTranscriptEvent>.broadcast();
  final Completer<void> _done = Completer<void>();
  final List<Uint8List> _pendingAudioChunks = <Uint8List>[];

  StreamSubscription<Object>? _messageSubscription;
  StreamSubscription<Uint8List>? _audioSubscription;
  var _isReady = false;
  var _isAudioDone = false;
  var _isCommitted = false;
  var _isDisposed = false;
  var _nextAckId = 1;

  /// Stream of all typed server and SDK streaming events.
  Stream<SttStreamingEvent> get events => _events.stream;

  /// Stream of partial and committed transcript events.
  Stream<SttTranscriptEvent> get transcriptEvents => _transcriptEvents.stream;

  /// Completes when the session has closed and local resources are released.
  Future<void> get done => _done.future;

  /// Sends a commit message if it has not already been sent.
  Future<void> commit() async {
    if (_isDisposed || _isCommitted) {
      return;
    }
    if (!_isReady) {
      _isAudioDone = true;
      return;
    }

    _connection
        .addText(jsonEncode(<String, Object?>{'message_type': 'COMMIT'}));
    _isCommitted = true;
  }

  /// Cancels subscriptions and closes the WebSocket connection.
  Future<void> dispose() async {
    if (_isDisposed) {
      return;
    }
    _isDisposed = true;
    await _audioSubscription?.cancel();
    await _messageSubscription?.cancel();
    await _connection.close();
    await _closeControllers();
  }

  void _start(Stream<Uint8List> audioStream) {
    _messageSubscription = _connection.messages.listen(
      _handleServerMessage,
      onError: (Object error) => _emitInvalid('WebSocket message failed.'),
      onDone: _finish,
      cancelOnError: false,
    );
    _audioSubscription = audioStream.listen(
      _handleAudioChunk,
      onError: (Object error) {
        _emitInvalid('Audio stream failed.');
      },
      onDone: () {
        _isAudioDone = true;
        _flushAudioIfReady();
        unawaited(commit());
      },
      cancelOnError: false,
    );
    unawaited(_disposeWhenCancelled());
  }

  Future<void> _disposeWhenCancelled() async {
    await _cancellationToken.whenCancelled;
    await dispose();
  }

  void _handleAudioChunk(Uint8List chunk) {
    if (_isDisposed) {
      return;
    }

    try {
      SttStreamingOptions.validateChunk(chunk);
    } on IntronApiException catch (error) {
      _emitInvalid(error.message);
      unawaited(dispose());
      return;
    }

    if (!_isReady) {
      _pendingAudioChunks.add(chunk);
      return;
    }

    _sendAudioChunk(chunk);
  }

  void _handleServerMessage(Object message) {
    if (_isDisposed) {
      return;
    }

    final payload = _decodeServerMessage(message);
    if (payload == null) {
      _emitInvalid('Invalid STT streaming server message.');
      return;
    }

    final messageType = payload['message_type'];
    if (messageType is! String) {
      _emitInvalid('Missing STT streaming message type.');
      return;
    }

    final type = SttStreamingEventType.parse(messageType);
    final event = SttStreamingEvent(
      type: type,
      ackId: _optionalInt(payload, const <String>['ack_id', 'ackId']),
      text: _optionalString(payload, const <String>[
        'transcript',
        'transcript_text',
        'text',
        'partial_transcript',
        'committed_transcript',
      ]),
      message: _optionalString(payload, const <String>[
        'message',
        'error',
        'detail',
      ]),
      raw: payload,
    );
    _events.add(event);

    if (type == SttStreamingEventType.sessionCreated) {
      _isReady = true;
      _flushAudioIfReady();
      if (_isAudioDone) {
        unawaited(commit());
      }
      return;
    }

    if (type == SttStreamingEventType.partialTranscript ||
        type == SttStreamingEventType.committedTranscript) {
      final text = event.text;
      if (text != null) {
        _transcriptEvents.add(
          SttTranscriptEvent(
            text: text,
            isFinal: type == SttStreamingEventType.committedTranscript,
            ackId: event.ackId,
            raw: payload,
          ),
        );
      }
    }
  }

  void _flushAudioIfReady() {
    if (!_isReady || _isDisposed) {
      return;
    }

    for (final chunk in _pendingAudioChunks) {
      _sendAudioChunk(chunk);
    }
    _pendingAudioChunks.clear();
  }

  void _sendAudioChunk(Uint8List chunk) {
    _connection.addText(
      jsonEncode(<String, Object?>{
        'message_type': 'INPUT_AUDIO_CHUNK',
        'audio_base_64': base64Encode(chunk),
        'ack_id': _nextAckId,
      }),
    );
    _nextAckId += 1;
  }

  Map<String, Object?>? _decodeServerMessage(Object message) {
    Object? decoded;
    try {
      if (message is String) {
        decoded = jsonDecode(message);
      } else if (message is List<int>) {
        decoded = jsonDecode(utf8.decode(message));
      } else {
        return null;
      }
    } on FormatException {
      return null;
    }

    return decoded is Map<String, Object?> ? decoded : null;
  }

  void _emitInvalid(String message) {
    _events.add(
      SttStreamingEvent(
        type: SttStreamingEventType.invalidMessage,
        message: message,
      ),
    );
  }

  Future<void> _finish() async {
    if (_isDisposed) {
      await _closeControllers();
      return;
    }
    _isDisposed = true;
    await _audioSubscription?.cancel();
    await _closeControllers();
  }

  Future<void> _closeControllers() async {
    if (!_events.isClosed) {
      await _events.close();
    }
    if (!_transcriptEvents.isClosed) {
      await _transcriptEvents.close();
    }
    if (!_done.isCompleted) {
      _done.complete();
    }
  }
}

String? _optionalString(Map<String, Object?> payload, List<String> keys) {
  for (final key in keys) {
    final value = payload[key];
    if (value is String) {
      return value;
    }
  }

  return null;
}

int? _optionalInt(Map<String, Object?> payload, List<String> keys) {
  for (final key in keys) {
    final value = payload[key];
    if (value is int) {
      return value;
    }
    if (value is String) {
      return int.tryParse(value);
    }
  }

  return null;
}
