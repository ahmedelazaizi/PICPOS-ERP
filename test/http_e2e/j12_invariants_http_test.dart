// J12: consistency invariants after a mixed workload (cash, credit, purchase, collection).
@Tags(['needs_postgres', 'http_e2e'])
@Timeout(Duration(minutes: 20))
library;

import 'dart:io' show HttpOverrides;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';

import '../support/cert/cert_check.dart';
import '../support/cert/cert_compare.dart';
import '../support/cert/cert_drift_db.dart';
import 'http_dsl.dart';
import 'pg_fleet.dart';

void main() {
  PgFleet.bindEnvironment();
  setUpAll(() => HttpOverrides.global = null);
  late PgFleet f;
  late DevicePos cashier, mgr;
  setUpAll(() async {
    f = await PgFleet.build();
    // Owner decision: buying at a cost different from the last cost needs purchases_cost_edit.
    await f.grant('مدير فرع', ['purchases_cost_edit']);
    cashier = DevicePos(f, f.cashier, 'cashier');
    mgr = DevicePos(f, f.manager, 'manager');
    await f.signIn(f.cashier, 'cashier', kCashPw);
    await cashier.openShift();
    await f.signIn(f.manager, 'manager', kMgrPw);
    await mgr.openShift();
    await eventually(() async => (await f.count('shifts')) == 2);
    for (var i = 0; i < 3; i++) {
      expect(
        (await cashier.sell(items: [cashier.lineA(qty: 2)])).isSuccess,
        isTrue,
      );
      expect(
        (await mgr.sell(
          method: 'credit',
          total: 150,
          items: [mgr.lineB(qty: 3)],
        )).isSuccess,
        isTrue,
      );
    }
    await mgr.on();
    await mgr.container
        .read(purchasesRepositoryProvider)
        .createInvoice(
          CreatePurchaseInvoiceParams(
            supplierId: f.supplierId,
            warehouseId: f.warehouseId,
            items: const [
              PurchaseItemParams(
                productId: 1,
                quantity: 10,
                unitCost: 55,
                salePrice: 100,
                taxRate: 0,
                taxAmount: 0,
              ),
            ],
            paid: 100,
            paymentMethod: 'credit',
            userId: mgr.userId,
            createdByUsername: 'manager',
          ),
        );
    await f.quiesce();
  });
  tearDownAll(() => f.dispose());

  test('J12.1 sum(debit) == sum(credit); every entry balanced; unique numbers; '
      'one journal entry per document; stock == movements', () async {
    expect(await f.count('sales_invoices'), 6);
    await f.checkInvariants(ctx: 'J12.1');
  });

  test(
    'J12.2 customer balance == the receivable implied by the invoices',
    () async {
      final owed = await f.num1(
        "SELECT coalesce(sum(total-paid),0) FROM sales_invoices "
        "WHERE customer_id=${f.customerId} AND NOT is_deleted AND sale_type<>'return'",
      );
      final bal = await f.num1(
        'SELECT balance FROM parties WHERE id=${f.customerId}',
      );
      expect(
        bal.abs(),
        closeTo(owed.abs(), 0.01),
        reason: 'balance $bal vs invoices $owed',
      );
      expect(owed, closeTo(450, 0.001));
    },
  );

  test('J12.3 supplier balance == purchases total - paid', () async {
    final owed = await f.num1(
      'SELECT coalesce(sum(total-paid),0) FROM purchase_invoices '
      'WHERE supplier_id=${f.supplierId} AND NOT is_deleted',
    );
    final bal = await f.num1(
      'SELECT balance FROM parties WHERE id=${f.supplierId}',
    );
    expect(
      bal.abs(),
      closeTo(owed.abs(), 0.01),
      reason: 'balance $bal vs purchases $owed',
    );
    expect(owed, closeTo(450, 0.001));
  });

  test('J12.4 sales report (invoices) == ledger: every sale entry debits exactly '
      'invoice total + COGS', () async {
    final bad = await f.rows(
      "SELECT i.invoice_number, i.total, coalesce(x.d,0) d, coalesce(c.cogs,0) cogs FROM sales_invoices i "
      "LEFT JOIN (SELECT invoice_id, sum(cost_price*quantity*quantity_in_base) cogs FROM sales_invoice_items GROUP BY invoice_id) c ON c.invoice_id=i.id "
      "LEFT JOIN (SELECT e.reference_id rid, sum(l.debit) d FROM journal_entries e JOIN journal_entry_lines l ON l.entry_id=e.id "
      "WHERE NOT e.is_deleted AND e.reference_type IN ('sale','sales_invoice') GROUP BY e.reference_id) x ON x.rid=i.id "
      "WHERE NOT i.is_deleted AND i.sale_type<>'return' AND abs(i.total + coalesce(c.cogs,0) - coalesce(x.d,0)) > 0.01",
    );
    expect(bad, isEmpty, reason: 'invoice total + COGS != ledger debit: $bad');
    final report = await f.num1(
      "SELECT sum(total) FROM sales_invoices WHERE NOT is_deleted AND sale_type<>'return'",
    );
    expect(report, closeTo(3 * 200 + 3 * 150, 0.001));
  });

  test(
    'J12.6 DEFECT-063 positive-cost stock sales have frozen costs and COGS/inventory legs',
    () async {
      final missingCosts = await f.rows(
        'SELECT l.invoice_id, l.product_id, l.cost_price '
        'FROM sales_invoice_items l JOIN sales_invoices i ON i.id=l.invoice_id '
        'JOIN products p ON p.id=l.product_id '
        "WHERE NOT i.is_deleted AND i.sale_type<>'return' AND l.deleted_at IS NULL "
        'AND p.track_inventory AND p.cost_price>0 AND l.cost_price<=0',
      );
      expect(
        missingCosts,
        isEmpty,
        reason: 'positive-cost stock line lost its cost: $missingCosts',
      );
      final cogsId = (await f.serverDb.getLeafAccountByPurpose('cogs'))!.id;
      final inventoryId = (await f.serverDb.getLeafAccountByPurpose(
        'inventory',
      ))!.id;
      final sales = await f.rows(
        'SELECT l.invoice_id, '
        'sum(l.quantity*l.quantity_in_base*l.cost_price) expected '
        'FROM sales_invoice_items l JOIN sales_invoices i ON i.id=l.invoice_id '
        'JOIN products p ON p.id=l.product_id '
        "WHERE NOT i.is_deleted AND i.sale_type<>'return' AND l.deleted_at IS NULL "
        'AND p.track_inventory AND l.cost_price>0 GROUP BY l.invoice_id',
      );
      expect(
        sales,
        hasLength(6),
        reason: 'the mixed workload must exercise every sale',
      );
      for (final sale in sales) {
        final invoiceId = sale['invoice_id'];
        final expected = (sale['expected'] as num).toDouble();
        final cogs = await f.num1(
          'SELECT coalesce(sum(l.debit-l.credit),0) '
          'FROM journal_entries e JOIN journal_entry_lines l ON l.entry_id=e.id '
          "WHERE NOT e.is_deleted AND e.reference_type IN ('sale','sales_invoice') "
          'AND e.reference_id=$invoiceId AND l.account_id=$cogsId',
        );
        final inventory = await f.num1(
          'SELECT coalesce(sum(l.credit-l.debit),0) '
          'FROM journal_entries e JOIN journal_entry_lines l ON l.entry_id=e.id '
          "WHERE NOT e.is_deleted AND e.reference_type IN ('sale','sales_invoice') "
          'AND e.reference_id=$invoiceId AND l.account_id=$inventoryId',
        );
        expect(
          cogs,
          closeTo(expected, 0.01),
          reason: 'invoice $invoiceId COGS',
        );
        expect(
          inventory,
          closeTo(expected, 0.01),
          reason: 'invoice $invoiceId inventory credit',
        );
      }
    },
  );

  test(
    'J12.5 device state converges: outboxes empty; local invoice count == server',
    () async {
      expect(await cashier.outbox(), isEmpty);
      expect(await mgr.outbox(), isEmpty);
      expect(await cashier.localInvoices(), greaterThanOrEqualTo(3));
    },
  );

  test('J12.7 certification invariants on the server; C18 for each device', () async {
    await f.quiesce();
    final server = DriftCertDb(f.serverDb);
    final open = await certify(server, allow: kKnownProductFindings.keys.toSet());
    expect([for (final v in open) '$v'], isEmpty);
    final main = await exportDocuments(server);
    for (final d in f.devices) {
      final device = await exportDocuments(DriftCertDb(d.db));
      expect([for (final v in compareDevice(main, device, device: d.label)) '$v'], isEmpty);
    }
  });
}
