import 'dart:async';

import '../../domain/models/pooled_instance.dart';

/// Next request id. Workers offset this by isolate index to avoid collisions.
int requestIdCounter = 0;

/// Next pooled instance id.
int instanceIdCounter = 0;

/// Instances currently alive in this worker isolate.
Map<int, PooledInstance> workerInstances = {};

/// Completers waiting for a callback reply inside this worker isolate.
Map<int, Completer> isolateRequestCompleters = {};
