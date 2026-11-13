// P0-B — سيناريوهات تكميلية عالية الخطورة (وردية/بنك/إلغاء): تُنفَّذ بالخدمات الحقيقية.
// الاسم = رقم السيناريو في .agents/qa/scenario_catalog.md.
@Tags(['qa', 'p0'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';

import 'qa_world.dart';

typedef _F = ({QaWorld q, QaCatalog cat, QaUser cashier, int shift});

Future<_F> _fresh({double opening = 0}) async {
  final q = await QaWorld.create();
  addTearDown(q.dispose);
  final cat = await q.seedCatalog();
  final cashier = await q.user(QaRole.cashier);
  final shift = await q.openShift(cashier, opening: opening);
  return (q: q, cat: cat, cashier: cashier, shift: shift);
}

/// فروق (رصيد الخزنة − حركة حسابها في الأستاذ) لكل خزنة مرتبطة بحساب.
Future<Map<String, double>> _safeVsLedger(QaWorld q) async {
  final rows = await q.db.customSelect(
      'select s.name, s.balance b, '
      '(select coalesce(sum(l.debit - l.credit),0) from journal_entry_lines l '
      ' join journal_entries e on e.id = l.entry_id '
      ' where l.account_id = s.linked_account_id and e.is_deleted = 0) led '
      'from safes s where s.linked_account_id is not null').get();
  return {
    for (final r in rows) '${r.data['name']}': (r.data['b'] as num).toDouble() - (r.data['led'] as num).toDouble()
  };
}

void main() {
  // ───────────────────────── SHF-005 ─────────────────────────
  group('[SHF-005] ملخص الإغلاق بعد: بيع نقدي/بطاقة/آجل، مرتجع نقدي، مصروف، سند قبض، مرتجع مشتريات', () {
    test('كل مبلغ في خانته، المتوقع = افتتاحي + داخل − خارج، والإغلاق بالعدّ الصحيح بلا فرق', () async {
      final f = await _fresh(opening: 100);
      final q = f.q;
      final cust = await q.addCustomer('عميل SHF5');
      final sup = await q.addSupplier('مورد SHF5');

      final cashInv = await q.sell(f.cashier, [q.line(f.cat.a, 4, 100)]); // نقد 400
      await q.sell(f.cashier, [q.line(f.cat.b, 2, 80)], method: 'card'); // بنك 160
      await q.sell(f.cashier, [q.line(f.cat.a, 2, 100)], method: 'credit', customerId: cust); // آجل 200
      expect(await q.returnInvoice(f.cashier, cashInv, {f.cat.a: 1}), isTrue); // مرتجع نقد 100
      await q.db.createPaymentVoucher(
          amount: 30, category: 'expense', safeId: q.cashSafeId, userId: f.cashier.id); // مصروف 30
      await q.receiptFromCustomer(f.cashier, cust, 50); // قبض 50
      await q.paymentToSupplier(f.cashier, sup, 40); // سند صرف مورد 40

      final agg = await q.shiftTotals(f.shift, forUser: f.cashier);
      expect(agg.salesCash, closeTo(400, kEps));
      expect(agg.salesBank, closeTo(160, kEps));
      expect(agg.salesCredit, closeTo(200, kEps));
      expect(agg.returnsCash, closeTo(100, kEps));
      expect(agg.expensesCash, closeTo(30, kEps), reason: 'المصروف في خانته');
      expect(agg.receiptCash, closeTo(50, kEps));
      expect(agg.paymentCash, closeTo(40, kEps));
      expect(agg.systemCash, closeTo(100 + 400 + 50 - 100 - 30 - 40, kEps));
      expect(agg.systemBank, closeTo(160, kEps));
      // الخزنة النقدية الفعلية = المتوقع (الافتتاحي لا يدخل الخزنة في هذا العالم)
      expect(await q.safeBalance(), closeTo(agg.systemCash - 100, kEps));

      final s = await q.closeShift(f.shift, counted: agg.systemCash);
      expect(s.variance, closeTo(0, kEps));
      expect(await q.w.linesOf('shift_close', f.shift), isEmpty, reason: 'لا فرق ⇒ لا قيد فروقات');
      await q.journalBalanced();
    });
  });

  // ───────────────────────── SHF-005b: إلغاء فاتورة مختلطة ─────────────────────────
  group('[SHF-005] إلغاء فاتورة مختلطة/بطاقة', () {
    test('بعد إلغاء فاتورة بطاقة (بصلاحية): خزنة البنك = حسابها والمخزون يعود', () async {
      final f = await _fresh();
      final q = f.q;
      await q.grant(f.cashier, PermissionCodes.voidPaidInvoice);
      final inv = await q.sell(f.cashier, [q.line(f.cat.a, 3, 100)], method: 'card');
      await q.db.voidSalesInvoice(inv, deletedBy: f.cashier.id);
      expect(await q.stockOf(f.cat.a), closeTo(50, kEps));
      final diffs = await _safeVsLedger(q);
      for (final e in diffs.entries) {
        expect(e.value, closeTo(0, kEps), reason: 'خزنة ${e.key} بعد إلغاء فاتورة بطاقة');
      }
      await q.journalBalanced();
    });

    test('بعد إلغاء فاتورة مختلطة: خزنتا النقد والبنك = حسابيهما', () async {
      final f = await _fresh();
      final q = f.q;
      await q.grant(f.cashier, PermissionCodes.voidPaidInvoice);
      final inv = await q.sell(f.cashier, [q.line(f.cat.a, 2, 100)], method: 'mixed', cash: 120, bank: 80);
      await q.db.voidSalesInvoice(inv, deletedBy: f.cashier.id);
      for (final e in (await _safeVsLedger(q)).entries) {
        expect(e.value, closeTo(0, kEps), reason: 'خزنة ${e.key} بعد إلغاء فاتورة مختلطة');
      }
      await q.journalBalanced();
    });
  });

  // ───────────────────────── RET-011b: استبدال فاتورة بطاقة ─────────────────────────
  group('[RET-011] استبدال/مرتجع فاتورة بطاقة', () {
    test('[RET-011] [DEFECT-012] مرتجع فاتورة بطاقة: خزنة البنك = حسابها في الأستاذ',
        skip: 'DEFECT-012: مرتجع الجزء البنكي يُقيَّد على الحساب المعيَّن 1113 لا على حساب خزنة البنك المرتبطة', () async {
      final f = await _fresh();
      final q = f.q;
      final inv = await q.sell(f.cashier, [q.line(f.cat.a, 3, 100)], method: 'card');
      expect(await q.returnInvoice(f.cashier, inv, {f.cat.a: 1}), isTrue);
      for (final e in (await _safeVsLedger(q)).entries) {
        expect(e.value, closeTo(0, kEps), reason: 'خزنة ${e.key} بعد مرتجع بطاقة');
      }
      final agg = await q.shiftTotals(f.shift, forUser: f.cashier);
      expect(agg.returnsBank, closeTo(100, kEps), reason: 'مرتجع البطاقة في خانة البنك');
      expect(agg.returnsCash, closeTo(0, kEps));
      await q.journalBalanced();
    });
  });
}
