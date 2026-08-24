/// Base exception for errors surfaced by the Intron Voice SDK.
class IntronApiException implements Exception {
  /// Creates an API exception with safe diagnostic metadata.
  const IntronApiException(
    this.message, {
    this.statusCode,
    this.serverErrorCode,
    this.retryAfter,
    this.requestId,
    this.isRetryable = false,
    this.cause,
  });

  /// Human-readable error message safe to show in logs.
  final String message;

  /// HTTP status code associated with the error, when available.
  final int? statusCode;

  /// Server-provided error code, when available.
  final String? serverErrorCode;

  /// Duration after which retrying may be appropriate.
  final Duration? retryAfter;

  /// Server request identifier useful for support and tracing.
  final String? requestId;

  /// Whether retrying the operation may succeed.
  final bool isRetryable;

  /// Original cause captured by the SDK, when available.
  final Object? cause;

  @override
  String toString() {
    final details = <String>[
      if (statusCode != null) 'statusCode: $statusCode',
      if (serverErrorCode != null) 'serverErrorCode: $serverErrorCode',
      if (requestId != null) 'requestId: $requestId',
      if (retryAfter != null) 'retryAfter: $retryAfter',
      'isRetryable: $isRetryable',
    ].join(', ');

    return details.isEmpty
        ? '$runtimeType: $message'
        : '$runtimeType: $message ($details)';
  }
}

/// Exception thrown when authentication or authorization fails.
class IntronAuthenticationException extends IntronApiException {
  /// Creates an authentication exception.
  const IntronAuthenticationException(
    super.message, {
    super.statusCode,
    super.serverErrorCode,
    super.retryAfter,
    super.requestId,
    super.isRetryable,
    super.cause,
  });
}

/// Exception thrown when a request is rate limited.
class IntronRateLimitException extends IntronApiException {
  /// Creates a rate-limit exception.
  const IntronRateLimitException(
    super.message, {
    super.statusCode,
    super.serverErrorCode,
    super.retryAfter,
    super.requestId,
    super.isRetryable = true,
    super.cause,
  });
}

/// Exception thrown when SDK or server protocol data is invalid.
class IntronProtocolException extends IntronApiException {
  /// Creates a protocol exception.
  const IntronProtocolException(
    super.message, {
    super.statusCode,
    super.serverErrorCode,
    super.retryAfter,
    super.requestId,
    super.isRetryable,
    super.cause,
  });
}

/// Exception thrown when a network transport fails.
class IntronTransportException extends IntronApiException {
  /// Creates a transport exception.
  const IntronTransportException(
    super.message, {
    super.statusCode,
    super.serverErrorCode,
    super.retryAfter,
    super.requestId,
    super.isRetryable = true,
    super.cause,
  });
}

/// Exception thrown when an operation is cancelled by the caller.
class IntronRequestCancelledException extends IntronApiException {
  /// Creates a cancellation exception.
  const IntronRequestCancelledException(
    super.message, {
    super.statusCode,
    super.serverErrorCode,
    super.retryAfter,
    super.requestId,
    super.isRetryable,
    super.cause,
  });
}
