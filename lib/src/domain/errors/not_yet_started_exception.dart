import 'pool_exception.dart';

/// Thrown when a caller uses an instance that has not finished starting.
class const IsolateNotYetStartedException(super.message, [super.stackTrace])
    extends IsolatePoolException;
