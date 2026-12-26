// PERM-1 (R-6): cancelling an invoice a voucher or a cheque settled puts that
// money back on account — no allocation stays on the cancelled invoice, and the
// party's balance and ledger do not move for it.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';

import '../integration_pg/_support/ar1_open_balance_scenarios.dart';
import '../integration_pg/_support/fix40_settled_invoice.dart';
import '../integration_pg/_support/pay1_voucher_flow.dart';

Future<(double, double)> _onInvoice(VoucherFlow v, OpenBalanceCase c) async {
  final row = await v.db.customSelect(
      'SELECT COALESCE(SUM(a.allocated_amount), 0.0) AS net '
      'FROM payment_allocations a WHERE a.invoice_id = ${c.invoiceId} '
      "AND a.invoice_type = '${c.supplier ? 'purchase' : 'sales'}'")
      .getSingle();
  return ((row.data['net'] as num).toDouble(), (await v.read(c)).paid);
}

/// The party balance and what its ledger account nets to.
Future<(double, double)> _books(VoucherFlow v, OpenBalanceCase c) async {
  final party = (await v.db.getPartyById(c.partyId))!;
  final row = await v.db.customSelect(
      'SELECT COALESCE(SUM(l.debit - l.credit), 0.0) AS net '
      'FROM journal_entry_lines l JOIN journal_entries e ON e.id = l.entry_id '
      'WHERE l.account_id = ${party.accountId} AND e.is_posted = 1 '
      'AND e.is_deleted = 0').getSingle();
  return (party.balance, (row.data['net'] as num).toDouble());
}

void main() {
  for (final supplier in [true, false]) {
    final side = supplier ? 'purchase' : 'sale';
    for (final cheque in [false, true]) {
      test('$side paid by ${cheque ? 'a cheque' : 'a voucher'}: cancelling it '
          'returns the money on account', () async {
        final db = AppDatabase.forTesting();
        addTearDown(db.close);
        final v = (await SettledInvoice.create(db)).v;
        addTearDown(v.f.container.dispose);
        final c = await v.invoiceFor(supplier, 'party');
        final paper = cheque ? (await v.payByCheques(c, [1000])).single : null;
        if (!cheque) await v.pay(c, 1000);
        expect(await _onInvoice(v, c), (1000.0, 1000.0));

        if (supplier) {
          await db.voidPurchaseInvoice(c.invoiceId, deletedBy: v.f.userId);
        } else {
          await db.voidSalesInvoice(c.invoiceId, deletedBy: v.f.userId);
        }

        expect(await _onInvoice(v, c), (0.0, 0.0));
        // Credit: the party is 1000 ahead, by its card and by its ledger.
        expect(await _books(v, c), (-1000.0, supplier ? 1000.0 : -1000.0));

        if (paper != null) {
          await v.cheque(paper, 'bounced');
          expect(await _onInvoice(v, c), (0.0, 0.0));
          expect(await _books(v, c), (0.0, 0.0));
        }
      });
    }
  }
}
