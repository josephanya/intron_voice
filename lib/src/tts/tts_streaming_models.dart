import 'dart:typed_data';

import '../errors/intron_exceptions.dart';
import 'tts_models.dart';

/// Lifecycle state for a TTS streaming session.
enum TtsSessionState {
  /// The SDK is opening a WebSocket connection.
  connecting,

  /// The server has created a session and text can be sent.
  ready,

  /// Text has been sent on the current session.
  active,

  /// The SDK is committing a session before completion or rollover.
  committing,

  /// The SDK is opening a replacement session after rollover.
  reconnecting,

  /// The stream completed normally.
  completed,

  /// The stream failed.
  failed,

  /// The caller cancelled the stream.
  cancelled,
}

/// Lifecycle state change emitted by a TTS streaming session.
class TtsSessionStateEvent {
  /// Creates a session state event.
  const TtsSessionStateEvent({
    required this.state,
    required this.sessionIndex,
    this.error,
  });

  /// Current session lifecycle state.
  final TtsSessionState state;

  /// Zero-based WebSocket session index.
  final int sessionIndex;

  /// Typed failure that caused this state, when applicable.
  final IntronApiException? error;
}

/// Streaming TTS message types emitted by the SDK.
enum TtsStreamingEventType {
  /// The server created a streaming session.
  sessionCreated('SESSION_CREATED'),

  /// The server acknowledged a text chunk.
  textChunkAck('TEXT_CHUNK_ACK'),

  /// The server returned an audio chunk.
  fetchAudioChunk('FETCH_AUDIO_CHUNK'),

  /// The server returned committed audio.
  committedAudio('COMMITTED_AUDIO'),

  /// The server returned a generic streaming error.
  error('ERROR'),

  /// The server rejected the input.
  inputError('INPUT_ERROR'),

  /// The server rejected authentication.
  authenticationError('AUTHENTICATION_ERROR'),

  /// The server reported resource exhaustion.
  resourceExhausted('RESOURCE_EXHAUSTED'),

  /// The server reported quota exhaustion.
  quotaExceeded('QUOTA_EXCEEDED'),

  /// The server reported the session time limit was exceeded.
  sessionTimeLimitExceeded('SESSION_TIME_LIMIT_EXCEEDED'),

  /// The server reported insufficient text activity.
  insufficientTextActivity('INSUFFICIENT_TEXT_ACTIVITY'),

  /// The server reported a chunk identifier mismatch.
  chunkIdMismatchWithTotal('CHUNK_ID_MISMATCH_WITH_TOTAL'),

  /// The server reported the submitted text chunk was too small.
  chunkSizeTooSmall('CHUNCK_SIZE_TOO_SMALL'),

  /// The server reported the submitted text chunk was too large.
  chunkSizeTooLarge('CHUNK_SIZE_TOO_LARGE'),

  /// The SDK received an invalid or unknown server message.
  invalidMessage('INVALID_MESSAGE');

  /// Creates an event type with the server [value].
  const TtsStreamingEventType(this.value);

  /// Server message type string.
  final String value;

  /// Parses a server message type.
  static TtsStreamingEventType parse(String value) {
    for (final type in values) {
      if (type.value == value) {
        return type;
      }
    }

    return invalidMessage;
  }

  /// Whether this message type represents an error or invalid protocol event.
  bool get isError => switch (this) {
        error ||
        inputError ||
        authenticationError ||
        resourceExhausted ||
        quotaExceeded ||
        sessionTimeLimitExceeded ||
        insufficientTextActivity ||
        chunkIdMismatchWithTotal ||
        chunkSizeTooSmall ||
        chunkSizeTooLarge ||
        invalidMessage =>
          true,
        _ => false,
      };
}

/// Configuration for a streaming TTS WebSocket session.
class TtsStreamingOptions {
  /// Creates streaming TTS options.
  const TtsStreamingOptions({
    required this.voice,
    this.sessionRolloverAfter = const Duration(seconds: 270),
  });

  /// Minimum documented input text chunk length.
  static const int minTextChunkLength = 10;

  /// Maximum documented input text chunk length.
  static const int maxTextChunkLength = 100;

  /// Documented maximum WebSocket session lifetime.
  static const Duration maxSessionLifetime = Duration(seconds: 300);

  /// Documented maximum idle text gap.
  static const Duration maxIdleTextGap = Duration(seconds: 60);

  /// Voice and output configuration for generated speech.
  final TtsVoiceConfig voice;

  /// Duration after which the SDK rolls over to a fresh session.
  final Duration sessionRolloverAfter;

  /// Validates streaming options and throws a typed protocol error if invalid.
  void validate() {
    voice.validate();
    if (sessionRolloverAfter <= Duration.zero) {
      throw const IntronProtocolException(
        'Session rollover interval must be positive.',
      );
    }
    if (sessionRolloverAfter >= maxSessionLifetime) {
      throw const IntronProtocolException(
        'Session rollover must occur before the 300 second session limit.',
      );
    }
  }

  /// Validates a text [chunk] against documented streaming limits.
  static void validateTextChunk(String chunk) {
    final length = chunk.length;
    if (length < minTextChunkLength) {
      throw IntronProtocolException(
        'Streaming TTS text chunks must be at least '
        '$minTextChunkLength characters.',
      );
    }
    if (length > maxTextChunkLength) {
      throw IntronProtocolException(
        'Streaming TTS text chunks must be at most '
        '$maxTextChunkLength characters.',
      );
    }
  }
}

/// Typed event emitted by a streaming TTS session.
class TtsStreamingEvent {
  /// Creates a streaming event.
  const TtsStreamingEvent({
    required this.type,
    this.sessionIndex = 0,
    this.ackId,
    this.chunkId,
    this.audioBytes,
    this.message,
    this.raw = const <String, Object?>{},
  });

  /// Event type.
  final TtsStreamingEventType type;

  /// Zero-based WebSocket session index that produced the event.
  final int sessionIndex;

  /// Text chunk acknowledgement identifier, when present.
  final int? ackId;

  /// Audio chunk identifier, when present.
  final int? chunkId;

  /// Decoded audio bytes, when this event carries audio.
  final Uint8List? audioBytes;

  /// Human-readable message, when present.
  final String? message;

  /// Raw decoded server payload.
  final Map<String, Object?> raw;
}

/// Decoded audio event emitted by a streaming TTS session.
class TtsAudioChunkEvent {
  /// Creates a decoded streaming TTS audio event.
  const TtsAudioChunkEvent({
    required this.audioBytes,
    required this.isCommitted,
    this.chunkId,
    this.sessionIndex = 0,
    this.raw = const <String, Object?>{},
  });

  /// Decoded audio bytes.
  final Uint8List audioBytes;

  /// Audio chunk identifier, when present.
  final int? chunkId;

  /// Zero-based WebSocket session index that produced the audio.
  final int sessionIndex;

  /// Whether this event represents the final committed audio payload.
  final bool isCommitted;

  /// Raw decoded server payload.
  final Map<String, Object?> raw;
}
