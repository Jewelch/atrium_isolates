@TestOn('vm')
library;

import 'dart:io';

import 'package:test/test.dart';

/// If a developer weakens or deletes a mutation contract check, this lock fails.
void main() {
  test('mutation contract keeps enigma needles and source digests', () {
    final source = File('test/mutation_contract_test.dart').readAsStringSync();
    expect(source, contains('atrium lib sources keep exact byte digests'));
    expect(
      source,
      contains('4bb2780d3886a41ccb495e6f0c2fe743cfcd54f372fde2182b99a2a2c01f35c6'),
    );
    expect(source, contains('Cannot kill isolate - pool has been stopped'));
    expect(
      source,
      contains(
        'WARNING: Attempting to run job when pool is not started (state: IsolatePoolState.notStarted)',
      ),
    );
    expect(
      source,
      contains(
        'No alive isolates available to add instance. All isolates may have been killed.',
      ),
    );
    expect(source, contains("Process.runSync('shasum', <String>['-a', '256', path])"));
    expect(source, isNot(contains('throwsA(anything)')));
    final result = Process.runSync(
      'shasum',
      <String>['-a', '256', 'test/mutation_contract_test.dart'],
    );
    expect(result.exitCode, 0);
    expect(
      (result.stdout as String).trim().split(RegExp(r'\s+')).first,
      '9c298444af71b8e1ecf09318fd5e79024bf3490de19986020d3222c0bc1eabcd',
    );
  });
}
