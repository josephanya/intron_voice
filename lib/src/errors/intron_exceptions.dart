import 'dart:convert';
import 'dart:io';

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

  /// Maps an HTTP response into a typed SDK exception.
  factory IntronApiException.fromHttpResponse({
    required int statusCode,
    required Map<String, String> headers,
    String? body,
    Object? cause,
  }) {
    final retryAfter = _parseRetryAfter(headers);
    final requestId = _headerValue(headers, 'x-request-id') ??
        _headerValue(headers, 'request-id') ??
        _headerValue(headers, 'x-amzn-requestid');

    final parsedBody = _parseErrorBody(body);
    if (parsedBody.isMalformed) {
      return IntronProtocolException(
        'Malformed server error response.',
        statusCode: statusCode,
        retryAfter: retryAfter,
        requestId: requestId,
        cause: cause,
      );
    }

    final message = _safeErrorMessage(parsedBody.message);
    final serverErrorCode = parsedBody.code;

    if (statusCode == 401 || statusCode == 403) {
      return IntronAuthenticationException(
        message,
        statusCode: statusCode,
        serverErrorCode: serverErrorCode,
        retryAfter: retryAfter,
        requestId: requestId,
        cause: cause,
      );
    }

    if (statusCode == 408) {
      return IntronTimeoutException(
        message,
        statusCode: statusCode,
        serverErrorCode: serverErrorCode,
        retryAfter: retryAfter,
        requestId: requestId,
        isRetryable: true,
        cause: cause,
      );
    }

    if (statusCode == 429) {
      return IntronRateLimitException(
        message,
        statusCode: statusCode,
        serverErrorCode: serverErrorCode,
        retryAfter: retryAfter,
        requestId: requestId,
        cause: cause,
      );
    }

    if (statusCode >= 500) {
      return IntronTransportException(
        message,
        statusCode: statusCode,
        serverErrorCode: serverErrorCode,
        retryAfter: retryAfter,
        requestId: requestId,
        isRetryable: true,
        cause: cause,
      );
    }

    if (statusCode == 400) {
      return IntronProtocolException(
        message,
        statusCode: statusCode,
        serverErrorCode: serverErrorCode,
        retryAfter: retryAfter,
        requestId: requestId,
        cause: cause,
      );
    }

    return IntronApiException(
      message,
      statusCode: statusCode,
      serverErrorCode: serverErrorCode,
      retryAfter: retryAfter,
      requestId: requestId,
      cause: cause,
    );
  }

  /// Maps a lower-level transport failure into a typed SDK exception.
  factory IntronApiException.fromTransportError(Object error) {
    return IntronTransportException(
      'Network transport failed.',
      isRetryable: true,
      cause: error,
    );
  }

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

/// Exception thrown when a request times out.
class IntronTimeoutException extends IntronApiException {
  /// Creates a timeout exception.
  const IntronTimeoutException(
    super.message, {
    super.statusCode,
    super.serverErrorCode,
    super.retryAfter,
    super.requestId,
    super.isRetryable = true,
    super.cause,
  });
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

final class _ParsedErrorBody {
  const _ParsedErrorBody({this.message, this.code, this.isMalformed = false});

  final String? message;
  final String? code;
  final bool isMalformed;
}

_ParsedErrorBody _parseErrorBody(String? body) {
  if (body == null || body.trim().isEmpty) {
    return const _ParsedErrorBody();
  }

  Object? decoded;
  try {
    decoded = jsonDecode(body);
  } on FormatException {
    return const _ParsedErrorBody(isMalformed: true);
  }

  if (decoded is! Map<String, Object?>) {
    return const _ParsedErrorBody();
  }

  final message = decoded['message'] ?? decoded['error'] ?? decoded['detail'];
  final code = decoded['code'] ?? decoded['error_code'];

  return _ParsedErrorBody(
    message: message is String ? message : null,
    code: code is String ? code : null,
  );
}

String _safeErrorMessage(String? message) {
  final sanitized = _redactSensitiveText(message?.trim() ?? 'Request failed.');
  if (sanitized.isEmpty) {
    return 'Request failed.';
  }

  return sanitized;
}

Duration? _parseRetryAfter(Map<String, String> headers) {
  final value = _headerValue(headers, 'retry-after')?.trim();
  if (value == null || value.isEmpty) {
    return null;
  }

  final seconds = int.tryParse(value);
  if (seconds != null) {
    return Duration(seconds: seconds);
  }

  final DateTime date;
  try {
    date = HttpDate.parse(value);
  } on FormatException {
    return null;
  }

  final duration = date.difference(DateTime.now().toUtc());
  return duration.isNegative ? Duration.zero : duration;
}

String? _headerValue(Map<String, String> headers, String name) {
  final lowerName = name.toLowerCase();
  for (final entry in headers.entries) {
    if (entry.key.toLowerCase() == lowerName) {
      return entry.value;
    }
  }

  return null;
}

String _redactSensitiveText(String value) {
  return value
      .replaceAllMapped(
        RegExp(
          r'Authorization\s*[:=]\s*Bearer\s+[^\s,;]+',
          caseSensitive: false,
        ),
        (_) => 'Authorization: Bearer [REDACTED]',
      )
      .replaceAllMapped(
        RegExp(r'Bearer\s+[^\s,;]+', caseSensitive: false),
        (_) => 'Bearer [REDACTED]',
      )
      .replaceAllMapped(
        RegExp(r'(api[_-]?key\s*[:=]\s*)[^\s,;]+', caseSensitive: false),
        (match) => '${match.group(1)}[REDACTED]',
      );
}
