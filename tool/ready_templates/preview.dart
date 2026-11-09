import 'dart:io';

Future<void> main() async {
  final flutter = Platform.isWindows ? 'flutter.bat' : 'flutter';
  final preview = await Process.start(
    flutter,
    [
      'test',
      'test/unit/ready_templates_render_test.dart',
      '--plain-name',
      'sample PDF fingerprint and owner preview',
    ],
    mode: ProcessStartMode.inheritStdio,
    runInShell: Platform.isWindows,
    environment: {'INVOICE_READY_PREVIEWS': '1'},
  );
  exitCode = await preview.exitCode;
  if (exitCode == 0) stdout.writeln(r'PDF previews: D:\qa\template-previews\');
}
