import 'pool_exception.dart';

/// Thrown when a pool or callback job exceeds its timeout.
class const IsolateTimeoutException(
  /// Operation that timed out.
  final String operation,

  /// Timeout that elapsed, in milliseconds.
  final int timeoutMs,
  super.message, [
  super.stackTrace,
]) extends IsolatePoolException {
  @override
  String toString() {
    final msg = switch (stackTrace) {
      final trace? when trace != .empty => '$message\n$trace',
      _ => message,
    };

    return '$operation timed out after $timeoutMs ms: $msg';
  }
}
