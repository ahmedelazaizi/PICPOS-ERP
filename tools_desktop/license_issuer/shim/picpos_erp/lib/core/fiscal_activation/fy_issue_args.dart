// FYA-A: pure argument parsing for the fiscal-year activation issuer tools
// (tool/license/generate_fya_keypair.dart and issue_fy_activation.dart).
// Same style as core/edition/license_issue_args.dart. No I/O here: path rules
// that need the file system (outside any git tree) live in the tools.

import 'fy_activation_code.dart';

// Exit codes shared with issuer_tool_spec.md section 3.
const int kFyExitOk = 0;
const int kFyExitBadInput = 64;
const int kFyExitDecryptFailed = 65;
const int kFyExitSelfCheckFailed = 70;
const int kFyExitIoFailed = 74;
const int kFyExitInsideRepo = 77;

/// Smallest passphrase accepted when a key file is created (characters).
const int kFyMinPassphraseLength = 16;

/// Date window of the fiscal-year date picker (design: issuer_tool_spec.md).
final DateTime kFyIssueMinStart = DateTime.utc(2020, 1, 1);
final DateTime kFyIssueMaxStart = DateTime.utc(2050, 12, 31);

/// A start date further than this from today needs a typed confirmation.
const int kFyFarStartDays = 400;

const int kFyMaxCompanyLength = 120;

class FyKeygenArgs {
  const FyKeygenArgs({required this.kid, required this.outPath});
  final int kid;
  final String outPath;
}

class FyIssueArgs {
  const FyIssueArgs({
    required this.keyPath,
    required this.machineId,
    required this.fyStart,
    required this.company,
    this.ledgerPath,
  });
  final String keyPath;

  /// Canonical: 16 upper-case hex characters.
  final String machineId;

  /// UTC calendar date.
  final DateTime fyStart;

  /// Free text for the ledger only. It never enters the code.
  final String company;

  /// Null = next to the key file (decided by the tool).
  final String? ledgerPath;
}

const String keygenUsage =
    'Usage: dart run tool/license/generate_fya_keypair.dart '
    '--kid <1..15> --out <path outside any git repository>\\fy_key_<kid>.enc';

const String fyIssueUsage =
    'Usage: dart run tool/license/issue_fy_activation.dart --key <file.enc> '
    '--machine-id <16 hex> --fy-start YYYY-MM-DD --company "<name>" '
    '[--ledger <file.csv>]';

typedef _Options = ({Map<String, String>? values, String? error});

_Options _collect(List<String> arguments, Set<String> known) {
  final values = <String, String>{};
  var i = 0;
  while (i < arguments.length) {
    final a = arguments[i];
    if (!a.startsWith('--')) {
      return (values: null, error: 'unexpected argument "$a"');
    }
    final eq = a.indexOf('=');
    final name = eq < 0 ? a : a.substring(0, eq);
    if (!known.contains(name)) {
      return (values: null, error: 'unknown option $name');
    }
    if (values.containsKey(name)) {
      return (values: null, error: 'duplicate option $name');
    }
    String value;
    if (eq >= 0) {
      value = a.substring(eq + 1);
    } else {
      if (i + 1 >= arguments.length) {
        return (values: null, error: 'option $name needs a value');
      }
      value = arguments[++i];
    }
    values[name] = value;
    i++;
  }
  return (values: values, error: null);
}

({FyKeygenArgs? args, String? error}) parseFyKeygenArgs(List<String> arguments) {
  final o = _collect(arguments, {'--kid', '--out'});
  final v = o.values;
  if (v == null) return (args: null, error: o.error);
  final kidText = v['--kid'];
  final out = v['--out'];
  if (kidText == null || out == null) {
    return (args: null, error: '--kid and --out are required');
  }
  final kid = RegExp(r'^\d{1,2}$').hasMatch(kidText) ? int.parse(kidText) : -1;
  if (kid < 1 || kid > 15) {
    return (args: null, error: '--kid must be an integer in 1..15');
  }
  if (out.trim().isEmpty || out.contains('\u0000')) {
    return (args: null, error: 'invalid --out');
  }
  return (args: FyKeygenArgs(kid: kid, outPath: out), error: null);
}

({FyIssueArgs? args, String? error}) parseFyIssueArgs(List<String> arguments) {
  final o = _collect(
    arguments,
    {'--key', '--machine-id', '--fy-start', '--company', '--ledger'},
  );
  final v = o.values;
  if (v == null) return (args: null, error: o.error);
  for (final required in ['--key', '--machine-id', '--fy-start', '--company']) {
    if (!v.containsKey(required)) {
      return (args: null, error: '$required is required');
    }
  }

  final key = v['--key']!;
  if (key.trim().isEmpty || key.contains('\u0000')) {
    return (args: null, error: 'invalid --key');
  }

  final machineId = normalizeFyMachineId(v['--machine-id']!);
  if (machineId == null) {
    return (
      args: null,
      error: '--machine-id must be 16 hexadecimal characters '
          '(dashes and spaces are allowed)',
    );
  }

  final fyStart = parseFyStartDate(v['--fy-start']!);
  if (fyStart == null) {
    return (
      args: null,
      error: '--fy-start must be a real date YYYY-MM-DD between 2020-01-01 '
          'and 2050-12-31',
    );
  }

  final company = v['--company']!.trim();
  if (company.isEmpty ||
      company.runes.length > kFyMaxCompanyLength ||
      RegExp(r'[\u0000-\u001F\u007F\u0085\u2028\u2029]').hasMatch(company)) {
    return (
      args: null,
      error: '--company must be 1..$kFyMaxCompanyLength characters '
          'without control characters or line breaks',
    );
  }

  final ledger = v['--ledger'];
  if (ledger != null && (ledger.trim().isEmpty || ledger.contains('\u0000'))) {
    return (args: null, error: 'invalid --ledger');
  }

  return (
    args: FyIssueArgs(
      keyPath: key,
      machineId: machineId,
      fyStart: fyStart,
      company: company,
      ledgerPath: ledger,
    ),
    error: null,
  );
}

/// Strict `YYYY-MM-DD`, a real calendar date inside the allowed window.
DateTime? parseFyStartDate(String input) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(input);
  if (m == null) return null;
  final y = int.parse(m.group(1)!);
  final mo = int.parse(m.group(2)!);
  final d = int.parse(m.group(3)!);
  final date = DateTime.utc(y, mo, d);
  if (date.year != y || date.month != mo || date.day != d) return null;
  if (date.isBefore(kFyIssueMinStart) || date.isAfter(kFyIssueMaxStart)) {
    return null;
  }
  return date;
}

/// Reasons to ask the operator for a typed `y` before issuing.
List<String> fyStartWarnings(DateTime fyStart, DateTime nowUtc) {
  final warnings = <String>[];
  if (fyStart.day != 1) {
    warnings.add('the fiscal year does not start on the first of a month');
  }
  final today = DateTime.utc(nowUtc.year, nowUtc.month, nowUtc.day);
  if (fyStart.difference(today).inDays.abs() > kFyFarStartDays) {
    warnings.add('the start date is more than $kFyFarStartDays days from today');
  }
  return warnings;
}
