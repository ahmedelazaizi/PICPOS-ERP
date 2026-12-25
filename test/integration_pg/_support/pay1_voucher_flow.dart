// PAY-1: a voucher settles the party's open invoices. Vouchers, cheques and
// returns go through the services the screens call; runs on SQLite
// (test/integration) and PostgreSQL.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/report_providers.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/presentation/treasury_picpos/widgets/receipt_dialog_allocations.dart';
import 'package:picpos_erp/services/cheque_receipt_service.dart';
import 'package:picpos_erp/services/voucher_allocation_save.dart';

import 'ar1_open_balance_scenarios.dart';
import 'ar1_return_cancel_flow.dart';

/// What the invoice and its party look like after a step.
typedef Settled = ({double paid, String status, double open, double balance});

class VoucherFlow {
  VoucherFlow(this.f);
  final ReturnCancelFlow f;
  AppDatabase get db => f.db;

  static Future<VoucherFlow> create(AppDatabase db) async {
    final f = await ReturnCancelFlow.create(db);
    final roleId = (await (db.select(db.users)
              ..where((u) => u.id.equals(f.userId)))
            .getSingle())
        .roleId!;
    final perm = await (db.select(db.permissions)
          ..where((p) => p.code.equals(PermissionCodes.purchasesCostEdit))
          ..limit(1))
        .getSingle();
    await db.addPermissionToRole(roleId, perm.id);
    // The PostgreSQL seed gives the drawer a branch; its shift belongs there.
    await db.update(db.shifts).write(ShiftsCompanion(
        branchId: Value((await db.getSafeById(f.safeId))!.branchId)));
    await db.adjustSafeBalance(f.safeId, 5000);
    return VoucherFlow(f);
  }

  /// Buys [units] × 100 on credit; from [supplierId], or from a new supplier.
  Future<OpenBalanceCase> buy(String name,
      {double units = 10, int? supplierId}) async {
    final party = supplierId ??
        await db.insertParty(PartiesCompanion.insert(
            name: name,
            isCustomer: const Value(false),
            isSupplier: const Value(true)));
    final id = await f.container
        .read(purchasesRepositoryProvider)
        .createInvoice(CreatePurchaseInvoiceParams(
          supplierId: party,
          warehouseId: f.warehouseId,
          paid: 0,
          paymentMethod: 'credit',
          userId: f.userId,
          items: [
            PurchaseItemParams(
                productId: f.productId,
                quantity: units,
                unitCost: 100,
                salePrice: 0,
                taxRate: 0,
                taxAmount: 0),
          ],
        ));
    return (
      partyId: party,
      invoiceId: id,
      supplier: true,
      open: units * 100,
      card: units * 100,
    );
  }

  Future<OpenBalanceCase> invoiceFor(bool supplier, String name) =>
      supplier ? buy(name) : f.sell(name);

  Future<void> returnUnits(OpenBalanceCase c, double units) async {
    if (!c.supplier) return f.returnUnits(c, units);
    final line =
        (await db.getPurchaseInvoiceItemsWithProduct(c.invoiceId)).single.item;
    await f.container.read(purchasesRepositoryProvider).processPurchaseReturn(
      invoice: (await db.getPurchaseInvoiceById(c.invoiceId))!,
      reason: 'pay1',
      returnItems: [
        PurchaseReturnItem(
            itemId: line.id,
            productId: line.productId,
            returnQuantity: units,
            unitCost: line.unitCost,
            taxAmount: line.taxAmount,
            originalQuantity: line.quantity),
      ],
    );
  }

  /// The allocation a voucher dialog proposes for [amount], untouched by hand.
  Future<ReceiptAllocationSave> proposed(OpenBalanceCase c, double amount,
      {String method = 'cash', int? firstInvoiceId}) async {
    final treasury = f.container.read(treasuryRepositoryProvider);
    final open = [
      for (final i in await treasury.getOpenInvoicesForParty(
          partyId: c.partyId, forSupplier: c.supplier))
        (
          invoiceType: i.invoiceType,
          id: i.id,
          number: i.number,
          date: i.date,
          total: i.total,
          paid: i.paid,
        ),
    ];
    final state = ReceiptDialogAllocations(firstInvoiceId)
      ..synchronize(c.partyId, amount, open);
    final save = state.prepare(
      partyId: c.partyId,
      safeId: f.safeId,
      userId: f.userId,
      amount: amount,
      method: method,
      voucherNumber: 'PAY1-${c.invoiceId}-$amount',
      voucherRowId: 0,
      supplier: c.supplier,
    );
    state.dispose();
    await preflightReceiptAllocations(treasury, save.preflight);
    return save;
  }

  /// A cash voucher for [amount], allocated as proposed.
  Future<void> pay(OpenBalanceCase c, double amount,
      {int? firstInvoiceId}) async {
    final save = await proposed(c, amount, firstInvoiceId: firstInvoiceId);
    final treasury = f.container.read(treasuryRepositoryProvider);
    final id = c.supplier
        ? await treasury.createPaymentVoucher(
            amount: amount,
            category: 'supplier_payment',
            safeId: f.safeId,
            partyId: c.partyId)
        : await treasury.createReceiptVoucher(
            amount: amount,
            category: 'customer_payment',
            safeId: f.safeId,
            partyId: c.partyId);
    await recordReceiptAllocations(db, save.withVoucherRowId(id));
  }

  /// A cheque voucher; returns the paper ids in the order of [cheques].
  Future<List<int>> payByCheques(
      OpenBalanceCase c, List<double> cheques) async {
    final amount = cheques.fold(0.0, (s, a) => s + a);
    final save = await proposed(c, amount, method: 'check');
    final papers = [
      for (var i = 0; i < cheques.length; i++)
        (paperGid: paperGid(c, i), amount: cheques[i]),
    ];
    final now = DateTime.now();
    final due = now.add(const Duration(days: 30));
    final ids = <int>[];
    if (c.supplier) {
      final repo = f.container.read(commercialPapersRepositoryProvider);
      for (final p in papers) {
        ids.add(await repo.createPaper(
            paperNumber: p.paperGid,
            type: 'cheque',
            direction: 'issued',
            partyId: c.partyId,
            amount: p.amount,
            issueDate: now,
            dueDate: due,
            globalId: p.paperGid));
      }
    } else {
      final result = await db.createChequeReceipt(ChequeReceiptRequest(
        globalId: 'pay1-voucher-${c.invoiceId}',
        safeId: f.safeId,
        category: 'customer_payment',
        partyId: c.partyId,
        lines: [
          for (final p in papers)
            ChequeReceiptLine(
                number: p.paperGid,
                amount: p.amount,
                dueDate: due,
                issueDate: now,
                partyId: c.partyId,
                globalId: p.paperGid),
        ],
      ));
      ids.addAll(result.paperIds);
    }
    await recordReceiptAllocations(
        db, save.withVoucherRowId(ids.first, cheques: papers));
    return ids;
  }

  static String paperGid(OpenBalanceCase c, int i) =>
      'pay1-${c.supplier ? 'out' : 'in'}-${c.invoiceId}-$i';

  Future<void> cheque(int paperId, String status) => db.changePaperStatus(
      paperId: paperId, newStatus: status, changedBy: f.userId);

  Future<Settled> read(OpenBalanceCase c) async {
    final (double paid, String status) = c.supplier
        ? await (db.select(db.purchaseInvoices)
              ..where((i) => i.id.equals(c.invoiceId)))
            .getSingle()
            .then((i) => (i.paid, i.status))
        : await f.invoice(c).then((i) => (i.paid, i.status));
    return (
      paid: paid,
      status: status,
      open: await db.getInvoiceOpenRemaining(c.invoiceId, supplier: c.supplier),
      balance: (await db.getPartyById(c.partyId))!.balance,
    );
  }

  /// The invoice, the account statement, both ageings and the voucher screen
  /// say the same thing. [balance] is below [open] by what stays on account.
  Future<void> expectSettled(OpenBalanceCase c, Settled want, String step) async {
    expect(await read(c), want, reason: step);
    final statement = await db.getPartyStatement(c.partyId);
    expect(statement.last.balance.abs(), want.balance.abs(),
        reason: '$step: closing balance of the account statement');
    final tab = await db.getPartyOpenInvoices(
        partyId: c.partyId, supplier: c.supplier);
    expect(tab.fold(0.0, (s, r) => s + r.remaining), want.open,
        reason: '$step: ageing tab of the statement');
    if (want.balance > 0) {
      final rows = (await db.getArAgingReport(
              asOfDate: DateTime.now().add(const Duration(days: 1)),
              customersOnly: !c.supplier))
          .where((r) => r.partyId == c.partyId);
      expect(
          rows.fold(
              0.0,
              (s, r) =>
                  s +
                  r.bucket0_30 +
                  r.bucket31_60 +
                  r.bucket61_90 +
                  r.bucket90Plus),
          want.open,
          reason: '$step: ageing report');
    }
    if (!c.supplier) {
      final i = await f.invoice(c);
      expect(i.paid,
          i.paidUnallocated + await db.getPaymentAllocationsTotal(i.id),
          reason: '$step: what a client recalculates after a pull');
    }
  }
}

void voucherFlowTests(Future<AppDatabase> Function() open) {
  late VoucherFlow v;
  // One database for the file: every test has its own party and invoices.
  setUpAll(() async => v = await VoucherFlow.create(await open()));
  tearDownAll(() => v.f.container.dispose());

  for (final supplier in [false, true]) {
    final side = supplier ? 'supplier' : 'customer';

    test('$side: partial, full and excess payment', () async {
      final part = await v.invoiceFor(supplier, '$side partial');
      final journals = (await v.db.select(v.db.journalEntries).get()).length;
      final moves = (await v.db.select(v.db.safeTransactions).get()).length;
      await v.pay(part, 400);
      await v.expectSettled(part,
          (paid: 400, status: 'partial', open: 600, balance: 600), 'partial');
      expect((await v.db.select(v.db.journalEntries).get()).length,
          journals + 1, reason: 'the allocation posts no second entry');
      expect((await v.db.select(v.db.safeTransactions).get()).length,
          moves + 1, reason: 'and moves no second amount');
      await v.pay(part, 600);
      await v.expectSettled(part,
          (paid: 1000, status: 'paid', open: 0, balance: 0), 'then the rest');

      final over = await v.invoiceFor(supplier, '$side excess');
      await v.pay(over, 1300);
      await v.expectSettled(
          over,
          (paid: 1000, status: 'paid', open: 0, balance: -300),
          'excess stays on account');
    });

    test('$side: the same after a partial return of 400', () async {
      for (final (amount, paid) in [(250.0, 250.0), (600.0, 600.0), (900.0, 600.0)]) {
        final c = await v.invoiceFor(supplier, '$side return $amount');
        await v.returnUnits(c, 4);
        await v.pay(c, amount);
        await v.expectSettled(
            c,
            (
              paid: paid,
              status: 'partial_return',
              open: 600 - paid,
              balance: 600 - amount,
            ),
            'paid $amount of 600');
      }
    });

    test('$side: a returned cheque reopens only what it had settled',
        () async {
      final c = await v.invoiceFor(supplier, '$side cheques');
      final papers = await v.payByCheques(c, [300, 500]);
      const both = (paid: 800.0, status: 'partial', open: 200.0, balance: 200.0);
      await v.expectSettled(c, both, 'two cheques');
      await v.cheque(papers.last, 'bounced');
      const first =
          (paid: 300.0, status: 'partial', open: 700.0, balance: 700.0);
      await v.expectSettled(c, first, 'second cheque returned');
      await v.db.reverseChequeAllocations(VoucherFlow.paperGid(c, 1));
      await v.expectSettled(c, first, 'a replay changes nothing');
      if (!supplier) {
        await v.cheque(papers.last, 'deposited');
        await v.expectSettled(c, both, 'presented again');
        await v.cheque(papers.last, 'bounced');
        await v.expectSettled(c, first, 'returned again');
      }
      await v.cheque(papers.first, 'bounced');
      await v.expectSettled(
          c,
          (paid: 0, status: 'pending', open: 1000, balance: 1000),
          'both returned');
    });
  }

  test('oldest first by default; the invoice whose button was used comes first',
      () async {
    final older = await v.buy('two invoices', units: 3);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    final newer = await v.buy('', units: 4, supplierId: older.partyId);
    await v.pay(older, 100);
    expect((await v.read(older)).paid, 100);
    expect((await v.read(newer)).paid, 0);
    await v.pay(older, 450, firstInvoiceId: newer.invoiceId);
    expect((await v.read(newer)).paid, 400);
    expect((await v.read(older)).paid, 150);
    expect((await v.read(older)).balance, 150);
  });

  test('a cheque saved before this link keeps its invoice as it was', () async {
    final c = await v.f.sell('older voucher');
    final papers = await v.payByCheques(c, [1000]);
    await v.db.customStatement("UPDATE payments SET global_id = 'older-random' "
        "WHERE global_id = '${chequeAllocationGid(VoucherFlow.paperGid(c, 0))}'");
    await v.cheque(papers.single, 'bounced');
    expect(await v.read(c),
        (paid: 1000.0, status: 'paid', open: 0.0, balance: 1000.0));
  });

  test('an open ageing report rereads after a voucher', () async {
    final c = await v.f.sell('live ageing');
    final params = (
      asOfDate: DateTime.now().add(const Duration(days: 1)),
      customersOnly: true
    );
    final container = v.f.container;
    final seen = <double>[];
    final sub = container.listen(arAgingReportProvider(params), (_, next) {
      if (!next.isLoading && next.hasValue) {
        final rows = next.value!.where((r) => r.partyId == c.partyId);
        seen.add(rows.fold(0.0, (s, r) => s + r.bucket0_30 + r.bucket31_60 + r.bucket61_90 + r.bucket90Plus));
      }
    });
    addTearDown(sub.close);
    Future<void> until(double amount) async {
      for (var i = 0; i < 200 && (seen.isEmpty || seen.last != amount); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(seen.lastOrNull, amount);
    }

    await until(1000);
    await v.pay(c, 400);
    await until(600);
  });
}
