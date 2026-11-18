// النسخ الاحتياطي يجب أن يكون لقطةً متسقةً كاملة حتى والكتابة جارية (H5).
//
// العيب (db_corruption_bulk_invoices.md §H5، وقياسه في
// .agents/qa/bulk_load_results_round2.md قسم «ج»): `createDatabaseBackup` كانت
// تنسخ ملف `.db` وحده بـ`File.copy` بعد `wal_checkpoint(TRUNCATE)` — فإن تعذّر التفريغ
// (قارئ آخر يمسك لقطة: busy) خرجت نسخةٌ **ناقصة** تُعرَض كناجحة، وإن كتب checkpoint تلقائي
// في `.db` أثناء النسخ خرجت نسخةٌ **ممزّقة** (database disk image is malformed).
// الإصلاح: لقطة `VACUUM INTO` على اتصال التطبيق نفسه (قراءة متسقة تشمل ما في الـWAL).
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/data_dir.dart';
import 'package:picpos_erp/data/database/backup_placement.dart';
import 'package:picpos_erp/data/database/connection_io.dart';
import 'package:picpos_erp/data/database/wal_checkpoint.dart';

class _Db extends GeneratedDatabase {
  _Db(File f)
      : super(NativeDatabase(f, setup: (d) {
          d.execute('PRAGMA journal_mode = WAL;');
          d.execute('PRAGMA wal_autocheckpoint = 0;'); // لا checkpoint تلقائي: الصفوف تبقى في WAL
        }));
  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];
  @override
  int get schemaVersion => 1;
}

Future<int> _count(File f) async {
  final db = _Db(f);
  try {
    final r = await db.customSelect('SELECT COUNT(*) c FROM t').getSingle();
    return r.data['c'] as int;
  } finally {
    await db.close();
  }
}

void main() {
  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('picpos_backup_snap_');
    DataDir.debugEnvironment = {'PICPOS_DATA_DIR': tmp.path};
  });
  tearDown(() {
    DataDir.debugEnvironment = null;
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  /// 5 صفوف في `.db` (بعد TRUNCATE)، ثم قارئٌ يمسك لقطةً، ثم 5 صفوف جديدة في WAL فقط ⇒
  /// `wal_checkpoint(TRUNCATE)` يرجع busy (الحالة الفعلية لنسخة الإقلاع التلقائية).
  Future<String?> backupWhileReaderHoldsSnapshot(
      Future<String?> Function(_Db live) doBackup) async {
    final dbPath = await getDatabasePath();
    final live = _Db(File(dbPath));
    addTearDown(live.close);
    await live.customStatement('CREATE TABLE t (x INTEGER)');
    for (var i = 1; i <= 5; i++) {
      await live.customStatement('INSERT INTO t VALUES (?)', [i]);
    }
    expect(await walCheckpointTruncate(live), isTrue);
    final reader = _Db(File(dbPath));
    addTearDown(reader.close);
    String? path;
    await reader.transaction(() async {
      await reader.customSelect('SELECT COUNT(*) c FROM t').get(); // يثبّت اللقطة
      for (var i = 6; i <= 10; i++) {
        await live.customStatement('INSERT INTO t VALUES (?)', [i]);
      }
      expect(await walCheckpointTruncate(live), isFalse,
          reason: 'التجربة تفترض busy (قارئ يمسك لقطة)');
      path = await doBackup(live);
    });
    return path;
  }

  test('النسخة تحوي كل الصفوف الملتزمة حتى لو تعذّر checkpoint (قارئ ممسك)', () async {
    final path = await backupWhileReaderHoldsSnapshot((live) => createDatabaseBackup(
          checkpoint: () => walCheckpointTruncate(live),
          snapshot: (dest) => vacuumIntoSnapshot(live, dest),
        ));
    expect(path, isNotNull);
    expect(await _count(File(path!)), 10,
        reason: 'لقطة متسقة تشمل ما في الـWAL، لا نسخة ناقصة');
  });

  test('requireCheckpoint (أداة التصفير) لا يعتمد على نجاح checkpoint حين تنجح اللقطة', () async {
    final path = await backupWhileReaderHoldsSnapshot((live) => createDatabaseBackup(
          checkpoint: () => walCheckpointTruncate(live),
          requireCheckpoint: true,
          snapshot: (dest) => vacuumIntoSnapshot(live, dest),
        ));
    expect(path, isNotNull, reason: 'اللقطة كاملة؛ لا داعي لإلغاء النسخة');
    expect(await _count(File(path!)), 10);
  });

  test('فشل اللقطة يرجع إلى المسار القديم (checkpoint + File.copy) ولا يُسقط النسخة', () async {
    final path = await backupWhileReaderHoldsSnapshot((live) => createDatabaseBackup(
          checkpoint: () => walCheckpointTruncate(live),
          snapshot: (dest) async => false,
        ));
    expect(path, isNotNull, reason: 'نسخة ناقصة أحسن من ولا نسخة (السلوك القديم)');
    expect(File(path!).existsSync(), isTrue);
  });

  test('snapshotViaReaderConnection: لقطة كاملة على اتصال مستقل رغم قارئ ممسك، وبلا .partial متبقٍّ',
      () async {
    final path = await backupWhileReaderHoldsSnapshot((live) => createDatabaseBackup(
          checkpoint: () => walCheckpointTruncate(live),
          requireCheckpoint: true,
          snapshot: snapshotViaReaderConnection,
        ));
    expect(path, isNotNull);
    expect(await _count(File(path!)), 10);
    expect(BackupDiagnostics.lastFailure, isNull);
    final names = Directory(File(path).parent.path).listSync().map((e) => e.path.split(Platform.pathSeparator).last);
    expect(names.where((n) => n.contains(backupPartialSuffix)), isEmpty);
  });

  /// نسخة تالفة (صفحة بيانات ممسوحة) تُرفض بعد النسخ، تُحذف، وتبقى النسخة السابقة السليمة.
  Future<void> corruptCopy(File src, String dst) async {
    await src.copy(dst);
    final b = File(dst).readAsBytesSync();
    for (var i = 4096; i < 8192 && i < b.length; i++) {
      b[i] = 0xFF;
    }
    File(dst).writeAsBytesSync(b);
  }

  test('نسخة ممزّقة تُرفض وتُحذف ولا تمسّ النسخة السابقة السليمة (فحص قبل الاعتماد)', () async {
    final dbPath = await getDatabasePath();
    final live = _Db(File(dbPath));
    addTearDown(live.close);
    await live.customStatement('CREATE TABLE t (x INTEGER)');
    for (var i = 1; i <= 5; i++) {
      await live.customStatement('INSERT INTO t VALUES (?)', [i]);
    }
    expect(await walCheckpointTruncate(live), isTrue);
    final good = await createDatabaseBackup(
        checkpoint: () => walCheckpointTruncate(live), snapshot: snapshotViaReaderConnection);
    expect(good, isNotNull);
    final goodBytes = File(good!).readAsBytesSync();
    await Future<void>.delayed(const Duration(milliseconds: 1100)); // اسم بطابع ثانية مختلف
    final bad = await createDatabaseBackup(
        checkpoint: () => walCheckpointTruncate(live), snapshot: null, debugCopyFile: corruptCopy);
    expect(bad, isNull, reason: 'النسخة الفاسدة لا تُعتمد');
    expect(BackupDiagnostics.lastFailure, isNotNull);
    final folder = File(good).parent;
    final names = folder.listSync().map((e) => e.path.split(Platform.pathSeparator).last).toList();
    expect(names.where((n) => n.contains(backupPartialSuffix)), isEmpty, reason: 'لا بقايا: $names');
    expect(names.where((n) => n.endsWith('.db')).length, 1, reason: 'النسخة السليمة السابقة فقط: $names');
    expect(File(good).readAsBytesSync(), goodBytes, reason: 'السابقة لم تُمسّ');
  });

  test('فشل اللقطة + نسخ ملف سليم ⇒ تُعتمد بعد الفحص (المسار الاحتياطي يعمل)', () async {
    final path = await backupWhileReaderHoldsSnapshot((live) => createDatabaseBackup(
          checkpoint: () => walCheckpointTruncate(live),
          snapshot: (dest) async => false,
        ));
    expect(path, isNotNull);
    expect(BackupDiagnostics.lastFailure, isNull);
  });

  test('cleanStalePartials يحذف .partial القديمة فقط', () async {
    final dir = Directory('${tmp.path}${Platform.pathSeparator}bk')..createSync();
    final old = File('${dir.path}${Platform.pathSeparator}pre_backup_x.db.partial')..writeAsStringSync('x');
    final fresh = File('${dir.path}${Platform.pathSeparator}pre_backup_y.db.partial')..writeAsStringSync('y');
    final good = File('${dir.path}${Platform.pathSeparator}pre_backup_z.db')..writeAsStringSync('z');
    old.setLastModifiedSync(DateTime.now().subtract(const Duration(hours: 2)));
    await cleanStalePartials(dir, 'pre_backup_');
    expect(old.existsSync(), isFalse);
    expect(fresh.existsSync(), isTrue);
    expect(good.existsSync(), isTrue);
  });

  test('بلا snapshot: السلوك القديم (يُوثَّق: ناقصة عند busy) — لا يتغيّر', () async {
    final path = await backupWhileReaderHoldsSnapshot((live) => createDatabaseBackup(
          checkpoint: () => walCheckpointTruncate(live),
        ));
    expect(path, isNotNull);
    expect(await _count(File(path!)), 5, reason: 'قارئ ممسك ⇒ File.copy تنسخ .db بلا الإطارات الجديدة');
  });
}
