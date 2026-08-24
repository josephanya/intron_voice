/// Injectable clock used to make time-sensitive SDK behavior testable.
abstract interface class IntronClock {
  /// Current wall-clock time.
  DateTime now();

  /// Completes after [duration].
  Future<void> delay(Duration duration);
}

/// Clock implementation backed by the Dart runtime.
class SystemIntronClock implements IntronClock {
  /// Creates a runtime-backed clock.
  const SystemIntronClock();

  @override
  DateTime now() => DateTime.now();

  @override
  Future<void> delay(Duration duration) => Future<void>.delayed(duration);
}
