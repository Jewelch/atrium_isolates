import 'pool_exception.dart';

/// Thrown when the pool has already been stopped.
class const IsolatePoolStoppedException(super.message, [super.stackTrace])
    extends IsolatePoolException;
