/// Error buckets used by [IsolatePool.setErrorHandler].
enum IsolateErrorType {
  /// Catch-all handler.
  all,

  /// Worker initialization failed.
  initialization,

  /// A [PooledJob] failed.
  job,

  /// A [PooledInstance] operation failed.
  instance,

  /// Request or ping communication failed.
  communication,

  /// Error that does not match the buckets above.
  unknown,
}
