/// Health-check settings used by [IsolatePool].
///
/// When [enabled] is true, the pool pings workers with [Isolate.ping] and can
/// mark a worker dead after [maxConsecutiveFailures] missed pings.
class const IsolateHealthConfig({
  /// Whether ping-based health checks run at all. Defaults to `true`.
  final bool enabled = true,

  /// How long a ping may wait before the worker is treated as unresponsive.
  ///
  /// Defaults to 2 seconds.
  final Duration pingTimeout = const .new(seconds: 2),

  /// How long a successful ping or completed job keeps a worker "fresh".
  ///
  /// Defaults to 30 seconds.
  final Duration stalenessThreshold = const .new(seconds: 30),

  /// Missed pings allowed before the worker is marked dead. Defaults to 2.
  final int maxConsecutiveFailures = 2,

  /// Whether jobs and instance calls wait for a health check first.
  ///
  /// Defaults to `false` so dispatch is not delayed by a ping.
  final bool checkBeforeDispatching = false,
}) {
  /// Health checks disabled. Timeouts and failure counts are zeroed.
  const new disabled()
    : this(
        enabled: false,
        pingTimeout: .zero,
        stalenessThreshold: .zero,
        maxConsecutiveFailures: 0,
        checkBeforeDispatching: false,
      );

  /// Short ping timeout, one allowed miss, and a check before each dispatch.
  const new aggressive()
    : this(
        enabled: true,
        pingTimeout: const .new(milliseconds: 500),
        stalenessThreshold: const .new(seconds: 10),
        maxConsecutiveFailures: 1,
        checkBeforeDispatching: true,
      );

  /// Longer ping timeout, three allowed misses, and no pre-dispatch check.
  const new relaxed()
    : this(
        enabled: true,
        pingTimeout: const .new(seconds: 5),
        stalenessThreshold: const .new(minutes: 2),
        maxConsecutiveFailures: 3,
        checkBeforeDispatching: false,
      );

  @override
  String toString() {
    final StringBuffer msg = .new('IsolateHealthConfig(')
      ..writeln('enabled: $enabled, ')
      ..writeln('pingTimeout: $pingTimeout, ')
      ..writeln('stalenessThreshold: $stalenessThreshold, ')
      ..writeln('maxConsecutiveFailures: $maxConsecutiveFailures, ')
      ..writeln('checkBeforeDispatching: $checkBeforeDispatching')
      ..writeln(')');

    return msg.toString();
  }
}
