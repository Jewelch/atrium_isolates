import 'pool_exception.dart';

/// Thrown when a pooled instance id is unknown.
class const NoSuchIsolateInstanceException(super.message, [super.stackTrace])
    extends IsolatePoolException;
