/// How [IsolatePool.start] brings workers up.
enum InitializationPolicy {
  /// Start one worker, wait until it is ready, then start the next.
  sequential,

  /// Spawn every worker together. Faster, with more startup contention.
  concurrent,
}
