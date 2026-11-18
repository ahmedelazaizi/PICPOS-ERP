// bulk_writer.dart — الكاتب في اختبار L3 (قتل العملية أثناء الكتابة).
//
// ⚠️ لماذا يُشغَّل بـ`flutter test` لا `dart run`؟ لأن AppDatabase يستورد
// package:flutter (dart:ui)، وتشغيله بـ`dart run` يفشل في الترجمة (جُرّب:
// "Dart library 'dart:ui' is not available on this platform"). عملية
// flutter_tester عملية نظام مستقلة يقتلها السكربت الأب، وهذا يحقق نية L3.
//
//   flutter test tool/qa/bulk_writer.dart --no-pub      (يشغّله run_kill_loop.ps1)
//
// متغيرات البيئة:
//   QA_DB_FILE   مسار ملف SQLite (تحت D:\qa\db_corruption\<ts>\)   [إلزامي]
//   QA_OUT_DIR   مجلد السجلات (ok.log / progress.log / check_<n>.json / ready_<n>)
//   QA_ITER      رقم الجولة
//   QA_MODE      init | write | verify
//   QA_W_MIN / QA_W_MAX   أسطر الفاتورة (100..800)
//   QA_PRODUCTS  عدد المنتجات (800)
//
// كل جولة تبدأ بفتح القاعدة (وهنا يجري تعافي WAL بعد القتل السابق) ثم تفحص:
// integrity_check + foreign_key_check + الثوابت + أن كل فاتورة أبلغ بنجاحها
// (ok.log) موجودة فعلاً. ثم (في write) تكتب فواتير كبيرة في حلقة حتى تُقتل.
// بلا SQLCipher. لا يمس lib/.
// ignore_for_file: avoid_dynamic_calls
@Tags(['qa', 'load'])
library;

import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/data_dir.dart';
import 'package:picpos_erp/data/database/backup_placement.dart' show BackupDiagnostics;
import 'package:picpos_erp/data/database/backup_verify.dart';
import 'package:picpos_erp/data/database/connection_io.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/test_connection_marker.dart';
import 'package:picpos_erp/data/database/wal_checkpoint.dart';

import 'bulk_support.dart';

void _append(String path, String line) =>
    File(path).writeAsStringSync('$line\n', mode: FileMode.append, flush: true);

void main() {
  test('bulk_writer', timeout: Timeout.none, () async {
    final env = Platform.environment;
    final dbPath = env['QA_DB_FILE'];
    if (dbPath == null || dbPath.isEmpty) {
      markTestSkipped('QA_DB_FILE غير مضبوط — هذا الملف يُشغَّل من run_kill_loop.ps1.');
      return;
    }
    final out = Directory(env['QA_OUT_DIR'] ?? File(dbPath).parent.path)..createSync(recursive: true);
    final sep = Platform.pathSeparator;
    final iter = int.tryParse(env['QA_ITER'] ?? '') ?? 0;
    final mode = env['QA_MODE'] ?? 'write';
    final wMin = int.tryParse(env['QA_W_MIN'] ?? '') ?? 100;
    final wMax = int.tryParse(env['QA_W_MAX'] ?? '') ?? 800;
    final products = int.tryParse(env['QA_PRODUCTS'] ?? '') ?? 800;
    final okLog = '${out.path}${sep}ok.log';
    final progress = '${out.path}${sep}progress.log';

    // QA_BACKUP=1 (run_kill_loop.ps1 -Backup): النسخ الاحتياطي الإنتاجي يعمل **بالتوازي مع الكتابة**
    // (لقطة VACUUM INTO على اتصال مستقل + فحص قبل الاعتماد) ليُقتل التشغيل أثناءه أيضًا.
    // يتطلب اسم الملف = getDatabaseFileName() لأن createDatabaseBackup تحسب المسار من DataDir.
    final backupOn = env['QA_BACKUP'] == '1';
    if (backupOn) {
      DataDir.debugEnvironment = {'PICPOS_DATA_DIR': File(dbPath).parent.path};
      debugSetBackupKey(qaDbKey());
      if (File(dbPath).uri.pathSegments.last != getDatabaseFileName()) {
        fail('QA_BACKUP=1 يتطلب أن يكون اسم الملف ${getDatabaseFileName()} (got $dbPath)');
      }
    }
    final t0 = Stopwatch()..start();
    final world = await BulkWorld.open(File(dbPath), products: products);
    addTearDown(world.close);
    final openMs = t0.elapsedMilliseconds;
    // QA_PAD_MB (init فقط): جدول حشو لتطويل نافذة النسخ الاحتياطي/اللقطة قبل القتل.
    final padMb = int.tryParse(env['QA_PAD_MB'] ?? '') ?? 0;
    if (mode == 'init' && padMb > 0) {
      await world.db.customStatement(
          'CREATE TABLE IF NOT EXISTS qa_pad(id INTEGER PRIMARY KEY, b BLOB)');
      for (var done = 0; done < padMb; done += 25) {
        final k = min(25, padMb - done);
        await world.db.customStatement(
            'INSERT INTO qa_pad(b) WITH RECURSIVE c(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM c WHERE x<$k) '
            'SELECT randomblob(1048576) FROM c');
      }
    }

    // ───── فحص ما بعد القتل ─────
    final rep = await checkInvariants(world.db);
    final reported = <int>[];
    if (File(okLog).existsSync()) {
      for (final l in File(okLog).readAsLinesSync()) {
        final p = l.split(' ');
        if (p.length >= 2 && p[0] == 'OK') reported.add(int.parse(p[1]));
      }
    }
    final missing = <int>[];
    for (var i = 0; i < reported.length; i += 500) {
      final chunk = reported.sublist(i, min(i + 500, reported.length));
      final rows = await world.db
          .customSelect('SELECT id FROM sales_invoices WHERE id IN (${chunk.join(',')})')
          .get();
      final have = {for (final r in rows) r.data['id'] as int};
      missing.addAll(chunk.where((id) => !have.contains(id)));
    }
    var begins = 0, oks = 0;
    if (File(progress).existsSync()) {
      for (final l in File(progress).readAsLinesSync()) {
        if (l.startsWith('BEGIN')) begins++;
        if (l.startsWith('END')) oks++;
      }
    }
    final check = {
      'iter': iter,
      'mode': mode,
      'open_ms': openMs,
      'wal_bytes_at_open_after_recovery': world.walBytes,
      'reported_ok_so_far': reported.length,
      'reported_but_missing': missing,
      'begin_without_end_so_far': begins - oks,
      'encryption': await world.encryptionEvidence(),
      ...rep.toJson(),
    };
    final tmp = File('${out.path}${sep}check_$iter.tmp');
    tmp.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(check), flush: true);
    tmp.renameSync('${out.path}${sep}check_$iter.json');

    // ───── فحص نسخ «انقطاع الكهرباء المحاكى» (WAL مبتور عند بايت عشوائي) ─────
    // يُنشئها run_kill_loop.ps1 -PowerLoss تحت <out>\pl\p_<n>.db(+ -wal مبتور). لا فاتورة
    // مُبلَّغة يجب أن تبقى (الالتزام غير المزامَن قد يضيع شرعياً)، لكن يجب: integrity_check=ok
    // وفحص صفحات SQLCipher (HMAC) وثوابت الاتساق (لا فاتورة جزئية).
    final plDir = Directory('${out.path}${sep}pl');
    if (plDir.existsSync()) {
      final done = File('${out.path}${sep}pl_checked.log');
      final seen = done.existsSync() ? done.readAsLinesSync().toSet() : <String>{};
      final results = <Map<String, Object?>>[];
      for (final f in plDir.listSync().whereType<File>().where((f) => f.path.endsWith('.db'))) {
        final name = f.uri.pathSegments.last;
        if (seen.contains(name)) continue;
        Map<String, Object?> r;
        try {
          final copy = AppDatabase.withExecutor(
              markTestExecutor(NativeDatabase(f, setup: keyOnlySetup)));
          try {
            final rr = await checkInvariants(copy);
            r = {'file': name, ...rr.toJson()};
          } finally {
            await copy.close();
          }
        } catch (e) {
          r = {'file': name, 'open_error': e.toString()};
        }
        results.add(r);
        _append(done.path, name);
      }
      if (results.isNotEmpty) {
        File('${out.path}${sep}power_$iter.json').writeAsStringSync(
            const JsonEncoder.withIndent('  ').convert(results),
            flush: true);
      }
    }

    // ───── فحص النسخ الاحتياطية المعتمدة (.db) المتبقية بعد القتل (QA_BACKUP=1) ─────
    // كل `.db` في backups/ يجب أن يمرّ فحصًا كاملًا مستقلًّا (integrity_check + cipher_integrity_check
    // + مفتاح) **وثوابت مالية** (نسخة = لقطة متّسقة بين معاملتين، فلا فاتورة جزئية). أما `.partial`
    // فهي بقايا نسخة قُتلت أثناءها: مسموحة لكن يجب ألا تظهر كنسخة (.db) وتُحصى فقط.
    if (backupOn) {
      final bkDir = Directory('${File(dbPath).parent.path}${sep}backups');
      final seenF = File('${out.path}${sep}bk_checked.log');
      final seenBk = seenF.existsSync() ? seenF.readAsLinesSync().toSet() : <String>{};
      final rows = <Map<String, Object?>>[];
      var partials = 0;
      if (bkDir.existsSync()) {
        for (final f in bkDir.listSync().whereType<File>()) {
          final name = f.uri.pathSegments.last;
          if (name.contains('.partial')) {
            partials++;
            continue;
          }
          if (!name.endsWith('.db') || seenBk.contains(name)) continue;
          final r = <String, Object?>{'file': name, 'bytes': f.lengthSync()};
          r['verify'] = await verifyBackupFile(f.path, key: qaDbKey());
          try {
            final copy = AppDatabase.withExecutor(
                markTestExecutor(NativeDatabase(f, setup: keyOnlySetup)));
            try {
              final rr = await checkInvariants(copy);
              r['violations'] = rr.violations;
              r['invoices'] = rr.counts['invoices'];
            } finally {
              await copy.close();
            }
          } catch (e) {
            r['open_error'] = e.toString().split('\n').first;
          }
          rows.add(r);
          _append(seenF.path, name);
        }
      }
      File('${out.path}${sep}bkcheck_$iter.json').writeAsStringSync(
          const JsonEncoder.withIndent('  ')
              .convert({'iter': iter, 'partials_present': partials, 'backups': rows}),
          flush: true);
    }

    // ───── وضع dual (جولة 2، L4 موسَّع): نسختان/عمليتان على الملف نفسه ─────
    // كل عملية = «نسخة تطبيق» كاملة (AppDatabase + المنسّق) تكتب فواتير 5..QA_W_MAX سطراً
    // لمدة QA_DUAL_SECONDS بعد حاجز `go`، وتسجّل كل رمز خطأ (517/BUSY/...) وزمن قراءة واجهة
    // كل 100ms. المعاملة read-first ⇒ نتوقع SQLITE_BUSY_SNAPSHOT عند تداخل الالتزام (H4).
    if (mode == 'dual') {
      final secs = int.tryParse(env['QA_DUAL_SECONDS'] ?? '') ?? 120;
      File('${out.path}${sep}ready_$iter').writeAsStringSync('$pid', flush: true);
      final waitGo = Stopwatch()..start();
      while (!File('${out.path}${sep}go').existsSync()) {
        if (waitGo.elapsed > const Duration(minutes: 10)) fail('لم يصل go');
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final rnd = Random(iter * 104729 + 7);
      final errs = <String, int>{};
      final invMs = <int>[], readMs = <int>[];
      var ok = 0, readErrs = 0;
      final firstErrs = <String>[];
      final reader = Timer.periodic(const Duration(milliseconds: 100), (_) async {
        final sw = Stopwatch()..start();
        try {
          await world.db.customSelect('SELECT COUNT(*) c FROM sales_invoices').get();
        } catch (e) {
          readErrs++;
          bump(errs, 'read:${errCode(e)}');
        }
        readMs.add(sw.elapsedMilliseconds);
      });
      final clock = Stopwatch()..start();
      while (clock.elapsed.inSeconds < secs) {
        final lines = 5 + rnd.nextInt(wMax - 4);
        _append(progress, 'BEGIN iter=$iter n=${ok + 1} lines=$lines');
        final sw = Stopwatch()..start();
        try {
          final r = await world.bigSale(lines, start: rnd.nextInt(products));
          if (r.isSuccess) {
            ok++;
            _append(okLog, 'OK ${r.invoiceId} $lines');
            _append(progress, 'END iter=$iter n=$ok id=${r.invoiceId}');
          } else {
            final c = errCode(r.errorMessage ?? '');
            bump(errs, 'failure:$c');
            if (firstErrs.length < 6) firstErrs.add('failure:${r.errorMessage}');
            _append(progress, 'FAIL iter=$iter ${r.errorMessage}');
          }
        } catch (e) {
          bump(errs, 'exc:${errCode(e)}');
          if (firstErrs.length < 6) firstErrs.add('exc:$e');
          _append(progress, 'FAIL iter=$iter $e');
        }
        invMs.add(sw.elapsedMilliseconds);
      }
      reader.cancel();
      File('${out.path}${sep}dual_$iter.json').writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert({
            'iter': iter,
            'seconds': secs,
            'invoices_ok': ok,
            'attempts': invMs.length,
            'errors_by_code': errs,
            'first_errors': firstErrs,
            'invoice_ms': {'p50': pct(invMs, .5), 'p95': pct(invMs, .95), 'max': pct(invMs, 1)},
            'ui_read_ms': {'n': readMs.length, 'p50': pct(readMs, .5), 'p95': pct(readMs, .95), 'max': pct(readMs, 1)},
            'ui_read_errors': readErrs,
            'wal_bytes_end': world.walBytes,
          }),
          flush: true);
      return;
    }

    if (mode != 'write') return; // init / verify: لا كتابة

    // ───── الكتابة حتى القتل ─────
    // محتوى ready = pid عملية flutter_tester الفعلية (يقتلها run_kill_loop.ps1 بـStop-Process -Force).
    File('${out.path}${sep}ready_$iter').writeAsStringSync('$pid', flush: true);
    final rnd = Random(iter * 7919 + 13);
    var n = 0;
    if (backupOn) {
      // حلقة نسخ احتياطي متوازية. bk_active = ملف يوجد طوال النسخة (يرصده run_kill_loop.ps1 -KillMode backup).
      final active = File('${out.path}${sep}bk_active');
      unawaited(() async {
        final brnd = Random(iter * 31 + 5);
        while (true) {
          await Future<void>.delayed(Duration(milliseconds: 100 + brnd.nextInt(1500)));
          try {
            active.writeAsStringSync('${DateTime.now().millisecondsSinceEpoch}', flush: true);
            _append(progress, 'BKBEGIN iter=$iter t=${DateTime.now().millisecondsSinceEpoch}');
            final sw = Stopwatch()..start();
            final pth = await createDatabaseBackup(
              checkpoint: () => walCheckpointTruncate(world.db),
              snapshot: snapshotViaReaderConnection,
            );
            _append(progress, 'BKEND iter=$iter ms=${sw.elapsedMilliseconds} ok=${pth != null} why=${BackupDiagnostics.lastFailure ?? '-'}');
          } catch (e) {
            _append(progress, 'BKFAIL iter=$iter $e');
          } finally {
            try {
              active.deleteSync();
            } catch (_) {}
          }
        }
      }());
    }
    while (true) {
      final lines = wMin + rnd.nextInt(wMax - wMin + 1);
      _append(progress, 'BEGIN iter=$iter n=${++n} lines=$lines');
      final r = await world.bigSale(lines, start: rnd.nextInt(products));
      if (r.isSuccess) {
        _append(okLog, 'OK ${r.invoiceId} $lines');
        _append(progress, 'END iter=$iter n=$n id=${r.invoiceId}');
      } else {
        _append(progress, 'FAIL iter=$iter n=$n ${r.errorMessage}');
      }
    }
  });
}
