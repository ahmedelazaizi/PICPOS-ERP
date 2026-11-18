import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:picpos_erp/core/edition/license_issue_args.dart';
import 'package:picpos_erp/core/edition/license_payload.dart';
import 'package:picpos_erp/core/utils/license_encoding.dart';

Future<void> main(List<String> arguments) async {
  final parsed = parseIssueArgs(arguments);
  final args = parsed.args;
  if (args == null) {
    stderr.writeln('${parsed.error}\n$issueUsage');
    exitCode = 64;
    return;
  }

  final privateKeyText = await File(args.privateKeyPath).readAsString();
  final seed = base64Url.decode(_pad(privateKeyText.trim()));
  if (seed.length != 32) {
    stderr.writeln('The private key file must contain one Ed25519 seed.');
    exitCode = 65;
    return;
  }

  final algorithm = Ed25519();
  final keyPair = await algorithm.newKeyPairFromSeed(seed);
  final payloadMap = buildLicensePayload(
    machineId: args.machineId,
    issuedAt: DateTime.now().toUtc().toIso8601String(),
    edition: args.edition,
    modules: args.modules,
    licenseId: args.licenseId,
  );
  final payload = utf8.encode(jsonEncode(payloadMap));
  stderr.writeln('Issuing payload: ${utf8.decode(payload)}');
  final signature = await algorithm.sign(payload, keyPair: keyPair);
  stdout.writeln(
    'PP2-${encodeUnpaddedBase64Url(payload)}.${encodeUnpaddedBase64Url(signature.bytes)}',
  );
}

String _pad(String value) => value.padRight((value.length + 3) ~/ 4 * 4, '=');
