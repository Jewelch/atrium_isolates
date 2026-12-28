import 'pool_exception.dart';

/// Thrown when a worker fails during [IsolatePool.start] initialization.
class const IsolateInitializationException(
  /// Index of the worker that failed to start.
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

    return 'Failed to initialize isolate #$isolateIndex: $msg';
  }
}
