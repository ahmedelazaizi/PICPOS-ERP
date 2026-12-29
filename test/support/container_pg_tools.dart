// أدوات PostgreSQL من حاوية الاختبار: هذا الجهاز بلا تثبيت PostgreSQL، فتُمرَّر
// أوامر البرنامج نفسها (`postgres_dump.dart`) إلى `docker exec`.
import 'dart:io';

import 'package:path/path.dart' as p;

const _container = 'picpos-cloud-test-postgres-1';

/// يصلح لـ`debugPgToolRunner`. الملفات تُنقل بين الجهاز والحاوية، والاتصال من
/// داخلها، فلا يلزم المضيف ولا المنفذ ولا ملف كلمة المرور.
Future<ProcessResult> containerPgTool(
    String tool, List<String> args, Map<String, String> environment) async {
  final inside = '/tmp/picpos_bkp_${DateTime.now().microsecondsSinceEpoch}';
  const there = '$_container:';
  final out = <String>[];
  String? target, source;
  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    if (a == '--host' || a == '--port') {
      i++;
    } else if (a == '--file') {
      target = args[++i];
      out.addAll(['--file', inside]);
    } else if (p.isAbsolute(a) && File(a).existsSync()) {
      source = a;
      out.add(inside);
    } else {
      out.add(a);
    }
  }
  if (source != null) await _docker(['cp', source, '$there$inside']);
  final result =
      await Process.run('docker', ['exec', _container, tool, ...out]);
  if (target != null && result.exitCode == 0) {
    await _docker(['cp', '$there$inside', target]);
  }
  await Process.run('docker', ['exec', _container, 'rm', '-f', inside]);
  return result;
}

Future<void> _docker(List<String> args) async {
  final r = await Process.run('docker', args);
  if (r.exitCode != 0) throw StateError('docker ${args.first}: ${r.stderr}');
}
