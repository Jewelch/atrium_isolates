import 'dart:async';
import 'dart:isolate';

import '../../domain/errors/errors.dart';
import '../../domain/models/pooled_instance.dart';
import '../pool/pool.dart';
import '../../domain/models/messages.dart';

/// Request helpers used by [PooledInstanceProxy.callRemoteMethod].
extension IsolatePoolExtensions on IsolatePool {
  /// Sends [action] to instance [instanceId] and returns the worker result.
  ///
  /// [isolateIndex] overrides the worker that owns the instance. A negative or
  /// omitted index uses the instance's original worker.
  Future<R> sendRequest<R>(
    int instanceId,
    PooledAction action, [
    int? isolateIndex,
  ]) async {
    isolateIndex ??= -1;

    if (state == .stopped) {
      throw const IsolatePoolStoppedException(
        'Isolate pool has been stopped, cannot send request',
      );
    }

    if (!pooledInstances.containsKey(instanceId)) {
      throw NoSuchIsolateInstanceException(
        'Cannot send request to non-existing instance, instanceId $instanceId',
      );
    }

    final instance = pooledInstances[instanceId]!;

    if (instance.state == .starting) {
      throw IsolateNotYetStartedException(
        'Cannot send request to instance in Starting state, instanceId $instanceId',
      );
    }

    final targetIsolate = (isolateIndex >= 0)
        ? isolateIndex
        : instance.isolateIndex;

    if (targetIsolate > mainToWorkerSendPorts.length - 1) {
      throw IsolatePoolException(
        'Invalid isolate index $targetIsolate (only ${mainToWorkerSendPorts.length} isolates available). Valid indices are 0...${mainToWorkerSendPorts.length - 1}',
      );
    }

    if (isolateIndex >= 0 && isolateIndex != instance.isolateIndex) {
      print(
        '⚠️ Warning: Attempting to call instance $instanceId on isolate $targetIsolate, '
        'but instance was created in isolate ${instance.isolateIndex}. '
        'This may fail if the instance does not exist in the target isolate.',
      );
    }

    if (healthConfig.enabled && healthConfig.checkBeforeDispatching) {
      final isHealthy = await ensureIsolateHealthyInternal(targetIsolate);
      if (!isHealthy) {
        throw IsolateDeadException(
          targetIsolate,
          'Isolate #$targetIsolate hosting instance $instanceId is not responsive',
        );
      }
    }

    final Request request = .new(instanceId, action);

    mainToWorkerSendPorts[targetIsolate]!.send(request);

    final Completer<R> completer = .new();
    requestCompleters[request.id] = completer;

    trackRequestToInstanceInternal(request.id, instanceId);

    return completer.future;
  }
}

/// Worker-side send port storage for [PooledInstance].
abstract class InternalPooledInstance {
  late SendPort _sendPort;

  /// Send port of the worker that owns this instance.
  // ignore: unnecessary_getters_setters
  SendPort get sendPort => _sendPort;

  /// Sets the worker send port. Pool internals only.
  set sendPort(SendPort port) => _sendPort = port;
}

/// Kotlin-style `let` / `also` on a dynamic receiver.
extension DynamicX on dynamic {
  /// Runs [func] when the receiver is non-null. Otherwise casts the receiver to [R].
  R let<R>(R Function(dynamic it) func) {
    if (this != null) return func(this);
    return this as R;
  }

  /// Always runs [func] with the receiver.
  R also<R>(R Function(dynamic it) func) => func(this);
}

/// Kotlin-style `let` / `also` on a typed receiver.
extension FunctionObjX<T> on T {
  /// Runs [func] when the receiver is non-null. Otherwise casts the receiver to [R].
  R let<R>(R Function(T it) func) {
    if (this != null) return func(this);
    return this as R;
  }

  /// Always runs [func] with the receiver.
  R also<R>(R Function(T it) func) => func(this);
}
