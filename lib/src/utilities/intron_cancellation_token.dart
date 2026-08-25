import 'dart:async';

import '../errors/intron_exceptions.dart';

/// Read-only signal used to cancel in-flight SDK operations.
class IntronCancellationToken {
  IntronCancellationToken._();

  /// A token that is never cancelled.
  static final IntronCancellationToken none = _NeverCancelledToken();

  /// Completes when cancellation is requested.
  Future<void> get whenCancelled => _neverCancelled.future;

  /// Whether cancellation has already been requested.
  bool get isCancelled => false;

  /// Throws [IntronRequestCancelledException] if cancellation was requested.
  void throwIfCancelled() {}

  static final Completer<void> _neverCancelled = Completer<void>();
}

/// Mutable owner for an [IntronCancellationToken].
class IntronCancellationTokenSource {
  /// Creates a cancellation token source.
  IntronCancellationTokenSource() : token = _MutableIntronCancellationToken();

  /// Token observed by SDK operations.
  final IntronCancellationToken token;

  /// Whether cancellation has already been requested.
  bool get isCancelled => token.isCancelled;

  /// Requests cancellation.
  void cancel() {
    if (token is _MutableIntronCancellationToken) {
      (token as _MutableIntronCancellationToken).cancel();
    }
  }
}

final class _MutableIntronCancellationToken extends IntronCancellationToken {
  _MutableIntronCancellationToken()
      : _completer = Completer<void>(),
        super._();

  final Completer<void> _completer;

  @override
  Future<void> get whenCancelled => _completer.future;

  @override
  bool get isCancelled => _completer.isCompleted;

  void cancel() {
    if (!_completer.isCompleted) {
      _completer.complete();
    }
  }

  @override
  void throwIfCancelled() {
    if (isCancelled) {
      throw const IntronRequestCancelledException('Request was cancelled.');
    }
  }
}

final class _NeverCancelledToken extends IntronCancellationToken {
  _NeverCancelledToken() : super._();
}
