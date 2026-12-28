import 'pool_exception.dart';

/// Thrown when pending work is cancelled because the pool stopped.
class const IsolatePoolJobCancelledException(super.message, [super.stackTrace])
    extends IsolatePoolException;
