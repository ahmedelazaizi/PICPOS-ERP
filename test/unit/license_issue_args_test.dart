// Edition gate B-1b + LITE-3c (d-5): issuer CLI argument parsing
// (tool/license/issue_license.dart). `--edition` is mandatory: no default.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/license_issue_args.dart';

void main() {
  test('missing --edition is refused (no default full edition)', () {
    // The legacy two-argument usage used to mean "full"; it is now an error.
    final r = parseIssueArgs(['key.txt', 'MACHINE']);
    expect(r.args, isNull);
    expect(r.error, contains('--edition'));
    // Bilingual: English and Arabic in the same message.
    expect(r.error, contains('الخيار --edition'));
    expect(r.error, contains('missing required option'));
    expect(issueUsage, contains('Usage:'));
    expect(issueUsage, contains('الاستعمال:'));
    expect(issueUsage, contains('--edition=<lite|full>'));
  });

  test('--edition=lite and --edition=full are accepted', () {
    for (final e in ['lite', 'full']) {
      final r = parseIssueArgs(['key.txt', 'MACHINE', '--edition=$e']);
      expect(r.error, isNull, reason: e);
      expect(r.args!.privateKeyPath, 'key.txt');
      expect(r.args!.machineId, 'MACHINE');
      expect(r.args!.edition, e);
      expect(r.args!.modules, isEmpty);
      expect(r.args!.licenseId, isNull);
      expect(r.args!.ledgerPath, isNull);
    }
  });

  test('flags are parsed in any position', () {
    final r = parseIssueArgs([
      '--edition=full',
      'k',
      '--modules=pos_core,reports',
      'M',
      '--license-id=L-7',
      '--ledger=ledger.csv',
    ]);
    expect(r.error, isNull);
    expect(r.args!.edition, 'full');
    expect(r.args!.modules, ['pos_core', 'reports']);
    expect(r.args!.licenseId, 'L-7');
    expect(r.args!.ledgerPath, 'ledger.csv');
  });

  test('restricted, unknown or empty editions are refused locally', () {
    for (final e in ['restaurant', 'trade', 'gold', 'Lite', 'FULL', '']) {
      final r = parseIssueArgs(['k', 'M', '--edition=$e']);
      expect(r.args, isNull, reason: e);
      expect(r.error, isNotNull, reason: e);
    }
    // `--edition` without `=value` is the empty value: refused too.
    expect(parseIssueArgs(['k', 'M', '--edition']).args, isNull);
  });

  test('bad modules / unknown flag / wrong arity are refused', () {
    const e = '--edition=lite';
    expect(parseIssueArgs(['k', 'M', e, '--modules=Bad-Id']).error, isNotNull);
    expect(parseIssueArgs(['k', 'M', e, '--modules=a,a']).error, isNotNull);
    expect(parseIssueArgs(['k', 'M', e, '--nope=1']).error, isNotNull);
    expect(parseIssueArgs(['k', 'M', e, '--ledger=']).error, isNotNull);
    expect(parseIssueArgs(['k', e]).error, isNotNull);
    expect(parseIssueArgs(['k']).error, isNotNull);
    expect(parseIssueArgs(['k', 'M', 'x', e]).error, isNotNull);
  });
}
