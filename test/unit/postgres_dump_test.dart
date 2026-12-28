// MTOOL: on PostgreSQL the backup is pg_dump from the installation folder.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:picpos_erp/data/database/pg_config.dart';
import 'package:picpos_erp/services/maintenance/postgres_dump.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('picpos_pgdump_test_'));
  tearDown(() => root.deleteSync(recursive: true));

  test('the newest installed version comes first', () {
    for (final v in ['9.6', '16', '18', '17']) {
      Directory(p.join(root.path, 'PostgreSQL', v, 'bin'))
          .createSync(recursive: true);
    }
    final folders = postgresBinFolders(environment: {'ProgramFiles': root.path});
    expect([for (final d in folders) p.basename(d.parent.path)],
        ['18', '17', '16', '9.6']);
  });

  test('without pg_dump there is no backup, and the reason names it', () async {
    final bin = Directory(p.join(root.path, 'bin'))..createSync();
    final out = Directory(p.join(root.path, 'out'));
    await expectLater(
      dumpPostgres(const PostgresConfig(), binFolders: [bin], outputFolder: out),
      throwsA(isA<BackupUnavailable>()
          .having((e) => e.message, 'message', contains('pg_dump'))),
    );
    expect(out.existsSync(), isFalse);
  });
}
