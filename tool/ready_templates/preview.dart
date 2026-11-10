import 'dart:io';

/// The render tests that export a PDF per design when
/// `INVOICE_READY_PREVIEWS=1`: the sales set, then the revision-3 documents.
const _previewTests = [
  ('test/unit/ready_templates_render_test.dart', 'sample PDF fingerprint'),
  ('test/unit/ready_documents_render_test.dart', 'sample content, fingerprint'),
  // Cash-customer / bare-company variants → D:\qa\template-previews\empty-blocks\
  (
    'test/unit/ready_empty_blocks_previews_test.dart',
    'cash customer prints no customer card',
  ),
  // A4/A5 payment card (unpaid / cash only / full) and the statements (empty
  // vs full extras, empty party) -> D:\qa\template-previews\collapse2\
  ('test/unit/ready_collapse_previews_test.dart', 'closes up on its rows'),
  ('test/unit/ready_collapse_previews_test.dart', 'leave no frame'),
];

/// `--themes`: the colour-theme previews (A4/A5/80/58 in three accents) go to
/// `D:\qa\template-previews\themes\` instead.
const _themeTest = 'test/unit/ready_theme_previews_test.dart';

Future<void> main(List<String> args) async {
  final flutter = Platform.isWindows ? 'flutter.bat' : 'flutter';
  if (args.contains('--themes')) {
    final run = await Process.start(
      flutter,
      ['test', _themeTest],
      mode: ProcessStartMode.inheritStdio,
      runInShell: Platform.isWindows,
      environment: {'INVOICE_THEME_PREVIEWS': '1'},
    );
    exitCode = await run.exitCode;
    if (exitCode == 0) {
      stdout.writeln(r'Theme previews: D:\qa\template-previews\themes\');
    }
    return;
  }
  for (final (file, name) in _previewTests) {
    final preview = await Process.start(
      flutter,
      ['test', file, '--plain-name', name],
      mode: ProcessStartMode.inheritStdio,
      runInShell: Platform.isWindows,
      environment: {'INVOICE_READY_PREVIEWS': '1'},
    );
    exitCode = await preview.exitCode;
    if (exitCode != 0) return;
  }
  stdout.writeln(r'PDF previews: D:\qa\template-previews\');
}
