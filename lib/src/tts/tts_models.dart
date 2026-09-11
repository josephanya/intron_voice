import 'dart:typed_data';

import '../errors/intron_exceptions.dart';
import '../intron_voice_catalog.dart';

/// Voice gender values supported by TTS REST APIs.
enum TtsVoiceGender {
  /// Male voice.
  male('male'),

  /// Female voice.
  female('female');

  /// Creates a voice gender with the server [value].
  const TtsVoiceGender(this.value);

  /// Server request value.
  final String value;
}

/// TTS output audio formats supported by REST APIs.
enum TtsOutputAudioFormat {
  /// WAV audio output.
  wav('wav'),

  /// OPUS audio output.
  opus('opus');

  /// Creates an output format with the server [value].
  const TtsOutputAudioFormat(this.value);

  /// Server request value.
  final String value;
}

/// Processing status values returned by queued TTS jobs.
enum TtsProcessingStatus {
  /// Text audio generation has been queued.
  textAudioQueued('TTS_TEXT_AUDIO_QUEUED'),

  /// Text audio generation is pending.
  textAudioPending('TTS_TEXT_AUDIO_PENDING'),

  /// Text audio generation is processing.
  textAudioProcessing('TTS_TEXT_AUDIO_PROCESSING'),

  /// Text audio generation completed successfully.
  textAudioGenerated('TTS_TEXT_AUDIO_GENERATED'),

  /// Text audio generation failed.
  textAudioProcessingFailed('TTS_TEXT_AUDIO_PROCESSING_FAILED');

  /// Creates a TTS status with the server [value].
  const TtsProcessingStatus(this.value);

  /// Server status value.
  final String value;

  /// Parses a server status string.
  static TtsProcessingStatus parse(String value) {
    for (final status in values) {
      if (status.value == value) {
        return status;
      }
    }

    throw IntronProtocolException('Unknown TTS processing status: $value');
  }

  /// Whether this status ends queued TTS processing.
  bool get isTerminal =>
      this == textAudioGenerated || this == textAudioProcessingFailed;
}

/// Safe metadata attached to TTS REST responses.
class TtsRequestMetadata {
  /// Creates response metadata.
  const TtsRequestMetadata({this.requestId, this.retryAfter});

  /// Server request identifier, when available.
  final String? requestId;

  /// Retry-after duration supplied by the server, when available.
  final Duration? retryAfter;
}

/// Voice and output configuration for a TTS request.
class TtsVoiceConfig {
  /// Creates a TTS voice configuration.
  const TtsVoiceConfig({
    required this.language,
    required this.accent,
    required this.gender,
    this.outputFormat = TtsOutputAudioFormat.wav,
  });

  /// Creates a TTS voice configuration from catalog values.
  factory TtsVoiceConfig.fromCatalog({
    required IntronLanguage language,
    required TtsVoiceAccent accent,
    required TtsVoiceGender gender,
    TtsOutputAudioFormat outputFormat = TtsOutputAudioFormat.wav,
  }) {
    return TtsVoiceConfig(
      language: language.code,
      accent: accent.value,
      gender: gender,
      outputFormat: outputFormat,
    );
  }

  /// Required input text language code.
  final String language;

  /// Voice accent name.
  final String accent;

  /// Voice gender.
  final TtsVoiceGender gender;

  /// Requested output audio format.
  final TtsOutputAudioFormat outputFormat;

  /// Validates voice configuration values.
  void validate() {
    if (language.trim().isEmpty) {
      throw const IntronProtocolException(
          'TTS voice language must not be empty.');
    }
    if (accent.trim().isEmpty) {
      throw const IntronProtocolException(
          'TTS voice accent must not be empty.');
    }
  }

  /// Converts this configuration to the documented JSON body fields.
  Map<String, Object?> toJson() {
    validate();
    return <String, Object?>{
      'voice_language': language,
      'voice_accent': accent,
      'voice_gender': gender.value,
      'output_audio_format': outputFormat.value,
    };
  }
}

/// Text input and voice configuration for TTS generation.
class TtsRequest {
  /// Creates a TTS request.
  const TtsRequest({required this.text, required this.voice});

  /// Maximum text length documented by the TTS REST APIs.
  static const int maxTextLength = 4096;

  /// Text to synthesize.
  final String text;

  /// Voice and output configuration.
  final TtsVoiceConfig voice;

  /// Validates text and voice fields.
  void validate() {
    if (text.trim().isEmpty) {
      throw const IntronProtocolException('TTS text must not be empty.');
    }
    if (text.length > maxTextLength) {
      throw const IntronProtocolException(
        'TTS text must be 4096 characters or fewer.',
      );
    }
    voice.validate();
  }

  /// Converts this request to the documented JSON body.
  Map<String, Object?> toJson() {
    validate();
    return <String, Object?>{'text': text, ...voice.toJson()};
  }
}

/// Result returned by synchronous TTS generation.
class TtsGenerationResult {
  /// Creates a synchronous TTS generation result.
  const TtsGenerationResult({
    required this.status,
    this.textId,
    this.audioPath,
    this.audioBytes,
    this.duration,
    this.failureMessage,
    this.metadata = const TtsRequestMetadata(),
  });

  /// Text identifier for async continuation, when provided by the service.
  final String? textId;

  /// Processing status returned by the service.
  final TtsProcessingStatus status;

  /// Remote audio path returned by the service, when available.
  final String? audioPath;

  /// Downloaded audio bytes, when the response body contains audio bytes.
  final Uint8List? audioBytes;

  /// Generated audio duration, when reported by the service.
  final Duration? duration;

  /// Failure details, when processing failed.
  final String? failureMessage;

  /// Safe response metadata.
  final TtsRequestMetadata metadata;
}

/// Result returned immediately after queueing TTS generation.
class TtsJob {
  /// Creates a queued TTS job.
  const TtsJob({
    required this.textId,
    this.metadata = const TtsRequestMetadata(),
  });

  /// Text identifier used by the TTS status endpoint.
  final String textId;

  /// Safe response metadata.
  final TtsRequestMetadata metadata;
}

/// Status response for a queued TTS job.
class TtsJobStatus {
  /// Creates a TTS job status response.
  const TtsJobStatus({
    required this.textId,
    required this.status,
    this.audioPath,
    this.audioBytes,
    this.duration,
    this.failureMessage,
    this.metadata = const TtsRequestMetadata(),
  });

  /// Text identifier used by the TTS status endpoint.
  final String textId;

  /// Current processing status.
  final TtsProcessingStatus status;

  /// Remote audio path returned by the service, when available.
  final String? audioPath;

  /// Downloaded audio bytes, when available.
  final Uint8List? audioBytes;

  /// Generated audio duration, when reported by the service.
  final Duration? duration;

  /// Failure details, when processing failed.
  final String? failureMessage;

  /// Safe response metadata.
  final TtsRequestMetadata metadata;
}

/// Exception thrown when queued TTS processing fails.
class TtsProcessingFailedException extends IntronApiException {
  /// Creates a TTS processing failure exception.
  const TtsProcessingFailedException(
    super.message, {
    required this.textId,
    super.statusCode,
    super.serverErrorCode,
    super.retryAfter,
    super.requestId,
    super.isRetryable,
    super.cause,
  });

  /// Text identifier that failed processing.
  final String textId;
}
