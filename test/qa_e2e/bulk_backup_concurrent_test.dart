// bulk_backup_concurrent_test.dart — جولة 2 (ج): النسخ الاحتياطي **الحقيقي**
// (`createDatabaseBackup` في lib/data/database/connection_io.dart مع نفس callback
// `walCheckpointTruncate` الذي يمرّره الإنتاج) أثناء كتابة فواتير كبيرة **متزامنة فعلاً**
// على الاتصال نفسه. بعد كل نسخة: فتحها (بالمفتاح نفسه عند QA_SQLCIPHER_KEY) و
// `PRAGMA integrity_check` كاملاً (+ `cipher_integrity_check` على SQLCipher) والثوابت المالية.
// يكشف H5 (db_corruption_bulk_invoices.md §2): نسخة ممزّقة لأن `wal_autocheckpoint=500`
// يكتب في `.db` أثناء `File.copy`.
//
// القاعدة ملفٌّ تحت PICPOS_DATA_DIR = D:\qa\db_corruption\<ts>_H5 (بالمسار نفسه الذي يحسبه
// الإنتاج: getDatabasePath()). لتطويل نافذة النسخ يُضخَّم الملف بجدول حشو `qa_pad`
// (QA_H5_PAD_MB، افتراضي 200) — حجمٌ واقعيٌّ لقاعدة متجر قديمة.
//
// التفعيل: QA_BULK_LOAD=1. متغيرات: QA_H5_PAD_MB, QA_H5_BACKUPS (40), QA_H5_LINES_MIN/MAX
// (100/400), QA_H5_PAUSE_MS (0), QA_H5_MAX_S (840: سقف زمني للتشغيل).
// ignore_for_file: avoid_dynamic_calls
@Tags(['qa', 'load'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/data_dir.dart';
import 'package:picpos_erp/data/database/backup_placement.dart' show BackupDiagnostics;
import 'package:picpos_erp/data/database/connection_io.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/test_connection_marker.dart';
import 'package:picpos_erp/data/database/wal_checkpoint.dart';

import '../../tool/qa/bulk_support.dart';

final _enabled = Platform.environment['QA_BULK_LOAD'] == '1';
const _skip = 'حمل ثقيل: فعّله بـ QA_BULK_LOAD=1 (انظر ترويسة الملف).';
int _int(String k, int d) => int.tryParse(Platform.environment[k] ?? '') ?? d;

Future<void> _pad(BulkWorld world, int padMb) async {
  if (padMb <= 0) return;
  await world.db.customStatement('CREATE TABLE IF NOT EXISTS qa_pad(id INTEGER PRIMARY KEY, b BLOB)');
  for (var done = 0; done < padMb; done += 25) {
    final n = min(25, padMb - done);
    await world.db.customStatement(
        'INSERT INTO qa_pad(b) WITH RECURSIVE c(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM c WHERE x<$n) '
        'SELECT randomblob(1048576) FROM c');
  }
  await walCheckpointTruncate(world.db);
}

/// بايتات 24..35 من ترويسة الملف (file change counter، حجم القاعدة بالصفحات، freelist...) كنص hex.
String _hdr(String path) {
  try {
    final raf = File(path).openSync();
    try {
      raf.setPositionSync(24);
      return raf.readSync(12).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    } finally {
      raf.closeSync();
    }
  } catch (_) {
    return '';
  }
}

void main() {
  test('H5 createDatabaseBackup during concurrent invoice writes',
      skip: _enabled ? false : _skip, timeout: Timeout.none, () async {
    final padMb = _int('QA_H5_PAD_MB', 200);
    final nBackups = _int('QA_H5_BACKUPS', 40);
    final lMin = _int('QA_H5_LINES_MIN', 100);
    final lMax = _int('QA_H5_LINES_MAX', 400);
    final pauseMs = _int('QA_H5_PAUSE_MS', 0);
    final maxS = _int('QA_H5_MAX_S', 840);
    final throttleMs = _int('QA_H5_THROTTLE_MS', 0);
    // QA_H5_FIXED: '1' = المسار الإنتاجي المُصلَح (لقطة VACUUM INTO على اتصال قراءة مستقل + فحص
    // قبل الاعتماد)؛ 'copy' = مسار النسخ الاحتياطي القديم File.copy **لكن بنافذة نسخ مبطّأة
    // (QA_H5_THROTTLE_MS)** ومعه الفحص قبل الاعتماد — يُثبت أن النسخة الممزّقة تُرفض لا تُعتمد؛
    // غير ذلك = السلوك الأصلي. QA_H5_NOVERIFY=1 يعطّل الفحص (لإعادة إنتاج العيب الأصلي).
    final fixedEnv = Platform.environment['QA_H5_FIXED'] ?? '';
    final fixedMode = fixedEnv == '1';
    final copyMode = fixedEnv == 'copy';
    final noVerify = Platform.environment['QA_H5_NOVERIFY'] == '1';
    debugSetBackupKey(qaDbKey());
    addTearDown(() => debugSetBackupKey(null));
    var rejected = 0;
    final rejectReasons = <String, int>{};
    final root = Directory('${qaRoot()}${Platform.pathSeparator}${tsNow()}_H5')
      ..createSync(recursive: true);
    DataDir.debugEnvironment = {'PICPOS_DATA_DIR': root.path};
    addTearDown(() => DataDir.debugEnvironment = null);
    final dbPath = await getDatabasePath();
    // ignore: avoid_print
    print('[H5] dir=${root.path} db=$dbPath encrypted=$qaEncrypted pad=${padMb}MB');
    // QA_H5_SPLIT=1 (افتراضي): نصف المنتجات قبل الحشو ونصفها بعده ⇒ صفحات «ساخنة» تُعدَّل في
    // مكانها (رصيد/حركة المخزون) موزَّعة على جانبَي مؤشر النسخ. بدونه كل الصفحات الساخنة في
    // أول الملف فيمرّ مؤشر النسخ عليها قبل أي checkpoint ولا يمكن حدوث تمزق بنيوياً (طبقة نتائج
    // التشغيلات الأولى 1–4 كانت هكذا).
    final split = (Platform.environment['QA_H5_SPLIT'] ?? '1') == '1';
    var world = await BulkWorld.open(File(dbPath), products: split ? 400 : 800);
    if (split) {
      // يُملأ الحشو أولاً ثم تُنشأ باقي المنتجات (صفحاتها بعد الحشو).
      await _pad(world, padMb);
      await world.close();
      world = await BulkWorld.open(File(dbPath), products: 800);
    }
    addTearDown(world.close);

    if (!split) await _pad(world, padMb);
    final ev = await world.encryptionEvidence();
    // ignore: avoid_print
    print('[H5] evidence=${jsonEncode(ev)}');

    var stop = false;
    var invOk = 0;
    final invErrs = <String, int>{};
    final rnd = Random(77);
    final invMs = <int>[];
    final writer = () async {
      while (!stop) {
        final lines = lMin + rnd.nextInt(lMax - lMin + 1);
        final swInv = Stopwatch()..start();
        try {
          final r = await world.bigSale(lines, start: rnd.nextInt(700));
          if (r.isSuccess) {
            invOk++;
          } else {
            bump(invErrs, 'failure:${errCode(r.errorMessage ?? '')}');
          }
        } catch (e) {
          bump(invErrs, 'exc:${errCode(e)}');
        }
        invMs.add(swInv.elapsedMilliseconds);
      }
    }();

    final rows = <Map<String, Object?>>[];
    var bad = 0, nullPath = 0;
    final all = Stopwatch()..start();
    for (var i = 1; i <= nBackups && all.elapsed.inSeconds < maxS; i++) {
      final invAtStart = invOk;
      final sw = Stopwatch()..start();
      var tCkptEnd = 0;
      String hdrStart = '';
      Future<bool> ckpt() async {
        final ok = await walCheckpointTruncate(world.db);
        tCkptEnd = DateTime.now().millisecondsSinceEpoch; // بدء نافذة File.copy
        hdrStart = _hdr(dbPath);
        return ok;
      }

      // QA_H5_THROTTLE_MS>0: **محاكاة** قرص/مضاد فيروسات بطيء — نفس خطوات الإنتاج (TRUNCATE ثم
      // نسخ ملف .db وحده) لكن النسخ على دفعات 4MB بينها تأخير، لإطالة نافذة النسخ إلى ثوانٍ.
      // ليست File.copy الإنتاجية؛ تُثبت الآلية (checkpoint أثناء القراءة ⇒ نسخة ممزقة) لا تواترها.
      final String? path;
      Future<void> throttledCopy(File src, String dst) async {
        final rd = await src.open();
        final out = await File(dst).open(mode: FileMode.writeOnlyAppend);
        try {
          while (true) {
            final chunk = await rd.read(4 * 1024 * 1024);
            if (chunk.isEmpty) break;
            await out.writeFrom(chunk);
            await Future<void>.delayed(Duration(milliseconds: throttleMs));
          }
        } finally {
          await rd.close();
          await out.close();
        }
      }

      if (copyMode && throttleMs > 0) {
        path = await createDatabaseBackup(
          checkpoint: ckpt,
          snapshot: null,
          debugCopyFile: (s, d) async {
            // PathExists كالأصل: ننشئ الملف فارغًا بـcreateSync(exclusive).
            File(d).createSync(exclusive: true);
            await throttledCopy(s, d);
          },
          verify: noVerify ? (_) async => null : null,
        );
      } else if (throttleMs > 0 && !fixedMode) {
        await ckpt();
        final dst = '${root.path}${Platform.pathSeparator}slow_$i.db';
        final src = await File(dbPath).open();
        final out = await File(dst).open(mode: FileMode.write);
        try {
          while (true) {
            final chunk = await src.read(4 * 1024 * 1024);
            if (chunk.isEmpty) break;
            await out.writeFrom(chunk);
            await Future<void>.delayed(Duration(milliseconds: throttleMs));
          }
        } finally {
          await src.close();
          await out.close();
        }
        path = dst;
      } else {
        path = await createDatabaseBackup(
          checkpoint: ckpt,
          // QA_H5_FIXED=1: المسار المُصلَح (لقطة VACUUM INTO على اتصال قراءة مستقل) كما
          // تمرّره مواضع النداء الإنتاجية.
          snapshot: fixedMode ? snapshotViaReaderConnection : null,
          verify: noVerify ? (_) async => null : null,
        );
      }
      final tEnd = DateTime.now().millisecondsSinceEpoch;
      // ترويسة الملف الحي (عدّاد التغيير + حجم الصفحات) بعد انتهاء النسخ: اختلافها عن بدايته يعني
      // أن checkpoint تلقائياً **كتب في .db أثناء File.copy** (أدق من عدّ COMMITs).
      final hdrEnd = _hdr(dbPath);
      final ckptDuringCopy = hdrStart.isNotEmpty && hdrStart != hdrEnd;
      final copyMs = sw.elapsedMilliseconds;
      // COMMIT hooks (QA_COMMIT_MARKER) داخل نافذة النسخ [بعد TRUNCATE، قبل عودة النسخ] ⇒ كتابة
      // متزامنة مع File.copy فعلاً (لا تخمين). كلٌّ منها قد يتبعه checkpoint تلقائي (500 صفحة).
      var commitsInCopy = -1;
      final mk = Platform.environment['QA_COMMIT_MARKER'];
      if (mk != null && mk.isNotEmpty && File(mk).existsSync()) {
        commitsInCopy = 0;
        for (final l in File(mk).readAsLinesSync().reversed) {
          final p = l.split(' ');
          if (p.length < 2) continue;
          final t = int.tryParse(p[1]) ?? 0;
          if (t < tCkptEnd) break;
          if (t <= tEnd) commitsInCopy++;
        }
      }
      if (path == null) {
        nullPath++;
        rejected++;
        final why = (BackupDiagnostics.lastFailure ?? 'unknown').split(':').first;
        bump(rejectReasons, why);
        rows.add({
          'n': i,
          'path': null,
          'ms': copyMs,
          'rejected_reason': BackupDiagnostics.lastFailure,
          'db_header_changed_during_copy': ckptDuringCopy,
        });
        // لا نسخة جزئية متبقّية: المجلد لا يحوي إلا نسخًا معتمدة (.db) وربما .partial جارية.
        // ignore: avoid_print
        print('[H5 #$i] REJECTED ms=$copyMs ${BackupDiagnostics.lastFailure}');
        continue;
      }
      final invDuring = invOk - invAtStart;
      final size = File(path).lengthSync();
      final row = <String, Object?>{
        'n': i,
        'ms': copyMs,
        'bytes': size,
        'invoices_committed_during_backup': invDuring,
        'commit_hooks_during_copy_window': commitsInCopy,
        'db_header_changed_during_copy': ckptDuringCopy,
      };
      try {
        final copy = AppDatabase.withExecutor(markTestExecutor(
            NativeDatabase.createInBackground(File(path), setup: keyOnlySetup)));
        try {
          final rep = await checkInvariants(copy);
          row['integrity'] = rep.integrity;
          row['violations'] = rep.violations;
          row['invoices_in_copy'] = rep.counts['invoices'];
          if (!rep.ok) bad++;
        } finally {
          await copy.close();
        }
      } catch (e) {
        bad++;
        row['open_error'] = e.toString().split('\n').first;
      }
      if (row['violations'] != null && (row['violations'] as List).isNotEmpty || row['open_error'] != null) {
        try {
          File(path).copySync('${root.path}${Platform.pathSeparator}bad_$i.db');
        } catch (_) {}
      }
      if (throttleMs > 0) {
        final isBad = (row['violations'] as List?)?.isNotEmpty == true || row['open_error'] != null;
        if (isBad) {
          // نبقيها كدليل (slow_i.db) وتُحذف الصحيحة لتوفير القرص.
        } else {
          try {
            File(path).deleteSync();
          } catch (_) {}
        }
      }
      rows.add(row);
      // ignore: avoid_print
      print('[H5 #$i] ${jsonEncode(row)}');
      if (pauseMs > 0) await Future<void>.delayed(Duration(milliseconds: pauseMs));
    }
    stop = true;
    await writer;
    final res = <String, Object?>{
      'encrypted': qaEncrypted,
      'evidence': ev,
      'pad_mb': padMb,
      'throttle_ms_per_4mb': throttleMs,
      'fixed_mode_vacuum_into': fixedMode,
      'copy_mode_verified_throttled': copyMode,
      'verification_disabled': noVerify,
      'backups_rejected_by_verification': rejected,
      'reject_reasons': rejectReasons,
      'backup_ms': {'p50': pct([for (final r in rows) r['ms'] as int], .5), 'max': pct([for (final r in rows) r['ms'] as int], 1)},
      'invoice_ms': {'p50': pct(invMs, .5), 'p95': pct(invMs, .95), 'max': pct(invMs, 1)},
      'invoice_lines': '$lMin..$lMax',
      'backups_requested': nBackups,
      'backups_taken': rows.length - nullPath,
      'backups_null': nullPath,
      'backups_bad_or_inconsistent': bad,
      'backups_with_commit_during_copy': rows.where((r) => ((r['commit_hooks_during_copy_window'] as int?) ?? 0) > 0).length,
      'backups_with_db_header_change_during_copy': rows.where((r) => r['db_header_changed_during_copy'] == true).length,
      'total_commit_hooks_during_copy': rows.fold<int>(0, (a, r) => a + (((r['commit_hooks_during_copy_window'] as int?) ?? 0) < 0 ? 0 : ((r['commit_hooks_during_copy_window'] as int?) ?? 0))),
      'invoices_ok_during_run': invOk,
      'invoice_errors': invErrs,
      'elapsed_s': all.elapsed.inSeconds,
      'rows': rows,
    };
    File('${root.path}${Platform.pathSeparator}h5_results.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(res));
    // ignore: avoid_print
    print('[H5 SUMMARY] taken=${res['backups_taken']} bad=$bad null=$nullPath invoices=$invOk errs=$invErrs');
    final live = await checkInvariants(world.db);
    expect(live.ok, isTrue, reason: 'القاعدة الحية نفسها: ${live.violations}');
    // الحكم: لا نسخة فاسدة. (هذا الاختبار يُثبت H5 إن فشل هنا.)
    expect(bad, 0, reason: 'نسخ ممزقة/غير متسقة: $bad من ${rows.length}');
  });
}
