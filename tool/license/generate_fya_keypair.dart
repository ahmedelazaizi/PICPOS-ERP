// Generates a fiscal-year activation key pair. The private key is written ONLY
// as a passphrase-encrypted file OUTSIDE any git tree and is never printed.
// Only the public key and its fingerprint go to the screen.
//
// Usage: dart run tool/license/generate_fya_keypair.dart --kid 1 --out <path>
// Exit codes: 0 ok, 64 bad input, 70 file not usable, 74 I/O, 77 inside a repo.
import 'dart:io';

import 'package:picpos_erp/core/fiscal_activation/fy_issue_args.dart';

import 'fy_issuer_support.dart';

Future<void> main(List<String> arguments) async {
  final parsed = parseFyKeygenArgs(arguments);
  final args = parsed.args;
  if (args == null) {
    stderr.writeln('${parsed.error}\n$keygenUsage');
    exitCode = kFyExitBadInput;
    return;
  }
  exitCode = await runFyKeygen(
    args,
    FyIssuerIo(
      readPassphrase: readPassphraseFromTerminal,
      out: stdout.writeln,
      err: stderr.writeln,
    ),
  );
}
