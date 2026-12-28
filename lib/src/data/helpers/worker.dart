import 'dart:async';
import 'dart:isolate';

import 'package:atrium_isolates/src/data/helpers/zone_lookup.dart';

import '../../domain/errors/errors.dart';
import '../../domain/models/external_job.dart';
import '../../domain/models/messages.dart';
import '../../domain/models/pooled_instance.dart';
import 'worker_ids.dart';

/// Completes the matching request completer from [response].
///
/// [requestCompleters] defaults to [isolateRequestCompleters] inside a worker.
void processResponse(
  Response response, [
  Map<int, Completer>? requestCompleters,
]) {
  final completers = requestCompleters ?? isolateRequestCompleters;

  if (!completers.containsKey(response.requestId)) {
    throw BadResponseReceivedException(
      'Response to non-existent request (ID: ${response.requestId}) received',
    );
  }

  final completer = completers[response.requestId]!;

  if (!completer.isCompleted) {
    if (response.error != null) {
      final error = response.error;
      final StackTrace stackTrace = response.stackTrace ?? .current;
      final StackTrace callerStackTrace = .current;

      if (error is Exception || error is Error) {
        completer.completeError(error, stackTrace);
      } else if (error is IsolateError) {
        // Unreachable: [IsolateError] implements [Exception], so the branch above always wins.
        // coverage:ignore-start
        final combinedError = error.withCombinedStackTrace(callerStackTrace);
        completer.completeError(
          combinedError.unwrappedError,
          combinedError.originalStackTrace,
        );
        // coverage:ignore-end
      } else {
        completer.completeError(
          IsolateError(
            error,
            response.isolateIndex,
            error.toString(),
            stackTrace,
          ),
          callerStackTrace,
        );
      }
    } else {
      completer.complete(response.result);
    }
  } else {
    throw BadResponseReceivedException(
      'Response to non-existent request (ID: ${response.requestId}) received\n'
      'This can happen if the request was already completed/cancelled.',
    );
  }

  completers.remove(response.requestId);
}

/// Worker isolate entry point. Must stay a top-level function.
void pooledIsolateBody(PooledIsolateParams params) async {
  final ReceivePort isolatePort = .new();

  requestIdCounter = 1000000000 * (params.isolateIndex + 1);

  isolatePort.listen((message) async {
    switch (message) {
      case Request():
        if (!workerInstances.containsKey(message.instanceId)) {
          final errorMsg =
              'Isolate [${params.isolateIndex}] received request for unknown instance ${message.instanceId}';
          print(errorMsg);

          final NoSuchIsolateInstanceException error = .new(errorMsg);
          final Response response = .new(
            message.id,
            null,
            error,
            .current,
            params.isolateIndex,
          );
          params.sendPort.send(response);
          params.errorSendPort?.send(error);
          return;
        }

        final instance = workerInstances[message.instanceId]!;

        try {
          final result = await instance.receiveRemoteCall(message.action);
          final Response response = .new(
            message.id,
            result,
            null,
            null,
            params.isolateIndex,
          );
          params.sendPort.send(response);
        } catch (e, st) {
          final Response response = .new(
            message.id,
            null,
            e,
            st,
            params.isolateIndex,
          );
          params.sendPort.send(response);
          params.errorSendPort?.send(
            IsolateError(
              e,
              params.isolateIndex,
              'Error processing request: ${e.toString()}',
              st,
            ),
          );
        }
      case Response():
        if (!isolateRequestCompleters.containsKey(message.requestId)) {
          final errorMsg =
              'Isolate ${params.isolateIndex} received response for unknown request ${message.requestId}';
          params.errorSendPort?.send(
            BadResponseReceivedException(errorMsg, StackTrace.current),
          );
          return;
        }

        processResponse(message);
      case PooledInstance():
        try {
          await message.init();
          message.sendPort = params.sendPort;
          workerInstances[message.instanceId] = message;
          params.sendPort.send(CreationResponse(message.instanceId, null));
        } catch (e, st) {
          params.sendPort.send(CreationResponse(message.instanceId, e, st));
          params.errorSendPort?.send(
            IsolateError(
              e,
              params.isolateIndex,
              'Error creating instance: ${e.toString()}',
              st,
            ),
          );
        }
      case DestroyRequest():
        if (!workerInstances.containsKey(message.instanceId)) {
          final errorMsg =
              'Isolate ${params.isolateIndex} received destroy request for unknown instance ${message.instanceId}';

          params.errorSendPort?.send(
            BadResponseReceivedException(errorMsg, StackTrace.current),
          );
          workerInstances.remove(message.instanceId);
          return;
        }

        try {
          final instance = workerInstances[message.instanceId];
          await instance?.dispose();
        } catch (e, st) {
          params.errorSendPort?.send(
            IsolateError(
              e,
              params.isolateIndex,
              'Error disposing instance: ${e.toString()}',
              st,
            ),
          );
        } finally {
          workerInstances.remove(message.instanceId);
        }
      case PooledJobRequest():
        try {
          final result = await message.job.job();
          params.sendPort.send(
            PooledJobResult(
              result,
              message.jobIndex,
              message.isolateIndex,
              null,
              null,
            ),
          );
        } catch (e, st) {
          final IsolateError error = .new(
            e,
            params.isolateIndex,
            'Error executing job: ${e.toString()}',
            st,
          );
          params.sendPort.send(
            PooledJobResult(
              null,
              message.jobIndex,
              message.isolateIndex,
              error,
              st,
            ),
          );
          params.errorSendPort?.send(error);
        }
      case ExternalJob():
        try {
          await message.job.job();
        } catch (e, st) {
          final IsolateError error = .new(
            e,
            params.isolateIndex,
            'Error executing external job: ${e.toString()}',
            st,
          );
          params.errorSendPort?.send(error);
        }
      default:
        params.errorSendPort?.send(
          IsolateError(
            ArgumentError('Unknown message type: ${message.runtimeType}'),
            params.isolateIndex,
            'Unknown message type received',
            StackTrace.current,
          ),
        );
    }
  });

  try {
    await params.initFunc?.call();
  } catch (e, st) {
    final IsolateInitializationException error = .new(
      params.isolateIndex,
      'Error during initialization: ${e.toString()}',
      st,
    );
    params.errorSendPort?.send(error);
    params.stopwatch.stop();

    return params.sendPort.send(
      params.copyWith(
        sendPort: isolatePort.sendPort,
        nextIsolateIndex: params.isolateIndex + 1,
        initializationError: error,
      ),
    );
  }

  params.stopwatch.stop();

  params.sendPort.send(
    params.copyWith(
      sendPort: isolatePort.sendPort,
      nextIsolateIndex: params.isolateIndex + 1,
    ),
  );

  if (params.policy == .concurrent) {
    if (!isInTest) {
      print(
        '[atrium_isolates]: Isolate #${params.isolateIndex} initialized, '
        'took ${params.stopwatch.elapsedMilliseconds} milliseconds',
      );
    }
  }
}
