// Issues a PP2 licence key. `--edition=<lite|full>` is mandatory (no default).
// Every issue is appended to a ledger beside the private key file, outside any
// git tree (see issue_license_support.dart). Exit codes: 0 ok, 64 bad
// arguments, 65 bad key file, 74 ledger I/O, 77 ledger inside a repo.
import 'dart:io';

import 'package:picpos_erp/core/edition/license_issue_args.dart';

import 'issue_license_support.dart';

Future<void> main(List<String> arguments) async {
  final parsed = parseIssueArgs(arguments);
  final args = parsed.args;
  if (args == null) {
    stderr.writeln('${parsed.error}\n$issueUsage');
    exitCode = kIssueExitBadInput;
    return;
  }
  exitCode = await runIssueLicense(
    args,
    IssueLicenseIo(out: stdout.writeln, err: stderr.writeln),
  );
}
