// FYA-A: argument parsing of the fiscal-year activation issuer tools.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_issue_args.dart';

List<String> _issue({
  String key = r'K:\keys\fy_key_1.enc',
  String machine = '0123456789ABCDEF',
  String start = '2027-01-01',
  String company = 'Example Co',
  List<String> extra = const [],
}) =>
    [
      '--key', key,
      '--machine-id', machine,
      '--fy-start', start,
      '--company', company,
      ...extra,
    ];

void main() {
  test('exit codes match the issuer spec', () {
    expect(kFyExitOk, 0);
    expect(kFyExitBadInput, 64);
    expect(kFyExitDecryptFailed, 65);
    expect(kFyExitSelfCheckFailed, 70);
    expect(kFyExitInsideRepo, 77);
  });

  group('keygen args', () {
    test('accepts separate and = forms', () {
      final a = parseFyKeygenArgs(['--kid', '1', '--out', r'K:\k\fy_key_1.enc']);
      expect(a.error, isNull);
      expect(a.args!.kid, 1);
      expect(a.args!.outPath, r'K:\k\fy_key_1.enc');
      final b = parseFyKeygenArgs(['--out=x.enc', '--kid=15']);
      expect(b.args!.kid, 15);
    });

    test('rejects bad kid, missing options, unknown, duplicate and stray args',
        () {
      for (final kid in ['0', '16', '-1', 'a', '', '01x', '100']) {
        expect(parseFyKeygenArgs(['--kid', kid, '--out', 'x']).args, isNull,
            reason: 'kid "$kid"');
      }
      expect(parseFyKeygenArgs(['--kid', '1']).args, isNull);
      expect(parseFyKeygenArgs(['--out', 'x']).args, isNull);
      expect(parseFyKeygenArgs(['--kid', '1', '--out', 'x', '--nope=1']).args,
          isNull);
      expect(parseFyKeygenArgs(['--kid', '1', '--kid', '2', '--out', 'x']).args,
          isNull);
      expect(parseFyKeygenArgs(['--kid', '1', '--out', 'x', 'extra']).args,
          isNull);
      expect(parseFyKeygenArgs(['--kid', '1', '--out']).args, isNull);
      expect(parseFyKeygenArgs(['--kid', '1', '--out', ' ']).args, isNull);
      expect(parseFyKeygenArgs([]).args, isNull);
    });
  });

  group('issue args', () {
    test('a full command line parses and normalizes', () {
      final r = parseFyIssueArgs(_issue(
          machine: '0123-4567-89ab-cdef', extra: ['--ledger', 'issued.csv']));
      expect(r.error, isNull);
      final a = r.args!;
      expect(a.keyPath, r'K:\keys\fy_key_1.enc');
      expect(a.machineId, '0123456789ABCDEF');
      expect(a.fyStart, DateTime.utc(2027, 1, 1));
      expect(a.company, 'Example Co');
      expect(a.ledgerPath, 'issued.csv');
      expect(parseFyIssueArgs(_issue()).args!.ledgerPath, isNull);
    });

    test('a passphrase can be passed neither as an option nor positionally',
        () {
      for (final extra in [
        ['--passphrase', 'x'],
        ['--pass=x'],
        ['--password', 'x'],
        ['hunter2'],
      ]) {
        expect(parseFyIssueArgs(_issue(extra: extra)).args, isNull,
            reason: '$extra');
      }
    });

    test('machine id: 16 hex only', () {
      for (final m in [
        '', '0123456789ABCDE', '0123456789ABCDEF0', '0123456789ABCDEG',
        'not-a-machine-id', '0x23456789ABCDEF',
      ]) {
        final r = parseFyIssueArgs(_issue(machine: m));
        expect(r.args, isNull, reason: 'machine "$m"');
        expect(r.error, contains('--machine-id'));
      }
    });

    test('fy-start: real dates inside 2020-01-01 .. 2050-12-31 only', () {
      for (final d in [
        '2019-12-31', '2051-01-01', '2027-13-01', '2027-02-30', '2027-00-10',
        '2027-1-1', '27-01-01', '2027/01/01', ' 2027-01-01', '20270101', '',
      ]) {
        expect(parseFyIssueArgs(_issue(start: d)).args, isNull, reason: d);
      }
      expect(parseFyStartDate('2020-01-01'), DateTime.utc(2020, 1, 1));
      expect(parseFyStartDate('2050-12-31'), DateTime.utc(2050, 12, 31));
      expect(parseFyStartDate('2028-02-29'), DateTime.utc(2028, 2, 29));
      expect(parseFyStartDate('2027-02-29'), isNull);
    });

    test('company: required, no line breaks or control characters, <= 120', () {
      expect(parseFyIssueArgs(_issue(company: '')).args, isNull);
      expect(parseFyIssueArgs(_issue(company: '   ')).args, isNull);
      expect(parseFyIssueArgs(_issue(company: 'a\nb')).args, isNull);
      expect(parseFyIssueArgs(_issue(company: 'a\rb')).args, isNull);
      expect(parseFyIssueArgs(_issue(company: 'a\u0000b')).args, isNull);
      expect(parseFyIssueArgs(_issue(company: 'x' * 121)).args, isNull);
      expect(parseFyIssueArgs(_issue(company: 'x' * 120)).args, isNotNull);
      expect(parseFyIssueArgs(_issue(company: 'شركة المثال، التجارية')).args,
          isNotNull);
    });

    test('missing required options are refused one by one', () {
      for (final drop in ['--key', '--machine-id', '--fy-start', '--company']) {
        final args = _issue();
        final i = args.indexOf(drop);
        args.removeRange(i, i + 2);
        final r = parseFyIssueArgs(args);
        expect(r.args, isNull, reason: drop);
        expect(r.error, contains(drop));
      }
    });
  });

  group('fy-start warnings', () {
    final now = DateTime.utc(2026, 12, 14, 9);
    test('first of a month near today: no warning', () {
      expect(fyStartWarnings(DateTime.utc(2027, 1, 1), now), isEmpty);
    });
    test('not the first of a month warns', () {
      expect(fyStartWarnings(DateTime.utc(2027, 1, 15), now), hasLength(1));
    });
    test('more than 400 days from today warns, exactly 400 does not', () {
      final today = DateTime.utc(2026, 12, 14);
      final d400 = today.add(const Duration(days: 400));
      // use first-of-month dates to isolate the distance rule
      expect(fyStartWarnings(DateTime.utc(2028, 3, 1), now), isNotEmpty);
      expect(
          fyStartWarnings(DateTime.utc(d400.year, d400.month, 1), now)
              .where((w) => w.contains('days')),
          isEmpty);
      expect(fyStartWarnings(DateTime.utc(2025, 10, 1), now), isNotEmpty);
      final start = DateTime.utc(2028, 1, 1);
      expect(start.difference(DateTime.utc(2026, 11, 27)).inDays, 400);
      expect(fyStartWarnings(start, DateTime.utc(2026, 11, 27, 23)), isEmpty);
      expect(start.difference(DateTime.utc(2026, 11, 26)).inDays, 401);
      expect(fyStartWarnings(start, DateTime.utc(2026, 11, 26)), hasLength(1));
    });
  });
}
