/// Runs pool paths that stay silent under package:test (`isInTest == false`).
library;

import 'dart:async';

import 'package:atrium_isolates/atrium_isolates.dart';
import 'package:atrium_isolates/src/domain/models/messages.dart';

class HostJob extends PooledJob<int> {
  @override
  Future<int> job() async => 1;
}

Future<void> main() async {
  final pool = IsolatePool(1);
  await pool.start();
  await pool.scheduleJob(HostJob());
  await pool.addIsolate(debugLabel: 'host');
  pool.stop();

  final sequential = IsolatePool(2);
  await sequential.start(policy: InitializationPolicy.sequential);
  sequential.stop();

  final pool2 = IsolatePool(1);
  await pool2.start();
  final name = pool2.workerToMainSendPorts.keys.first;
  pool2.workerToMainSendPorts[name]!.send(
    const PooledJobResult(1, 999, 0, 'plain-error', null),
  );
  await Future<void>.delayed(const Duration(milliseconds: 40));
  pool2.stop();

  final pool3 = IsolatePool(1);
  await pool3.start();
  final jobPort = pool3.workerToMainSendPorts.values.first;
  jobPort.send(const PooledJobResult(1, 0, 0, null, null));
  await Future<void>.delayed(const Duration(milliseconds: 40));
  pool3.stop();
}
