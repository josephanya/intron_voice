import 'dart:typed_data';

import '../errors/intron_exceptions.dart';

/// Streaming STT message types emitted by the SDK.
enum SttStreamingEventType {
  /// The server created a streaming session.
  sessionCreated('SESSION_CREATED'),

  /// The server acknowledged an audio chunk.
  audioChunkAck('AUDIO_CHUCK_ACK'),

  /// A partial transcript was received.
  partialTranscript('PARTIAL_TRANSCRIPT'),

  /// A committed transcript was received.
  committedTranscript('COMMITTED_TRANSCRIPT'),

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

  /// The server reported the submitted chunk was too small.
  chunkSizeTooSmall('CHUNCK_SIZE_TOO_SMALL'),

  /// The server reported the submitted chunk was too large.
  chunkSizeTooLarge('CHUNK_SIZE_TOO_LARGE'),

  /// The server reported insufficient audio activity.
  insufficientAudioActivity('INSUFFICIENT_AUDIO_ACTIVITY'),

  /// The server reported a chunk identifier mismatch.
  chunkIdMismatchWithTotal('CHUNK_ID_MISMATCH_WITH_TOTAL'),

  /// The SDK received an invalid or unknown server message.
  invalidMessage('INVALID_MESSAGE');

  /// Creates an event type with the server [value].
  const SttStreamingEventType(this.value);

  /// Server message type string.
  final String value;

  /// Parses a server message type.
  static SttStreamingEventType parse(String value) {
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
        chunkSizeTooSmall ||
        chunkSizeTooLarge ||
        insufficientAudioActivity ||
        chunkIdMismatchWithTotal ||
        invalidMessage =>
          true,
        _ => false,
      };
}

/// Configuration for a streaming STT WebSocket session.
class SttStreamingOptions {
  /// Creates streaming STT options.
  const SttStreamingOptions({
    this.sampleRate = 16000,
    this.bitDepth = 16,
    this.channels = 1,
    this.language = 'en',
  });

  /// Minimum documented input audio chunk size.
  static const int minChunkBytes = 1024;

  /// Maximum documented input audio chunk size.
  static const int maxChunkBytes = 32768;

  /// PCM input sample rate in Hz.
  final int sampleRate;

  /// PCM input bit depth. The STT stream accepts PCM16 little-endian audio.
  final int bitDepth;

  /// Number of PCM input channels.
  final int channels;

  /// Input language code.
  final String language;

  /// Validates streaming options and throws a typed protocol error if invalid.
  void validate() {
    if (sampleRate <= 0) {
      throw const IntronProtocolException('Sample rate must be positive.');
    }
    if (bitDepth != 16) {
      throw const IntronProtocolException(
        'Streaming STT requires PCM16 little-endian audio.',
      );
    }
    if (channels <= 0) {
      throw const IntronProtocolException('Channel count must be positive.');
    }
    if (language.trim().isEmpty) {
      throw const IntronProtocolException('Language must not be empty.');
    }
  }

  /// Validates a PCM audio [chunk] against documented streaming limits.
  static void validateChunk(Uint8List chunk) {
    if (chunk.length < minChunkBytes) {
      throw IntronProtocolException(
        'Streaming STT audio chunks must be at least $minChunkBytes bytes.',
      );
    }
    if (chunk.length > maxChunkBytes) {
      throw IntronProtocolException(
        'Streaming STT audio chunks must be at most $maxChunkBytes bytes.',
      );
    }
  }
}

/// Typed event emitted by a streaming STT session.
class SttStreamingEvent {
  /// Creates a streaming event.
  const SttStreamingEvent({
    required this.type,
    this.ackId,
    this.text,
    this.message,
    this.raw = const <String, Object?>{},
  });

  /// Event type.
  final SttStreamingEventType type;

  /// Audio chunk acknowledgement identifier, when present.
  final int? ackId;

  /// Transcript or text payload, when present.
  final String? text;

  /// Human-readable message, when present.
  final String? message;

  /// Raw decoded server payload.
  final Map<String, Object?> raw;
}

/// Transcript event emitted by a streaming STT session.
class SttTranscriptEvent {
  /// Creates a transcript event.
  const SttTranscriptEvent({
    required this.text,
    required this.isFinal,
    this.ackId,
    this.raw = const <String, Object?>{},
  });

  /// Transcript text.
  final String text;

  /// Whether this transcript is committed/final.
  final bool isFinal;

  /// Audio chunk acknowledgement identifier, when present.
  final int? ackId;

  /// Raw decoded server payload.
  final Map<String, Object?> raw;
}
