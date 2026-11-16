// Regression: partial/stale treasury receipts must not change invoice paid legs.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';

import 'qa_world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const scenarios = [
    (name: 'partial receipt', paid: 100.0, receipt: 40.0, rounding: 0.0),
    (name: 'stale receipt after edit', paid: 60.0, receipt: 100.0, rounding: 0.0),
    (name: 'different receipt amount', paid: 25.22, receipt: 11.24, rounding: 0.0),
    (name: 'sub-cent receipt difference', paid: 100.0, receipt: 99.996, rounding: 0.0),
    (name: 'no receipts', paid: 100.0, receipt: 0.0, rounding: 0.0),
    (name: 'stale receipt after paid cleared', paid: 0.0, receipt: 100.0, rounding: 0.0),
    (name: 'rounding adjustment', paid: 100.0, receipt: 100.02, rounding: 0.02),
  ];
  for (final engine in ['dao', 'factory', 'credit-dao', 'dao-deferred', 'credit-deferred']) {
    for (final scenario in scenarios) {
      if (scenario.rounding != 0 && !['dao', 'factory'].contains(engine)) continue;
      test('$engine ${scenario.name}: paid total and receiving account survive', () async {
        final world = await QaWorld.create();
        addTearDown(world.dispose);
        final db = world.db;
        final catalog = await world.seedCatalog();
        final customer = await world.addCustomer('Receipt mismatch customer');
        final bank = await db.into(db.safes).insert(SafesCompanion.insert(
          name: 'Receipt receiving bank', safeType: const Value('bank')));
        await db.linkUnlinkedSafesToSubAccounts();
        final total = 100 + scenario.rounding;
        final invoice = await db.createSalesInvoice(
          invoiceNumber: 'MISMATCH-$engine-${scenarios.indexOf(scenario)}', customerId: customer,
          warehouseId: catalog.warehouseId, userId: world.w.userId,
          subtotal: total, discount: 0, tax: 0, total: total, paid: 100,
          paymentMethod: 'click', clickAmount: 100, clickSafeId: bank,
          roundingAdjustment: scenario.rounding,
          deferAutoPost: true, deliveryStatus: engine.endsWith('deferred') ? 'pending' : null,
          items: [SalesInvoiceItemsCompanion.insert(invoiceId: 0,
            productId: catalog.a, quantity: 1, unitPrice: total,
            costPrice: const Value(60), total: total)],
        );
        final receiptQuery = db.update(db.safeTransactions)..where((row) =>
          row.referenceType.equals('sales_invoice') & row.referenceId.equals(invoice));
        if (scenario.receipt == 0) {
          await (db.delete(db.safeTransactions)..where((row) =>
            row.referenceType.equals('sales_invoice') & row.referenceId.equals(invoice))).go();
        } else {
          await receiptQuery.write(SafeTransactionsCompanion(amount: Value(scenario.receipt)));
        }
        // Reproduce edit/reversal timing: invoice header has moved on, receipts have not.
        await (db.update(db.salesInvoices)..where((row) => row.id.equals(invoice))).write(
          SalesInvoicesCompanion(paid: Value(scenario.paid), clickPaid: Value(scenario.paid)));
        final stored = (await db.getSalesInvoiceById(invoice))!;
        if (engine == 'factory') {
          await world.w.container.read(journalEntryFactoryProvider).generateSalesAccountingEntry(
            invoiceId: invoice, invNumber: stored.invoiceNumber,
            tax: 0, paid: scenario.paid, remaining: 100 - scenario.paid,
            invoiceTotal: total, roundingAdjustment: scenario.rounding,
            paymentMethod: 'click', deliveryFee: 0, customerId: customer,
            items: await db.getSalesInvoiceItems(invoice),
          );
        } else if (engine == 'credit-dao' || engine == 'credit-deferred') {
          await db.autoPostCreditSale(stored);
        } else {
          await db.autoPostCashSale(stored);
        }
        final entries = await db.customSelect(
          'SELECT e.id, SUM(l.debit) d, SUM(l.credit) c FROM journal_entries e '
          'JOIN journal_entry_lines l ON l.entry_id=e.id '
          "WHERE e.reference_id=? AND e.reference_type IN ('sale','sales_invoice','deferred_sale') GROUP BY e.id",
          variables: [Variable(invoice)],
        ).get();
        expect(entries, hasLength(1));
        final entry = entries.single;
        expect(entry.read<double>('d'), closeTo(entry.read<double>('c'), .000001));
        if (scenario.receipt > 0) {
          final safe = (await db.getSafeById(bank))!;
          final bankDebit = await db.customSelect(
            'SELECT COALESCE(SUM(debit),0) d FROM journal_entry_lines WHERE entry_id=? AND account_id=?',
            variables: [Variable(entry.read<int>('id')), Variable(safe.linkedAccountId!)],
          ).getSingle();
          final expectedReceipt = scenario.receipt.clamp(0, scenario.paid);
          expect(bankDebit.read<double>('d'), closeTo(expectedReceipt, .000001));
        }
        final party = (await db.getPartyById(customer))!;
        final paidDebit = await db.customSelect(
          'SELECT COALESCE(SUM(l.debit),0) d FROM journal_entry_lines l '
          'JOIN accounts a ON a.id=l.account_id WHERE l.entry_id=? '
          "AND a.code LIKE '111%'",
          variables: [Variable(entry.read<int>('id'))],
        ).getSingle();
        expect(paidDebit.read<double>('d'), closeTo(scenario.paid, .000001),
          reason: 'Paid legs must equal the invoice paid amount, not treasury receipts');
        final receivable = await db.customSelect(
          'SELECT COALESCE(SUM(debit),0) d FROM journal_entry_lines WHERE entry_id=? AND account_id=?',
          variables: [Variable(entry.read<int>('id')), Variable(party.accountId!)],
        ).getSingle();
        if (!engine.endsWith('deferred')) {
          expect(receivable.read<double>('d'), closeTo(100 - scenario.paid, .000001));
        }
      });
    }
  }
}
