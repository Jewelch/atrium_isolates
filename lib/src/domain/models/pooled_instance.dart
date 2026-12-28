import 'dart:async';
import 'dart:isolate';

import '../errors/errors.dart';
import '../../data/helpers/pool_extensions.dart';
import '../../data/helpers/worker_ids.dart';
import '../../data/pool/pool.dart';
import 'messages.dart';

/// Marker type for messages sent to a [PooledInstance].
///
/// Subclass this type for each operation. The instance fields are the payload.
abstract class PooledAction {}

/// Callback invoked on the main isolate when a worker instance sends a [PooledAction].
typedef PooledCallback<T> = T Function(PooledAction action);

/// Stateful object that lives inside one pool worker.
///
/// The pool copies the instance to the worker, calls [init], then routes
/// [PooledAction]s through [receiveRemoteCall]. [dispose] runs on destroy.
abstract class PooledInstance extends InternalPooledInstance {
  /// Assigns a process-wide [instanceId] from [instanceIdCounter].
  PooledInstance() : instanceId = instanceIdCounter++;

  /// Id used by the pool and by [PooledInstanceProxy].
  final int instanceId;

  /// Sends [action] back to the main isolate and waits for the callback result.
  Future<R> callRemoteMethod<R>(PooledAction action) async =>
      _sendRequest<R>(action);

  /// Runs once on the worker after the instance is received.
  Future<void> init();

  /// Runs on the worker when the instance is destroyed. Default is a no-op.
  Future<void> dispose() async {}

  /// Handles one [PooledAction] on the worker.
  Future<dynamic> receiveRemoteCall(PooledAction action);

  Future<R> _sendRequest<R>(PooledAction action) {
    final Request request = .new(instanceId, action);
    sendPort.send(request);
    final Completer<R> completer = .new();
    isolateRequestCompleters[request.id] = completer;
    return completer.future;
  }
}

/// Main-isolate handle for a [PooledInstance] running on a worker.
class const PooledInstanceProxy<T>({
  /// Same id as the worker instance.
  required final int instanceId,

  /// Worker index that owns the instance.
  required final int isolateId,

  /// Pool that created this proxy.
  required IsolatePool pool,

  /// Optional main-isolate callback for actions sent from the worker.
  required final PooledCallback<T>? remoteCallback,

  /// Direct send port to the worker, when known.
  SendPort? sendPort,
}) {
  // Public constructor names stay `pool` and `sendPort`. Initializing formals
  // would rename those parameters to the private fields.
  // ignore: prefer_initializing_formals
  this : _pool = pool, _sendPort = sendPort;

  final SendPort? _sendPort;
  final IsolatePool _pool;

  /// Worker send port, or `null` if the proxy was built without one.
  SendPort? get sendPort => _sendPort;

  /// Sends [action] to the worker instance and returns the result.
  ///
  /// [isolate] overrides the worker index. When omitted, the instance's original
  /// worker is used. Throws if the pool is stopped or the worker call fails.
  Future<R> callRemoteMethod<R>(PooledAction action, {int? isolate}) {
    isolate ??= -1;

    if (_pool.state == .stopped) {
      throw const IsolatePoolStoppedException(
        'Isolate pool has been stopped, cannot call pooled instance method',
      );
    }

    final targetIsolateIndex = isolate >= 0 ? isolate : isolateId;

    return _pool.sendRequest<R>(instanceId, action, targetIsolateIndex);
  }
}
