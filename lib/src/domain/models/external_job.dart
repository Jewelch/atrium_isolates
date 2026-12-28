import 'pooled_job.dart';

/// Job sent straight to a worker, skipping the pool queue.
class const ExternalJob<T>(
  /// Job to execute.
  final PooledJob<T> job,
);
