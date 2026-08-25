import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../client/intron_client_config.dart';
import '../errors/intron_exceptions.dart';
import '../logging/intron_logger.dart';
import '../utilities/intron_cancellation_token.dart';
import '../utilities/intron_clock.dart';
import 'intron_http_transport.dart';
import 'intron_retry_policy.dart';

/// Transport-independent HTTP client shared by REST API implementations.
class IntronHttpClient {
  /// Creates an HTTP client backed by an injectable [transport].
  IntronHttpClient({
    required this.config,
    required this.transport,
    required this.clock,
    required Future<Map<String, String>> Function() authorizationHeaders,
    IntronRetryPolicy retryPolicy = const IntronRetryPolicy(),
    IntronLogger? logger,
    Random? random,
    this.ownsTransport = false,
  })  : _authorizationHeaders = authorizationHeaders,
        _retryPolicy = retryPolicy,
        _logger = logger,
        _random = random;

  /// Client configuration.
  final IntronClientConfig config;

  /// Injectable transport used to send requests.
  final IntronHttpTransport transport;

  /// Clock used for retry delays.
  final IntronClock clock;

  /// Whether [dispose] should close [transport].
  final bool ownsTransport;

  final Future<Map<String, String>> Function() _authorizationHeaders;
  final IntronRetryPolicy _retryPolicy;
  final IntronLogger? _logger;
  final Random? _random;

  /// Sends a JSON request and returns the raw HTTP response.
  Future<IntronHttpResponse> sendJson({
    required IntronHttpMethod method,
    required String path,
    Object? jsonBody,
    Map<String, String> headers = const <String, String>{},
    Map<String, String> queryParameters = const <String, String>{},
    Set<int> acceptedStatusCodes = const <int>{},
    bool idempotent = true,
    IntronCancellationToken? cancellationToken,
  }) {
    final body = jsonBody == null
        ? null
        : Uint8List.fromList(utf8.encode(jsonEncode(jsonBody)));
    return send(
      IntronHttpRequest(
        method: method,
        url: _resolveUrl(path, queryParameters),
        headers: <String, String>{
          'Accept': 'application/json',
          if (body != null) 'Content-Type': 'application/json',
          ...headers,
        },
        body: body,
      ),
      acceptedStatusCodes: acceptedStatusCodes,
      idempotent: idempotent,
      cancellationToken: cancellationToken,
    );
  }

  /// Sends a multipart form request and returns the raw HTTP response.
  Future<IntronHttpResponse> sendMultipart({
    required String path,
    List<IntronMultipartField> fields = const <IntronMultipartField>[],
    List<IntronMultipartFile> files = const <IntronMultipartFile>[],
    Map<String, String> headers = const <String, String>{},
    Map<String, String> queryParameters = const <String, String>{},
    Set<int> acceptedStatusCodes = const <int>{},
    bool idempotent = false,
    IntronCancellationToken? cancellationToken,
  }) {
    return send(
      IntronHttpRequest(
        method: IntronHttpMethod.post,
        url: _resolveUrl(path, queryParameters),
        headers: <String, String>{'Accept': 'application/json', ...headers},
        multipartFields: fields,
        multipartFiles: files,
      ),
      acceptedStatusCodes: acceptedStatusCodes,
      idempotent: idempotent,
      cancellationToken: cancellationToken,
    );
  }

  /// Sends [request], applying authorization, error mapping, and retry policy.
  Future<IntronHttpResponse> send(
    IntronHttpRequest request, {
    Set<int> acceptedStatusCodes = const <int>{},
    bool idempotent = true,
    IntronCancellationToken? cancellationToken,
  }) async {
    final token = cancellationToken ?? IntronCancellationToken.none;
    var attempt = 0;

    while (true) {
      token.throwIfCancelled();
      attempt += 1;

      try {
        final response = await transport.send(
          request.copyWith(
            headers: <String, String>{
              ...await _authorizationHeaders(),
              ...request.headers,
            },
          ),
        );

        if (response.statusCode < 400 ||
            acceptedStatusCodes.contains(response.statusCode)) {
          return response;
        }

        final error = IntronApiException.fromHttpResponse(
          statusCode: response.statusCode,
          headers: response.headers,
          body: utf8.decode(response.body, allowMalformed: true),
        );
        if (!_shouldRetry(error, attempt, idempotent)) {
          throw error;
        }

        await _delayBeforeRetry(error.retryAfter, attempt, token);
      } on IntronApiException catch (error) {
        if (!_shouldRetry(error, attempt, idempotent)) {
          rethrow;
        }

        await _delayBeforeRetry(error.retryAfter, attempt, token);
      } on Object catch (error) {
        final transportError = IntronApiException.fromTransportError(error);
        if (!_shouldRetry(transportError, attempt, idempotent)) {
          throw transportError;
        }

        await _delayBeforeRetry(transportError.retryAfter, attempt, token);
      }
    }
  }

  /// Releases resources owned by this HTTP client.
  Future<void> dispose() async {
    if (ownsTransport) {
      await transport.close();
    }
  }

  bool _shouldRetry(IntronApiException error, int attempt, bool idempotent) {
    if (attempt > _retryPolicy.maxRetries) {
      return false;
    }
    if (!idempotent && !_retryPolicy.retryNonIdempotentRequests) {
      return false;
    }
    if (error is IntronTimeoutException || error is IntronRateLimitException) {
      return true;
    }
    if (error is IntronTransportException) {
      final statusCode = error.statusCode;
      return statusCode == null ||
          statusCode == 502 ||
          statusCode == 503 ||
          statusCode == 504;
    }

    return false;
  }

  Future<void> _delayBeforeRetry(
    Duration? retryAfter,
    int attempt,
    IntronCancellationToken token,
  ) async {
    final delay = retryAfter ??
        _retryPolicy.backoffDelay(attempt, random: _random ?? Random(0));
    _logger?.log(
      IntronLogRecord(
        level: IntronLogLevel.debug,
        message: 'Retrying HTTP request after transient failure.',
        context: <String, Object?>{'delay': delay.toString()},
      ),
    );

    await Future.any(<Future<void>>[clock.delay(delay), token.whenCancelled]);
    token.throwIfCancelled();
  }

  Uri _resolveUrl(String path, Map<String, String> queryParameters) {
    final resolved = config.apiBaseUrl.resolve(path);
    if (queryParameters.isEmpty) {
      return resolved;
    }

    return resolved.replace(
      queryParameters: <String, String>{
        ...resolved.queryParameters,
        ...queryParameters,
      },
    );
  }
}
