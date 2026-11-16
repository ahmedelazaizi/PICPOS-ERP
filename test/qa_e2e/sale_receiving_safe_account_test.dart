// Owner RC1: every payment debit must follow the safe that received it.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';

import 'qa_world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final engine in ['dao', 'factory', 'credit-dao', 'dao-deferred']) {
    for (final method in ['cash', 'card', 'click', 'transfer', 'bank', 'mixed', 'credit']
        .where((method) => engine != 'dao-deferred' || method != 'credit')) {
      test('$engine $method: receiving safe owns debit and journal balances', () async {
        final world = await QaWorld.create();
        addTearDown(world.dispose);
        final db = world.db;
        final catalog = await world.seedCatalog();
        final customer = await world.addCustomer('Receiving safe customer');
        final bank = await db.into(db.safes).insert(SafesCompanion.insert(
          name: 'Receiving bank', safeType: const Value('bank')));
        final click = await db.into(db.safes).insert(SafesCompanion.insert(
          name: 'Receiving click', safeType: const Value('click')));
        await db.linkUnlinkedSafesToSubAccounts();
        // The mixed case deliberately uses two different BANK safes: grouping
        // by safe type would lose one linked account. Card also lands in Click.
        final secondBank = await db.into(db.safes).insert(SafesCompanion.insert(
          name: 'Second bank', safeType: const Value('bank')));
        await db.linkUnlinkedSafesToSubAccounts();
        final paid = method == 'credit' ? 0.0 : engine == 'credit-dao' ? 40.0 : 100.0;
        final receiving = method == 'card' ? click : bank;
        final cash = method == 'cash' ? paid : 0.0;
        final bankPaid = ['card', 'transfer', 'bank'].contains(method) ? paid
            : method == 'mixed' ? paid * .3 : 0.0;
        final clickPaid = method == 'click' ? paid : method == 'mixed' ? paid * .7 : 0.0;
        final invoice = await db.createSalesInvoice(
          invoiceNumber: 'SAFE-$engine-$method', customerId: customer,
          warehouseId: catalog.warehouseId, userId: world.w.userId,
          subtotal: 100, discount: 0, tax: 0, total: 100, paid: paid,
          paymentMethod: method, cashAmount: cash, bankAmount: bankPaid,
          clickAmount: clickPaid, cashSafeId: world.cashSafeId,
          bankSafeId: receiving, clickSafeId: method == 'mixed' ? secondBank : bank,
          deferAutoPost: true, deliveryStatus: engine == 'dao-deferred' ? 'pending' : null,
          items: [SalesInvoiceItemsCompanion.insert(invoiceId: 0,
            productId: catalog.a, quantity: 1, unitPrice: 100,
            costPrice: const Value(60), total: 100)],
        );
        final stored = (await db.getSalesInvoiceById(invoice))!;
        if (engine == 'factory') {
          await world.w.container.read(journalEntryFactoryProvider).generateSalesAccountingEntry(
            invoiceId: invoice, invNumber: stored.invoiceNumber,
            tax: 0, paid: paid, remaining: 100 - paid, invoiceTotal: 100,
            paymentMethod: method, deliveryFee: 0, customerId: customer,
            items: await db.getSalesInvoiceItems(invoice),
          );
        } else if (engine == 'credit-dao' || method == 'credit') {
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
        expect(entries.single.read<double>('d'), closeTo(entries.single.read<double>('c'), .001));
        final expected = <int, double>{
          if (cash > 0) world.cashSafeId: cash,
          if (bankPaid > 0) receiving: bankPaid,
          if (clickPaid > 0) method == 'mixed' ? secondBank : bank: clickPaid,
        };
        for (final leg in expected.entries) {
          final safe = (await db.getSafeById(leg.key))!;
          expect(safe.balance, closeTo(leg.value, .001));
          final debit = await db.customSelect(
            'SELECT COALESCE(SUM(debit),0) d FROM journal_entry_lines WHERE entry_id=? AND account_id=?',
            variables: [Variable(entries.single.read<int>('id')), Variable(safe.linkedAccountId!)],
          ).getSingle();
          expect(debit.read<double>('d'), closeTo(leg.value, .001), reason: safe.name);
        }
        final party = (await db.getPartyById(customer))!;
        final ar = await db.customSelect(
          'SELECT COALESCE(SUM(debit),0) d FROM journal_entry_lines WHERE entry_id=? AND account_id=?',
          variables: [Variable(entries.single.read<int>('id')), Variable(party.accountId!)],
        ).getSingle();
        expect(ar.read<double>('d'), closeTo(100 - paid, .001));
      });
    }
  }
}
