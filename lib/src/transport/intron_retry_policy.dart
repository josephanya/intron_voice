import 'dart:math';

/// Configuration for bounded HTTP retry behavior.
class IntronRetryPolicy {
  /// Creates a retry policy.
  const IntronRetryPolicy({
    this.maxRetries = 2,
    this.initialDelay = const Duration(milliseconds: 200),
    this.maximumDelay = const Duration(seconds: 5),
    this.jitterFactor = 0.2,
    this.retryNonIdempotentRequests = false,
  })  : assert(maxRetries >= 0, 'maxRetries must not be negative'),
        assert(jitterFactor >= 0, 'jitterFactor must not be negative');

  /// Number of retries after the first attempt.
  final int maxRetries;

  /// Initial exponential backoff delay.
  final Duration initialDelay;

  /// Maximum backoff delay.
  final Duration maximumDelay;

  /// Jitter ratio applied to computed backoff delays.
  final double jitterFactor;

  /// Whether non-idempotent requests may be retried automatically.
  final bool retryNonIdempotentRequests;

  /// Returns the bounded exponential delay for [retryAttempt].
  Duration backoffDelay(int retryAttempt, {Random? random}) {
    final multiplier = 1 << max(0, retryAttempt - 1);
    final baseMilliseconds = initialDelay.inMilliseconds * multiplier;
    final boundedMilliseconds = min(
      baseMilliseconds,
      maximumDelay.inMilliseconds,
    );

    if (boundedMilliseconds <= 0 || jitterFactor == 0) {
      return Duration(milliseconds: boundedMilliseconds);
    }

    final randomSource = random ?? Random();
    final jitterWindow = boundedMilliseconds * jitterFactor;
    final jitter = (randomSource.nextDouble() * jitterWindow).round();
    final delayedMilliseconds = min(
      boundedMilliseconds + jitter,
      maximumDelay.inMilliseconds,
    );

    return Duration(milliseconds: delayedMilliseconds);
  }
}
