# atrium_isolates

Keep a pool of Dart isolates alive and send jobs or persistent instances to them.

Public types: `IsolatePool`, `PooledJob`, `PooledAction`, `PooledInstance`,
`PooledInstanceProxy`, and `IsolateHealthConfig`.

```dart
import 'package:atrium_isolates/atrium_isolates.dart';
```

## Layout

- `lib/src/domain/enums` — pool state, start policy, error buckets, instance status
- `lib/src/domain/errors` — typed failures
- `lib/src/domain/models` — jobs, instances, messages, health config
- `lib/src/data/pool` — pool runtime
- `lib/src/data/helpers` — worker entry, sendability, request helpers

## Features

- Create and manage a pool of isolates
- Schedule one-off jobs on a free worker
- Create persistent instances in a worker and call them through a proxy
- Send progress values from a `CallbackIsolateJob`
- Optional ping health checks before dispatch

## Jobs

Inherit `PooledJob`, put sendable fields on the subclass, and implement `job()`.
`IsolatePool.scheduleJob` copies the job to a worker and returns the result.

```dart
import 'package:atrium_isolates/atrium_isolates.dart';

void main() async {
  final pool = IsolatePool(4);
  await pool.start();
  final result = await pool.scheduleJob(MyJob());
  pool.stop();
}

class MyJob extends PooledJob<String> {
  @override
  Future<String> job() async => 'Result from isolate';
}
```

## Persistent instances

Pass a `PooledInstance` to `addInstance`. The returned proxy sends
`PooledAction` values to `receiveRemoteCall`.

```dart
import 'package:atrium_isolates/atrium_isolates.dart';

void main() async {
  final pool = IsolatePool(4);
  await pool.start();
  final proxy = await pool.addInstance(MyInstance());
  final result = await proxy.callRemoteMethod(MyAction('parameter'));
  pool.stop();
}

class MyInstance extends PooledInstance {
  @override
  Future<void> init() async {}

  @override
  Future<dynamic> receiveRemoteCall(PooledAction action) async {
    if (action is MyAction) return 'Processed: ${action.parameter}';
    return null;
  }
}

class MyAction extends PooledAction {
  MyAction(this.parameter);
  final String parameter;
}
```

## Health checks

`IsolateHealthConfig` controls ping timeout, staleness, consecutive failures,
and whether the pool checks a worker before dispatch. Use
`IsolateHealthConfig.disabled()` to turn checks off.

## Tests and coverage

```bash
dart test
./.vscode/tasks/lcov.sh
```

`./.vscode/tasks/lcov.sh` merges `dart test` coverage with
`.vscode/tasks/coverage_host.dart`, which runs the `isInTest == false` log paths.
The gate fails unless `lib/` stays at 100% line coverage.

## License

MIT. See [LICENSE](LICENSE). Thanks to Maxim Saplin, original author (2022).
This package copyright Jewel Cheriaa, 2026.
