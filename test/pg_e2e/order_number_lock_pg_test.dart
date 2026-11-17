// order_number_lock_pg_test.dart — getNextDailyOrderNumber على PostgreSQL:
// اتصالان (يمثّلان عمليتين) لا يحصلان على الرقم نفسه. يُتخطّى بلا PG_TEST_DSN
// (127.0.0.1:55432/picpos_qa_<suite> فقط — safePgConfig). يشغّله
// tool/qa/run_pg_order_number.ps1 على قاعدة مؤقتة.
@Tags(['qa'])
library;

import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'pg_world.dart';

Future<void> _insertInvoice(AppDatabase db, PgWorld w, int n) =>
    db.into(db.salesInvoices).insert(SalesInvoicesCompanion.insert(
          invoiceNumber: 'LOCK-$n-${DateTime.now().microsecondsSinceEpoch}',
          warehouseId: w.warehouse,
          userId: w.user,
          invoiceDate: DateTime.now(),
          orderNumber: Value(n),
        ));

void main() {
  final skip = (Platform.environment['PG_TEST_DSN'] ?? '').isEmpty
      ? 'يتطلب PG_TEST_DSN (tool/qa/run_pg_order_number.ps1).'
      : false;

  test('عمليتان متداخلتان لا تأخذان order_number نفسه (المعاملة الأولى غير ملتزمة)',
      skip: skip, timeout: const Timeout(Duration(minutes: 3)), () async {
    final a = await freshPg();
    final w = await PgWorld.seed(a);
    // حدّ كبير كي لا يكون التكرار التفافاً على الحدّ الافتراضي (100).
    await a.customStatement(
        "INSERT INTO settings (key, value) VALUES ('order_counter_limit', '100000') "
        "ON CONFLICT (key) DO UPDATE SET value = '100000'");
    final b = extraPg();
    addTearDown(b.close);
    await b.customSelect('SELECT 1').get();

    var bFinished = false;
    var bFinishedBeforeACommit = false;
    int? n1, n2;
    Future<void>? bFuture;
    await a.transaction(() async {
      n1 = await a.getNextDailyOrderNumber();
      await _insertInvoice(a, w, n1!);
      bFuture = b.transaction(() async {
        n2 = await b.getNextDailyOrderNumber();
        await _insertInvoice(b, w, n2!);
      }).whenComplete(() => bFinished = true);
      await Future<void>.delayed(const Duration(seconds: 2));
      bFinishedBeforeACommit = bFinished;
    });
    await bFuture;

    expect(bFinishedBeforeACommit, isFalse,
        reason: 'الثانية يجب أن تنتظر التزام الأولى (قفل)، لا أن تقرأ MAX قديماً');
    expect(n2, isNot(n1), reason: 'order_number مكرر: $n1 / $n2');
    expect(n2, n1! + 1);
  });

  test('تسلسل متوازٍ: 40 رقماً من اتصالين بلا تكرار', skip: skip,
      timeout: const Timeout(Duration(minutes: 3)), () async {
    final a = await freshPg();
    final w = await PgWorld.seed(a);
    await a.customStatement(
        "INSERT INTO settings (key, value) VALUES ('order_counter_limit', '100000') "
        "ON CONFLICT (key) DO UPDATE SET value = '100000'");
    final b = extraPg();
    addTearDown(b.close);
    await b.customSelect('SELECT 1').get();
    final got = <int>[];
    Future<void> run(AppDatabase db) async {
      for (var i = 0; i < 20; i++) {
        await db.transaction(() async {
          final n = await db.getNextDailyOrderNumber();
          await _insertInvoice(db, w, n);
          got.add(n);
        });
      }
    }

    await Future.wait([run(a), run(b)]);
    expect(got.length, 40);
    expect(got.toSet().length, 40, reason: 'تكرار: $got');
  });
}
