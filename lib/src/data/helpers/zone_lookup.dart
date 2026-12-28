import 'dart:async';

/// `true` when the current zone belongs to `package:test`.
///
/// Used only to silence worker startup logs during tests. The lookup is wrapped
/// because a missing zone key must not crash isolate startup.
bool get isInTest {
  try {
    return Zone.current[#test.invoker] != null;
  } catch (_) {
    return false;
  }
}
