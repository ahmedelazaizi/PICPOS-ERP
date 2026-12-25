// FIX-40: an invoice settled by a voucher or a cheque is then edited or voided.
// After every step the safe, the party's ledger account and `parties.balance`
// say the same thing. Runs on SQLite (test/integration) and PostgreSQL.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/purchase_edit_change.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';

import 'ar1_open_balance_scenarios.dart';
import 'pay1_voucher_flow.dart';

/// What the books say about an invoice and its party.
typedef Books = ({
  double safe,
  double ledger,
  double balance,
  double paid,
  String status,
  double open,
});

class SettledInvoice {
  SettledInvoice(this.v);
  final VoucherFlow v;
  AppDatabase get db => v.db;

  static Future<SettledInvoice> create(AppDatabase db) async {
    final v = await VoucherFlow.create(db);
    // The sales side is locked in production; its void path is still tested.
    await db.setSetting('invoice_edit_policy', 'open');
    final roleId = (await (db.select(db.users)
              ..where((u) => u.id.equals(v.f.userId)))
            .getSingle())
        .roleId!;
    for (final code in const [
      PermissionCodes.purchasesEdit,
      PermissionCodes.voidPaidInvoice,
    ]) {
      final perm = await (db.select(db.permissions)
            ..where((p) => p.code.equals(code))
            ..limit(1))
          .getSingle();
      await db.addPermissionToRole(roleId, perm.id);
    }
    return SettledInvoice(v);
  }

  Future<double> _sum(String sql, [List<Variable<Object>> vars = const []]) async =>
      ((await db.customSelect(sql, variables: vars).getSingle())
              .data
              .values
              .single as num)
          .toDouble();

  /// What the party owes us by its own ledger account; a supplier we owe is
  /// positive, as in `parties.balance`.
  Future<double> _ledger(OpenBalanceCase c) async {
    final party = (await db.getPartyById(c.partyId))!;
    expect(party.accountId, isNotNull, reason: 'the party has its own account');
    final net = await _sum(
        'SELECT COALESCE(SUM(l.debit - l.credit), 0.0) FROM journal_entry_lines l '
        'JOIN journal_entries e ON e.id = l.entry_id '
        'WHERE l.account_id = ? AND e.is_posted = ${db.sqlBool(true)} '
        'AND e.is_deleted = ${db.sqlBool(false)}',
        [Variable<int>(party.accountId!)]);
    return double.parse((c.supplier ? -net : net).toStringAsFixed(3));
  }

  Future<Books> read(OpenBalanceCase c) async {
    final s = await v.read(c);
    return (
      safe: (await db.getSafeById(v.f.safeId))!.balance,
      ledger: await _ledger(c),
      balance: s.balance,
      paid: s.paid,
      status: s.status,
      open: s.open,
    );
  }

  Future<void> expectBooks(OpenBalanceCase c, Books want, String step) async =>
      expect(await read(c), want, reason: step);

  /// Saves the purchase the way the invoice screen does.
  Future<PurchaseEditOutcome> edit(OpenBalanceCase c,
          {required double units,
          required double paid,
          int? supplierId,
          String? notes}) =>
      v.f.container.read(purchasesRepositoryProvider).updateInvoice(
            UpdatePurchaseInvoiceParams(
              invoiceId: c.invoiceId,
              supplierId: supplierId ?? c.partyId,
              warehouseId: v.f.warehouseId,
              paid: paid,
              paymentMethod: 'credit',
              notes: notes,
              userId: v.f.userId,
              items: [
                PurchaseItemParams(
                    productId: v.f.productId,
                    quantity: units,
                    unitCost: 100,
                    salePrice: 0,
                    taxRate: 0,
                    taxAmount: 0),
              ],
            ),
          );

  Future<void> voidPurchase(OpenBalanceCase c) => db.voidPurchaseInvoice(
      c.invoiceId,
      reason: 'fix40',
      deletedBy: v.f.userId);

  /// Rows the engine may not add to when it refuses.
  Future<List<double>> rowCounts() async => [
        for (final table in const [
          'journal_entries',
          'safe_transactions',
          'stock_movements',
        ])
          await _sum('SELECT COUNT(*) FROM $table'),
      ];
}

void settledInvoiceTests(Future<AppDatabase> Function() open) {
  late SettledInvoice s;
  late VoucherFlow v;
  setUpAll(() async {
    s = await SettledInvoice.create(await open());
    v = s.v;
  });
  tearDownAll(() => v.f.container.dispose());

  Future<double> safeNow() async =>
      (await v.db.getSafeById(v.f.safeId))!.balance;

  group('P-1: editing a purchase settled by a voucher', () {
    test('the safe pays once and the ledger follows the new total', () async {
      final c = await v.buy('edit after voucher');
      final safe = await safeNow();
      await v.pay(c, 1000);
      await s.expectBooks(c, (
        safe: safe - 1000, ledger: 0, balance: 0,
        paid: 1000, status: 'paid', open: 0,
      ), 'settled by the voucher');

      expect(await s.edit(c, units: 10, paid: 1000),
          PurchaseEditOutcome.unchanged);
      await s.expectBooks(c, (
        safe: safe - 1000, ledger: 0, balance: 0,
        paid: 1000, status: 'paid', open: 0,
      ), 'saved without a change');

      expect(await s.edit(c, units: 11, paid: 1000),
          PurchaseEditOutcome.reposted);
      await s.expectBooks(c, (
        safe: safe - 1000, ledger: 100, balance: 100,
        paid: 1000, status: 'partial', open: 100,
      ), 'one unit more');

      await s.voidPurchase(c);
      await s.expectBooks(c, (
        safe: safe - 1000, ledger: -1000, balance: -1000,
        paid: 1000, status: 'voided', open: 0,
      ), 'then voided: the voucher stays on account');
    });

    test('a direct payment beside the voucher is the only part re-recorded',
        () async {
      final c = await v.buy('edit, both kinds');
      final safe = await safeNow();
      await v.db.addPurchasePayment(
          invoiceId: c.invoiceId,
          amount: 300,
          safeId: v.f.safeId,
          userId: v.f.userId);
      await v.pay(c, 500);
      await s.edit(c, units: 11, paid: 800);
      await s.expectBooks(c, (
        safe: safe - 800, ledger: 300, balance: 300,
        paid: 800, status: 'partial', open: 300,
      ), 'quantity');
      await s.edit(c, units: 11, paid: 600);
      await s.expectBooks(c, (
        safe: safe - 600, ledger: 500, balance: 500,
        paid: 600, status: 'partial', open: 500,
      ), 'the direct part lowered to 100');
      await s.voidPurchase(c);
      await s.expectBooks(c, (
        safe: safe - 500, ledger: -500, balance: -500,
        paid: 600, status: 'voided', open: 0,
      ), 'the void gives back the direct part only');
    });

    test('refused when the invoice would no longer hold what was allocated',
        () async {
      final c = await v.buy('edit refused');
      final other = await v.buy('another supplier', units: 1);
      await v.pay(c, 1000);
      final before = await s.read(c);
      final rows = await s.rowCounts();
      for (final (name, attempt) in [
        ('total below', () => s.edit(c, units: 9, paid: 900)),
        ('paid below', () => s.edit(c, units: 11, paid: 999.999)),
        ('supplier', () => s.edit(c, units: 10, paid: 1000, supplierId: other.partyId)),
      ]) {
        await expectLater(
            attempt(),
            throwsA(isA<PurchaseEditBlockedException>()
                .having((e) => '$e', 'message', contains('1000.000'))),
            reason: name);
        await s.expectBooks(c, before, name);
        expect(await s.rowCounts(), rows, reason: name);
      }
      expect((await v.db.getPurchaseInvoiceById(c.invoiceId))!.supplierId,
          c.partyId);
    });

    test('a cheque returned after the edit reopens the new total', () async {
      final c = await v.buy('edit after cheque');
      final papers = await v.payByCheques(c, [1000]);
      final safe = await safeNow();
      await s.edit(c, units: 11, paid: 1000);
      await s.expectBooks(c, (
        safe: safe, ledger: 100, balance: 100,
        paid: 1000, status: 'partial', open: 100,
      ), 'edited');
      await v.cheque(papers.single, 'bounced');
      await s.expectBooks(c, (
        safe: safe, ledger: 1100, balance: 1100,
        paid: 0, status: 'pending', open: 1100,
      ), 'returned');
      // Nothing is allocated any more, so nothing holds the supplier.
      final other = await v.buy('takes the invoice over', units: 1);
      await s.edit(c, units: 11, paid: 0, supplierId: other.partyId);
      expect((await v.db.getPartyById(c.partyId))!.balance, 0);
      expect((await v.db.getPartyById(other.partyId))!.balance, 1200);
    });
  });

  group('P-2: voiding an invoice settled by a voucher or a cheque', () {
    for (final supplier in [true, false]) {
      final side = supplier ? 'purchase' : 'sale';
      Future<void> cancel(OpenBalanceCase c) => supplier
          ? s.voidPurchase(c)
          : v.db.voidSalesInvoice(c.invoiceId,
              reason: 'fix40', deletedBy: v.f.userId);
      Future<void> delete(OpenBalanceCase c) => supplier
          ? v.db.deletePurchaseInvoice(c.invoiceId, deletedBy: v.f.userId)
          : v.db.deleteSalesInvoice(c.invoiceId, deletedBy: v.f.userId);

      for (final (verb, act) in [('void', cancel), ('delete', delete)]) {
        test('$side, $verb: the voucher stays on account', () async {
          for (final paid in [1000.0, 400.0]) {
            final c = await v.invoiceFor(supplier, '$side $verb $paid');
            await v.pay(c, paid);
            final safe = await safeNow();
            await act(c);
            await s.expectBooks(c, (
              safe: safe, ledger: -paid, balance: -paid,
              paid: paid, status: 'voided', open: 0,
            ), 'paid $paid');
          }
        });

        test('$side, $verb: a cheque returned afterwards leaves nothing',
            () async {
          final c = await v.invoiceFor(supplier, '$side $verb cheque');
          final papers = await v.payByCheques(c, [1000]);
          final safe = await safeNow();
          await act(c);
          await s.expectBooks(c, (
            safe: safe, ledger: -1000, balance: -1000,
            paid: 1000, status: 'voided', open: 0,
          ), 'cancelled');
          await v.cheque(papers.single, 'bounced');
          await s.expectBooks(c, (
            safe: safe, ledger: 0, balance: 0,
            paid: 0, status: 'voided', open: 0,
          ), 'returned');
        });
      }
    }

    test('purchase: a payment above the total is given back whole', () async {
      final c = await v.buy('overpaid');
      final safe = await safeNow();
      await s.edit(c, units: 10, paid: 1200);
      await s.expectBooks(c, (
        safe: safe - 1200, ledger: -200, balance: -200,
        paid: 1200, status: 'paid', open: 0,
      ), 'overpaid');
      await s.voidPurchase(c);
      await s.expectBooks(c, (
        safe: safe, ledger: 0, balance: 0,
        paid: 1200, status: 'voided', open: 0,
      ), 'voided');
    });
  });

  test('P-7: a payment counts the invoices it still settles', () async {
    Future<(double, int)> shown(OpenBalanceCase c) async {
      final row =
          (await v.db.getPartyPaymentMatches(partyId: c.partyId)).single;
      return (row.allocated, row.invoiceCount);
    }

    final c = await v.f.sell('matching');
    final papers = await v.payByCheques(c, [500]);
    expect(await shown(c), (500.0, 1));
    await v.cheque(papers.single, 'bounced');
    await v.cheque(papers.single, 'deposited');
    expect(await shown(c), (500.0, 1), reason: 'returned and presented again');

    final two = await v.buy('two invoices', units: 3);
    await v.buy('', units: 4, supplierId: two.partyId);
    await v.pay(two, 700);
    expect(await shown(two), (700.0, 2));
  });
}