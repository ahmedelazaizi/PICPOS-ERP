// Issues a fiscal-year activation code for one host machine and one year.
// The passphrase is read interactively only; the code is self-verified before
// anything is printed; every issue is appended to a ledger outside any git tree.
//
// Usage: see fyIssueUsage. Exit codes: 0 ok, 64 bad input, 65 wrong passphrase,
// 70 self-check failed, 74 I/O, 77 path inside a repo.
import 'dart:io';

import 'package:picpos_erp/core/fiscal_activation/fy_issue_args.dart';

import 'fy_issuer_support.dart';

Future<void> main(List<String> arguments) async {
  final parsed = parseFyIssueArgs(arguments);
  final args = parsed.args;
  if (args == null) {
    stderr.writeln('${parsed.error}\n$fyIssueUsage');
    exitCode = kFyExitBadInput;
    return;
  }
  exitCode = await runFyIssue(
    args,
    FyIssuerIo(
      readPassphrase: readPassphraseFromTerminal,
      out: stdout.writeln,
      err: stderr.writeln,
      confirm: confirmFromTerminal,
    ),
  );
}
