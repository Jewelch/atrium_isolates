import 'dart:async';

import 'external_job.dart';

/// One-shot unit of work executed on a pool worker.
///
/// Fields on the subclass are copied to the worker. They must be sendable.
/// See [SendPort.send] for the isolate transfer rules.
abstract class const PooledJob<E>() {
  /// Work executed on the worker. The future result is sent back to the caller.
  Future<E> job();

  /// Wraps this job so a worker can run it without going through the job queue.
  // ignore: library_private_types_in_public_api
  ExternalJob<E> wrap() => .new(this);
}
