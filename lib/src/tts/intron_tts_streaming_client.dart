import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../client/intron_client_config.dart';
import '../errors/intron_exceptions.dart';
import '../transport/intron_web_socket_transport.dart';
import '../utilities/intron_cancellation_token.dart';
import '../utilities/intron_clock.dart';
import 'tts_streaming_models.dart';

/// Client for WebSocket TTS streaming operations.
class IntronTtsStreamingClient {
  /// Creates a streaming TTS client.
  const IntronTtsStreamingClient({
    required this.config,
    required this.transport,
    required this.clock,
    required Future<Map<String, String>> Function() authorizationHeaders,
  }) : _authorizationHeaders = authorizationHeaders;

  /// Client configuration used to resolve the WebSocket endpoint.
  final IntronClientConfig config;

  /// Injectable WebSocket transport.
  final IntronWebSocketTransport transport;

  /// Clock used for rollover and reconnect delays.
  final IntronClock clock;

  final Future<Map<String, String>> Function() _authorizationHeaders;

  /// Starts a WebSocket TTS stream for [textStream].
  Future<TtsStreamingSession> startStreamingSpeech({
    required Stream<String> textStream,
    required TtsStreamingOptions options,
    IntronCancellationToken? cancellationToken,
  }) async {
    options.validate();
    final token = cancellationToken ?? IntronCancellationToken.none;
    token.throwIfCancelled();

    final session = TtsStreamingSession._(
      connect: () async {
        return transport.connect(
          IntronWebSocketRequest(
            url: _streamingUrl(options),
            headers: await _authorizationHeaders(),
          ),
        );
      },
      cancellationToken: token,
      clock: clock,
      rolloverAfter: options.sessionRolloverAfter,
    );
    await session._start(textStream);
    return session;
  }

  Uri _streamingUrl(TtsStreamingOptions options) {
    return config.websocketBaseUrl.resolve('/tts/v1/stream').replace(
      queryParameters: <String, String>{
        'voice_accent': options.voice.accent,
        'voice_gender': options.voice.gender.value,
        'voice_language': options.voice.language,
        'output_audio_format': options.voice.outputFormat.value,
      },
    );
  }
}

/// Active TTS streaming WebSocket session.
class TtsStreamingSession {
  TtsStreamingSession._({
    required Future<IntronWebSocketConnection> Function() connect,
    required IntronCancellationToken cancellationToken,
    required IntronClock clock,
    required Duration rolloverAfter,
  })  : _connect = connect,
        _cancellationToken = cancellationToken,
        _clock = clock,
        _rolloverAfter = rolloverAfter;

  final Future<IntronWebSocketConnection> Function() _connect;
  final IntronCancellationToken _cancellationToken;
  final IntronClock _clock;
  final Duration _rolloverAfter;
  IntronWebSocketConnection? _connection;
  final StreamController<TtsStreamingEvent> _events =
      StreamController<TtsStreamingEvent>.broadcast();
  final StreamController<TtsAudioChunkEvent> _audioChunkEvents =
      StreamController<TtsAudioChunkEvent>.broadcast();
  final StreamController<TtsSessionStateEvent> _stateEvents =
      StreamController<TtsSessionStateEvent>.broadcast();
  final Completer<void> _done = Completer<void>();
  final List<String> _pendingTextChunks = <String>[];

  StreamSubscription<Object>? _messageSubscription;
  StreamSubscription<String>? _textSubscription;
  TtsSessionState _state = TtsSessionState.connecting;
  var _isReady = false;
  var _isTextDone = false;
  var _isCommitted = false;
  var _isDisposed = false;
  var _isReconnecting = false;
  var _expectingSocketClose = false;
  var _nextAckId = 1;
  var _sessionIndex = 0;
  var _rolloverGeneration = 0;

  /// Stream of all typed server and SDK streaming events.
  Stream<TtsStreamingEvent> get events => _events.stream;

  /// Stream of decoded TTS audio chunks.
  Stream<TtsAudioChunkEvent> get audioChunkEvents => _audioChunkEvents.stream;

  /// Stream of session lifecycle state changes.
  Stream<TtsSessionStateEvent> get stateEvents => _stateEvents.stream;

  /// Current lifecycle state.
  TtsSessionState get state => _state;

  /// Zero-based index of the active WebSocket session.
  int get sessionIndex => _sessionIndex;

  /// Completes when the session has closed and local resources are released.
  Future<void> get done => _done.future;

  /// Requests audio for a previously submitted text chunk.
  void fetchAudioChunk(int chunkId) {
    if (_isDisposed) {
      return;
    }
    if (chunkId <= 0) {
      throw const IntronProtocolException('TTS chunk id must be positive.');
    }

    _connection?.addText(
      jsonEncode(<String, Object?>{
        'message_type': 'FETCH_AUDIO_CHUNK',
        'chunk_id': chunkId,
      }),
    );
  }

  /// Sends a commit message if it has not already been sent.
  Future<void> commit() async {
    if (_isDisposed || _isCommitted) {
      return;
    }
    if (!_isReady) {
      _isTextDone = true;
      return;
    }

    _setState(TtsSessionState.committing);
    _connection
        ?.addText(jsonEncode(<String, Object?>{'message_type': 'COMMIT'}));
    _isCommitted = true;
  }

  /// Cancels subscriptions and closes the WebSocket connection.
  Future<void> dispose() async {
    if (_isDisposed) {
      return;
    }
    _isDisposed = true;
    _rolloverGeneration += 1;
    if (_state != TtsSessionState.failed &&
        _state != TtsSessionState.completed) {
      _setState(TtsSessionState.cancelled);
    }
    await _textSubscription?.cancel();
    await _messageSubscription?.cancel();
    await _connection?.close();
    await _closeControllers();
  }

  Future<void> _start(Stream<String> textStream) async {
    await _openConnection(isReconnect: false);
    if (_isDisposed) {
      return;
    }
    _textSubscription = textStream.listen(
      _handleTextChunk,
      onError: (Object error) {
        _fail(IntronTransportException('Text stream failed.', cause: error));
      },
      onDone: () {
        _isTextDone = true;
        _flushTextIfReady();
        unawaited(commit());
      },
      cancelOnError: false,
    );
    unawaited(_disposeWhenCancelled());
  }

  Future<void> _openConnection({required bool isReconnect}) async {
    if (_isDisposed) {
      return;
    }

    _setState(
      isReconnect ? TtsSessionState.reconnecting : TtsSessionState.connecting,
    );
    try {
      _connection = await _connect();
    } on Object catch (error) {
      _fail(IntronApiException.fromTransportError(error));
      return;
    }

    _isReady = false;
    _isCommitted = false;
    final connection = _connection;
    if (connection == null) {
      return;
    }
    _messageSubscription = connection.messages.listen(
      _handleServerMessage,
      onError: (Object error) => _fail(
        IntronApiException.fromTransportError(error),
      ),
      onDone: _finish,
      cancelOnError: false,
    );
    _startRolloverTimer();
  }

  Future<void> _disposeWhenCancelled() async {
    await _cancellationToken.whenCancelled;
    await dispose();
  }

  void _handleTextChunk(String chunk) {
    if (_isDisposed) {
      return;
    }

    try {
      TtsStreamingOptions.validateTextChunk(chunk);
    } on IntronApiException catch (error) {
      _emitInvalid(error.message);
      unawaited(dispose());
      return;
    }

    if (!_isReady) {
      _pendingTextChunks.add(chunk);
      return;
    }

    _sendTextChunk(chunk);
  }

  void _handleServerMessage(Object message) {
    if (_isDisposed) {
      return;
    }

    final payload = _decodeServerMessage(message);
    if (payload == null) {
      _emitInvalid('Invalid TTS streaming server message.');
      return;
    }

    final messageType = payload['message_type'];
    if (messageType is! String) {
      _emitInvalid('Missing TTS streaming message type.');
      return;
    }

    final type = TtsStreamingEventType.parse(messageType);
    final event = TtsStreamingEvent(
      type: type,
      sessionIndex: _sessionIndex,
      ackId: _optionalInt(payload, const <String>['ack_id', 'ackId']),
      chunkId: _optionalInt(payload, const <String>['chunk_id', 'chunkId']),
      audioBytes: _optionalAudioBytes(payload),
      message: _optionalString(payload, const <String>[
        'message',
        'error',
        'detail',
      ]),
      raw: payload,
    );
    _events.add(event);

    if (type == TtsStreamingEventType.sessionCreated) {
      _isReady = true;
      _setState(TtsSessionState.ready);
      _flushTextIfReady();
      if (_isTextDone) {
        unawaited(commit());
      }
      return;
    }

    if (type == TtsStreamingEventType.fetchAudioChunk ||
        type == TtsStreamingEventType.committedAudio) {
      final audioBytes = event.audioBytes;
      if (audioBytes == null) {
        _emitInvalid('Missing TTS audio payload.');
        return;
      }
      _audioChunkEvents.add(
        TtsAudioChunkEvent(
          audioBytes: audioBytes,
          chunkId: event.chunkId,
          sessionIndex: _sessionIndex,
          isCommitted: type == TtsStreamingEventType.committedAudio,
          raw: payload,
        ),
      );
      if (type == TtsStreamingEventType.committedAudio) {
        _setState(TtsSessionState.completed);
      }
    }

    if (type == TtsStreamingEventType.sessionTimeLimitExceeded) {
      unawaited(_rollover());
    }
  }

  void _flushTextIfReady() {
    if (!_isReady || _isDisposed) {
      return;
    }

    for (final chunk in _pendingTextChunks) {
      _sendTextChunk(chunk);
    }
    _pendingTextChunks.clear();
  }

  void _sendTextChunk(String chunk) {
    _connection?.addText(
      jsonEncode(<String, Object?>{
        'message_type': 'INPUT_TEXT_CHUNK',
        'text': chunk,
        'ack_id': _nextAckId,
      }),
    );
    _setState(TtsSessionState.active);
    _nextAckId += 1;
  }

  void _startRolloverTimer() {
    _rolloverGeneration += 1;
    final generation = _rolloverGeneration;
    unawaited(() async {
      await _clock.delay(_rolloverAfter);
      if (_isDisposed ||
          _isTextDone ||
          _isCommitted ||
          generation != _rolloverGeneration) {
        return;
      }
      await _rollover();
    }());
  }

  Future<void> _rollover() async {
    if (_isDisposed || _isReconnecting || _isTextDone) {
      return;
    }

    _isReconnecting = true;
    _rolloverGeneration += 1;
    final oldConnection = _connection;
    final oldSubscription = _messageSubscription;
    _isReady = false;
    _setState(TtsSessionState.committing);
    oldConnection?.addText(
      jsonEncode(<String, Object?>{'message_type': 'COMMIT'}),
    );
    _expectingSocketClose = true;
    await oldSubscription?.cancel();
    await oldConnection?.close();
    _expectingSocketClose = false;
    _sessionIndex += 1;
    _nextAckId = 1;

    await _openConnection(isReconnect: true);
    _isReconnecting = false;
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
      TtsStreamingEvent(
        type: TtsStreamingEventType.invalidMessage,
        sessionIndex: _sessionIndex,
        message: message,
      ),
    );
  }

  void _setState(TtsSessionState state, {IntronApiException? error}) {
    _state = state;
    _stateEvents.add(
      TtsSessionStateEvent(
        state: state,
        sessionIndex: _sessionIndex,
        error: error,
      ),
    );
  }

  void _fail(IntronApiException error) {
    if (_isDisposed) {
      return;
    }
    _events.add(
      TtsStreamingEvent(
        type: TtsStreamingEventType.invalidMessage,
        sessionIndex: _sessionIndex,
        message: error.message,
      ),
    );
    _setState(TtsSessionState.failed, error: error);
    unawaited(dispose());
  }

  Future<void> _finish() async {
    if (_expectingSocketClose || _isReconnecting) {
      return;
    }
    if (_isDisposed) {
      await _closeControllers();
      return;
    }
    _isDisposed = true;
    _rolloverGeneration += 1;
    _setState(
        _isCommitted ? TtsSessionState.completed : TtsSessionState.failed);
    await _textSubscription?.cancel();
    await _closeControllers();
  }

  Future<void> _closeControllers() async {
    if (!_events.isClosed) {
      await _events.close();
    }
    if (!_audioChunkEvents.isClosed) {
      await _audioChunkEvents.close();
    }
    if (!_stateEvents.isClosed) {
      await _stateEvents.close();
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

Uint8List? _optionalAudioBytes(Map<String, Object?> payload) {
  final value = _optionalString(payload, const <String>[
    'audio_base_64',
    'audio_base64',
    'audioBase64',
    'audio',
  ]);
  if (value == null || value.isEmpty) {
    return null;
  }

  try {
    return base64Decode(value);
  } on FormatException {
    return null;
  }
}
