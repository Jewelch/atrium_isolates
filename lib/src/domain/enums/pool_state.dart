/// Lifecycle of an [IsolatePool].
enum IsolatePoolState {
  /// Constructed, [IsolatePool.start] has not completed.
  notStarted,

  /// Workers are running and can accept jobs and instances.
  started,

  /// [IsolatePool.stop] ran. Create a new pool instead of restarting.
  stopped,
}
