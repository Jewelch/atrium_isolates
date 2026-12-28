import 'pool_exception.dart';

/// Error that originated inside a worker isolate.
///
/// [originalError] keeps the worker's original object. [unwrappedError] returns
/// that object so callers can catch the original type. [withCombinedStackTrace]
/// appends the main-isolate catch stack to [originalStackTrace].
// Parent constructor parameter is `stackTrace`, not `originalStackTrace`.
// ignore: use_super_parameters
class const IsolateError(
  /// Error object thrown in the worker.
  final Object originalError,

  /// Index of the worker where [originalError] was thrown.
  final int isolateIndex,
  String message, [

  /// Stack trace from the worker.
  final StackTrace originalStackTrace = .empty,
]) extends IsolatePoolException {
  this : super(message, originalStackTrace);

  @override
  String toString() {
    final msg = switch (originalStackTrace) {
      final trace when trace != .empty => '$message\n$trace',
      _ => message,
    };

    return 'Error in isolate #$isolateIndex: $msg';
  }

  /// Original worker error, without the [IsolateError] wrapper.
  Object get unwrappedError => originalError;

  /// Copy of this error with [mainStackTrace] appended to [originalStackTrace].
  IsolateError withCombinedStackTrace(StackTrace mainStackTrace) {
    final combinedStack = _combineStackTraces(
      originalStackTrace,
      mainStackTrace,
    );
    return .new(originalError, isolateIndex, message, combinedStack);
  }

  /// Concatenates the worker stack and the main-isolate catch stack.
  static StackTrace _combineStackTraces(StackTrace original, StackTrace main) {
    final originalString = original.toString();
    final mainString = main.toString();

    return .fromString(
      '=== Stack trace in isolate (where error originated) ===\n'
      '$originalString\n'
      '=== Stack trace in main isolate (where error was caught) ===\n'
      '$mainString',
    );
  }
}
