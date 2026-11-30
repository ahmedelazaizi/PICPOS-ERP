// P-1 بند ٢: حجزُ دفعة الطاولة (`TableSessionService.reservePayment`) بلا قفلٍ
// كان يسمح لاتصالين متزامنين بحجزَين معلّقين على الطلب نفسِه (ازدواج دفع).
// يُتخطّى بلا PG_TEST_DSN (127.0.0.1:55432/picpos_qa_<suite> فقط). يشغّله:
//   & D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\qa\run_pg_order_number.ps1 -TestFile test/pg_e2e/table_payment_reserve_concurrency_pg_test.dart
@Tags(['qa'])
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/table_session_service.dart';

import 'pg_world.dart';

void main() {
  final skip = (Platform.environment['PG_TEST_DSN'] ?? '').isEmpty
      ? 'يتطلب PG_TEST_DSN (tool/qa/run_pg_order_number.ps1 -TestFile ...).'
      : false;

  test('حجزان متداخلان على الطلب نفسِه: الثاني ينتظر القفل ثم يُرفض (حجز واحد لا اثنان)',
      skip: skip, timeout: const Timeout(Duration(minutes: 3)), () async {
    final a = await freshPg();
    final b = extraPg();
    addTearDown(b.close);
    await b.customSelect('SELECT 1').get();
    final sa = TableSessionService(a);
    final sb = TableSessionService(b);

    final tableId = await a.createTable(name: 'ط');
    final orderId = await sa.openTable(
        tableId: tableId, guestCount: 2, userId: null, userName: 'أحمد');
    final productId = await a
        .into(a.products)
        .insert(ProductsCompanion.insert(code: 'S-1', name: 'مشويّ'));
    await a.addOrUpdateTableOrderItem(
      orderId: orderId,
      productId: productId,
      quantity: 1,
      unitPrice: 200,
      taxRate: 0,
    );

    var bFinished = false;
    var bFinishedBeforeACommit = false;
    Object? bError;
    Future<void>? bFuture;
    await a.transaction(() async {
      await sa.reservePayment(orderId: orderId, amount: 100);
      bFuture = sb.reservePayment(orderId: orderId, amount: 100).then((_) {
        bFinished = true;
      }, onError: (Object e) {
        bError = e;
        bFinished = true;
      });
      await Future<void>.delayed(const Duration(seconds: 2));
      bFinishedBeforeACommit = bFinished;
    });
    await bFuture;

    final pending = await sa.pendingReservations(orderId);
    final paid = (await a.select(a.tableOrders).get()).single.paidAmount;
    // ignore: avoid_print
    print('PGLOCK table reserve: bFinishedBeforeACommit=$bFinishedBeforeACommit '
        'bError=$bError pending=${pending.length} paid=$paid');
    expect(bFinishedBeforeACommit, isFalse,
        reason: 'الثاني يجب أن ينتظر قفل صفّ الطلب حتى يلتزم الأوّل');
    expect(bError, isA<TableTransitionException>(),
        reason: 'بعد التزام الأوّل يرى الثاني الحجزَ المعلّق فيُرفض');
    expect(pending.length, 1, reason: 'حجزان معلّقان لنفس الطاولة');
    expect(paid, 100);
  });
}
