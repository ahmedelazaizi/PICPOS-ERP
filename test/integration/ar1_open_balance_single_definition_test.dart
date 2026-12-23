// AR-1 / C6 + D1-D3: one definition of what is still open on an invoice, and
// voucher allocation that respects it.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/ar1_open_balance_scenarios.dart';

void main() {
  late AppDatabase db;
  late Map<String, OpenBalanceCase> cases;

  setUp(() async {
    db = AppDatabase.forTesting();
    cases = await seedOpenBalanceScenarios(db);
  });
  tearDown(() => db.close());

  Future<void> allocate(String name, double amount, {int? invoiceId}) async {
    final c = cases[name]!;
    await db.recordVoucherAllocations(
      paymentNumber: 'AR1-$name-$amount',
      paymentDate: scenarioAsOf,
      amount: amount,
      paymentMethod: 'cash',
      safeId: (await db.select(db.safes).get()).first.id,
      paymentType: c.supplier ? 'payment' : 'receipt',
      partyId: c.partyId,
      allocations: [
        (
          invoiceType: c.supplier ? 'purchase' : 'sales',
          invoiceId: invoiceId ?? c.invoiceId,
          amount: amount,
        ),
      ],
    );
  }

  Future<(double, String)> paidAndStatus(String name) async {
    final c = cases[name]!;
    if (c.supplier) {
      final i = await (db.select(db.purchaseInvoices)
            ..where((i) => i.id.equals(c.invoiceId)))
          .getSingle();
      return (i.paid, i.status);
    }
    final i = await (db.select(db.salesInvoices)
          ..where((i) => i.id.equals(c.invoiceId)))
        .getSingle();
    return (i.paid, i.status);
  }

  test('every reader shows the same open balance', () async {
    await expectOneOpenBalance(db, cases);
  });

  for (final (name, open) in [
    ('partial return', 600.0),
    ('return document', 300.0),
    ('taxed purchase return', 696.0),
  ]) {
    test('$name: settles at $open and keeps the return status', () async {
      await expectLater(allocate(name, open + 1), throwsStateError);
      expect(await paidAndStatus(name), (0.0, 'partial_return'));

      await allocate(name, open);
      expect(await paidAndStatus(name), (open, 'partial_return'));
      final shown = await readOpenBalances(db, cases[name]!);
      expect(shown.values.every((v) => v == 0), isTrue, reason: '$shown');
      await expectLater(allocate(name, 1), throwsStateError);
    });
  }

  test('an ordinary invoice still moves from partial to paid', () async {
    await allocate('unallocated voucher', 30);
    expect(await paidAndStatus('unallocated voucher'), (30.0, 'partial'));
    await allocate('unallocated voucher', 70);
    expect(await paidAndStatus('unallocated voucher'), (100.0, 'paid'));
  });

  test('a rounding difference does not keep an invoice open', () async {
    await allocate('rounding', 40);
    expect((await paidAndStatus('rounding')).$2, 'paid');
  });

  test('dead documents are never allocated and leave no payment row', () async {
    final sales = await (db.select(db.salesInvoices)
          ..where((i) =>
              i.invoiceNumber.isIn(['DD-C', 'DD-D', 'DD-V', 'FR-1', 'RD-1-RET'])))
        .get();
    expect(sales, hasLength(5));
    for (final i in sales) {
      await expectLater(
          allocate('dead documents', 1, invoiceId: i.id), throwsStateError,
          reason: i.invoiceNumber);
    }
    final purchases = await (db.select(db.purchaseInvoices)
          ..where((i) =>
              i.invoiceNumber.isIn(['DP-C', 'DP-D', 'DP-R', 'DP-V'])))
        .get();
    expect(purchases, hasLength(4));
    for (final i in purchases) {
      await expectLater(
          allocate('dead purchases', 1, invoiceId: i.id), throwsStateError,
          reason: i.invoiceNumber);
    }
    expect(await db.select(db.payments).get(), isEmpty);
    expect(await db.select(db.paymentAllocations).get(), isEmpty);
  });
}
