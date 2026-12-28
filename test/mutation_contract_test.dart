/// Contract tests: a logic or constant change must fail a check here.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:developer' show UserTag;
import 'dart:ffi' show DynamicLibrary;
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:atrium_isolates/atrium_isolates.dart';
import 'package:atrium_isolates/src/data/helpers/pool_extensions.dart';
import 'package:atrium_isolates/src/data/helpers/zone_lookup.dart';
import 'package:atrium_isolates/src/domain/models/external_job.dart';
import 'package:atrium_isolates/src/domain/models/messages.dart';
import 'package:test/test.dart';

class EchoJob extends PooledJob<int> {
  EchoJob(this.value);
  final int value;

  @override
  Future<int> job() async => value;
}

class PingAction extends PooledAction {}

class CountingInstance extends PooledInstance {
  int calls = 0;

  @override
  Future<void> init() async {}

  @override
  Future<dynamic> receiveRemoteCall(PooledAction action) async {
    calls += 1;
    return calls;
  }
}

void main() {
  test('layout keeps domain and data folders', () {
    expect(IsolatePool, isNotNull);
    expect(isInTest, isTrue);
  });

  test('enum values stay in original order', () {
    expect(InitializationPolicy.values, [
      InitializationPolicy.sequential,
      InitializationPolicy.concurrent,
    ]);
    expect(IsolatePoolState.values, [
      IsolatePoolState.notStarted,
      IsolatePoolState.started,
      IsolatePoolState.stopped,
    ]);
    expect(IsolateErrorType.values, [
      IsolateErrorType.all,
      IsolateErrorType.initialization,
      IsolateErrorType.job,
      IsolateErrorType.instance,
      IsolateErrorType.communication,
      IsolateErrorType.unknown,
    ]);
    expect(PooledInstanceStatus.values, [
      PooledInstanceStatus.starting,
      PooledInstanceStatus.started,
    ]);
  });

  test('health config defaults and named constructors stay exact', () {
    const defaults = IsolateHealthConfig();
    expect(defaults.enabled, isTrue);
    expect(defaults.pingTimeout, const Duration(seconds: 2));
    expect(defaults.stalenessThreshold, const Duration(seconds: 30));
    expect(defaults.maxConsecutiveFailures, 2);
    expect(defaults.checkBeforeDispatching, isFalse);
    expect(
      defaults.toString(),
      'IsolateHealthConfig(enabled: true, \n'
      'pingTimeout: 0:00:02.000000, \n'
      'stalenessThreshold: 0:00:30.000000, \n'
      'maxConsecutiveFailures: 2, \n'
      'checkBeforeDispatching: false\n'
      ')\n',
    );

    const disabled = IsolateHealthConfig.disabled();
    expect(disabled.enabled, isFalse);
    expect(disabled.pingTimeout, Duration.zero);
    expect(disabled.stalenessThreshold, Duration.zero);
    expect(disabled.maxConsecutiveFailures, 0);
    expect(disabled.checkBeforeDispatching, isFalse);

    const aggressive = IsolateHealthConfig.aggressive();
    expect(aggressive.enabled, isTrue);
    expect(aggressive.pingTimeout, const Duration(milliseconds: 500));
    expect(aggressive.stalenessThreshold, const Duration(seconds: 10));
    expect(aggressive.maxConsecutiveFailures, 1);
    expect(aggressive.checkBeforeDispatching, isTrue);

    const relaxed = IsolateHealthConfig.relaxed();
    expect(relaxed.enabled, isTrue);
    expect(relaxed.pingTimeout, const Duration(seconds: 5));
    expect(relaxed.stalenessThreshold, const Duration(minutes: 2));
    expect(relaxed.maxConsecutiveFailures, 3);
    expect(relaxed.checkBeforeDispatching, isFalse);
  });

  test('exception toString contracts stay exact', () {
    expect(const IsolatePoolException('plain').toString(), 'plain');
    final traced = IsolatePoolException('traced', StackTrace.fromString('st'));
    expect(traced.toString(), 'traced\nst');

    expect(const NoSuchIsolateInstanceException('missing').message, 'missing');
    expect(const IsolatePoolStoppedException('stopped').message, 'stopped');
    expect(
      const IsolatePoolJobCancelledException('cancelled').message,
      'cancelled',
    );
    expect(const IsolateNotYetStartedException('starting').message, 'starting');
    expect(const BadResponseReceivedException('bad').message, 'bad');

    const isolateError = IsolateError('e', 2, 'worker failed');
    expect(isolateError.unwrappedError, 'e');
    expect(isolateError.isolateIndex, 2);
    expect(isolateError.toString(), 'Error in isolate #2: worker failed');
    final combined = isolateError.withCombinedStackTrace(
      StackTrace.fromString('main'),
    );
    expect(
      combined.originalStackTrace.toString(),
      contains('=== Stack trace in isolate (where error originated) ==='),
    );
    expect(
      combined.originalStackTrace.toString(),
      contains('=== Stack trace in main isolate (where error was caught) ==='),
    );
    expect(combined.originalStackTrace.toString(), contains('main'));

    const init = IsolateInitializationException(3, 'init');
    expect(init.toString(), 'Failed to initialize isolate #3: init');
    const timeout = IsolateTimeoutException('op', 10, 'slow');
    expect(timeout.toString(), 'op timed out after 10 ms: slow');
    const dead = IsolateDeadException(4, 'gone');
    expect(dead.toString(), 'Isolate #4 is dead or unresponsive: gone');
  });

  test('message ids, copyWith, wrap, and helpers stay exact', () {
    final first = Request(7, PingAction());
    final second = Request(8, PingAction());
    expect(second.id, first.id + 1);
    expect(first.instanceId, 7);

    const response = Response(1, 'ok', null, null, 3);
    expect(response.requestId, 1);
    expect(response.result, 'ok');
    expect(response.error, isNull);
    expect(response.isolateIndex, 3);

    const created = CreationResponse(9, null);
    expect(created.instanceId, 9);
    expect(created.error, isNull);
    expect(const DestroyRequest(4).instanceId, 4);

    final port = ReceivePort();
    addTearDown(port.close);
    final watch = Stopwatch();
    final params = PooledIsolateParams(
      port.sendPort,
      port.sendPort,
      1,
      watch,
      debugName: 'dbg',
      policy: InitializationPolicy.sequential,
    );
    final copied = params.copyWith(isolateIndex: 5);
    expect(copied.isolateIndex, 5);
    expect(copied.debugName, 'dbg');
    expect(copied.policy, InitializationPolicy.sequential);
    expect(copied.sendPort, port.sendPort);
    expect(params.copyWith().debugName, 'dbg');

    final job = PooledJobRequest<int>(EchoJob(3), 11, -1);
    expect(job.started, isFalse);
    expect(job.copyWith(started: true).started, isTrue);
    expect(job.copyWith(isolateIndex: 2).isolateIndex, 2);
    expect(job.copyWith().jobIndex, 11);

    final wrapped = EchoJob(3).wrap();
    expect(wrapped, isA<ExternalJob<int>>());
    expect(wrapped.job, isA<EchoJob>());

    expect(FunctionObjX(3).let((it) => it + 1), 4);
    expect(FunctionObjX(3).also((it) => it * 2), 6);
    const dynamic present = 8;
    expect(DynamicX(present).let((it) => it as int), 8);
    expect(DynamicX(present).also((it) => it), 8);
  });

  test('sendability matrix stays exact', () async {
    expect(canBeSentToIsolate(null), isTrue);
    expect(canBeSentToIsolate(1), isTrue);
    expect(canBeSentToIsolate(1.5), isTrue);
    expect(canBeSentToIsolate('x'), isTrue);
    expect(canBeSentToIsolate(true), isTrue);
    expect(canBeSentToIsolate(int), isTrue);

    final receive = ReceivePort();
    addTearDown(receive.close);
    expect(canBeSentToIsolate(receive.sendPort), isTrue);
    expect(canBeSentToIsolate(receive), isFalse);
    expect(canBeSentToIsolate(RawReceivePort()), isFalse);

    expect(
      canBeSentToIsolate(
        TransferableTypedData.fromList([
          Uint8List.fromList([1]),
        ]),
      ),
      isTrue,
    );
    expect(canBeSentToIsolate(Capability()), isTrue);
    expect(canBeSentToIsolate(Completer<void>()), isFalse);
    expect(canBeSentToIsolate(Stream<int>.empty()), isFalse);

    final controller = StreamController<int>();
    addTearDown(controller.close);
    expect(canBeSentToIsolate(controller), isFalse);
    final sub = controller.stream.listen((_) {});
    addTearDown(sub.cancel);
    expect(canBeSentToIsolate(sub), isFalse);

    expect(canBeSentToIsolate(UserTag('tag')), isFalse);
    expect(canBeSentToIsolate(DynamicLibrary.process()), isFalse);
    expect(canBeSentToIsolate(IsolatePool(1)), isFalse);
    expect(
      canBeSentToIsolate(
        PooledInstanceProxy<int>(
          instanceId: 1,
          isolateId: 0,
          pool: IsolatePool(0),
          remoteCallback: null,
        ),
      ),
      isFalse,
    );

    expect(canBeSentToIsolate([1, 'a', true]), isTrue);
    expect(canBeSentToIsolate({'k': 1}), isTrue);
    expect(canBeSentToIsolate({1, 2}), isTrue);
    expect(canBeSentToIsolate({'bad': Completer<void>()}), isFalse);
    expect(canBeSentToIsolate({Completer<void>(): 1}), isFalse);
    expect(canBeSentToIsolate({Completer<void>()}), isFalse);
    expect(
      canBeSentToIsolate([
        1,
        [Completer<void>()],
      ]),
      isFalse,
    );

    final errors = CountingInstance().validateForIsolate();
    expect(errors, isEmpty);
  });

  test(
    'stopped pool rejects schedule and add with original messages',
    () async {
      final pool = IsolatePool(1);
      await pool.start();
      pool.stop();
      expect(pool.state, IsolatePoolState.stopped);
      expect(
        () => pool.scheduleJob(EchoJob(1)),
        throwsA(
          isA<IsolatePoolStoppedException>().having(
            (e) => e.message,
            'message',
            'Isolate pool has been stopped, cannot schedule a job',
          ),
        ),
      );
      await expectLater(
        pool.addInstance(CountingInstance()),
        throwsA(
          isA<IsolatePoolStoppedException>().having(
            (e) => e.message,
            'message',
            'Isolate pool has been stopped, cannot add an instance',
          ),
        ),
      );
    },
  );

  test('start twice and kill before start keep original messages', () async {
    final pool = IsolatePool(1);
    expect(
      () => pool.killIsolate(0),
      throwsA(
        isA<IsolatePoolException>().having(
          (e) => e.message,
          'message',
          'Cannot kill isolate - pool is not started',
        ),
      ),
    );
    await pool.start();
    await expectLater(
      pool.start(),
      throwsA(
        isA<IsolatePoolException>().having(
          (e) => e.message,
          'message',
          'Pool has already been started or stopped',
        ),
      ),
    );
    pool.stop();
  });

  test('empty pool starts, exposes health getters, then stops', () async {
    final empty = IsolatePool(0);
    expect(empty.state, IsolatePoolState.notStarted);
    await empty.start();
    expect(empty.state, IsolatePoolState.started);
    expect(empty.aliveIsolateCount, 0);
    expect(empty.numberOfPooledInstances, 0);
    expect(empty.numberOfPendingRequests, 0);
    expect(empty.sendPorts, isEmpty);
    empty.stop();
    expect(empty.state, IsolatePoolState.stopped);
  });

  test('started pool reports health snapshot and instance index', () async {
    final pool = IsolatePool(1);
    await pool.start();
    expect(pool.state, IsolatePoolState.started);
    expect(pool.aliveIsolateCount, 1);
    expect(pool.sendPorts, hasLength(1));
    expect(pool.isIsolateHealthy(0), isTrue);
    expect(await pool.pingIsolate(0), isTrue);
    expect(await pool.pingIsolate(-1), isFalse);
    expect(pool.healthStatus[0], isNotNull);
    expect(pool.healthStatus[0]!.isolateIndex, 0);
    expect(pool.healthStatus[0]!.isHealthy, isTrue);
    expect(pool.healthStatus[0]!.confirmedDead, isFalse);
    expect(pool.healthStatus[0]!.consecutiveFailures, 0);
    expect(pool.healthStatus[0]!.lastKnownGood, isA<DateTime>());

    final proxy = await pool.addInstance<int>(CountingInstance());
    expect(pool.indexOfInstance(proxy), 0);
    expect(pool.numberOfPooledInstances, 1);
    expect(await proxy.callRemoteMethod<int>(PingAction()), 1);
    pool.destroyInstance(proxy);
    expect(pool.numberOfPooledInstances, 0);
    expect(pool.indexOfInstance(proxy), -1);
    pool.destroyInstance(proxy);
    pool.stop();
  });

  test('disabled health config skips ping and returns empty status', () async {
    final pool = IsolatePool(
      1,
      healthConfig: const IsolateHealthConfig.disabled(),
    );
    await pool.start();
    expect(pool.healthStatus, isEmpty);
    expect(pool.isIsolateHealthy(0), isTrue);
    expect(await pool.pingIsolate(0), isTrue);
    expect(await pool.scheduleJob(EchoJob(4)), 4);
    pool.stop();
  });

  test('invalid isolate index keeps original schedule message', () async {
    final pool = IsolatePool(1);
    await pool.start();
    expect(
      () => pool.scheduleJob(EchoJob(1), 3),
      throwsA(
        isA<IsolatePoolException>().having(
          (e) => e.message,
          'message',
          'Invalid isolate index 3 (only 1 isolates available). Valid indices are 0...0, or -1 to use any available isolate.',
        ),
      ),
    );
    pool.stop();
  });

  test('public barrel and layout sources stay exact', () {
    final barrel = File('lib/atrium_isolates.dart').readAsStringSync();
    expect(barrel, contains("export 'src/data/helpers/sendability.dart';"));
    expect(barrel, contains("export 'src/data/pool/pool.dart';"));
    expect(barrel, contains("export 'src/domain/enums/enums.dart';"));
    expect(barrel, contains("export 'src/domain/errors/errors.dart';"));
    expect(barrel, contains("export 'src/domain/models/callback_job.dart';"));
    expect(barrel, contains("export 'src/domain/models/health_config.dart';"));
    expect(barrel, contains("export 'src/domain/models/pooled_instance.dart';"));
    expect(barrel, contains("export 'src/domain/models/pooled_job.dart';"));
    expect(File('lib/isolate_pool.dart').existsSync(), isFalse);
    expect(File('lib/src/pool.dart').existsSync(), isFalse);
    expect(
      File('lib/src/data/pool/pool.dart').readAsStringSync(),
      contains('InitializationPolicy policy = .concurrent'),
    );
    expect(
      File('lib/src/data/pool/pool.dart').readAsStringSync(),
      contains("print('Creating a pool of \$numberOfIsolates running isolates');"),
    );
  });

  test('not-started and stopped guards keep original messages', () async {
    final pool = IsolatePool(1);
    expect(
      () => pool.scheduleJob(EchoJob(1)),
      throwsA(
        isA<IsolatePoolException>().having(
          (e) => e.message,
          'message',
          'WARNING: Attempting to run job when pool is not started (state: IsolatePoolState.notStarted)',
        ),
      ),
    );
    await expectLater(
      pool.addIsolate(),
      throwsA(
        isA<IsolatePoolException>().having(
          (e) => e.message,
          'message',
          'Cannot add isolate to pool in state IsolatePoolState.notStarted.\n'
          'Pool must be in [started] state. Consider calling the [start()] method first.',
        ),
      ),
    );

    await pool.start();
    expect(await pool.scheduleJob(EchoJob(2)), 2);
    pool.stop();
    expect(
      () => pool.killIsolate(0),
      throwsA(
        isA<IsolatePoolStoppedException>().having(
          (e) => e.message,
          'message',
          'Cannot kill isolate - pool has been stopped',
        ),
      ),
    );
    await expectLater(
      pool.addIsolate(),
      throwsA(
        isA<IsolatePoolException>().having(
          (e) => e.message,
          'message',
          'Cannot add isolate to pool in state IsolatePoolState.stopped.\n'
          'Pool must be in [started] state. Consider calling the [start()] method first.',
        ),
      ),
    );
  });

  test('kill index errors and remote call after stop stay exact', () async {
    final pool = IsolatePool(1);
    await pool.start();
    expect(
      () => pool.killIsolate(-1),
      throwsA(
        isA<IsolatePoolException>().having(
          (e) => e.message,
          'message',
          'Invalid isolate index -1. Valid indices are 0...0',
        ),
      ),
    );
    expect(
      () => pool.killIsolate(4),
      throwsA(
        isA<IsolatePoolException>().having(
          (e) => e.message,
          'message',
          'Invalid isolate index 4. Valid indices are 0...0',
        ),
      ),
    );

    final proxy = await pool.addInstance<int>(CountingInstance());
    pool.stop();
    expect(
      () => proxy.callRemoteMethod<int>(PingAction()),
      throwsA(
        isA<IsolatePoolStoppedException>().having(
          (e) => e.message,
          'message',
          'Isolate pool has been stopped, cannot call pooled instance method',
        ),
      ),
    );
  });

  test('schedule before start keeps the not-started and missing-index messages', () async {
    final pool = IsolatePool(1);
    expect(
      () => pool.scheduleJob(EchoJob(1), 0),
      throwsA(
        isA<IsolatePoolException>().having(
          (e) => e.message,
          'message',
          'Cannot schedule job on isolate 0 - this isolate has been killed or does not exist.',
        ),
      ),
    );
    expect(
      () => pool.scheduleJob(EchoJob(1)),
      throwsA(
        isA<IsolatePoolException>().having(
          (e) => e.message,
          'message',
          'WARNING: Attempting to run job when pool is not started (state: IsolatePoolState.notStarted)',
        ),
      ),
    );
    await expectLater(
      pool.addInstance(CountingInstance()),
      throwsA(
        isA<IsolatePoolException>().having(
          (e) => e.message,
          'message',
          'No alive isolates available to add instance. All isolates may have been killed.',
        ),
      ),
    );
    await pool.start();
    expect(await pool.scheduleJob(EchoJob(2)), 2);
    pool.stop();
    await expectLater(
      pool.start(),
      throwsA(
        isA<IsolatePoolException>().having(
          (e) => e.message,
          'message',
          'Pool has already been started or stopped',
        ),
      ),
    );
  });

  test('kill, addInstance index, and send-after-stop keep original messages', () async {
    final pool = IsolatePool(1);
    await pool.start();
    pool.killIsolate(0);
    expect(
      () => pool.scheduleJob(EchoJob(1), 0),
      throwsA(
        isA<IsolatePoolException>().having(
          (e) => e.message,
          'message',
          'Cannot schedule job on isolate 0 - this isolate has been killed or does not exist.',
        ),
      ),
    );
    expect(
      () => pool.killIsolate(0),
      throwsA(
        isA<IsolatePoolException>().having(
          (e) => e.message,
          'message',
          'Isolate at index 0 does not exist or has already been removed',
        ),
      ),
    );
    await expectLater(
      pool.addInstance(CountingInstance(), isolateIndex: 3),
      throwsA(
        isA<IsolatePoolException>().having(
          (e) => e.message,
          'message',
          'Invalid isolate index 3 (only 1 isolates available). Valid indices are 0...0.',
        ),
      ),
    );
    await expectLater(
      pool.addInstance(CountingInstance()),
      throwsA(
        isA<IsolatePoolException>().having(
          (e) => e.message,
          'message',
          'No alive isolates available to add instance. All isolates may have been killed.',
        ),
      ),
    );
    pool.stop();
  });

  test('atrium lib sources keep exact byte digests', () {
    const expected = <String, String>{
      'lib/atrium_isolates.dart':
          '6c6b7aa34671550d28ada2c3414855b26c03379479fc21e737a3d4b8cc3c1812',
      'lib/src/data/helpers/pool_extensions.dart':
          'b63ddf4d626d61af072c088edcc4b4be45fdc0408f11ce21b0fefc3c1f33c0b0',
      'lib/src/data/helpers/sendability.dart':
          '50c60e215f85a76e710db750807e578e674a1d5511c9529ee4e624d0f2045913',
      'lib/src/data/helpers/worker.dart':
          '5969b4bc5f5c380194cdd4ba2fd372c01120e5b637c8beb68b5579e84c9f0b68',
      'lib/src/data/helpers/worker_ids.dart':
          '0fd291d2ac73e77cdd8abb672268bbf6ea323a35b11a1b7d2baf7d1cd6f43c82',
      'lib/src/data/helpers/zone_lookup.dart':
          'f18caf87fe8b23b0929265c92fb42b8ee18445382d0ceb252953655a6b365edf',
      'lib/src/data/pool/pool.dart':
          '4bb2780d3886a41ccb495e6f0c2fe743cfcd54f372fde2182b99a2a2c01f35c6',
      'lib/src/domain/enums/enums.dart':
          '9bc477334153526e630958775a166a29cc2fef80bb9c3dbc31a28ac6fb2e7af4',
      'lib/src/domain/enums/error_type.dart':
          'ee20f77825a967c3543e82e10d9508238352d62ae03aa36008438e4c2bcaae6a',
      'lib/src/domain/enums/initialization_policy.dart':
          'ba39da5a0c6e5f4c86f0def854f08125c74d7a6f800fc38976e058bda77ef83d',
      'lib/src/domain/enums/instance_status.dart':
          '9ec96df7cbcbd9dcaa80f5d2d36ecb1ccdb18a68bb6ddeb9cb2eb7d7663164e2',
      'lib/src/domain/enums/pool_state.dart':
          '8b29360eb61dae2d2692c32e2bd3833d22c1c717bcb6cdd1727d8c0cf572ac7d',
      'lib/src/domain/errors/bad_response_exception.dart':
          '754d27e2e5853d2711aa89806b72c899fb2d98120df647ff6ad5c25e9a4f7b1d',
      'lib/src/domain/errors/dead_exception.dart':
          '6c9110d1d9544e60619e668c744566c88dcd33be644dbd7daaf7b2bf5691e06e',
      'lib/src/domain/errors/errors.dart':
          'b728b906dbae07234b3c9fc09dcda687bf403136c63cdc7e0fccb07d802e292d',
      'lib/src/domain/errors/initialization_exception.dart':
          '41c71562be95fa4cf2998b38cc87f8d10cd0072d7c3fcb1f896d779b07312cda',
      'lib/src/domain/errors/isolate_error.dart':
          '0073d1ace4acdf5e55e3cf3cdc765069179a908276aca8ffab34d346e3929303',
      'lib/src/domain/errors/job_cancelled_exception.dart':
          'f3e02e2410129cf03b97291fb8eaafaa91578396000a17293b0f21dfc939035a',
      'lib/src/domain/errors/no_such_instance_exception.dart':
          '8b38774b3bfe87edee607eb8efd6c7e5a66c25709a3d2a47ec1fda722c7af168',
      'lib/src/domain/errors/not_yet_started_exception.dart':
          'b1fc34adac1b02e61292b7a3077383f76d389d0745eab9c34c51eaac18edc7e6',
      'lib/src/domain/errors/pool_exception.dart':
          '5a2222513bdd96464d7eb24bc1cbbfe8be8280c3870f5e60f05284f89d0a7068',
      'lib/src/domain/errors/pool_stopped_exception.dart':
          '88f4e1da5ce82cd8b082b1673ad1400ed28a1a26b7efd5829cfb57441d36ffe9',
      'lib/src/domain/errors/timeout_exception.dart':
          '279c0ae7740c61c693b8c303a111ce87e10e5adc9d4a47b3544671fdef78bb4a',
      'lib/src/domain/models/callback_job.dart':
          'ca1485480a848c8499a8d760082c045698c722aed0cdb359508d266dd368fbb1',
      'lib/src/domain/models/external_job.dart':
          'c8ceaf2e97b3b8260e7e40df9dffa2c9fd0018b2f0ff17a816ea7974be3d7a23',
      'lib/src/domain/models/health_config.dart':
          'd247663fc344cc8627377257b5f4e42e6c195bd85e98bfd9f8a3811a42fccd31',
      'lib/src/domain/models/health_info.dart':
          '55295362dc6debe8fb89d61cf8522354abf3903394845cd1eb6d7eeb2b4eb65c',
      'lib/src/domain/models/messages.dart':
          '33f150cef2c5de5156a31650f94ab08ae1d579e9fed60e6e242833dcbc901e2a',
      'lib/src/domain/models/pooled_instance.dart':
          '7a77fe96e509f99d112ddd5724cb60170ffe34c6b3b71062f2a26eea85ee0a9b',
      'lib/src/domain/models/pooled_job.dart':
          '4fd863f14e0617d6f3c857834dcd31ba809acc260a93766dd959a0aeb2e6c5c2',
    };
    expected.forEach((path, digest) {
      expect(File(path).existsSync(), isTrue, reason: path);
      final result = Process.runSync('shasum', <String>['-a', '256', path]);
      expect(result.exitCode, 0, reason: path);
      expect(
        (result.stdout as String).trim().split(RegExp(r'\s+')).first,
        digest,
        reason: path,
      );
    });
    expect(
      Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.dart'))
          .length,
      expected.length,
    );
  });
}
