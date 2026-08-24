/// Severity for log records emitted by the SDK.
enum IntronLogLevel {
  /// Verbose diagnostic information.
  debug,

  /// Routine informational messages.
  info,

  /// Recoverable issue or unusual condition.
  warning,

  /// Failed operation or unrecoverable issue.
  error,
}

/// A structured log record emitted by the SDK.
class IntronLogRecord {
  /// Creates a structured log record.
  const IntronLogRecord({
    required this.level,
    required this.message,
    this.context = const <String, Object?>{},
    this.error,
    this.stackTrace,
  });

  /// Severity of the log record.
  final IntronLogLevel level;

  /// Log message safe for the host application.
  final String message;

  /// Additional structured context safe for diagnostics.
  final Map<String, Object?> context;

  /// Error associated with the record, when available.
  final Object? error;

  /// Stack trace associated with the record, when available.
  final StackTrace? stackTrace;
}

/// Receives log records from the SDK.
abstract interface class IntronLogger {
  /// Writes a log [record].
  void log(IntronLogRecord record);
}

/// Removes sensitive values from messages and structured logging context.
class IntronLogSanitizer {
  /// Creates a log sanitizer.
  const IntronLogSanitizer();

  static final RegExp _authorizationPattern = RegExp(
    r'Authorization\s*[:=]\s*Bearer\s+[^\s,;]+',
    caseSensitive: false,
  );
  static final RegExp _bearerPattern = RegExp(
    r'Bearer\s+[^\s,;]+',
    caseSensitive: false,
  );
  static final RegExp _apiKeyPattern = RegExp(
    r'(api[_-]?key\s*[:=]\s*)[^\s,;]+',
    caseSensitive: false,
  );

  /// Placeholder used when a sensitive value is removed.
  static const String redactedValue = '[REDACTED]';

  /// Returns [value] with credentials replaced by [redactedValue].
  String redactText(String value) => value
      .replaceAllMapped(
        _authorizationPattern,
        (_) => 'Authorization: Bearer $redactedValue',
      )
      .replaceAllMapped(_bearerPattern, (_) => 'Bearer $redactedValue')
      .replaceAllMapped(
        _apiKeyPattern,
        (match) => '${match.group(1)}$redactedValue',
      );

  /// Returns a sanitized copy of [context].
  Map<String, Object?> redactContext(Map<String, Object?> context) {
    return context.map((key, value) {
      final lowerKey = key.toLowerCase();
      if (lowerKey == 'authorization' ||
          lowerKey == 'api-key' ||
          lowerKey == 'api_key' ||
          lowerKey == 'apikey' ||
          lowerKey == 'token') {
        return MapEntry(key, redactedValue);
      }

      if (value is String) {
        return MapEntry(key, redactText(value));
      }

      return MapEntry(key, value);
    });
  }

  /// Returns a sanitized copy of [record].
  IntronLogRecord redactRecord(IntronLogRecord record) {
    return IntronLogRecord(
      level: record.level,
      message: redactText(record.message),
      context: redactContext(record.context),
      error: record.error,
      stackTrace: record.stackTrace,
    );
  }
}

/// Logger wrapper that redacts credentials before forwarding records.
class RedactingIntronLogger implements IntronLogger {
  /// Creates a redacting logger wrapper.
  const RedactingIntronLogger(
    this.delegate, {
    this.sanitizer = const IntronLogSanitizer(),
  });

  /// Destination logger that receives sanitized records.
  final IntronLogger delegate;

  /// Sanitizer used before forwarding records.
  final IntronLogSanitizer sanitizer;

  @override
  void log(IntronLogRecord record) {
    delegate.log(sanitizer.redactRecord(record));
  }
}
