// Edition gate B-1b: issuer CLI argument parsing (tool/license/issue_license.dart).
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/license_issue_args.dart';

void main() {
  test('legacy positional usage still works and defaults to full', () {
    final r = parseIssueArgs(['key.txt', 'MACHINE']);
    expect(r.error, isNull);
    expect(r.args!.privateKeyPath, 'key.txt');
    expect(r.args!.machineId, 'MACHINE');
    expect(r.args!.edition, 'full');
    expect(r.args!.modules, isEmpty);
    expect(r.args!.licenseId, isNull);
  });

  test('flags are parsed in any position', () {
    final r = parseIssueArgs(
        ['--edition=full', 'k', '--modules=pos_core,reports', 'M', '--license-id=L-7']);
    expect(r.error, isNull);
    expect(r.args!.modules, ['pos_core', 'reports']);
    expect(r.args!.licenseId, 'L-7');
  });

  test('restricted or unknown editions are refused locally', () {
    for (final e in ['restaurant', 'trade', 'gold', '']) {
      final r = parseIssueArgs(['k', 'M', '--edition=$e']);
      expect(r.args, isNull, reason: e);
      expect(r.error, isNotNull, reason: e);
    }
  });

  test('bad modules / unknown flag / wrong arity are refused', () {
    expect(parseIssueArgs(['k', 'M', '--modules=Bad-Id']).error, isNotNull);
    expect(parseIssueArgs(['k', 'M', '--modules=a,a']).error, isNotNull);
    expect(parseIssueArgs(['k', 'M', '--nope=1']).error, isNotNull);
    expect(parseIssueArgs(['k']).error, isNotNull);
    expect(parseIssueArgs(['k', 'M', 'x']).error, isNotNull);
  });
}
