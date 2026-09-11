import '../errors/intron_exceptions.dart';
import '../intron_voice_catalog.dart';
import '../transport/intron_file_upload_source.dart';

/// Processing status values returned by asynchronous STT file transcription.
enum SttProcessingStatus {
  /// The file is queued and has not started processing.
  fileQueued('FILE_QUEUED'),

  /// The file is pending processing.
  filePending('FILE_PENDING'),

  /// The file is actively being processed.
  fileProcessing('FILE_PROCESSING'),

  /// The file has been transcribed successfully.
  fileTranscribed('FILE_TRANSCRIBED'),

  /// File processing failed on the service.
  fileProcessingFailed('FILE_PROCESSING_FAILED');

  /// Creates a processing status with the server [value].
  const SttProcessingStatus(this.value);

  /// Server status string.
  final String value;

  /// Parses a server status string.
  static SttProcessingStatus parse(String value) {
    for (final status in values) {
      if (status.value == value) {
        return status;
      }
    }

    throw IntronProtocolException('Unknown STT file status: $value');
  }

  /// Whether this status ends file processing.
  bool get isTerminal =>
      this == fileTranscribed || this == fileProcessingFailed;
}

/// Options for asynchronous STT file upload.
class SttUploadOptions {
  /// Creates asynchronous STT upload options.
  const SttUploadOptions({
    required this.language,
    this.enableDiarization,
    this.templateId,
    this.category,
    this.postProcessingOptions = const <String, String>{},
  });

  /// Creates upload options from a documented language catalog entry.
  factory SttUploadOptions.forLanguage(
    IntronLanguage language, {
    bool? enableDiarization,
    String? templateId,
    String? category,
    Map<String, String> postProcessingOptions = const <String, String>{},
  }) {
    return SttUploadOptions(
      language: language.code,
      enableDiarization: enableDiarization,
      templateId: templateId,
      category: category,
      postProcessingOptions: postProcessingOptions,
    );
  }

  /// Required input language code passed as `use_language_asr_input`.
  final String language;

  /// Whether diarized transcript output should be requested.
  final bool? enableDiarization;

  /// Custom post-processing template identifier.
  final String? templateId;

  /// File category for documented server-side post-processing.
  final String? category;

  /// Additional documented post-processing fields.
  final Map<String, String> postProcessingOptions;

  /// Validates upload option values.
  void validate() {
    if (language.trim().isEmpty) {
      throw const IntronProtocolException('STT language must not be empty.');
    }
  }
}

/// Metadata attached to STT file responses.
class SttRequestMetadata {
  /// Creates response metadata.
  const SttRequestMetadata({this.requestId, this.retryAfter});

  /// Server request identifier, when available.
  final String? requestId;

  /// Retry-after duration supplied by the server, when available.
  final Duration? retryAfter;
}

/// Result returned immediately after queueing a file upload.
class SttJob {
  /// Creates an asynchronous STT job.
  const SttJob({
    required this.fileId,
    required this.status,
    this.audioFileName,
    this.metadata = const SttRequestMetadata(),
  });

  /// File identifier used by the status endpoint.
  final String fileId;

  /// Current processing status.
  final SttProcessingStatus status;

  /// Audio file name submitted with the upload.
  final String? audioFileName;

  /// Safe response metadata.
  final SttRequestMetadata metadata;
}

/// Status response for an asynchronous STT file job.
class SttJobStatus {
  /// Creates a job status response.
  const SttJobStatus({
    required this.fileId,
    required this.status,
    this.audioFileName,
    this.transcript,
    this.processedDuration,
    this.structuredPostProcessing,
    this.failureMessage,
    this.metadata = const SttRequestMetadata(),
  });

  /// File identifier used by the status endpoint.
  final String fileId;

  /// Current processing status.
  final SttProcessingStatus status;

  /// Audio file name associated with the job.
  final String? audioFileName;

  /// Transcript text, when available.
  final String? transcript;

  /// Processed audio duration, when reported by the server.
  final Duration? processedDuration;

  /// Optional structured post-processing data.
  final Object? structuredPostProcessing;

  /// Failure message for `FILE_PROCESSING_FAILED`, when available.
  final String? failureMessage;

  /// Safe response metadata.
  final SttRequestMetadata metadata;
}

/// Completed asynchronous STT transcription result.
class SttResult {
  /// Creates a transcription result.
  const SttResult({
    required this.fileId,
    required this.status,
    required this.transcript,
    this.audioFileName,
    this.processedDuration,
    this.structuredPostProcessing,
    this.continuationFileId,
    this.metadata = const SttRequestMetadata(),
  });

  /// File identifier used by the status endpoint.
  final String fileId;

  /// Terminal processing status.
  final SttProcessingStatus status;

  /// Transcript text.
  final String transcript;

  /// Audio file name associated with the job.
  final String? audioFileName;

  /// Processed audio duration, when reported by the server.
  final Duration? processedDuration;

  /// Optional structured post-processing data.
  final Object? structuredPostProcessing;

  /// File ID returned by sync timeout responses for async continuation.
  final String? continuationFileId;

  /// Safe response metadata.
  final SttRequestMetadata metadata;
}

/// Upload source with STT-specific file format validation.
class SttAudioFile {
  /// Creates an STT audio file upload input.
  SttAudioFile(this.source, {this.duration}) {
    validateFileName(source.fileName);
    validateDuration(duration);
  }

  /// Maximum duration supported by the synchronous file transcription endpoint.
  static const Duration maxSyncDuration = Duration(seconds: 120);

  /// Supported asynchronous STT file extensions.
  static const Set<String> supportedExtensions = <String>{
    '.wav',
    '.mp3',
    '.mp4',
    '.m4a',
    '.ogg',
    '.webm',
    '.flac',
  };

  /// Upload source for file bytes.
  final IntronFileUploadSource source;

  /// Known audio duration, when available to the caller.
  final Duration? duration;

  /// Validates that [fileName] has a supported audio file extension.
  static void validateFileName(String fileName) {
    final lowerName = fileName.toLowerCase();
    final isSupported = supportedExtensions.any(lowerName.endsWith);
    if (!isSupported) {
      throw IntronProtocolException(
        'Unsupported STT audio file format for $fileName.',
      );
    }
  }

  /// Validates that [duration] can be submitted to the sync endpoint.
  static void validateDuration(Duration? duration) {
    if (duration != null && duration > maxSyncDuration) {
      throw SttAudioDurationLimitException(
        'Synchronous STT file transcription supports audio of 120 seconds or less.',
        duration: duration,
        maxDuration: maxSyncDuration,
      );
    }
  }
}

/// Exception thrown when sync STT audio exceeds the documented duration limit.
class SttAudioDurationLimitException extends IntronProtocolException {
  /// Creates a duration-limit exception.
  const SttAudioDurationLimitException(
    super.message, {
    required this.maxDuration,
    this.duration,
    super.statusCode,
    super.serverErrorCode,
    super.retryAfter,
    super.requestId,
    super.isRetryable,
    super.cause,
  });

  /// Submitted audio duration, when known.
  final Duration? duration;

  /// Maximum duration supported by the sync endpoint.
  final Duration maxDuration;
}

/// Exception thrown when asynchronous file processing fails.
class SttProcessingFailedException extends IntronApiException {
  /// Creates a processing failed exception.
  const SttProcessingFailedException(
    super.message, {
    required this.fileId,
    super.statusCode,
    super.serverErrorCode,
    super.retryAfter,
    super.requestId,
    super.isRetryable,
    super.cause,
  });

  /// File identifier that failed processing.
  final String fileId;
}
