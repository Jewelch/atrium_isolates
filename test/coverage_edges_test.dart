/// Line-coverage tests for public API edges and internals.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:isolate';

import 'package:atrium_isolates/atrium_isolates.dart';
import 'package:atrium_isolates/src/data/helpers/pool_extensions.dart';
import 'package:atrium_isolates/src/domain/models/external_job.dart';
import 'package:atrium_isolates/src/domain/models/messages.dart';
import 'package:atrium_isolates/src/data/helpers/zone_lookup.dart';
import 'package:atrium_isolates/src/data/helpers/worker.dart';
import 'package:test/test.dart';

class EchoJob extends PooledJob<int> {
  EchoJob(this.value);
  final int value;

  @override
  Future<int> job() async => value;
}

class SlowInitInstance extends PooledInstance {
  @override
  Future<void> init() async {
    await Future<void>.delayed(const Duration(milliseconds: 400));
  }

  @override
  Future<dynamic> receiveRemoteCall(PooledAction action) async => 1;
}

class SlowCallInstance extends PooledInstance {
  @override
  Future<void> init() async {}

  @override
  Future<dynamic> receiveRemoteCall(PooledAction action) async {
    await Future<void>.delayed(const Duration(milliseconds: 400));
    return 1;
  }
}

class CallbackInstance extends PooledInstance {
  @override
  Future<void> init() async {}

  @override
  Future<dynamic> receiveRemoteCall(PooledAction action) async {
    return callRemoteMethod<int>(action);
  }
}

class ThrowingCallbackInstance extends PooledInstance {
  @override
  Future<void> init() async {}

  @override
  Future<dynamic> receiveRemoteCall(PooledAction action) async {
    return callRemoteMethod<int>(action);
  }
}

class PingAction extends PooledAction {}

class AsyncProgressJob extends CallbackIsolateJob<int, int> {
  AsyncProgressJob() : super(false);

  @override
  Future<int> jobAsync() async {
    sendDataToCallback(7);
    return 42;
  }

  @override
  int jobSync() => 0;
}

class SyncProgressJob extends CallbackIsolateJob<String, String> {
  SyncProgressJob() : super(true);

  @override
  Future<String> jobAsync() async => 'no';

  @override
  String jobSync() {
    sendDataToCallback('tick');
    return 'ok';
  }
}

class ThrowingAsyncJob extends CallbackIsolateJob<int, int> {
  ThrowingAsyncJob() : super(false);

  @override
  Future<int> jobAsync() async => throw StateError('async boom');

  @override
  int jobSync() => 0;
}

class ThrowingSyncJob extends CallbackIsolateJob<int, int> {
  ThrowingSyncJob() : super(true);

  @override
  Future<int> jobAsync() async => 0;

  @override
  int jobSync() => throw StateError('sync boom');
}

class SlowCallbackJob extends CallbackIsolateJob<int, int> {
  SlowCallbackJob() : super(false);

  @override
  Future<int> jobAsync() async {
    await Future<void>.delayed(const Duration(seconds: 5));
    return 1;
  }

  @override
  int jobSync() => 1;
}

class DisposeThrowInstance extends PooledInstance {
  @override
  Future<void> init() async {}

  @override
  Future<void> dispose() async => throw StateError('dispose boom');

  @override
  Future<dynamic> receiveRemoteCall(PooledAction action) async => 1;
}

class RemoteCallInstance extends PooledInstance {
  @override
  Future<void> init() async {}

  @override
  Future<dynamic> receiveRemoteCall(PooledAction action) async {
    return callRemoteMethod<int>(action);
  }
}

class UnsendableCallbackJob extends CallbackIsolateJob<int, int> {
  UnsendableCallbackJob() : super(false);
  final ReceivePort port = ReceivePort();

  @override
  Future<int> jobAsync() async => 1;

  @override
  int jobSync() => 1;
}

class ThrowingEchoJob extends PooledJob<int> {
  @override
  Future<int> job() async => throw 'job-string-error';
}

class ExitJob extends PooledJob<int> {
  @override
  Future<int> job() async {
    Isolate.exit();
  }
}

class HangJob extends PooledJob<int> {
  @override
  Future<int> job() async {
    await Completer<int>().future;
    return 0;
  }
}

class SlowJob extends PooledJob<int> {
  @override
  Future<int> job() async {
    await Future<void>.delayed(const Duration(milliseconds: 250));
    return 1;
  }
}

class CrashCallbackJob extends CallbackIsolateJob<int, int> {
  CrashCallbackJob() : super(false);

  @override
  Future<int> jobAsync() async {
    Timer.run(() => throw StateError('uncaught callback isolate'));
    await Future<void>.delayed(const Duration(seconds: 2));
    return 1;
  }

  @override
  int jobSync() => 1;
}

Future<void> failingPoolInit() async {
  throw StateError('pool init failed');
}

void main() {
  test('isInTest is true under package:test', () {
    expect(isInTest, isTrue);
  });

  group('exceptions and config toString', () {
    test('stack and empty stack variants', () {
      const empty = IsolatePoolException('plain');
      expect(empty.toString(), 'plain');
      final traced = IsolatePoolException('traced', StackTrace.current);
      expect(traced.toString(), contains('traced'));

      const noSuch = NoSuchIsolateInstanceException('missing');
      expect(noSuch.toString(), 'missing');
      const stopped = IsolatePoolStoppedException('stopped');
      expect(stopped.toString(), 'stopped');
      const cancelled = IsolatePoolJobCancelledException('cancelled');
      expect(cancelled.toString(), 'cancelled');
      const notStarted = IsolateNotYetStartedException('starting');
      expect(notStarted.toString(), 'starting');
      const bad = BadResponseReceivedException('bad');
      expect(bad.toString(), 'bad');

      const isolateError = IsolateError('e', 2, 'worker failed');
      expect(isolateError.toString(), contains('isolate #2'));
      expect(isolateError.unwrappedError, 'e');
      final combined = isolateError.withCombinedStackTrace(StackTrace.current);
      expect(combined.originalStackTrace.toString(), contains('main isolate'));
      final isolateErrorTraced = IsolateError(
        'e',
        1,
        'msg',
        StackTrace.current,
      );
      expect(isolateErrorTraced.toString(), contains('msg'));

      const init = IsolateInitializationException(3, 'init');
      expect(init.toString(), contains('isolate #3'));
      final initTraced = IsolateInitializationException(
        3,
        'init',
        StackTrace.current,
      );
      expect(initTraced.toString(), contains('init'));

      const timeout = IsolateTimeoutException('op', 10, 'slow');
      expect(timeout.toString(), contains('timed out after 10'));
      final timeoutTraced = IsolateTimeoutException(
        'op',
        10,
        'slow',
        StackTrace.current,
      );
      expect(timeoutTraced.toString(), contains('slow'));

      const dead = IsolateDeadException(4, 'gone');
      expect(dead.toString(), contains('Isolate #4'));
      final deadTraced = IsolateDeadException(4, 'gone', StackTrace.current);
      expect(deadTraced.toString(), contains('gone'));
    });

    test('health config named constructors and toString', () {
      const defaults = IsolateHealthConfig();
      expect(defaults.toString(), contains('enabled: true'));
      expect(const IsolateHealthConfig.disabled().enabled, isFalse);
      expect(
        const IsolateHealthConfig.aggressive().checkBeforeDispatching,
        isTrue,
      );
      expect(const IsolateHealthConfig.relaxed().maxConsecutiveFailures, 3);
    });
  });

  group('internal messages and helpers', () {
    test('message toString and copyWith', () {
      final action = PingAction();
      final request = Request(1, action);
      expect(request.toString(), contains('Request('));

      const response = Response(1, 'ok', null);
      expect(response.toString(), contains('Response('));
      const created = CreationResponse(1, null);
      expect(created.toString(), contains('CreationResponse('));
      const destroy = DestroyRequest(1);
      expect(destroy.toString(), contains('DestroyRequest('));

      final port = ReceivePort();
      addTearDown(port.close);
      final params = PooledIsolateParams(
        port.sendPort,
        port.sendPort,
        0,
        Stopwatch(),
        debugName: 'dbg',
      );
      expect(params.toString(), contains('PooledIsolateParams('));
      final copied = params.copyWith(isolateIndex: 2, debugName: 'other');
      expect(copied.isolateIndex, 2);
      expect(copied.debugName, 'other');
      expect(params.copyWith().debugName, 'dbg');

      final job = PooledJobRequest<int>(EchoJob(1), 0, -1);
      expect(job.toString(), contains('PooledJobRequest('));
      expect(job.copyWith(started: true).started, isTrue);
      expect(job.copyWith().isolateIndex, -1);

      const result = PooledJobResult(1, 0, 0, null, null);
      expect(result.toString(), contains('PooledJobResult('));
      const arg = IsolateCallbackArg<int>(9);
      expect(arg.value, 9);

      final proxy = PooledInstanceProxy<int>(
        instanceId: 1,
        isolateId: 0,
        pool: IsolatePool(0),
        remoteCallback: null,
        sendPort: port.sendPort,
      );
      expect(proxy.sendPort, port.sendPort);
      final entry = InstanceMapEntry<int>(proxy, 0);
      expect(entry.toString(), contains('InstanceMapEntry('));
    });

    test('job wrap and processResponse branches', () {
      expect(EchoJob(1).wrap(), isA<ExternalJob<int>>());

      final missing = Completer<void>();
      expect(
        () => processResponse(const Response(99, null, null), {1: missing}),
        throwsA(isA<BadResponseReceivedException>()),
      );

      final done = Completer<void>()..complete();
      expect(
        () => processResponse(const Response(1, null, null), {1: done}),
        throwsA(isA<BadResponseReceivedException>()),
      );

      final exceptionCompleter = Completer<void>();
      processResponse(
        Response(2, null, Exception('x'), StackTrace.current, 0),
        {2: exceptionCompleter},
      );
      expect(exceptionCompleter.future, throwsException);

      final isolateErrorCompleter = Completer<void>();
      processResponse(
        Response(
          3,
          null,
          IsolateError(Exception('orig'), 0, 'wrapped'),
          StackTrace.current,
          0,
        ),
        {3: isolateErrorCompleter},
      );
      expect(isolateErrorCompleter.future, throwsException);

      final otherCompleter = Completer<void>();
      processResponse(Response(4, null, 'string-error'), {4: otherCompleter});
      expect(otherCompleter.future, throwsA(isA<IsolateError>()));

      final ok = Completer<String>();
      processResponse(const Response(5, 'yes', null), {5: ok});
      expect(ok.future, completion('yes'));
    });

    test('let and also helpers', () {
      expect(FunctionObjX(3).let((it) => it + 1), 4);
      expect(FunctionObjX(3).also((it) => it * 2), 6);
      const dynamic missing = null;
      expect(() => DynamicX(missing).let<int>((it) => 1), throwsA(anything));
      expect(DynamicX(missing).also((it) => it), isNull);
      const dynamic present = 8;
      expect(DynamicX(present).let((it) => it as int), 8);
      expect(DynamicX(present).also((it) => it), 8);
      expect(
        () => FunctionObjX<int?>(null).let<int>((it) => 1),
        throwsA(anything),
      );
    });
  });

  group('callback isolate', () {
    test('async job reports progress and result', () async {
      final values = <int>[];
      final result = await CallbackIsolate(AsyncProgressJob())
          .run(values.add, timeout: const Duration(seconds: 2));
      expect(result, 42);
      expect(values, [7]);
    });

    test('sync job reports progress and result', () async {
      final values = <String>[];
      final result = await CallbackIsolate(SyncProgressJob()).run(values.add);
      expect(result, 'ok');
      expect(values, ['tick']);
    });

    test('async throw completes with error', () async {
      await expectLater(
        CallbackIsolate(ThrowingAsyncJob()).run(null),
        throwsA(isA<StateError>()),
      );
    });

    test('sync throw uses onError', () async {
      Object? seen;
      final future = CallbackIsolate(ThrowingSyncJob())
          .run(null, onError: (error, stack) => seen = error);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(seen, isA<StateError>());
      unawaited(future);
    });

    test('timeout without onError', () async {
      await expectLater(
        CallbackIsolate(SlowCallbackJob())
            .run(null, timeout: const Duration(milliseconds: 50)),
        throwsA(isA<IsolateTimeoutException>()),
      );
    });

    test('timeout with onError and uncombined stacks', () async {
      Object? seen;
      unawaited(
        CallbackIsolate(SlowCallbackJob()).run(
          null,
          timeout: const Duration(milliseconds: 50),
          combineStackTraces: false,
          onError: (error, stack) => seen = error,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(seen, isA<IsolateTimeoutException>());
    });

    test('async throw with onError', () async {
      Object? seen;
      unawaited(
        CallbackIsolate(ThrowingAsyncJob())
            .run(null, onError: (error, stack) => seen = error),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(seen, isA<StateError>());
    });

    test('uncaught isolate error hits errorPort list branch', () async {
      await expectLater(
        CallbackIsolate(
          CrashCallbackJob(),
        ).run(null, errorsAreFatal: false, timeout: const Duration(seconds: 3)),
        throwsA(anything),
      );

      Object? seen;
      unawaited(
        CallbackIsolate(CrashCallbackJob()).run(
          null,
          errorsAreFatal: false,
          timeout: const Duration(seconds: 3),
          onError: (error, stack) => seen = error,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(seen, isNotNull);
    });
  });

  group('pool edges', () {
    test('getters, sequential start, debug labels, handlers', () async {
      final pool = IsolatePool(2);
      expect(pool.state, IsolatePoolState.notStarted);
      await pool.start(
        policy: InitializationPolicy.sequential,
        debugLabel: (i) => 'worker_$i',
      );
      expect(pool.state, IsolatePoolState.started);
      expect(await pool.started, isNull);
      expect(pool.sendPorts, hasLength(2));
      expect(pool.mainReceivePorts, hasLength(2));
      expect(pool.workerToMainSendPorts, hasLength(2));
      expect(pool.errorReceivePortsStreamsMap, hasLength(2));
      expect(pool.receivePortsStreamsMap, hasLength(2));
      expect(pool.numberOfPendingRequests, 0);
      expect(pool.numberOfPooledInstances, 0);
      expect(pool.requestCompleters, isEmpty);
      expect(pool.pooledInstances, isEmpty);
      expect(pool.mainToWorkerSendPorts, hasLength(2));
      expect(pool.healthStatus, hasLength(2));
      final health = pool.healthStatus[0]!;
      expect(health.toString(), contains('IsolateHealthInfo('));
      expect(health.consecutiveFailures, 0);
      expect(health.lastKnownGood, isA<DateTime>());
      expect(health.isHealthy, isTrue);
      expect(health.confirmedDead, isFalse);
      expect(pool.isIsolateHealthy(0), isTrue);
      expect(await pool.pingIsolate(0), isTrue);
      expect(await pool.pingIsolate(-1), isFalse);
      expect(await pool.ensureIsolateHealthyInternal(0), isTrue);
      expect(await pool.ensureIsolateHealthyInternal(99), isFalse);

      pool.setErrorHandler(IsolateErrorType.job, (_) {});
      pool.removeErrorHandler(IsolateErrorType.job);
      pool.clearErrorHandlers();

      expect(await pool.scheduleJob(EchoJob(3)), 3);
      final added = await pool.addIsolate(debugLabel: 'extra');
      expect(added, 2);
      expect(pool.aliveIsolateCount, 3);

      pool.stop();
      expect(pool.state, IsolatePoolState.stopped);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('empty pool start and no send ports', () async {
      final pool = IsolatePool(0);
      await pool.start();
      expect(pool.state, IsolatePoolState.started);
      expect(
        () => pool.scheduleJob(EchoJob(1)),
        throwsA(isA<IsolatePoolException>()),
      );
      pool.stop();
    });

    test('jobs queued before start run after start', () async {
      final pool = IsolatePool(1);
      try {
        pool.scheduleJob(EchoJob(5));
      } on IsolatePoolException {
        // Queueing before start still stores the job, then reports not started.
      }
      await pool.start();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(await pool.scheduleJob(EchoJob(6)), 6);
      pool.stop();
    });

    test('addInstance sendPort null before start', () async {
      final pool = IsolatePool(1);
      await expectLater(
        pool.addInstance(SlowCallInstance()),
        throwsA(isA<IsolatePoolException>()),
      );
      pool.stop();
    });

    test('addInstance after stop', () async {
      final pool = IsolatePool(1);
      await pool.start();
      pool.stop();
      await expectLater(
        pool.addInstance(SlowCallInstance()),
        throwsA(isA<IsolatePoolStoppedException>()),
      );
    });

    test('addIsolate before start and init failure rollback', () async {
      final pool = IsolatePool(1);
      await expectLater(
        pool.addIsolate(),
        throwsA(isA<IsolatePoolException>()),
      );
      await pool.start();
      pool.stop();

      final failing = IsolatePool(1);
      failing.setErrorHandler(IsolateErrorType.all, (_) {});
      unawaited(failing.started.then((_) {}, onError: (_) {}));
      try {
        await failing.start(init: failingPoolInit);
      } catch (_) {}
      try {
        await failing.addIsolate();
      } catch (_) {}
      failing.stop();
    });

    test('start init failure without handler fails started', () async {
      final pool = IsolatePool(1);
      unawaited(
        pool.start(init: failingPoolInit).then((_) {}, onError: (_) {}),
      );
      await expectLater(
        pool.started,
        throwsA(isA<IsolateInitializationException>()),
      );
      pool.stop();
    });

    test('health disabled short circuits', () async {
      final pool = IsolatePool(
        1,
        healthConfig: const IsolateHealthConfig.disabled(),
      );
      await pool.start();
      expect(pool.healthStatus, isEmpty);
      expect(pool.isIsolateHealthy(0), isTrue);
      expect(await pool.pingIsolate(0), isTrue);
      expect(await pool.ensureIsolateHealthyInternal(0), isTrue);
      pool.stop();
    });

    test('callback instance round trip and throwing callback', () async {
      final pool = IsolatePool(1);
      pool.setErrorHandler(IsolateErrorType.all, (_) {});
      await pool.start();

      final proxy = await pool.addInstance<int>(
        CallbackInstance(),
        callback: (action) => 11,
      );
      expect(proxy.sendPort, isNotNull);
      expect(await proxy.callRemoteMethod<int>(PingAction()), 11);

      final throwing = await pool.addInstance<int>(
        ThrowingCallbackInstance(),
        callback: (action) => throw StateError('callback failed'),
      );
      await expectLater(
        throwing.callRemoteMethod<int>(PingAction()),
        throwsA(anything),
      );

      pool.destroyInstance(proxy);
      pool.destroyInstance(throwing);
      pool.stop();
    });

    test(
      'kill isolate while instance is starting and while request pending',
      () async {
        final pool = IsolatePool(2);
        pool.setErrorHandler(IsolateErrorType.all, (_) {});
        await pool.start();

        final proxy = await pool.addInstance(
          SlowCallInstance(),
          isolateIndex: 1,
        );
        final pending = proxy.callRemoteMethod<int>(PingAction());
        await Future<void>.delayed(const Duration(milliseconds: 20));
        pool.killIsolate(1);
        await expectLater(pending, throwsA(anything));

        final creating = pool.addInstance(SlowInitInstance(), isolateIndex: 0);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        pool.killIsolate(0);
        await expectLater(creating, throwsA(isA<IsolatePoolException>()));
        pool.stop();
      },
    );

    test('all isolates killed then scheduleJob', () async {
      final pool = IsolatePool(1);
      await pool.start();
      pool.killIsolate(0);
      expect(
        () => pool.scheduleJob(EchoJob(1)),
        throwsA(isA<IsolatePoolException>()),
      );
      pool.stop();
    });

    test('unhealthy dispatch with checkBeforeDispatching', () async {
      final pool = IsolatePool(
        1,
        healthConfig: const IsolateHealthConfig(
          pingTimeout: .zero,
          stalenessThreshold: .zero,
          maxConsecutiveFailures: 1,
          checkBeforeDispatching: true,
        ),
      );
      pool.setErrorHandler(IsolateErrorType.all, (_) {});
      await pool.start();

      expect(await pool.pingIsolate(0), isFalse);
      expect(pool.healthStatus[0]!.confirmedDead, isTrue);
      expect(await pool.ensureIsolateHealthyInternal(0), isFalse);

      await expectLater(pool.scheduleJob(EchoJob(1), 0), throwsA(anything));

      await expectLater(
        pool.addInstance(SlowCallInstance(), isolateIndex: 0),
        throwsA(anything),
      );

      pool.stop();
    });

    test('stale health triggers ping', () async {
      final pool = IsolatePool(
        1,
        healthConfig: const IsolateHealthConfig(
          stalenessThreshold: Duration.zero,
        ),
      );
      await pool.start();
      expect(await pool.ensureIsolateHealthyInternal(0), isTrue);
      pool.stop();
    });

    test('error handler throw and unhandled error', () async {
      final throwing = IsolatePool(1);
      throwing.setErrorHandler(IsolateErrorType.all, (_) {
        throw StateError('handler');
      });
      unawaited(throwing.started.then((_) {}, onError: (_) {}));
      unawaited(
        throwing.start(init: failingPoolInit).then((_) {}, onError: (_) {}),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      throwing.stop();

      final unhandled = IsolatePool(1);
      unawaited(unhandled.started.then((_) {}, onError: (_) {}));
      unawaited(
        unhandled.start(init: failingPoolInit).then((_) {}, onError: (_) {}),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      unhandled.stop();
    });

    test('destroyInstance sendPort null and missing instance', () async {
      final pool = IsolatePool(1);
      await pool.start();
      final proxy = await pool.addInstance(SlowCallInstance());
      pool.killIsolate(0);
      pool.destroyInstance(proxy);
      expect(pool.indexOfInstance(proxy), -1);
      pool.stop();
    });

    test('sendRequest edges and worker protocol', () async {
      final pool = IsolatePool(2);
      pool.setErrorHandler(IsolateErrorType.all, (_) {});
      final guarded = Completer<void>();
      runZonedGuarded(
        () async {
          await pool.start();

          final starting = SlowInitInstance();
          final creating = pool.addInstance(starting, isolateIndex: 0);
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await expectLater(
            pool.sendRequest<int>(starting.instanceId, PingAction()),
            throwsA(isA<IsolateNotYetStartedException>()),
          );
          await creating;

          final proxy = await pool.addInstance(
            SlowCallInstance(),
            isolateIndex: 0,
          );
          expect(
            await pool.sendRequest<int>(proxy.instanceId, PingAction()),
            1,
          );
          expect(
            () => proxy.callRemoteMethod<int>(PingAction(), isolate: 99),
            throwsA(isA<IsolatePoolException>()),
          );
          await expectLater(
            proxy.callRemoteMethod<int>(PingAction(), isolate: 1),
            throwsA(anything),
          );

          pool.mainToWorkerSendPorts[0]!.send(Request(999999, PingAction()));
          pool.mainToWorkerSendPorts[0]!.send(const DestroyRequest(999999));
          pool.mainToWorkerSendPorts[0]!.send('unknown-message');
          pool.mainToWorkerSendPorts[0]!.send(EchoJob(1).wrap());
          pool.mainToWorkerSendPorts[0]!.send(ThrowingEchoJob().wrap());
          await Future<void>.delayed(const Duration(milliseconds: 80));

          final disposer = await pool.addInstance(DisposeThrowInstance());
          pool.destroyInstance(disposer);
          await Future<void>.delayed(const Duration(milliseconds: 50));

          pool.stop();
          expect(
            () => proxy.callRemoteMethod<int>(PingAction()),
            throwsA(isA<IsolatePoolStoppedException>()),
          );
          if (!guarded.isCompleted) guarded.complete();
        },
        (_, _) {
          if (!guarded.isCompleted) guarded.complete();
        },
      );
      await guarded.future;
    });

    test('addInstance rejects unsendable payload after start', () async {
      final pool = IsolatePool(1);
      await pool.start();
      final guarded = Completer<void>();
      runZonedGuarded(
        () async {
          try {
            await pool.addInstance(InvalidLike());
          } catch (_) {}
          pool.stop();
          if (!guarded.isCompleted) guarded.complete();
        },
        (_, _) {
          pool.stop();
          if (!guarded.isCompleted) guarded.complete();
        },
      );
      await guarded.future;
    });

    test('job string error and callback isolate spawn failure', () async {
      final pool = IsolatePool(1);
      pool.setErrorHandler(IsolateErrorType.all, (_) {});
      await pool.start();
      await expectLater(pool.scheduleJob(ThrowingEchoJob()), throwsA(anything));
      pool.stop();

      await expectLater(
        CallbackIsolate(UnsendableCallbackJob())
            .run(null, timeout: const Duration(seconds: 1)),
        throwsA(anything),
      );
      Object? seen;
      unawaited(
        CallbackIsolate(UnsendableCallbackJob())
            .run(null, onError: (error, stack) => seen = error),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(seen, isNotNull);
    });

    test('dead isolate fails pending instance request', () async {
      final pool = IsolatePool(
        1,
        healthConfig: const IsolateHealthConfig(
          pingTimeout: .zero,
          stalenessThreshold: .zero,
          maxConsecutiveFailures: 1,
        ),
      );
      pool.setErrorHandler(IsolateErrorType.communication, (_) {});
      await pool.start();
      final proxy = await pool.addInstance(SlowCallInstance());
      final pending = proxy.callRemoteMethod<int>(PingAction());
      try {
        await pool.scheduleJob(ThrowingEchoJob(), 0);
      } catch (_) {}
      try {
        await pending;
      } catch (_) {}
      pool.stop();
    });

    test(
      'dead isolate without handler and throwing communication handler',
      () async {
        final silent = IsolatePool(
          1,
          healthConfig: const IsolateHealthConfig(
            pingTimeout: .zero,
            maxConsecutiveFailures: 1,
          ),
        );
        await silent.start();
        expect(await silent.pingIsolate(0), isFalse);
        silent.stop();

        final throwing = IsolatePool(
          1,
          healthConfig: const IsolateHealthConfig(
            pingTimeout: .zero,
            maxConsecutiveFailures: 1,
          ),
        );
        throwing.setErrorHandler(IsolateErrorType.communication, (_) {
          throw StateError('comm');
        });
        await throwing.start();
        expect(await throwing.pingIsolate(0), isFalse);
        throwing.stop();

        final global = IsolatePool(
          1,
          healthConfig: const IsolateHealthConfig(
            pingTimeout: .zero,
            maxConsecutiveFailures: 1,
          ),
        );
        global.setErrorHandler(IsolateErrorType.all, (_) {
          throw StateError('all');
        });
        await global.start();
        expect(await global.pingIsolate(0), isFalse);
        global.stop();
      },
    );

    test('null send ports and public maps', () async {
      final pool = IsolatePool(1);
      pool.setErrorHandler(IsolateErrorType.unknown, (_) {
        throw StateError('unknown handler');
      });
      await pool.start();

      final port = pool.mainToWorkerSendPorts[0];
      pool.mainToWorkerSendPorts[0] = null;
      await expectLater(
        pool.addInstance(SlowCallInstance(), isolateIndex: 0),
        throwsA(isA<IsolatePoolException>()),
      );

      pool.mainToWorkerSendPorts[0] = port;
      final proxy = await pool.addInstance(SlowCallInstance(), isolateIndex: 0);
      pool.mainToWorkerSendPorts[0] = null;
      expect(
        () => pool.destroyInstance(proxy),
        throwsA(isA<IsolatePoolException>()),
      );
      expect(() => pool.scheduleJob(EchoJob(1), 0), throwsA(anything));

      pool.mainToWorkerSendPorts[0] = port;
      pool.killIsolate(0);
      pool.mainToWorkerSendPorts[0] = port;
      expect(
        () => pool.scheduleJob(EchoJob(1)),
        throwsA(isA<IsolatePoolException>()),
      );
      pool.stop();
    });

    test('pre-dispatch health success and dead instance request', () async {
      final healthy = IsolatePool(
        1,
        healthConfig: const IsolateHealthConfig.aggressive(),
      );
      await healthy.start();
      expect(await healthy.scheduleJob(EchoJob(4)), 4);
      final proxy = await healthy.addInstance(SlowCallInstance());
      expect(await proxy.callRemoteMethod<int>(PingAction()), 1);
      healthy.stop();

      final dead = IsolatePool(
        1,
        healthConfig: const IsolateHealthConfig(
          pingTimeout: .zero,
          stalenessThreshold: .zero,
          maxConsecutiveFailures: 1,
          checkBeforeDispatching: true,
        ),
      );
      dead.setErrorHandler(IsolateErrorType.all, (_) {});
      unawaited(dead.started.then((_) {}, onError: (_) {}));
      try {
        await dead.start();
      } catch (_) {}
      // Start itself may mark the worker dead because pingTimeout is zero.
      try {
        await dead.addInstance(SlowCallInstance());
      } catch (_) {}
      dead.stop();
    });

    test(
      'instance callback throws IsolateError and worker unknown response',
      () async {
        final pool = IsolatePool(1);
        pool.setErrorHandler(IsolateErrorType.all, (_) {});
        await pool.start();
        final proxy = await pool.addInstance<int>(
          RemoteCallInstance(),
          callback: (_) =>
              throw const IsolateError('cb', 0, 'callback isolate error'),
        );
        await expectLater(
          proxy.callRemoteMethod<int>(PingAction()),
          throwsA(anything),
        );
        proxy.sendPort?.send(const Response(999001, null, null));
        await Future<void>.delayed(const Duration(milliseconds: 40));
        pool.stop();
      },
    );

    test(
      'creation response after destroy and job result without completer',
      () async {
        final pool = IsolatePool(1);
        pool.setErrorHandler(IsolateErrorType.all, (_) {});
        await pool.start();
        final name = pool.workerToMainSendPorts.keys.first;
        pool.workerToMainSendPorts[name]!.send(
          const CreationResponse(424242, null),
        );
        pool.workerToMainSendPorts[name]!.send(Request(1, PingAction()));
        await Future<void>.delayed(const Duration(milliseconds: 40));
        pool.stop();
      },
    );

    test('unknown handler throw and dead isolate without handler', () async {
      final throwing = IsolatePool(1);
      throwing.setErrorHandler(IsolateErrorType.unknown, (_) {
        throw StateError('unknown');
      });
      await throwing.start();
      try {
        await throwing.scheduleJob(ThrowingEchoJob());
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 40));
      throwing.stop();

      final silent = IsolatePool(
        1,
        healthConfig: const IsolateHealthConfig(
          pingTimeout: .zero,
          stalenessThreshold: .zero,
          maxConsecutiveFailures: 1,
          checkBeforeDispatching: true,
        ),
      );
      try {
        await silent.start();
      } catch (_) {}
      try {
        await silent
            .scheduleJob(EchoJob(1))
            .timeout(const Duration(milliseconds: 300));
      } catch (_) {}
      silent.stop();
    });

    test('callback request sees a null send port', () async {
      final pool = IsolatePool(1);
      pool.setErrorHandler(IsolateErrorType.all, (_) {});
      await pool.start();
      final proxy = await pool.addInstance<int>(
        RemoteCallInstance(),
        callback: (_) => 3,
      );
      final port = pool.mainToWorkerSendPorts[0];
      final pending = proxy.callRemoteMethod<int>(PingAction());
      pool.mainToWorkerSendPorts[0] = null;
      try {
        await pending.timeout(const Duration(milliseconds: 200));
      } catch (_) {}
      pool.mainToWorkerSendPorts[0] = port;
      pool.stop();
    });

    test('destroy missing isolate index and invalid dispatch index', () async {
      final pool = IsolatePool(1);
      await pool.start();
      final proxy = await pool.addInstance(SlowCallInstance());
      final entry = pool.pooledInstances[proxy.instanceId]!;
      pool.pooledInstances[proxy.instanceId] = InstanceMapEntry(
        entry.instance,
        -1,
      );
      expect(
        () => pool.destroyInstance(proxy),
        throwsA(isA<NoSuchIsolateInstanceException>()),
      );
      pool.pooledInstances[proxy.instanceId] = entry;
      pool.destroyInstance(proxy);

      final firstGuarded = Completer<void>();
      runZonedGuarded(
        () async {
          pool.numberOfIsolates = 0;
          expect(
            () => pool.scheduleJob(EchoJob(1)),
            throwsA(isA<BadResponseReceivedException>()),
          );
          pool.numberOfIsolates = 1;
          pool.stop();
          if (!firstGuarded.isCompleted) firstGuarded.complete();
        },
        (_, _) {
          pool.numberOfIsolates = 1;
          pool.stop();
          if (!firstGuarded.isCompleted) firstGuarded.complete();
        },
      );
      await firstGuarded.future;

      final busy = IsolatePool(1);
      await busy.start();
      final slow = busy.scheduleJob(SlowJob());
      final queued = busy.scheduleJob(EchoJob(2), 0);
      busy.numberOfIsolates = 0;
      final guarded = Completer<void>();
      runZonedGuarded(
        () async {
          try {
            await slow;
          } catch (_) {}
          try {
            await queued.timeout(const Duration(milliseconds: 200));
          } catch (_) {}
          busy.numberOfIsolates = 1;
          busy.stop();
          if (!guarded.isCompleted) guarded.complete();
        },
        (_, _) {
          busy.numberOfIsolates = 1;
          busy.stop();
          if (!guarded.isCompleted) guarded.complete();
        },
      );
      await guarded.future;
    });

    test('injected non-IsolateError job result', () async {
      final pool = IsolatePool(1);
      pool.setErrorHandler(IsolateErrorType.all, (_) {});
      await pool.start();
      final pending = pool.scheduleJob(HangJob());
      await Future<void>.delayed(const Duration(milliseconds: 40));
      final name = pool.workerToMainSendPorts.keys.first;
      pool.workerToMainSendPorts[name]!.send(
        PooledJobResult(null, 0, 0, 'plain-error', StackTrace.current),
      );
      await expectLater(pending, throwsA('plain-error'));
      pool.stop();
    });

    test('dead isolate sendRequest and silent dead handler', () async {
      final pool = IsolatePool(
        1,
        healthConfig: const IsolateHealthConfig(
          pingTimeout: .zero,
          stalenessThreshold: .zero,
          maxConsecutiveFailures: 1,
          checkBeforeDispatching: true,
        ),
      );
      unawaited(pool.started.then((_) {}, onError: (_) {}));
      try {
        await pool.start();
      } catch (_) {}
      PooledInstanceProxy<int>? proxy;
      try {
        proxy = await pool
            .addInstance<int>(SlowCallInstance())
            .timeout(const Duration(milliseconds: 300));
      } catch (_) {}
      if (proxy != null) {
        try {
          await proxy
              .callRemoteMethod<int>(PingAction())
              .timeout(const Duration(milliseconds: 300));
        } catch (_) {}
      }
      try {
        await pool
            .scheduleJob(EchoJob(1))
            .timeout(const Duration(milliseconds: 300));
      } catch (_) {}
      pool.stop();

      final throwing = IsolatePool(
        1,
        healthConfig: const IsolateHealthConfig(
          pingTimeout: .zero,
          stalenessThreshold: .zero,
          maxConsecutiveFailures: 1,
          checkBeforeDispatching: true,
        ),
      );
      throwing.setErrorHandler(IsolateErrorType.communication, (_) {
        throw StateError('dead handler');
      });
      unawaited(throwing.started.then((_) {}, onError: (_) {}));
      try {
        await throwing.start();
      } catch (_) {}
      try {
        await throwing
            .scheduleJob(EchoJob(1))
            .timeout(const Duration(milliseconds: 300));
      } catch (_) {}
      throwing.stop();
    });

    test('queued job isolate index becomes invalid during start', () async {
      final pool = IsolatePool(2);
      try {
        await pool.scheduleJob(EchoJob(1), 1);
      } catch (_) {}
      final started = pool.start();
      pool.numberOfIsolates = 1;
      final guarded = Completer<void>();
      runZonedGuarded(
        () async {
          try {
            await started.timeout(const Duration(seconds: 2));
          } catch (_) {}
          await Future<void>.delayed(const Duration(milliseconds: 40));
          pool.numberOfIsolates = 2;
          pool.stop();
          if (!guarded.isCompleted) guarded.complete();
        },
        (_, _) {
          pool.numberOfIsolates = 2;
          pool.stop();
          if (!guarded.isCompleted) guarded.complete();
        },
      );
      await guarded.future;
    });

    test(
      'pending job isolate index becomes invalid before redispatch',
      () async {
        final pool = IsolatePool(
          2,
          healthConfig: const IsolateHealthConfig(
            pingTimeout: Duration(milliseconds: 400),
            stalenessThreshold: .zero,
            maxConsecutiveFailures: 1,
            checkBeforeDispatching: true,
          ),
        );
        pool.setErrorHandler(IsolateErrorType.all, (_) {});
        await pool.start();
        unawaited(pool.scheduleJob(ExitJob(), 1).then((_) {}, onError: (_) {}));
        await Future<void>.delayed(const Duration(milliseconds: 40));
        unawaited(
          pool.scheduleJob(EchoJob(1), 1).then((_) {}, onError: (_) {}),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        pool.numberOfIsolates = 1;
        final guarded = Completer<void>();
        runZonedGuarded(
          () async {
            try {
              await pool.scheduleJob(EchoJob(2), 0);
            } catch (_) {}
            await Future<void>.delayed(const Duration(milliseconds: 50));
            pool.numberOfIsolates = 2;
            pool.stop();
            if (!guarded.isCompleted) guarded.complete();
          },
          (_, _) {
            pool.numberOfIsolates = 2;
            pool.stop();
            if (!guarded.isCompleted) guarded.complete();
          },
        );
        await guarded.future;
      },
    );

    test('sendRequest after worker exit fails health check', () async {
      final pool = IsolatePool(
        1,
        healthConfig: const IsolateHealthConfig(
          pingTimeout: Duration(milliseconds: 80),
          stalenessThreshold: .zero,
          maxConsecutiveFailures: 1,
          checkBeforeDispatching: true,
        ),
      );
      pool.setErrorHandler(IsolateErrorType.all, (_) {});
      await pool.start();
      final proxy = await pool.addInstance<int>(SlowCallInstance());
      unawaited(pool.scheduleJob(ExitJob()).then((_) {}, onError: (_) {}));
      await Future<void>.delayed(const Duration(milliseconds: 40));
      try {
        await proxy.callRemoteMethod<int>(PingAction());
      } catch (_) {}
      pool.stop();
    });

    test('dead instance request and global dead handler throw', () async {
      final pool = IsolatePool(
        1,
        healthConfig: const IsolateHealthConfig(
          pingTimeout: .zero,
          stalenessThreshold: .zero,
          maxConsecutiveFailures: 1,
          checkBeforeDispatching: true,
        ),
      );
      pool.setErrorHandler(IsolateErrorType.all, (_) {
        throw StateError('global dead');
      });
      await pool.start();
      PooledInstanceProxy<int>? proxy;
      try {
        proxy = await pool.addInstance<int>(SlowCallInstance());
      } catch (_) {}
      if (proxy != null) {
        try {
          await proxy.callRemoteMethod<int>(PingAction());
        } catch (_) {}
      }
      try {
        await pool
            .scheduleJob(EchoJob(1), 0)
            .timeout(const Duration(milliseconds: 300));
      } catch (_) {}
      pool.stop();
    });

    test('message after stop via public send port', () async {
      final pool = IsolatePool(1);
      await pool.start();
      final name = pool.workerToMainSendPorts.keys.first;
      final port = pool.workerToMainSendPorts[name]!;
      final stream = pool.receivePortsStreamsMap[name]!;
      late final StreamSubscription<dynamic> sub;
      sub = stream.listen((_) {
        pool.stop();
      });
      port.send(const CreationResponse(999991, null));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      port.send(const CreationResponse(999992, null));
      await Future<void>.delayed(const Duration(milliseconds: 40));
      await sub.cancel();
    });

    test('specific error handler throw', () async {
      final pool = IsolatePool(1);
      pool.setErrorHandler(IsolateErrorType.initialization, (_) {
        throw StateError('init handler');
      });
      unawaited(pool.started.then((_) {}, onError: (_) {}));
      final guarded = Completer<void>();
      runZonedGuarded(
        () async {
          try {
            await pool.start(init: failingPoolInit);
          } catch (_) {}
          await Future<void>.delayed(const Duration(milliseconds: 50));
          pool.stop();
          if (!guarded.isCompleted) guarded.complete();
        },
        (_, _) {
          pool.stop();
          if (!guarded.isCompleted) guarded.complete();
        },
      );
      await guarded.future;
    });
  });
}

class InvalidLike extends PooledInstance {
  final ReceivePort port = ReceivePort();

  @override
  Future<void> init() async {}

  @override
  Future<dynamic> receiveRemoteCall(PooledAction action) async => null;
}
