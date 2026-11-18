// Edition gate B-1b: pure argument parsing for tool/license/issue_license.dart.
// Legacy usage `<private-key-path> <machine-id>` keeps working (edition=full).
// The issuer refuses locally any edition this build cannot enforce, so it never
// emits a key the app would reject.

import 'license_claims.dart';

class IssueArgs {
  const IssueArgs({
    required this.privateKeyPath,
    required this.machineId,
    this.edition = kEditionFull,
    this.modules = const [],
    this.licenseId,
  });
  final String privateKeyPath;
  final String machineId;
  final String edition;
  final List<String> modules;
  final String? licenseId;
}

const String issueUsage =
    'Usage: dart run tool/license/issue_license.dart <private-key-path> '
    '<machine-id> [--edition=full] [--modules=a,b] [--license-id=<id>]';

final RegExp _moduleIdPattern = RegExp(r'^[a-z][a-z0-9_]{0,31}$');

({IssueArgs? args, String? error}) parseIssueArgs(List<String> arguments) {
  final positional = <String>[];
  var edition = kEditionFull;
  var modules = <String>[];
  String? licenseId;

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
                '(supported: ${kSupportedEditionsRc1.join(", ")})',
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
      default:
        return (args: null, error: 'unknown option $name');
    }
  }

  if (positional.length != 2) {
    return (args: null, error: 'expected <private-key-path> <machine-id>');
  }
  return (
    args: IssueArgs(
      privateKeyPath: positional[0],
      machineId: positional[1],
      edition: edition,
      modules: modules,
      licenseId: licenseId,
    ),
    error: null,
  );
}
