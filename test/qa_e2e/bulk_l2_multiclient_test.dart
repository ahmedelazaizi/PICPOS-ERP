// bulk_l2_multiclient_test.dart — جولة 2 (د) L2 من db_corruption_bulk_invoices.md §3:
// «2 كاشير + 4 هواتف × N فاتورة بأحجام مختلطة (5–500 سطر)، وإعادة إرسال 10% من طلبات الهاتف
// بالـ globalId نفسه». كلهم على الاتصال الوحيد نفسه (كما في التطبيق: الواجهة + خادم M1 في
// isolate واحد) عبر المسارين الحقيقيين: SalesTransactionOrchestrator.completeSalesTransaction
// (الكاشير) و ApiSalesHandler.postSale (الهاتف).
//
// إعادة الإرسال: 10% من طلبات الهاتف تُرسَل مرتين بالـ globalId نفسه:
//   - نصفها **متزامنة** (الثانية تنطلق والأولى لم تنتهِ بعد = نافذة H7: الفحص قبل المعاملة)،
//   - ونصفها **متأخرة** (بعد انتهاء الأولى وبعد فواتير أخرى).
// الحكم: لا تكرار global_id، كل originals ناجحة موجودة مرة واحدة، لا 5xx غير مفسَّر
// (يُسجَّل كل رد غير 200 بنصه)، ثوابت مالية سليمة، integrity_check كامل.
//
// التفعيل: QA_BULK_LOAD=1. QA_L2_N (فواتير لكل مُنفِّذ، افتراضي 100)، QA_L2_RESEND (0.10)،
// QA_L2_SEED. على SQLCipher عبر tool/qa/with_sqlcipher.ps1 + QA_SQLCIPHER_KEY.
// ignore_for_file: avoid_dynamic_calls
@Tags(['qa', 'load'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/qa/bulk_support.dart';

final _enabled = Platform.environment['QA_BULK_LOAD'] == '1';
int _int(String k, int d) => int.tryParse(Platform.environment[k] ?? '') ?? d;

/// أحجام مختلطة: 70% صغيرة (5–20)، 25% متوسطة (50–150)، 5% كبيرة (300–500).
int _lines(Random r) {
  final x = r.nextDouble();
  if (x < .70) return 5 + r.nextInt(16);
  if (x < .95) return 50 + r.nextInt(101);
  return 300 + r.nextInt(201);
}

void main() {
  test('L2 2 cashiers + 4 phones + 10% resend by same globalId',
      skip: _enabled ? false : 'QA_BULK_LOAD=1', timeout: Timeout.none, () async {
    final n = _int('QA_L2_N', 100);
    final resendRatio = double.tryParse(Platform.environment['QA_L2_RESEND'] ?? '') ?? 0.10;
    final root = Directory('${qaRoot()}${Platform.pathSeparator}${tsNow()}_L2')..createSync(recursive: true);
    final world = await BulkWorld.open(File('${root.path}${Platform.pathSeparator}app.db'), products: 600);
    addTearDown(world.close);
    final ev = await world.encryptionEvidence();
    // ignore: avoid_print
    print('[L2] dir=${root.path} evidence=${jsonEncode(ev)}');

    final cashierOk = <int>[];
    final cashierErr = <String, int>{};
    final cashierMs = <int>[];
    final phoneOrigOk = <String>{};
    final phoneOrigFail = <String, int>{};
    final phoneMs = <int>[];
    final dupStatuses = <String, int>{}; // 'concurrent:200:duplicate' ...
    final dupSamples = <String>[];
    var resendsConcurrent = 0, resendsLate = 0;
    final lateQueue = <({String gid, int lines, int start})>[];

    Future<void> cashier(int id) async {
      final r = Random(1000 + id);
      for (var i = 0; i < n; i++) {
        final lines = _lines(r);
        final sw = Stopwatch()..start();
        try {
          final res = await world.bigSale(lines, start: r.nextInt(500));
          if (res.isSuccess) {
            cashierOk.add(res.invoiceId!);
          } else {
            bump(cashierErr, 'failure:${errCode(res.errorMessage ?? '')}');
          }
        } catch (e) {
          bump(cashierErr, 'exc:${errCode(e)}');
        }
        cashierMs.add(sw.elapsedMilliseconds);
      }
    }

    void recordDup(String kind, ({int status, String body}) r) {
      final dup = r.body.contains('"duplicate":true') || r.body.contains('"duplicate": true');
      final key = '$kind:${r.status}:${dup ? 'duplicate' : (r.status == 200 ? 'new-success!' : 'error')}';
      bump(dupStatuses, key);
      if ((r.status != 200 || !dup) && dupSamples.length < 8) {
        dupSamples.add('$key ${r.body.length > 220 ? r.body.substring(0, 220) : r.body}');
      }
    }

    Future<void> phone(int id) async {
      final r = Random(2000 + id);
      for (var i = 0; i < n; i++) {
        final gid = 'l2-$id-$i-${r.nextInt(1 << 30)}';
        final lines = _lines(r);
        final start = r.nextInt(500);
        final resend = r.nextDouble() < resendRatio;
        final concurrentDup = resend && r.nextBool();
        final sw = Stopwatch()..start();
        Future<({int status, String body})>? dupF;
        final first = world.phoneSaleGid(gid, lines: lines, start: start);
        if (concurrentDup) {
          resendsConcurrent++;
          dupF = world.phoneSaleGid(gid, lines: lines, start: start); // الأولى لم تنتهِ بعد
        }
        final res = await first;
        phoneMs.add(sw.elapsedMilliseconds);
        if (res.status == 200 && res.body.contains('"success":true')) {
          phoneOrigOk.add(gid);
        } else {
          bump(phoneOrigFail, '${res.status}:${res.body.length > 80 ? res.body.substring(0, 80) : res.body}');
        }
        if (dupF != null) recordDup('concurrent', await dupF);
        if (resend && !concurrentDup) {
          resendsLate++;
          lateQueue.add((gid: gid, lines: lines, start: start));
        }
        // إعادة إرسال متأخرة: بعد انتهاء فواتير أخرى (≥3 فواتير لاحقة).
        if (lateQueue.length > 3) {
          final q = lateQueue.removeAt(0);
          recordDup('late', await world.phoneSaleGid(q.gid, lines: q.lines, start: q.start));
        }
      }
    }

    final all = Stopwatch()..start();
    await Future.wait([for (var c = 0; c < 2; c++) cashier(c), for (var p = 0; p < 4; p++) phone(p)]);
    for (final q in lateQueue) {
      recordDup('late', await world.phoneSaleGid(q.gid, lines: q.lines, start: q.start));
    }
    final elapsed = all.elapsed.inSeconds;

    // ───── التحقق ─────
    final rep = await checkInvariants(world.db);
    Future<int> cnt(String sql) async =>
        ((await world.db.customSelect(sql).getSingle()).data.values.first as num).toInt();
    final totalInv = await cnt('SELECT COUNT(*) FROM sales_invoices WHERE is_deleted = 0');
    final phoneInv = await cnt("SELECT COUNT(*) FROM sales_invoices WHERE global_id LIKE 'l2-%'");
    final phoneDistinct = await cnt("SELECT COUNT(DISTINCT global_id) FROM sales_invoices WHERE global_id LIKE 'l2-%'");
    // كل originals ناجحة موجودة؟
    var missingPhone = 0;
    for (final gid in phoneOrigOk) {
      final c = await cnt("SELECT COUNT(*) FROM sales_invoices WHERE global_id = '$gid'");
      if (c != 1) missingPhone++;
    }
    // فاتورة هاتف فشل أصلها لكنها موجودة (قد تكون نتيجة dup concurrent نجح) — تُحصى.
    final phoneRowsNotReportedOk = phoneInv - phoneOrigOk.length;
    final cashierRows = await cnt("SELECT COUNT(*) FROM sales_invoices WHERE is_deleted = 0 AND (global_id IS NULL OR global_id NOT LIKE 'l2-%')");
    final res = <String, Object?>{
      'encrypted': qaEncrypted,
      'evidence': ev,
      'n_per_actor': n,
      'actors': {'cashiers': 2, 'phones': 4},
      'resend_ratio': resendRatio,
      'resends': {'concurrent': resendsConcurrent, 'late': resendsLate},
      'dup_responses': dupStatuses,
      'dup_samples': dupSamples,
      'cashier': {'ok': cashierOk.length, 'errors': cashierErr, 'p50': pct(cashierMs, .5), 'p95': pct(cashierMs, .95), 'max': pct(cashierMs, 1)},
      'phone': {'orig_ok': phoneOrigOk.length, 'orig_fail': phoneOrigFail, 'p50': pct(phoneMs, .5), 'p95': pct(phoneMs, .95), 'max': pct(phoneMs, 1)},
      'db': {
        'invoices_total': totalInv,
        'phone_rows': phoneInv,
        'phone_distinct_global_ids': phoneDistinct,
        'orig_ok_missing_or_duplicated': missingPhone,
        'phone_rows_not_reported_ok': phoneRowsNotReportedOk,
        'cashier_rows': cashierRows,
        'cashier_ok_reported': cashierOk.length,
      },
      'elapsed_s': elapsed,
      'invariants': rep.toJson(),
    };
    File('${root.path}${Platform.pathSeparator}l2_results.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(res));
    // ignore: avoid_print
    print('[L2 RESULT] ${const JsonEncoder.withIndent('  ').convert(res)}');
    expect(rep.ok, isTrue, reason: '${rep.violations}');
    expect(phoneRowsNotReportedOk, 0);
    expect(missingPhone, 0);
    expect(cashierRows, cashierOk.length);
  });
}
