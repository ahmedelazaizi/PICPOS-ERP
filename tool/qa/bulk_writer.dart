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
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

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

    final t0 = Stopwatch()..start();
    final world = await BulkWorld.open(File(dbPath), products: products);
    addTearDown(world.close);
    final openMs = t0.elapsedMilliseconds;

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
      ...rep.toJson(),
    };
    final tmp = File('${out.path}${sep}check_$iter.tmp');
    tmp.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(check), flush: true);
    tmp.renameSync('${out.path}${sep}check_$iter.json');

    if (mode != 'write') return; // init / verify: لا كتابة

    // ───── الكتابة حتى القتل ─────
    File('${out.path}${sep}ready_$iter').writeAsStringSync('ready', flush: true);
    final rnd = Random(iter * 7919 + 13);
    var n = 0;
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
