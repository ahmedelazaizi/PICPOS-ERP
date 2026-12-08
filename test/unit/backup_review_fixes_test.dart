// إصلاح ملاحظات مراجعة خارجية على تعديلات «تلف قاعدة البيانات»
// (.agents/qa/review_db_hardening.md): C1 نسخة ما قبل الترحيل، M1 تسلسل النسخ، M2 تسجيل الفشل.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/data_dir.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/backup_placement.dart';
import 'package:picpos_erp/data/database/connection_io.dart';
import 'package:picpos_erp/data/database/pre_migration_backup.dart';
import 'package:picpos_erp/data/database/wal_checkpoint.dart';

class _Db extends GeneratedDatabase {
  _Db(File f)
      : super(NativeDatabase(f, setup: (d) {
          d.execute('PRAGMA journal_mode = WAL;');
          d.execute('PRAGMA wal_autocheckpoint = 0;'); // لا checkpoint تلقائي: الصفوف تبقى في WAL
          d.execute('PRAGMA busy_timeout = 60000;'); // كالإنتاج
        }));
  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];
  @override
  int get schemaVersion => 1;
}

Future<List<String>> _values(File f) async {
  final db = _Db(f);
  try {
    final r = await db.customSelect('SELECT s FROM t ORDER BY x').get();
    return r.map((e) => e.data['s'] as String).toList();
  } finally {
    await db.close();
  }
}

/// يحاكي الملف الخام الممزَّق بعد قتل العملية في منتصف checkpoint (مُثبَت في
/// bulk_load_results_round2.md قسم «ح»): صفحات في `.db` مصفَّرة بينما نسختها الصحيحة في `-wal`.
/// القاعدة الحيّة سليمة (القراءة تمرّ عبر الـWAL)، أما `File.copy` للـ`.db` وحده فتالفة.
void _tearRawPagesThatLiveInWal(String dbPath) {
  final wal = File('$dbPath-wal').readAsBytesSync();
  final pageSize = ByteData.sublistView(wal).getUint32(8);
  final raw = File(dbPath).openSync(mode: FileMode.append);
  try {
    final pages = <int>{};
    for (var off = 32; off + 24 + pageSize <= wal.length; off += 24 + pageSize) {
      pages.add(ByteData.sublistView(wal).getUint32(off));
    }
    final len = raw.lengthSync();
    final zeros = Uint8List(pageSize);
    var torn = 0;
    for (final pg in pages) {
      if (pg == 1) continue; // ترويسة القاعدة تبقى
      final at = (pg - 1) * pageSize;
      if (at + pageSize > len) continue;
      raw.setPositionSync(at);
      raw.writeFromSync(zeros);
      torn++;
    }
    expect(torn, greaterThan(0), reason: 'التجربة تحتاج صفحات ممزَّقة فعلاً');
  } finally {
    raw.closeSync();
  }
}

void main() {
  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('picpos_backup_review_');
    DataDir.debugEnvironment = {'PICPOS_DATA_DIR': tmp.path};
    DiagnosticLogger.enableTestMode();
  });
  tearDown(() {
    DataDir.debugEnvironment = null;
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  /// قاعدة فيها 400 صفّ مفرَّغة في `.db`، ثم تعديلها كلها (إطارات في WAL فقط)، ثم تمزيق الخام.
  Future<_Db> tornLiveDb() async {
    final dbPath = await getDatabasePath();
    final live = _Db(File(dbPath));
    addTearDown(live.close);
    await live.customStatement('CREATE TABLE t (x INTEGER PRIMARY KEY, s TEXT)');
    await live.transaction(() async {
      for (var i = 1; i <= 400; i++) {
        await live.customStatement('INSERT INTO t VALUES (?, ?)', [i, 'row-$i-${'p' * 40}']);
      }
    });
    expect(await walCheckpointTruncate(live), isTrue);
    await live.customStatement("UPDATE t SET s = s || '-v2'");
    _tearRawPagesThatLiveInWal(dbPath);
    // القاعدة الحيّة ما زالت سليمة (تقرأ من الـWAL).
    final ok = await live.customSelect('PRAGMA integrity_check').getSingle();
    expect(ok.data.values.first, 'ok');
    return live;
  }

  group('C1: نسخة ما قبل الترحيل', () {
    test('السلوك القديم (بلا لقطة) يفشل على ملف خام ممزَّق مع WAL سليم — يوثّق العيب', () async {
      await tornLiveDb();
      final old = await createDatabaseBackup();
      expect(old, isNull, reason: 'File.copy للـ.db الممزَّق وحده مرفوض بالفحص');
      expect(BackupDiagnostics.lastFailure, isNotNull);
    });

    test('takePreMigrationBackup: لقطة القارئ المستقل تُنتج نسخة كاملة رغم تمزّق الخام', () async {
      final live = await tornLiveDb();
      final path = await takePreMigrationBackup(live);
      expect(path, isNotNull, reason: BackupDiagnostics.lastFailure);
      final v = await _values(File(path!));
      expect(v.length, 400);
      expect(v.every((s) => s.endsWith('-v2')), isTrue, reason: 'يشمل ما في الـWAL');
    });

    test('فشل اللقطة ⇒ checkpoint ثم نسخ مفحوص يشفي الخام (لا يرفض الترحيل)', () async {
      final live = await tornLiveDb();
      final path = await takePreMigrationBackup(live, snapshot: (dest) async => false);
      expect(path, isNotNull, reason: BackupDiagnostics.lastFailure);
      final v = await _values(File(path!));
      expect(v.length, 400);
      expect(v.every((s) => s.endsWith('-v2')), isTrue);
      final log = DiagnosticLogger.testLog.join('\n');
      expect(log, contains('MIGRATION-BACKUP'), reason: 'التراجع إلى المسار الاحتياطي يُسجَّل');
    });
  });

  group('M1: تسلسل النسخ داخل العملية', () {
    test('نسختان متزامنتان لا تتداخلان وتنجحان باسمين مختلفين', () async {
      final dbPath = await getDatabasePath();
      final live = _Db(File(dbPath));
      addTearDown(live.close);
      await live.customStatement('CREATE TABLE t (x INTEGER PRIMARY KEY, s TEXT)');
      await live.customStatement("INSERT INTO t VALUES (1, 'a')");
      var active = 0, maxActive = 0;
      Future<bool> slowSnapshot(String dest) async {
        active++;
        maxActive = math.max(maxActive, active);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        final ok = await vacuumIntoSnapshot(live, dest);
        active--;
        return ok;
      }

      final results = await Future.wait([
        createDatabaseBackup(snapshot: slowSnapshot),
        createDatabaseBackup(snapshot: slowSnapshot),
      ]);
      expect(results[0], isNotNull);
      expect(results[1], isNotNull);
      expect(results[0], isNot(results[1]));
      expect(maxActive, 1, reason: 'قفل داخل العملية: لا لقطتان معاً');
    });

    test('فشل إحداهما لا يترك القفل محجوزاً', () async {
      final dbPath = await getDatabasePath();
      final live = _Db(File(dbPath));
      addTearDown(live.close);
      await live.customStatement('CREATE TABLE t (x INTEGER PRIMARY KEY, s TEXT)');
      final first = createDatabaseBackup(snapshot: (d) async => throw StateError('boom'), checkpoint: () async => false, requireCheckpoint: true);
      final second = createDatabaseBackup(snapshot: (d) => vacuumIntoSnapshot(live, d));
      expect(await first, isNull);
      expect(await second, isNotNull);
    });

    test('checkpoint في مسار الرجوع لا يجمّد الاتصال الوحيد: مهلة انتظار قصيرة ثم تُعاد المهلة', () async {
      final dbPath = await getDatabasePath();
      final live = _Db(File(dbPath));
      addTearDown(live.close);
      await live.customStatement('CREATE TABLE t (x INTEGER PRIMARY KEY, s TEXT)');
      await live.customStatement("INSERT INTO t VALUES (1, 'a')");
      final reader = _Db(File(dbPath));
      addTearDown(reader.close);
      late bool flushed;
      late int elapsed;
      late Object? timeoutAfter;
      await reader.transaction(() async {
        await reader.customSelect('SELECT COUNT(*) c FROM t').get(); // قارئ ممسك لقطة
        await live.customStatement("INSERT INTO t VALUES (2, 'b')");
        final sw = Stopwatch()..start();
        flushed = await walCheckpointTruncate(live, busyWait: const Duration(milliseconds: 400));
        elapsed = sw.elapsedMilliseconds;
        timeoutAfter = (await live.customSelect('PRAGMA busy_timeout').getSingle()).data.values.first;
      });
      expect(flushed, isFalse);
      expect(elapsed, lessThan(8000), reason: 'كان ينتظر busy_timeout كاملاً (60s)');
      expect(timeoutAfter, 60000, reason: 'تُستعاد مهلة الإنتاج بعد المحاولة');
    }, timeout: const Timeout(Duration(seconds: 40)));
  });

  group('M2: فشل فحص النسخة يُسجَّل', () {
    test('رفض نسخة بالفحص يكتب في السجل التشخيصي (BACKUP) مع السبب', () async {
      final dbPath = await getDatabasePath();
      final live = _Db(File(dbPath));
      addTearDown(live.close);
      await live.customStatement('CREATE TABLE t (x INTEGER PRIMARY KEY, s TEXT)');
      for (var i = 1; i <= 300; i++) {
        await live.customStatement('INSERT INTO t VALUES (?, ?)', [i, 'r' * 60]);
      }
      expect(await walCheckpointTruncate(live), isTrue);
      Future<void> corrupt(File src, String dst) async {
        await src.copy(dst);
        final b = File(dst).readAsBytesSync();
        for (var i = 4096; i < 8192 && i < b.length; i++) {
          b[i] = 0xFF;
        }
        File(dst).writeAsBytesSync(b);
      }

      final bad = await createDatabaseBackup(snapshot: null, debugCopyFile: corrupt);
      expect(bad, isNull);
      final entries = DiagnosticLogger.testLog.where((l) => l.contains('[BACKUP]')).toList();
      expect(entries, isNotEmpty, reason: 'لا أثر للفشل في السجل التشخيصي');
      expect(entries.join('\n'), contains(BackupDiagnostics.lastFailure!.split('\n').first));
    });
  });
}
