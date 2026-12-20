import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// SHA-256 of the file with CR bytes dropped: the main tree keeps some sources
/// with CRLF, the shim copies are stored with LF; the content must be the same.
String fileHash256(String path) => sha256
    .convert(File(path).readAsBytesSync().where((b) => b != 13).toList())
    .toString();

void main() {
  test('every shim source has the same content as the main lib/ file', () {
    final repoRoot = p.normalize(p.join(Directory.current.path, '..', '..'));
    final shim = p.join(Directory.current.path, 'shim', 'picpos_erp');
    final listed = File(p.join(shim, 'COPIED_FILES.txt'))
        .readAsLinesSync()
        .where((l) => l.trim().isNotEmpty)
        .toList();
    expect(listed, isNotEmpty);
    for (final rel in listed) {
      final original = p.join(repoRoot, rel);
      final copy = p.join(shim, rel);
      expect(File(original).existsSync(), isTrue, reason: original);
      expect(fileHash256(copy), fileHash256(original), reason: rel);
    }
    // Nothing else sneaks into the shim's lib/.
    final inLib = Directory(p.join(shim, 'lib'))
        .listSync(recursive: true)
        .whereType<File>()
        .map((f) => p.relative(f.path, from: shim).replaceAll('\\', '/'))
        .toSet();
    expect(inLib, listed.toSet());
  });
}
