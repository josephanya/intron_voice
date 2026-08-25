import '../errors/intron_exceptions.dart';
import '../logging/intron_logger.dart';
import '../stt/intron_stt_client.dart';
import '../stt/intron_stt_streaming_client.dart';
import '../stt/stt_file_models.dart';
import '../stt/stt_streaming_models.dart';
import '../tts/intron_tts_client.dart';
import '../tts/intron_tts_streaming_client.dart';
import '../tts/tts_models.dart';
import '../tts/tts_streaming_models.dart';
import '../transport/intron_http_transport.dart';
import '../transport/intron_http_client.dart';
import '../transport/intron_web_socket_transport.dart';
import '../utilities/intron_cancellation_token.dart';
import '../utilities/intron_clock.dart';
import 'intron_client_config.dart';

import 'dart:typed_data';

/// Entry point for using the Intron Voice SDK.
class IntronClient {
  /// Creates an Intron Voice client with injectable dependencies.
  IntronClient({
    required this.config,
    this.httpTransport,
    this.webSocketTransport,
    IntronClock? clock,
    IntronLogger? logger,
  })  : clock = clock ?? const SystemIntronClock(),
        logger = logger == null ? null : RedactingIntronLogger(logger);

  /// Client configuration.
  final IntronClientConfig config;

  /// HTTP transport used by REST APIs.
  final IntronHttpTransport? httpTransport;

  /// WebSocket transport used by streaming APIs.
  final IntronWebSocketTransport? webSocketTransport;

  /// Clock used for time-sensitive behavior.
  final IntronClock clock;

  /// Optional logger with secret redaction applied.
  final IntronLogger? logger;

  /// Resolves bearer authentication headers for the next API request.
  Future<Map<String, String>> resolveAuthorizationHeaders() async {
    final tokenProvider = config.tokenProvider;
    final token = tokenProvider == null
        ? config.apiKey
        : (await tokenProvider.resolveToken()).trim();

    if (token == null || token.isEmpty) {
      throw const IntronAuthenticationException(
        'Authentication resolved to an empty token.',
      );
    }

    return <String, String>{'Authorization': 'Bearer $token'};
  }

  /// Creates an STT client for speech-to-text APIs.
  IntronSttClient get stt {
    final transport = httpTransport;
    if (transport == null) {
      throw const IntronProtocolException(
        'An HTTP transport is required to use STT APIs.',
      );
    }

    return IntronSttClient(
      httpClient: IntronHttpClient(
        config: config,
        transport: transport,
        clock: clock,
        authorizationHeaders: resolveAuthorizationHeaders,
        logger: logger,
      ),
      clock: clock,
    );
  }

  /// Creates a TTS client for text-to-speech APIs.
  IntronTtsClient get tts {
    final transport = httpTransport;
    if (transport == null) {
      throw const IntronProtocolException(
        'An HTTP transport is required to use TTS APIs.',
      );
    }

    return IntronTtsClient(
      httpClient: IntronHttpClient(
        config: config,
        transport: transport,
        clock: clock,
        authorizationHeaders: resolveAuthorizationHeaders,
        logger: logger,
      ),
      clock: clock,
    );
  }

  /// Uploads an audio file for asynchronous transcription.
  Future<SttJob> uploadAudioFile({
    required SttAudioFile audioFile,
    SttUploadOptions options = const SttUploadOptions(),
    IntronCancellationToken? cancellationToken,
  }) {
    return stt.uploadAudioFile(
      audioFile: audioFile,
      options: options,
      cancellationToken: cancellationToken,
    );
  }

  /// Uploads an audio file for synchronous transcription.
  Future<SttResult> transcribeAudioFileSync({
    required SttAudioFile audioFile,
    SttUploadOptions options = const SttUploadOptions(),
    IntronCancellationToken? cancellationToken,
  }) {
    return stt.transcribeAudioFileSync(
      audioFile: audioFile,
      options: options,
      cancellationToken: cancellationToken,
    );
  }

  /// Gets the current status for an asynchronous STT file job.
  Future<SttJobStatus> getFileStatus(
    String fileId, {
    bool structuredPostProcessing = false,
    IntronCancellationToken? cancellationToken,
  }) {
    return stt.getFileStatus(
      fileId,
      structuredPostProcessing: structuredPostProcessing,
      cancellationToken: cancellationToken,
    );
  }

  /// Waits until asynchronous file transcription reaches a terminal state.
  Future<SttResult> waitForTranscription({
    required String fileId,
    Duration pollingInterval = const Duration(seconds: 2),
    Duration timeout = const Duration(minutes: 10),
    bool structuredPostProcessing = false,
    SttStatusCallback? onStatus,
    IntronCancellationToken? cancellationToken,
  }) {
    return stt.waitForTranscription(
      fileId: fileId,
      pollingInterval: pollingInterval,
      timeout: timeout,
      structuredPostProcessing: structuredPostProcessing,
      onStatus: onStatus,
      cancellationToken: cancellationToken,
    );
  }

  /// Generates speech synchronously for [request].
  Future<TtsGenerationResult> generateSpeech({
    required TtsRequest request,
    IntronCancellationToken? cancellationToken,
  }) {
    return tts.generateSpeech(
      request: request,
      cancellationToken: cancellationToken,
    );
  }

  /// Queues speech generation for [request].
  Future<TtsJob> enqueueSpeech({
    required TtsRequest request,
    IntronCancellationToken? cancellationToken,
  }) {
    return tts.enqueueSpeech(
      request: request,
      cancellationToken: cancellationToken,
    );
  }

  /// Gets the current status for a queued TTS job.
  Future<TtsJobStatus> getTtsStatus(
    String textId, {
    IntronCancellationToken? cancellationToken,
  }) {
    return tts.getTtsStatus(
      textId,
      cancellationToken: cancellationToken,
    );
  }

  /// Waits until queued TTS generation reaches a terminal state.
  Future<TtsJobStatus> waitForSpeech({
    required String textId,
    Duration pollingInterval = const Duration(seconds: 2),
    Duration timeout = const Duration(minutes: 10),
    TtsStatusCallback? onStatus,
    IntronCancellationToken? cancellationToken,
  }) {
    return tts.waitForSpeech(
      textId: textId,
      pollingInterval: pollingInterval,
      timeout: timeout,
      onStatus: onStatus,
      cancellationToken: cancellationToken,
    );
  }

  /// Starts a WebSocket STT streaming transcription session.
  Future<SttStreamingSession> startStreamingTranscription({
    required Stream<Uint8List> audioStream,
    SttStreamingOptions options = const SttStreamingOptions(),
    IntronCancellationToken? cancellationToken,
  }) {
    final transport = webSocketTransport;
    if (transport == null) {
      throw const IntronProtocolException(
        'A WebSocket transport is required to use streaming STT APIs.',
      );
    }

    return IntronSttStreamingClient(
      config: config,
      transport: transport,
      clock: clock,
      authorizationHeaders: resolveAuthorizationHeaders,
    ).startStreamingTranscription(
      audioStream: audioStream,
      options: options,
      cancellationToken: cancellationToken,
    );
  }

  /// Starts a WebSocket TTS streaming synthesis session.
  Future<TtsStreamingSession> startStreamingSpeech({
    required Stream<String> textStream,
    required TtsStreamingOptions options,
    IntronCancellationToken? cancellationToken,
  }) {
    final transport = webSocketTransport;
    if (transport == null) {
      throw const IntronProtocolException(
        'A WebSocket transport is required to use streaming TTS APIs.',
      );
    }

    return IntronTtsStreamingClient(
      config: config,
      transport: transport,
      clock: clock,
      authorizationHeaders: resolveAuthorizationHeaders,
    ).startStreamingSpeech(
      textStream: textStream,
      options: options,
      cancellationToken: cancellationToken,
    );
  }

  /// Releases resources owned by this client.
  Future<void> dispose() async {}
}
