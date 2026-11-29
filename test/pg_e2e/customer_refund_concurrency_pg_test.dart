// customer_refund_concurrency_pg_test.dart — موجة الاسترداد (د)، م12:
// «منع التجاوز المتزامن بين الفروع» على PostgreSQL الحقيقيّ باتصالين مستقلّين
// (يمثّلان مضيفين/عمليتين على القاعدة نفسها). يُتخطّى بلا PG_TEST_DSN
// (127.0.0.1:55432/picpos_qa_<suite> فقط — safePgConfig). يشغّله:
//   & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\qa\run_pg_order_number.ps1 -TestFile test/pg_e2e/customer_refund_concurrency_pg_test.dart
//
// ⚠️ لماذا اتصالان: `AppDatabase` واحدٌ فوق اتصالٍ واحدٍ يُسلسل معاملاته في drift
// فلا سباقَ يظهر في مضيفٍ واحد؛ والسباقُ الحقيقيّ بين **اتصالين** (عمليتين أو
// مضيفين على قاعدةٍ مشتركة). هذا ما يحرسه `SELECT … FROM parties … FOR UPDATE`.
@Tags(['qa'])
library;

import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/customer_refund_service.dart';

import 'pg_world.dart';

Future<int> _customer(AppDatabase db, String name, {double credit = 1000}) async {
  final id = await db.insertParty(
      PartiesCompanion.insert(name: name, isCustomer: const Value(true)));
  await db.adjustPartyBalance(id, -credit);
  await db.into(db.commercialPapers).insert(CommercialPapersCompanion.insert(
      paperNumber: 'PGR-$id',
      type: 'cheque',
      direction: 'received',
      partyId: id,
      amount: 400,
      issueDate: DateTime(2026, 8, 1),
      dueDate: DateTime(2026, 9, 1)));
  return id;
}

Future<double> _refunded(AppDatabase db, int partyId) async {
  final r = await db.customSelect(
      "SELECT coalesce(sum(amount),0) s FROM safe_transactions "
      "WHERE party_id = $partyId AND category = 'customer_refund'").getSingle();
  return (r.data['s'] as num).toDouble();
}

Future<int> _deadlocks(AppDatabase db) async => ((await db
        .customSelect('SELECT deadlocks FROM pg_stat_database '
            'WHERE datname = current_database()')
        .getSingle())
    .data['deadlocks'] as num)
    .toInt();

void main() {
  final skip = (Platform.environment['PG_TEST_DSN'] ?? '').isEmpty
      ? 'يتطلب PG_TEST_DSN (tool/qa/run_pg_order_number.ps1 -TestFile ...).'
      : false;

  Future<Object?> refund(AppDatabase db, PgWorld w, int partyId, double amount) async {
    try {
      await db.createPaymentVoucher(
        amount: amount,
        category: kCustomerRefundCategory,
        partyId: partyId,
        safeId: w.safe,
        userId: w.user,
        reason: 'استرداد عربون PG',
      );
      return null;
    } catch (e) {
      return e;
    }
  }

  test('معاملتان متداخلتان: الثانية تنتظر قفل الطرف وتُرفض بعد التزام الأولى (٦٠٠ لا ١٢٠٠)',
      skip: skip, timeout: const Timeout(Duration(minutes: 3)), () async {
    final a = await freshPg();
    final w = await PgWorld.seed(a);
    final b = extraPg();
    addTearDown(b.close);
    await b.customSelect('SELECT 1').get();
    final c = await _customer(a, 'PG refund');

    var bFinished = false;
    var bFinishedBeforeACommit = false;
    Object? bError;
    Future<void>? bFuture;
    await a.transaction(() async {
      // A: يقفل صفّ الطرف ثمّ ينفّذ ٦٠٠ ولم يلتزم بعد.
      expect(await refund(a, w, c, 600), isNull);
      // B (اتصالٌ ثانٍ): الطلبُ نفسُه — يجب أن ينتظر القفلَ لا أن يقرأ السقف القديم.
      bFuture = refund(b, w, c, 600).then((e) {
        bError = e;
        bFinished = true;
      });
      await Future<void>.delayed(const Duration(seconds: 2));
      bFinishedBeforeACommit = bFinished;
    });
    await bFuture;

    final total = await _refunded(a, c);
    // ignore: avoid_print
    print('PGLOCK nested: bFinishedBeforeACommit=$bFinishedBeforeACommit '
        'bError=$bError totalRefunded=$total');
    expect(bFinishedBeforeACommit, isFalse,
        reason: 'الثانية يجب أن تنتظر قفل الطرف حتى يلتزم الأوّل');
    expect(bError, isA<CustomerRefundException>(),
        reason: 'بعد التزام الأوّل السقفُ صفر فتُرفض الثانية');
    expect(total, lessThanOrEqualTo(600.0), reason: 'تجاوز السقف: $total');
    expect(total, closeTo(600.0, 0.0005));
    expect((await a.getPartyById(c))!.balance, closeTo(-400.0, 0.0005));
  });

  test('اتصالان × عميلان × ٦ طلبات متوازية: مجموع ما نُفِّذ ≤ ٦٠٠ لكلٍّ ولا جمود',
      skip: skip, timeout: const Timeout(Duration(minutes: 5)), () async {
    final a = await freshPg();
    final w = await PgWorld.seed(a);
    final b = extraPg();
    addTearDown(b.close);
    await b.customSelect('SELECT 1').get();
    final c1 = await _customer(a, 'PG refund 1');
    final c2 = await _customer(a, 'PG refund 2');
    final dl0 = await _deadlocks(a);

    Future<List<Object?>> run(AppDatabase db) async => [
          for (var i = 0; i < 6; i++) ...[
            await refund(db, w, c1, 200),
            await refund(db, w, c2, 200),
          ]
        ];
    final results = await Future.wait([run(a), run(b)]);
    final all = results.expand((e) => e).toList();
    final ok = all.where((e) => e == null).length;
    final r1 = await _refunded(a, c1);
    final r2 = await _refunded(a, c2);
    final dl1 = await _deadlocks(a);
    // ignore: avoid_print
    print('PGLOCK parallel: ok=$ok rejected=${all.length - ok} refunded1=$r1 '
        'refunded2=$r2 deadlocks=${dl1 - dl0} '
        'errors=${all.whereType<Object>().map((e) => e.runtimeType).toSet()}');
    expect(r1, lessThanOrEqualTo(600.0), reason: 'تجاوز السقف: $r1');
    expect(r2, lessThanOrEqualTo(600.0), reason: 'تجاوز السقف: $r2');
    expect(r1, closeTo(600.0, 0.0005));
    expect(r2, closeTo(600.0, 0.0005));
    expect(ok, 6);
    expect(all.whereType<Object>().every((e) => e is CustomerRefundException),
        isTrue,
        reason: 'كلُّ رفضٍ تجاريّ لا خطأ بنية: $all');
    expect(dl1, dl0, reason: 'لا جمودَ (الطرف ثمّ الخزنة)');
    await w.balanced();
  });
}
