import 'pool_exception.dart';

/// Thrown when health checks mark a worker as dead or unresponsive.
class const IsolateDeadException(
  /// Index of the dead worker.
  final int isolateIndex,
  super.message, [
  super.stackTrace,
]) extends IsolatePoolException {
  @override
  String toString() {
    final msg = switch (stackTrace) {
      final trace? when trace != .empty => '$message\n$trace',
      _ => message,
    };

    return 'Isolate #$isolateIndex is dead or unresponsive: $msg';
  }
}
