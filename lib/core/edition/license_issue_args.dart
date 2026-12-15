// Edition gate B-1b: pure argument parsing for tool/license/issue_license.dart.
// LITE-3c (d-5): `--edition` is MANDATORY. There is no default edition, so a
// "full" licence can never be issued by forgetting a flag. The old two-argument
// usage `<private-key-path> <machine-id>` is refused with a usage message.
// The issuer refuses locally any edition this build cannot enforce, so it never
// emits a key the app would reject.

import 'license_claims.dart';

class IssueArgs {
  const IssueArgs({
    required this.privateKeyPath,
    required this.machineId,
    required this.edition,
    this.modules = const [],
    this.licenseId,
    this.ledgerPath,
  });
  final String privateKeyPath;
  final String machineId;
  final String edition;
  final List<String> modules;
  final String? licenseId;

  /// Optional override of the issued-licences ledger file. Null = the default
  /// file beside the private key (see tool/license/issue_license_support.dart).
  final String? ledgerPath;
}

const String issueUsage =
    'Usage: dart run tool/license/issue_license.dart <private-key-path> '
    '<machine-id> --edition=<lite|full> [--modules=a,b] [--license-id=<id>] '
    '[--ledger=<file>]\n'
    'الاستعمال: dart run tool/license/issue_license.dart <مسار-المفتاح-الخاص> '
    '<رقم-الجهاز> --edition=<lite|full> [--modules=a,b] [--license-id=<id>] '
    '[--ledger=<ملف>]\n'
    '--edition is required (lite or full); there is no default. / '
    'الخيار --edition إلزامي (lite أو full) ولا توجد قيمة افتراضية.';

const String _missingEditionError =
    'missing required option --edition=<lite|full> / '
    'الخيار --edition مطلوب ولا توجد قيمة افتراضية';

final RegExp _moduleIdPattern = RegExp(r'^[a-z][a-z0-9_]{0,31}$');

({IssueArgs? args, String? error}) parseIssueArgs(List<String> arguments) {
  final positional = <String>[];
  String? edition;
  var modules = <String>[];
  String? licenseId;
  String? ledgerPath;

  for (final a in arguments) {
    if (!a.startsWith('--')) {
      positional.add(a);
      continue;
    }
    final eq = a.indexOf('=');
    final name = eq < 0 ? a : a.substring(0, eq);
    final value = eq < 0 ? '' : a.substring(eq + 1);
    switch (name) {
      case '--edition':
        if (!kSupportedEditionsRc1.contains(value)) {
          return (
            args: null,
            error: 'edition "$value" is not supported by this build '
                '(supported: ${kSupportedEditionsRc1.join(", ")}) / '
                'الإصدار "$value" غير مدعوم في هذا البناء',
          );
        }
        edition = value;
      case '--modules':
        modules = value.isEmpty ? <String>[] : value.split(',');
        if (modules.length > kMaxLicenseModules ||
            modules.toSet().length != modules.length ||
            !modules.every(_moduleIdPattern.hasMatch)) {
          return (args: null, error: 'invalid --modules list');
        }
      case '--license-id':
        if (value.isEmpty || value.length > kMaxLicenseIdLength) {
          return (args: null, error: 'invalid --license-id');
        }
        licenseId = value;
      case '--ledger':
        if (value.isEmpty) return (args: null, error: 'invalid --ledger');
        ledgerPath = value;
      default:
        return (args: null, error: 'unknown option $name');
    }
  }

  if (positional.length != 2) {
    return (args: null, error: 'expected <private-key-path> <machine-id>');
  }
  if (edition == null) {
    return (args: null, error: _missingEditionError);
  }
  return (
    args: IssueArgs(
      privateKeyPath: positional[0],
      machineId: positional[1],
      edition: edition,
      modules: modules,
      licenseId: licenseId,
      ledgerPath: ledgerPath,
    ),
    error: null,
  );
}
