part of '../../data/pool/pool.dart';

/// Snapshot of one worker's health, returned by [IsolatePool.healthStatus].
class IsolateHealthInfo._({
  /// Worker index this snapshot belongs to.
  required final int isolateIndex,
  DateTime? lastKnownGood,
  bool? confirmedDead,
  int? consecutiveFailures,
}) {
  this
    : _lastKnownGood = lastKnownGood ?? .now(),
      _confirmedDead = confirmedDead ?? false,
      _consecutiveFailures = consecutiveFailures ?? 0;

  bool _confirmedDead;
  int _consecutiveFailures;
  DateTime _lastKnownGood;

  @override
  String toString() =>
      'IsolateHealthInfo('
      'index: $isolateIndex, '
      'lastKnownGood: $_lastKnownGood, '
      'confirmedDead: $_confirmedDead, '
      'consecutiveFailures: $_consecutiveFailures'
      ')';

  /// `true` after consecutive failed health checks reached the configured limit.
  bool get confirmedDead => _confirmedDead;

  /// Number of consecutive failed health checks.
  int get consecutiveFailures => _consecutiveFailures;

  /// `true` while the worker has not been confirmed dead.
  bool get isHealthy => !_confirmedDead;

  /// Last time a ping or completed job marked this worker healthy.
  DateTime get lastKnownGood => _lastKnownGood;
}
