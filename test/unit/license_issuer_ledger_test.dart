// LITE-3c (d-5): the licence issuer end to end with a key pair generated inside
// each test. The ledger of issued licences must hold no secret (no private key,
// no payload, no licence), is written beside the key file, and is refused
// inside any git tree.
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/license_issue_args.dart';
import 'package:picpos_erp/core/utils/license_encoding.dart';
import 'package:picpos_erp/services/license_service.dart';

import '../../tool/license/issue_license_support.dart';

const _machine = 'TEST-MACHINE-0001';
final _now = DateTime.utc(2026, 12, 15, 9, 30, 15);

class _Rig {
  _Rig._(this.dir, this.keyPath, this.seed, this.publicKeyB64);
  final Directory dir;
  final String keyPath;
  final List<int> seed;
  final String publicKeyB64;
  final List<String> out = [];
  final List<String> err = [];

  static Future<_Rig> create() async {
    final dir = Directory.systemTemp.createTempSync('lite3c_issuer_');
    final algorithm = Ed25519();
    final keyPair = await algorithm.newKeyPair();
    final seed = await keyPair.extractPrivateKeyBytes();
    final pub = (await keyPair.extractPublicKey()).bytes;
    final keyPath = '${dir.path}${Platform.pathSeparator}test_private_key.txt';
    File(keyPath).writeAsStringSync(base64Url.encode(seed));
    return _Rig._(dir, keyPath, seed, encodeUnpaddedBase64Url(pub));
  }

  IssueLicenseIo get io => IssueLicenseIo(
        out: out.add,
        err: err.add,
        now: () => _now,
      );

  String get ledgerPath =>
      '${dir.path}${Platform.pathSeparator}issued_licenses.csv';

  IssueArgs args(String edition, {String? licenseId, String? ledger}) =>
      IssueArgs(
        privateKeyPath: keyPath,
        machineId: _machine,
        edition: edition,
        licenseId: licenseId,
        ledgerPath: ledger,
      );

  void dispose() => dir.deleteSync(recursive: true);
}

List<String> _spellings(List<int> secret) => [
      base64.encode(secret),
      base64Url.encode(secret),
      base64Url.encode(secret).replaceAll('=', ''),
      secret.map((e) => e.toRadixString(16).padLeft(2, '0')).join(),
    ];

void main() {
  test('lite licence is signed, read back as lite, and one row is logged',
      () async {
    final rig = await _Rig.create();
    addTearDown(rig.dispose);

    final code = await runIssueLicense(
        rig.args('lite', licenseId: 'CONTRACT-77'), rig.io);
    expect(code, kIssueExitOk);
    expect(rig.out, hasLength(1));
    final license = rig.out.single;

    final verified = await LicenseVerifier(rig.publicKeyB64)
        .verifyDetailed(license, _machine);
    expect(verified.isValid, isTrue);
    expect(verified.claims!.edition, 'lite');
    expect(verified.claims!.licenseId, 'CONTRACT-77');
    // Another machine's key is still refused.
    expect(
        (await LicenseVerifier(rig.publicKeyB64)
                .verifyDetailed(license, 'OTHER-MACHINE'))
            .isValid,
        isFalse);

    final rows = File(rig.ledgerPath).readAsLinesSync();
    expect(rows, hasLength(2));
    expect(rows[0], issuedLicensesLedgerHeader);
    expect(
      rows[1],
      '2026-12-15T09:30:15.000Z,lite,$_machine,CONTRACT-77,'
      '${licenseFingerprint(license)}',
    );
  });

  test('full licence is read back as full', () async {
    final rig = await _Rig.create();
    addTearDown(rig.dispose);
    expect(await runIssueLicense(rig.args('full'), rig.io), kIssueExitOk);
    final verified = await LicenseVerifier(rig.publicKeyB64)
        .verifyDetailed(rig.out.single, _machine);
    expect(verified.claims!.edition, 'full');
    expect(File(rig.ledgerPath).readAsLinesSync()[1],
        contains(',full,$_machine,,'));
  });

  test('ledger holds a 16-hex fingerprint only: no key, payload or licence',
      () async {
    final rig = await _Rig.create();
    addTearDown(rig.dispose);
    expect(await runIssueLicense(rig.args('lite'), rig.io), kIssueExitOk);
    expect(await runIssueLicense(rig.args('full'), rig.io), kIssueExitOk);
    final license = rig.out.first;
    final ledger = File(rig.ledgerPath).readAsStringSync();

    expect(ledger, isNot(contains(license)));
    expect(ledger, isNot(contains('PP2-')));
    final payloadPart = license.substring(4, license.indexOf('.'));
    final signaturePart = license.substring(license.indexOf('.') + 1);
    expect(ledger, isNot(contains(payloadPart)));
    expect(ledger, isNot(contains(signaturePart)));
    for (final s in _spellings(rig.seed)) {
      expect(ledger, isNot(contains(s)));
    }
    final data = ledger.trim().split('\n').skip(1);
    expect(data, hasLength(2));
    for (final row in data) {
      final cols = row.split(',');
      expect(cols, hasLength(5));
      expect(cols.last, matches(RegExp(r'^[0-9a-f]{16}$')));
    }
    expect(licenseFingerprint(license), hasLength(16));
    // Nothing the tool printed on stderr carries the seed either.
    for (final s in _spellings(rig.seed)) {
      expect(rig.err.join('\n'), isNot(contains(s)));
    }
  });

  test('ledger is appended to, not overwritten; header written once', () async {
    final rig = await _Rig.create();
    addTearDown(rig.dispose);
    for (var i = 0; i < 3; i++) {
      expect(await runIssueLicense(rig.args('lite'), rig.io), kIssueExitOk);
    }
    final rows = File(rig.ledgerPath).readAsLinesSync();
    expect(rows, hasLength(4));
    expect(rows.where((r) => r == issuedLicensesLedgerHeader), hasLength(1));
  });

  test('default ledger sits beside the private key file', () {
    final p = issuedLicensesLedgerPath(
        '${Directory.systemTemp.path}${Platform.pathSeparator}k${Platform.pathSeparator}key.txt');
    expect(File(p).parent.path,
        File('${Directory.systemTemp.path}${Platform.pathSeparator}k').absolute.path);
    expect(p.endsWith(issuedLicensesLedgerName), isTrue);
  });

  test('a ledger path inside a git tree is refused and nothing is issued',
      () async {
    final rig = await _Rig.create();
    addTearDown(rig.dispose);
    // A fake repository: a `.git` entry makes the whole subtree a git tree.
    final repo = Directory('${rig.dir.path}${Platform.pathSeparator}repo')
      ..createSync();
    Directory('${repo.path}${Platform.pathSeparator}.git').createSync();
    final inRepo = '${repo.path}${Platform.pathSeparator}sub'
        '${Platform.pathSeparator}issued_licenses.csv';

    final code = await runIssueLicense(
        rig.args('lite', ledger: inRepo), rig.io);
    expect(code, kIssueExitInsideRepo);
    expect(rig.out, isEmpty);
    expect(File(inRepo).existsSync(), isFalse);
    expect(rig.err.join('\n'), contains('git'));

    // A worktree-style `.git` FILE counts as well.
    final wt = Directory('${rig.dir.path}${Platform.pathSeparator}wt')
      ..createSync();
    File('${wt.path}${Platform.pathSeparator}.git')
        .writeAsStringSync('gitdir: elsewhere');
    rig.err.clear();
    expect(
        await runIssueLicense(
            rig.args('full',
                ledger: '${wt.path}${Platform.pathSeparator}l.csv'),
            rig.io),
        kIssueExitInsideRepo);
    expect(rig.out, isEmpty);
  });

  test('default ledger beside a key that lives inside a repo is refused',
      () async {
    final rig = await _Rig.create();
    addTearDown(rig.dispose);
    final repo = Directory('${rig.dir.path}${Platform.pathSeparator}repo2')
      ..createSync();
    Directory('${repo.path}${Platform.pathSeparator}.git').createSync();
    final keyInRepo = '${repo.path}${Platform.pathSeparator}key.txt';
    File(rig.keyPath).copySync(keyInRepo);
    final code = await runIssueLicense(
        IssueArgs(
            privateKeyPath: keyInRepo, machineId: _machine, edition: 'lite'),
        rig.io);
    expect(code, kIssueExitInsideRepo);
    expect(rig.out, isEmpty);
  });

  test('when the ledger cannot be written the licence is not printed',
      () async {
    final rig = await _Rig.create();
    addTearDown(rig.dispose);
    // A directory where the ledger file should be => append fails.
    Directory(rig.ledgerPath).createSync();
    final code = await runIssueLicense(rig.args('lite'), rig.io);
    expect(code, kIssueExitIoFailed);
    expect(rig.out, isEmpty);
  });

  test('a key file that is not one Ed25519 seed exits 65 and logs nothing',
      () async {
    final rig = await _Rig.create();
    addTearDown(rig.dispose);
    File(rig.keyPath).writeAsStringSync('AAAA');
    final code = await runIssueLicense(rig.args('lite'), rig.io);
    expect(code, kIssueExitBadKey);
    expect(rig.out, isEmpty);
    expect(File(rig.ledgerPath).existsSync(), isFalse);
  });

  test('csv fields from the command line cannot inject formulas or columns',
      () {
    final row = ledgerRow(
      issuedAtUtc: _now,
      edition: 'lite',
      machineId: '=CMD()',
      licenseId: 'a,b',
      fingerprint: '0123456789abcdef',
    );
    expect(row, contains("'=CMD()"));
    expect(row, contains('"a,b"'));
  });
}
