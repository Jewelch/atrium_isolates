import 'dart:async';
import 'dart:isolate';

import '../errors/errors.dart';
import 'messages.dart';

/// Job that can push progress values back to the main isolate while it runs.
///
/// Set [synchronous] to `true` to execute [jobSync] instead of [jobAsync].
abstract class CallbackIsolateJob<R, A>(
  /// When `true`, [CallbackIsolate.run] calls [jobSync]. Otherwise [jobAsync].
  final bool synchronous,
) {
  /// Async body used when [synchronous] is `false`.
  Future<R> jobAsync();

  /// Sync body used when [synchronous] is `true`.
  R jobSync();

  /// Sends [arg] to the callback passed to [CallbackIsolate.run].
  void sendDataToCallback(A arg) {
    _sendPort?.send(IsolateCallbackArg<A>(arg));
  }

  SendPort? _sendPort;
  SendPort? _errorPort;
}

/// Runs one [CallbackIsolateJob] on a dedicated isolate, outside [IsolatePool].
class const CallbackIsolate<R, A>(
  /// Job executed by [run].
  final CallbackIsolateJob<R, A> job,
) {
  /// Spawns an isolate, runs [job], and completes with the job result.
  ///
  /// [callback] receives values from [CallbackIsolateJob.sendDataToCallback].
  /// [onError], when set, receives failures instead of completing the future
  /// with an error. [timeout] kills the isolate and reports
  /// [IsolateTimeoutException].
  Future<R> run(
    void Function(A arg)? callback, {
    Function(Object error, StackTrace stackTrace)? onError,
    bool errorsAreFatal = true,
    String? debugName,
    Duration? timeout,
    bool? combineStackTraces,
  }) async {
    combineStackTraces ??= true;

    final Completer<R> completer = .new();
    final ReceivePort receivePort = .new();
    final ReceivePort errorPort = .new();

    job._sendPort = receivePort.sendPort;
    job._errorPort = errorPort.sendPort;

    Isolate? isolateInstance;
    Timer? timeoutTimer;

    try {
      isolateInstance = await Isolate.spawn<CallbackIsolateJob<R, A>>(
        _isolateBody,
        job,
        errorsAreFatal: errorsAreFatal,
        debugName: debugName,
        onError: errorPort.sendPort,
      );

      if (timeout != null) {
        timeoutTimer = .new(timeout, () {
          if (!completer.isCompleted) {
            final IsolateTimeoutException error = .new(
              'job execution',
              timeout.inMilliseconds,
              'Job execution timed out after ${timeout.inMilliseconds} ms',
              .current,
            );

            if (onError != null) {
              onError(error, .current);
            } else {
              completer.completeError(error, .current);
            }

            isolateInstance?.kill(priority: Isolate.immediate);
            receivePort.close();
            errorPort.close();
          }
        });
      }

      receivePort.listen((data) {
        if (data is IsolateCallbackArg<A>) {
          callback?.call(data.value);
        } else if (data is R) {
          if (!completer.isCompleted) {
            completer.complete(data);
            if (timeoutTimer != null) timeoutTimer.cancel();
            if (isolateInstance != null) isolateInstance.kill();
            receivePort.close();
            errorPort.close();
          }
          // Unreachable: [_isolateBody] sends errors on [errorPort], not [receivePort].
          // If [R] were this type, `data is R` would match first. Kept for original behavior.
          // coverage:ignore-start
        } else if (data is _CallbackIsolateError) {
          if (!completer.isCompleted) {
            final error = data.error;
            final stackTrace = data.stackTrace;

            if (onError != null) {
              onError(error, stackTrace);
            } else {
              completer.completeError(error, stackTrace);
            }

            if (timeoutTimer != null) timeoutTimer.cancel();
            if (isolateInstance != null) isolateInstance.kill();
            receivePort.close();
            errorPort.close();
          }
          // coverage:ignore-end
        }
      });

      errorPort.listen((e) {
        if (!completer.isCompleted) {
          if (e is _CallbackIsolateError) {
            final error = e.error;
            final stackTrace = e.stackTrace;
            final StackTrace callerStackTrace = .current;
            final combinedStackTrace = combineStackTraces == true
                ? _combineStackTraces(stackTrace, callerStackTrace)
                : stackTrace;

            if (onError != null) {
              onError(error, combinedStackTrace);
            } else {
              completer.completeError(error, combinedStackTrace);
            }
          } else {
            if (onError != null) {
              onError(e, .current);
            } else {
              completer.completeError(e);
            }
          }

          if (timeoutTimer != null) timeoutTimer.cancel();
          if (isolateInstance != null) isolateInstance.kill();
          receivePort.close();
          errorPort.close();
        }
      });
    } catch (e, st) {
      if (!completer.isCompleted) {
        if (onError != null) {
          onError(e, st);
        } else {
          completer.completeError(e, st);
        }

        // Spawn failure leaves [isolateInstance] null; nothing after a successful
        // spawn throws in this method, so these two cleanups stay original and unused.
        if (isolateInstance != null) {
          isolateInstance.kill(); // coverage:ignore-line
        }
        receivePort.close();
        errorPort.close();
        if (timeoutTimer != null) timeoutTimer.cancel(); // coverage:ignore-line
      }
    }

    return completer.future;
  }
}

class _CallbackIsolateError(final Object error, final StackTrace stackTrace);

/// Isolate entry point for [CallbackIsolate.run]. Must stay a top-level function.
void _isolateBody(CallbackIsolateJob job) async {
  try {
    final result = job.synchronous ? job.jobSync() : await job.jobAsync();
    job._sendPort!.send(result);
  } catch (e, st) {
    job._errorPort!.send(_CallbackIsolateError(e, st));
  }
}

StackTrace _combineStackTraces(StackTrace isolateStack, StackTrace mainStack) {
  final isolateString = isolateStack.toString();
  final mainString = mainStack.toString();

  return .fromString(
    '=== Stack trace in isolate (where error originated) ===\n'
    '$isolateString\n'
    '=== Stack trace in main isolate (where error was caught) ===\n'
    '$mainString',
  );
}
