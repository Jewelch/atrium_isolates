import 'dart:async';
import 'dart:isolate';

import '../enums/enums.dart';
import '../../data/helpers/worker_ids.dart';
import 'pooled_instance.dart';
import 'pooled_job.dart';

/// Request to run [action] on the instance [instanceId].
class Request(final int instanceId, final PooledAction action) {
  /// Monotonic id assigned at construction.
  final int id = requestIdCounter++;

  @override
  String toString() =>
      'Request(instanceId: $instanceId, action: $action, id: $id)';
}

/// Reply to a [Request].
class const Response(
  final int requestId,
  final dynamic result,
  final dynamic error, [
  final StackTrace? stackTrace,
  final int isolateIndex = -1,
]) {
  @override
  String toString() =>
      'Response(requestId: $requestId, result: $result, error: $error, '
      'stackTrace: $stackTrace, isolateIndex: $isolateIndex)';
}

/// Reply to an instance creation request.
class const CreationResponse(
  final int instanceId,
  final dynamic error, [
  final StackTrace? stackTrace,
]) {
  @override
  String toString() =>
      'CreationResponse(instanceId: $instanceId, error: $error, stackTrace: $stackTrace)';
}

/// Request to dispose and drop the instance [instanceId].
class const DestroyRequest(final int instanceId) {
  @override
  String toString() => 'DestroyRequest(instanceId: $instanceId)';
}

/// Main-isolate record of a live proxy and the worker that owns it.
class InstanceMapEntry<T>(
  final PooledInstanceProxy<T> instance,
  final int isolateIndex,
) {
  PooledInstanceStatus state = .starting;

  @override
  String toString() =>
      'InstanceMapEntry(instance: $instance, isolateIndex: $isolateIndex, state: $state)';
}

/// Startup payload exchanged between the pool and a worker.
class const PooledIsolateParams(
  final SendPort sendPort,
  final SendPort? errorSendPort,
  final int isolateIndex,
  final Stopwatch stopwatch, {
  final FutureOr<void> Function()? initFunc,
  final int? nextIsolateIndex,
  final InitializationPolicy? policy,
  final dynamic initializationError,
  required final String debugName,
}) {
  @override
  String toString() =>
      'PooledIsolateParams(sendPort: $sendPort, errorSendPort: $errorSendPort, '
      'isolateIndex: $isolateIndex, initFunc: $initFunc, nextIsolateIndex: $nextIsolateIndex, '
      'policy: $policy, initializationError: $initializationError)';

  /// Copy with selected fields replaced. Omitted fields keep the current values.
  PooledIsolateParams copyWith({
    SendPort? sendPort,
    SendPort? errorSendPort,
    int? isolateIndex,
    FutureOr<void> Function()? initFunc,
    Stopwatch? stopwatch,
    int? nextIsolateIndex,
    InitializationPolicy? policy,
    dynamic initializationError,
    String? debugName,
  }) => .new(
    sendPort ?? this.sendPort,
    errorSendPort ?? this.errorSendPort,
    isolateIndex ?? this.isolateIndex,
    stopwatch ?? this.stopwatch,
    initFunc: initFunc ?? this.initFunc,
    nextIsolateIndex: nextIsolateIndex ?? this.nextIsolateIndex,
    policy: policy ?? this.policy,
    initializationError: initializationError ?? this.initializationError,
    debugName: debugName ?? this.debugName,
  );
}

/// Queued job plus the worker it should run on.
class const PooledJobRequest<T>(
  final PooledJob<T> job,
  final int jobIndex,
  final int isolateIndex, {
  final bool started = false,
}) {
  @override
  String toString() =>
      'PooledJobRequest(job: $job, jobIndex: $jobIndex, isolateIndex: $isolateIndex, started: $started)';

  /// Copy with a new worker index and/or started flag.
  PooledJobRequest<T> copyWith({int? isolateIndex, bool? started}) => .new(
    job,
    jobIndex,
    isolateIndex ?? this.isolateIndex,
    started: started ?? this.started,
  );
}

/// Worker reply for one [PooledJobRequest].
class const PooledJobResult(
  final dynamic data,
  final int jobIndex,
  final int isolateIndex,
  final dynamic error,
  final StackTrace? stackTrace,
) {
  @override
  String toString() =>
      'PooledJobResult(data: $data, jobIndex: $jobIndex, isolateIndex: $isolateIndex, '
      'error: $error, stackTrace: $stackTrace)';
}

/// Progress payload sent from a [CallbackIsolateJob] to the main isolate.
class const IsolateCallbackArg<A>(final A value);
