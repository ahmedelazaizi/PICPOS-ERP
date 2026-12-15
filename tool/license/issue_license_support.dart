// LITE-3c (d-5): the licence issuer's logic, split out of issue_license.dart so
// the tests can run it end to end with a throw-away key pair.
//
// Rules (same spirit as fy_issuer_support.dart):
//  - every issued licence adds one row to a ledger file written OUTSIDE any git
//    tree, beside the private key file by default;
//  - the ledger holds the date, edition, machine id, licence id and a short
//    fingerprint of the licence (first 16 hex chars of its SHA-256). It never
//    holds the private key, the signed payload or the licence itself;
//  - the ledger row is written BEFORE the licence is printed: if it cannot be
//    written nothing is printed.
//
// Exit codes: 0 ok, 64 bad arguments, 65 bad private key file, 74 ledger I/O,
// 77 ledger path inside a git tree.

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;
import 'package:picpos_erp/core/edition/license_issue_args.dart';
import 'package:picpos_erp/core/edition/license_payload.dart';
import 'package:picpos_erp/core/utils/license_encoding.dart';

import 'fy_issuer_support.dart' show csvField, isInsideGitTree;

const int kIssueExitOk = 0;
const int kIssueExitBadInput = 64;
const int kIssueExitBadKey = 65;
const int kIssueExitIoFailed = 74;
const int kIssueExitInsideRepo = 77;

const String issuedLicensesLedgerName = 'issued_licenses.csv';

const String issuedLicensesLedgerHeader =
    'issued_at_utc,edition,machine_id,license_id,license_fp';

const String _insideRepoMessage =
    'Refused: the ledger path is inside a git repository. The issued-licences '
    'ledger is written outside any repository only. / '
    'مرفوض: مسار سجل الترخيصات داخل مستودع git. السجل يُكتب خارج أي مستودع حصراً.';

/// Side effects of the tool, injectable for tests.
class IssueLicenseIo {
  IssueLicenseIo({
    required this.out,
    required this.err,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;
  final void Function(String line) out;
  final void Function(String line) err;
  final DateTime Function() now;
}

/// The ledger sits beside the private key file unless [override] is given.
String issuedLicensesLedgerPath(String privateKeyPath, {String? override}) =>
    p.normalize(p.absolute(
        override ?? p.join(p.dirname(privateKeyPath), issuedLicensesLedgerName)));

/// First 16 hex chars of the SHA-256 of the licence text.
String licenseFingerprint(String license) =>
    sha256.convert(utf8.encode(license)).toString().substring(0, 16);

/// One ledger row. Takes the fingerprint, never the licence.
String ledgerRow({
  required DateTime issuedAtUtc,
  required String edition,
  required String machineId,
  required String? licenseId,
  required String fingerprint,
}) =>
    [
      issuedAtUtc.toUtc().toIso8601String(),
      csvField(edition),
      csvField(machineId),
      csvField(licenseId ?? ''),
      fingerprint,
    ].join(',');

/// Appends [row] (header first on a new file). Throws on I/O failure.
void appendLedgerRow(String ledgerPath, String row) {
  final ledger = File(ledgerPath);
  Directory(p.dirname(ledgerPath)).createSync(recursive: true);
  final fresh = !ledger.existsSync() || ledger.lengthSync() == 0;
  ledger.writeAsStringSync(
    '${fresh ? '$issuedLicensesLedgerHeader\n' : ''}$row\n',
    mode: FileMode.append,
    flush: true,
  );
}

String _pad(String value) => value.padRight((value.length + 3) ~/ 4 * 4, '=');

Future<int> runIssueLicense(IssueArgs args, IssueLicenseIo io) async {
  final ledgerPath =
      issuedLicensesLedgerPath(args.privateKeyPath, override: args.ledgerPath);
  // Refuse before the key is even read: nothing is issued.
  if (isInsideGitTree(ledgerPath)) {
    io.err(_insideRepoMessage);
    return kIssueExitInsideRepo;
  }

  final privateKeyText = await File(args.privateKeyPath).readAsString();
  final seed = base64Url.decode(_pad(privateKeyText.trim()));
  if (seed.length != 32) {
    io.err('The private key file must contain one Ed25519 seed.');
    return kIssueExitBadKey;
  }

  final algorithm = Ed25519();
  final keyPair = await algorithm.newKeyPairFromSeed(seed);
  final issuedAt = io.now().toUtc();
  final payloadMap = buildLicensePayload(
    machineId: args.machineId,
    issuedAt: issuedAt.toIso8601String(),
    edition: args.edition,
    modules: args.modules,
    licenseId: args.licenseId,
  );
  final payload = utf8.encode(jsonEncode(payloadMap));
  io.err('Issuing payload: ${utf8.decode(payload)}');
  final signature = await algorithm.sign(payload, keyPair: keyPair);
  final license =
      'PP2-${encodeUnpaddedBase64Url(payload)}.${encodeUnpaddedBase64Url(signature.bytes)}';

  try {
    appendLedgerRow(
      ledgerPath,
      ledgerRow(
        issuedAtUtc: issuedAt,
        edition: args.edition,
        machineId: args.machineId,
        licenseId: args.licenseId,
        fingerprint: licenseFingerprint(license),
      ),
    );
  } on Object {
    io.err('Could not write the issued-licences ledger; nothing was printed. / '
        'تعذّرت كتابة سجل الترخيصات؛ لم يُطبع الترخيص.');
    return kIssueExitIoFailed;
  }

  io.out(license);
  return kIssueExitOk;
}
