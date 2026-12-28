/// Base exception for atrium isolate failures.
///
/// [message] is always present. [stackTrace] is optional and is included in
/// [toString] when it is not [StackTrace.empty].
class const IsolatePoolException(
  /// Human-readable description of the failure.
  final String message, [

  /// Stack trace captured when the exception was created, if available.
  final StackTrace? stackTrace,
]) implements Exception {
  @override
  String toString() => switch (stackTrace) {
    final trace? when trace != .empty => '$message\n$trace',
    _ => message,
  };
}
