// النسخة الاحتياطية بـ`VACUUM INTO` على SQLCipher **الحقيقي** (H5): الملف الناتج لازم يكون
// مشفَّراً بالمفتاح نفسه (لا نصّاً صريحاً)، ويفتح به، ويرفضه مفتاح خاطئ، ويشمل ما في الـWAL،
// وتبقى `createDatabaseBackup(snapshot:)` سليمة من البداية للنهاية على قاعدة مشفَّرة.
//
// يعمل فقط حين يكون المحرّك المحمَّل SQLCipher (انظر test/helpers/sqlcipher_real.dart):
//   powershell -File tool\run_sqlcipher_tests.ps1 test/integration/backup_snapshot_real_test.dart
//   (أو tool\qa\with_sqlcipher.ps1 flutter test ...). بدونه يُتخطّى بوضوح.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/data_dir.dart';
import 'package:picpos_erp/data/database/backup_placement.dart';
import 'package:picpos_erp/data/database/backup_verify.dart';
import 'package:picpos_erp/data/database/connection_io.dart';
import 'package:picpos_erp/data/database/wal_checkpoint.dart';
import 'package:picpos_erp/services/db_key_types.dart';

import '../helpers/sqlcipher_real.dart';

class _KeyedDb extends GeneratedDatabase {
  _KeyedDb(File f, DbKey key)
      : super(NativeDatabase(f, setup: (d) {
          d.execute('PRAGMA key = ${key.pragmaLiteral};');
          d.execute('PRAGMA journal_mode = WAL;');
          d.execute('PRAGMA wal_autocheckpoint = 0;'); // الصفوف تبقى في WAL
        }));
  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];
  @override
  int get schemaVersion => 1;
}

Future<int> _countWithKey(File f, DbKey key) async {
  final db = _KeyedDb(f, key);
  try {
    return (await db.customSelect('SELECT COUNT(*) c FROM t').getSingle()).data['c'] as int;
  } finally {
    await db.close();
  }
}

void main() {
  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('picpos_snap_real_');
    DataDir.debugEnvironment = {'PICPOS_DATA_DIR': tmp.path};
  });
  tearDown(() {
    DataDir.debugEnvironment = null;
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  final keys = <String, DbKey>{
    'rawV2 (x\'..\')': DbKey.raw('0123456789abcdef' * 4),
    'legacy passphrase': const DbKey(DbKeyKind.legacyDerived, 'a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f90'),
  };

  for (final e in keys.entries) {
    test('VACUUM INTO مشفَّر بالمفتاح نفسه وكامل (${e.key})', () async {
      if (!await requireSqlCipher()) return;
      final key = e.value;
      final dbPath = await getDatabasePath();
      final live = _KeyedDb(File(dbPath), key);
      addTearDown(live.close);
      await live.customStatement('CREATE TABLE t (x INTEGER)');
      for (var i = 1; i <= 5; i++) {
        await live.customStatement('INSERT INTO t VALUES (?)', [i]);
      }
      expect(await walCheckpointTruncate(live), isTrue);
      for (var i = 6; i <= 10; i++) {
        await live.customStatement('INSERT INTO t VALUES (?)', [i]); // في WAL فقط
      }

      // الإنتاج: اللقطة على اتصال قراءة مستقل بالمفتاح نفسه + فحص كامل قبل الاعتماد.
      debugSetBackupKey(key);
      addTearDown(() => debugSetBackupKey(null));
      final path = await createDatabaseBackup(
        checkpoint: () => walCheckpointTruncate(live),
        snapshot: snapshotViaReaderConnection,
      );
      expect(path, isNotNull, reason: BackupDiagnostics.lastFailure);
      final backup = File(path!);
      expect(looksPlain(backup), isFalse,
          reason: 'VACUUM INTO على SQLCipher لا يجوز أن ينتج SQLite نصّاً صريحاً');
      expect(await _countWithKey(backup, key), 10, reason: 'يفتح بالمفتاح نفسه ويشمل صفوف الـWAL');

      // مفتاح خاطئ يُرفض.
      final wrong = DbKey.raw('fedcba9876543210' * 4);
      await expectLater(_countWithKey(backup, wrong), throwsA(anything));
      // وبلا مفتاح أصلاً يُرفض.
      final plain = GeneratedDatabaseNoKey(backup);
      await expectLater(plain.run(), throwsA(anything));
    });
  }
  _verifyTests();
}

void _verifyTests() {
  late Directory tmp2;
  setUp(() {
    tmp2 = Directory.systemTemp.createTempSync('picpos_verify_real_');
    DataDir.debugEnvironment = {'PICPOS_DATA_DIR': tmp2.path};
  });
  tearDown(() {
    DataDir.debugEnvironment = null;
    try {
      tmp2.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('verifyBackupFile على SQLCipher: سليمة تمرّ؛ مفتاح خاطئ/نص صريح/صفحة تالفة تُرفض', () async {
    if (!await requireSqlCipher()) return;
    final key = DbKey.raw('0123456789abcdef' * 4);
    final f = File('${tmp2.path}${Platform.pathSeparator}k.db');
    final live = _KeyedDb(f, key);
    addTearDown(live.close);
    await live.customStatement('CREATE TABLE t (x INTEGER, pad BLOB)');
    for (var i = 0; i < 300; i++) {
      await live.customStatement('INSERT INTO t VALUES (?, randomblob(2000))', [i]);
    }
    expect(await walCheckpointTruncate(live), isTrue);
    final snap = '${tmp2.path}${Platform.pathSeparator}snap.db';
    expect(await snapshotViaReaderConnectionFor(f.path, snap, key), isNull);
    expect(await verifyBackupFile(snap, key: key), isNull, reason: 'سليمة بالمفتاح الصحيح');
    expect(await verifyBackupFile(snap, key: DbKey.raw('fedcba9876543210' * 4)), isNotNull);
    // تلف صفحة مشفَّرة (يكسر HMAC): يُرفض بـ cipher_integrity_check أو فشل الفتح/القراءة.
    final bytes = File(snap).readAsBytesSync();
    final badPath = '${tmp2.path}${Platform.pathSeparator}torn.db';
    final b2 = List<int>.from(bytes);
    for (var i = 4096 * 3; i < 4096 * 3 + 64; i++) {
      b2[i] ^= 0xFF;
    }
    File(badPath).writeAsBytesSync(b2);
    final why = await verifyBackupFile(badPath, key: key);
    expect(why, isNotNull, reason: 'صفحة مشفَّرة تالفة يجب ألا تُعتمد');
    // نسخة نص صريح (محرّك بلا تشفير) مع أن المفتاح مطلوب ⇒ تُرفض.
    final plainPath = '${tmp2.path}${Platform.pathSeparator}plain.db';
    final p = GeneratedDatabaseNoKey(File(plainPath));
    await p.customStatement('CREATE TABLE t (x INTEGER)');
    await p.close();
    // (المحرّك SQLCipher: ملف بلا مفتاح يُكتب نصًّا صريحًا.)
    expect(looksPlain(File(plainPath)), isTrue);
    expect(await verifyBackupFile(plainPath, key: key), contains('نصٌّ صريح'));
  });
}

/// لقطة من [src] إلى [dest] بالمفتاح [key] (يغلّف vacuumIntoOnReaderConnection مباشرةً).
Future<String?> snapshotViaReaderConnectionFor(String src, String dest, DbKey key) =>
    vacuumIntoOnReaderConnection(src, dest, key: key);

/// فتحٌ بلا `PRAGMA key` (ملف مشفَّر ⇒ يجب أن يفشل).
class GeneratedDatabaseNoKey extends GeneratedDatabase {
  GeneratedDatabaseNoKey(File f) : super(NativeDatabase(f));
  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];
  @override
  int get schemaVersion => 1;
  Future<void> run() async {
    try {
      await customSelect('SELECT COUNT(*) c FROM t').get();
    } finally {
      await close();
    }
  }
}
