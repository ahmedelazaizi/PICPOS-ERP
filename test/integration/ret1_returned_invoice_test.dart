// RET-1: returns on invoices settled by a voucher or a cheque.
// The PostgreSQL twin is test/integration_pg/ret1_returned_invoice_pg_test.dart.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/purchase_edit_change.dart';

import '../integration_pg/_support/pay1_voucher_flow.dart';
import '../integration_pg/_support/ret1_returned_invoice.dart';

/// Says this is a client device; any other call on it means the invoice went
/// past the check.
class _ClientMode implements SyncInterceptor {
  @override
  bool get isClientModeImpl => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  returnedInvoiceTests(() async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    return db;
  });

  test('R-2 on a client device: refused before anything is sent or marked',
      () async {
    final db = AppDatabase.forTesting();
    final v = await VoucherFlow.create(db);
    addTearDown(() async {
      SyncInterceptor.instance = null;
      v.f.container.dispose();
      await db.close();
    });
    final c = await v.buy('client');
    await v.returnUnits(c, 4);
    final repo = v.f.container.read(purchasesRepositoryProvider);
    SyncInterceptor.instance = _ClientMode();
    await expectLater(repo.voidInvoice(c.invoiceId),
        throwsA(isA<PurchaseHasReturnException>()));
    await expectLater(repo.deleteInvoice(c.invoiceId),
        throwsA(isA<PurchaseHasReturnException>()));
    expect((await v.read(c)).status, 'partial_return');
  });
}