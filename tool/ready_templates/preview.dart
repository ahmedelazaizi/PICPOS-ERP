import 'dart:io';

/// The render tests that export a PDF per design when
/// `INVOICE_READY_PREVIEWS=1`: the sales set, then the revision-3 documents.
const _previewTests = [
  ('test/unit/ready_templates_render_test.dart', 'sample PDF fingerprint'),
  ('test/unit/ready_documents_render_test.dart', 'sample content, fingerprint'),
];

Future<void> main() async {
  final flutter = Platform.isWindows ? 'flutter.bat' : 'flutter';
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
