/// Atrium isolates: keep workers alive and send jobs or persistent instances.
///
/// Public type names stay stable for existing callers.
library;

export 'src/data/helpers/sendability.dart';
export 'src/data/pool/pool.dart';
export 'src/domain/enums/enums.dart';
export 'src/domain/errors/errors.dart';
export 'src/domain/models/callback_job.dart';
export 'src/domain/models/health_config.dart';
export 'src/domain/models/pooled_instance.dart';
export 'src/domain/models/pooled_job.dart';
