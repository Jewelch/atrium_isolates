import 'pool_exception.dart';

/// Thrown when a worker or the pool receives a response it cannot match.
class const BadResponseReceivedException(super.message, [super.stackTrace])
    extends IsolatePoolException;
