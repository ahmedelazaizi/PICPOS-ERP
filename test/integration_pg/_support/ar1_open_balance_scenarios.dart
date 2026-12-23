// AR-1 / D1-D3: the INV-1 scenario table. Every invoice-based reader must show
// the same open balance; runs on SQLite (test/integration) and PostgreSQL.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

/// [open] is what is still owed on the party's invoices, worked out by hand.
/// [card] is `parties.balance`; it differs only where a voucher was never
/// allocated to an invoice.
typedef OpenBalanceCase = ({
  int partyId,
  int invoiceId,
  bool supplier,
  double open,
  double card,
});

final scenarioAsOf = DateTime(2026, 9, 30);

Future<Map<String, OpenBalanceCase>> seedOpenBalanceScenarios(
    AppDatabase db) async {
  await db.customSelect('SELECT 1').get();
  final wh = await db
      .into(db.warehouses)
      .insert(WarehousesCompanion.insert(name: 'ar1-open-wh'));
  final user = await db.into(db.users).insert(UsersCompanion.insert(
      username: 'ar1-open', passwordHash: 'x', displayName: 'ar1'));
  final safe = await db.into(db.safes).insert(SafesCompanion.insert(
      name: 'ar1-open-safe', globalId: const Value('gid-ar1-open-safe')));
  final issued = DateTime(2026, 9, 10);
  final cases = <String, OpenBalanceCase>{};

  Future<int> party(String name, bool supplier, double card) =>
      db.into(db.parties).insert(PartiesCompanion.insert(
          name: name,
          balance: Value(card),
          isCustomer: Value(!supplier),
          isSupplier: Value(supplier)));

  Future<int> sale(String no, int party, double total,
          {double paid = 0,
          double rounding = 0,
          String status = 'pending',
          bool deleted = false,
          String saleType = 'sale',
          String? notes}) =>
      db.into(db.salesInvoices).insert(SalesInvoicesCompanion.insert(
          invoiceNumber: no,
          warehouseId: wh,
          userId: user,
          customerId: Value(party),
          invoiceDate: issued,
          total: Value(total),
          paid: Value(paid),
          roundingAdjustment: Value(rounding),
          status: Value(status),
          isDeleted: Value(deleted),
          saleType: Value(saleType),
          notes: Value(notes),
          globalId: Value('gid-$no')));

  Future<int> purchase(String no, int party, double total,
          {double paid = 0, String status = 'pending', bool deleted = false}) =>
      db.into(db.purchaseInvoices).insert(PurchaseInvoicesCompanion.insert(
          invoiceNumber: no,
          supplierId: party,
          warehouseId: wh,
          invoiceDate: issued,
          total: Value(total),
          paid: Value(paid),
          status: Value(status),
          isDeleted: Value(deleted)));

  Future<void> txn(String no, int party, String type, String category,
          double amount, String? refType, int? refId,
          {bool deleted = false}) =>
      db.into(db.safeTransactions).insert(SafeTransactionsCompanion.insert(
          voucherNumber: no,
          safeId: safe,
          transactionType: type,
          category: category,
          amount: amount,
          balanceAfter: 0,
          partyId: Value(party),
          referenceType: Value(refType),
          referenceId: Value(refId),
          deletedAt: Value(deleted ? issued : null),
          createdAt: Value(issued.add(const Duration(days: 1)))));

  Future<void> customer(String name, double open, double card,
      Future<int> Function(int party) build) async {
    final id = await party('ar1-$name', false, card);
    cases[name] = (
      partyId: id,
      invoiceId: await build(id),
      supplier: false,
      open: open,
      card: card,
    );
  }

  Future<void> supplier(String name, double open, double card,
      Future<int> Function(int party) build) async {
    final id = await party('ar1-$name', true, card);
    cases[name] = (
      partyId: id,
      invoiceId: await build(id),
      supplier: true,
      open: open,
      card: card,
    );
  }

  // The three rows of the report's table.
  await customer('unallocated voucher', 100, 40, (p) async {
    final id = await sale('U-1', p, 100);
    await txn('U-1-R', p, 'receipt', 'customer_payment', 60, null, null);
    return id;
  });
  await customer('partial return', 600, 600, (p) async {
    final id = await sale('PR-1', p, 1000, status: 'partial_return');
    await txn('PR-1-M', p, 'memo', 'sales_return_balance', 400, 'sales_return',
        id);
    return id;
  });
  await customer('full return', 0, 0, (p) async {
    final id = await sale('FR-1', p, 1000, status: 'returned');
    await txn('FR-1-M', p, 'memo', 'sales_return_balance', 1000,
        'sales_return', id);
    return id;
  });
  // The other storage shape: a return document linked by its note.
  await customer('return document', 300, 300, (p) async {
    final id = await sale('RD-1', p, 500, status: 'partial_return');
    await sale('RD-1-RET', p, 200,
        status: 'completed',
        saleType: 'return',
        notes: 'Return for invoice #$id|gid:gid-RD-1');
    return id;
  });
  await customer('cash refund of a paid sale', 0, 0, (p) async {
    final id = await sale('CR-1', p, 10, paid: 10, status: 'partial_return');
    await txn('CR-1-P', p, 'payment', 'sales_return', 5, 'sales_return', id);
    return id;
  });
  await customer('return larger than the debt', 0, 0, (p) async {
    final id =
        await sale('RL-1', p, 1000, paid: 700, status: 'partial_return');
    await txn('RL-1-M', p, 'memo', 'sales_return_balance', 300, 'sales_return',
        id);
    await txn('RL-1-P', p, 'payment', 'sales_return', 100, 'sales_return', id);
    return id;
  });
  await customer('cancelled refund row', 900, 900, (p) async {
    final id = await sale('DR-1', p, 1000, status: 'partial_return');
    await txn('DR-1-M', p, 'memo', 'sales_return_balance', 100, 'sales_return',
        id);
    await txn('DR-1-X', p, 'memo', 'sales_return_balance', 250, 'sales_return',
        id,
        deleted: true);
    return id;
  });
  await customer('rounding', 40, 40,
      (p) => sale('RO-1', p, 100.3, paid: 60, rounding: 0.3));
  await customer('dead documents', 0, 50, (p) async {
    await sale('DD-C', p, 650, status: 'cancelled');
    await sale('DD-D', p, 600, deleted: true);
    return sale('DD-V', p, 700, status: 'voided');
  });

  // 1000 + 160 tax, 40% returned: the supplier is credited 464, not 400.
  await supplier('taxed purchase return', 696, 696, (p) async {
    final id = await purchase('TP-1', p, 1160, status: 'partial_return');
    await txn('TP-1-M', p, 'memo', 'purchase_return_balance', 464,
        'purchase_return', id);
    return id;
  });
  await supplier('edited purchase return', 900, 900, (p) async {
    final id = await purchase('EP-1', p, 1000, status: 'partial_return');
    await txn('EP-1-M', p, 'memo', 'purchase_return_balance', 300,
        'purchase_return', id);
    await txn('EP-1-X', p, 'memo', 'purchase_return_balance_reverse', 300,
        'purchase_return_reverse', id);
    await txn('EP-1-N', p, 'memo', 'purchase_return_balance', 100,
        'purchase_return', id);
    return id;
  });
  await supplier('dead purchases', 0, 50, (p) async {
    await purchase('DP-C', p, 650, status: 'cancelled');
    await purchase('DP-D', p, 600, deleted: true);
    await purchase('DP-R', p, 500, status: 'returned');
    return purchase('DP-V', p, 700, paid: 100, status: 'voided');
  });
  return cases;
}

/// What each reader shows as owed on the invoices of [c]'s party.
/// [branchId] is the branch of the invoices' warehouse; the seeded one has none.
Future<Map<String, double>> readOpenBalances(
    AppDatabase db, OpenBalanceCase c, {int branchId = -1}) async {
  final statement = await db.getPartyOpenInvoices(
      partyId: c.partyId, supplier: c.supplier, asOf: scenarioAsOf);
  final voucher = await db.getOpenInvoicesForParty(
      partyId: c.partyId, forSupplier: c.supplier);
  final aging = (await db.getArAgingReport(
          asOfDate: scenarioAsOf, customersOnly: !c.supplier))
      .where((r) => r.partyId == c.partyId);
  // A filter makes the financial-statement ageing invoice based.
  final scoped = (await (c.supplier
          ? db.getAgedPayables(scenarioAsOf, branchId: branchId)
          : db.getAgedReceivables(scenarioAsOf, branchId: branchId)))
      .where((r) => r['id'] == c.partyId);
  return {
    'statement ageing': statement.fold(0.0, (s, r) => s + r.remaining),
    'voucher allocation':
        voucher.fold(0.0, (s, r) => s + (r.total - r.paid)),
    if (c.card > 0.01)
      'ageing report': aging.fold(
          0.0,
          (s, r) =>
              s +
              r.bucket0_30 +
              r.bucket31_60 +
              r.bucket61_90 +
              r.bucket90Plus),
    'financial statements':
        scoped.fold(0.0, (s, r) => s + (r['totalBalance'] as double)),
    // What the purchase details dialog shows.
    'single invoice':
        await db.getInvoiceOpenRemaining(c.invoiceId, supplier: c.supplier),
  };
}

Future<void> expectOneOpenBalance(
    AppDatabase db, Map<String, OpenBalanceCase> cases) async {
  final wrong = <String>[];
  for (final MapEntry(key: name, value: c) in cases.entries) {
    final shown = await readOpenBalances(db, c);
    for (final MapEntry(key: reader, value: amount) in shown.entries) {
      if ((amount - c.open).abs() > 0.0005) {
        wrong.add('$name / $reader: $amount, expected ${c.open}');
      }
    }
  }
  expect(wrong, isEmpty, reason: wrong.join('\n'));
}
