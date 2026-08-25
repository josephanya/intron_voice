import '../errors/intron_exceptions.dart';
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
    this.language,
    this.enableDiarization,
    this.templateId,
    this.category,
    this.postProcessingOptions = const <String, String>{},
  });

  /// Input language code passed as `use_language_asr_input`.
  final String? language;

  /// Whether diarized transcript output should be requested.
  final bool? enableDiarization;

  /// Custom post-processing template identifier.
  final String? templateId;

  /// File category for documented server-side post-processing.
  final String? category;

  /// Additional documented post-processing fields.
  final Map<String, String> postProcessingOptions;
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

  /// Safe response metadata.
  final SttRequestMetadata metadata;
}

/// Upload source with STT-specific file format validation.
class SttAudioFile {
  /// Creates an STT audio file upload input.
  SttAudioFile(this.source) {
    validateFileName(source.fileName);
  }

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
