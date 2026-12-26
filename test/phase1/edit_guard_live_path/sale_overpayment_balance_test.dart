// ح-5 (ج-2): المدفوع الزائد (فكّة النقد) يُعالَج بالبناء في الإنشاء والتعديل معاً:
// الداخل إلى الدرج والأستاذ = min(المدفوع، الإجمالي)، بلا باقٍ ولا سطر على
// rounding_difference/cash_rounding، ورصيد الطرف لا يصير سالباً.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import '../../scenarios/scenario_world.dart';

// 0.001 · 0.010 · 0.011 · 0.5 · 4.0 (الإجمالي 16.000).
const _overpaid = <double>[16.001, 16.01, 16.011, 16.5, 20.0];

void main() {
  late ScenarioWorld w;
  late int product;
  setUp(() async {
    w = await ScenarioWorld.create();
    product = await w.addProduct('OVERPAY', price: 8, cost: 5, stock: 40);
  });
  tearDown(() => w.dispose());

  Future<void> edit(int id,
          {int? customerId, String method = 'cash', required double paid}) =>
      w.container.read(salesRepositoryProvider).updateFullSalesInvoice(
            invoiceId: id,
            userId: w.userId,
            customerId: customerId,
            warehouseId: w.warehouseId,
            paid: paid,
            paymentMethod: method,
            items: [w.line(product, 2, 8)],
          );

  /// كل قيد البيع/عكسه للفاتورة: متوازن بالوحدات الصغرى تماماً، بلا سطر تقريب،
  /// والقيد الفعّال (غير المعكوس) يُدين النقد بـ16 بالضبط.
  Future<void> expectBalancedNoRounding(int id) async {
    final entries = await w.db.customSelect(
      "SELECT e.id, e.reference_type t, COALESCE(SUM(ROUND(l.debit*1000)),0) d, "
      "COALESCE(SUM(ROUND(l.credit*1000)),0) c FROM journal_entries e "
      "JOIN journal_entry_lines l ON l.entry_id=e.id "
      "WHERE (e.reference_id=? AND e.reference_type IN ('sale','sales_invoice')) "
      "OR (e.reference_type='reversal' AND e.reference_id IN (SELECT id FROM "
      "journal_entries WHERE reference_id=? AND reference_type IN ('sale','sales_invoice'))) "
      "GROUP BY e.id",
      variables: [Variable<int>(id), Variable<int>(id)],
    ).get();
    expect(entries, isNotEmpty);
    for (final e in entries) {
      expect(e.read<double>('d'), e.read<double>('c'),
          reason: 'قيد #${e.data['id']} (${e.data['t']}) غير متوازن');
    }
    final rounding = await w.db.customSelect(
      "SELECT COUNT(*) n FROM journal_entry_lines l JOIN accounts a ON a.id=l.account_id "
      "JOIN account_mappings m ON m.account_id=a.id "
      "WHERE m.purpose IN ('rounding_difference','cash_rounding')",
    ).getSingle();
    expect(rounding.read<int>('n'), 0, reason: 'لا سطر على حسابات التقريب');
  }

  Future<double> activeCashDebit(int id) async {
    final r = await w.db.customSelect(
      "SELECT COALESCE(SUM(l.debit),0) s FROM journal_entry_lines l "
      "JOIN journal_entries e ON e.id=l.entry_id JOIN accounts a ON a.id=l.account_id "
      "WHERE e.reference_type IN ('sale','sales_invoice') AND e.reference_id=? "
      "AND e.is_deleted=0 AND e.is_posted=1 AND a.code LIKE '111%' "
      "AND e.id NOT IN (SELECT reference_id FROM journal_entries WHERE reference_type='reversal' AND reference_id IS NOT NULL)",
      variables: [Variable<int>(id)],
    ).getSingle();
    return r.read<double>('s');
  }

  group('الإنشاء: نقد أكبر من الإجمالي', () {
    for (final paid in _overpaid) {
      test('paid=$paid ⇒ يُحفظ 16.0 ويدخل الدرجَ 16.0 والقيد متوازن', () async {
        final sale = await w.sell([w.line(product, 2, 8)], paid: paid);
        final id = sale.invoiceId!;
        final inv = (await w.db.getSalesInvoiceById(id))!;
        expect(inv.paid, 16.0);
        expect(inv.status, 'completed');
        await expectBalancedNoRounding(id);
        expect(await activeCashDebit(id), 16.0);
        final safe = await w.db.customSelect(
          "SELECT COALESCE(SUM(amount),0) s FROM safe_transactions "
          "WHERE reference_id=? AND reference_type='sales_invoice'",
          variables: [Variable<int>(id)],
        ).getSingle();
        expect(safe.read<double>('s'), 16.0, reason: 'الدرج = الدفتر');
      });
    }

    // مسار الخادم (api_sales_handler) ينادي الـDAO مباشرة بلا الأوركستريتر،
    // ويرحّل بـautoPostCashSale (لا المصنع): القيد يجب أن يتّزن هنا أيضاً.
    for (final paid in [16.001, 16.01, 16.5]) {
      test('DAO مباشرة (مسار الخادم) paid=$paid ⇒ 16.0 ومتوازن', () async {
        final id = await w.db.createSalesInvoice(
          warehouseId: w.warehouseId,
          userId: w.userId,
          subtotal: 16,
          discount: 0,
          tax: 0,
          total: 16,
          paid: paid,
          paymentMethod: 'cash',
          cashSafeId: w.cashSafeId,
          items: [
            SalesInvoiceItemsCompanion.insert(
              invoiceId: 0,
              productId: product,
              quantity: 2,
              unitPrice: 8,
              total: 16,
              costPrice: const Value(5),
            ),
          ],
        );
        expect((await w.db.getSalesInvoiceById(id))!.paid, 16.0);
        await expectBalancedNoRounding(id);
        expect(await activeCashDebit(id), 16.0);
      });
    }

    // توصيل غير مسلَّم ⇒ `_autoPostDeferredRevenue` (إيراد مؤجَّل) لا يمرّ بسطر
    // التقريب؛ فالمدفوع الزائد يُردّ قبله.
    for (final paid in [16.01, 16.5]) {
      test('إيراد مؤجَّل (توصيل غير مسلَّم) paid=$paid ⇒ لا قيد غير متوازن', () async {
        final id = await w.db.createSalesInvoice(
          warehouseId: w.warehouseId,
          userId: w.userId,
          subtotal: 16,
          discount: 0,
          tax: 0,
          total: 16,
          paid: paid,
          paymentMethod: 'cash',
          deliveryStatus: 'pending',
          cashSafeId: w.cashSafeId,
          items: [
            SalesInvoiceItemsCompanion.insert(
              invoiceId: 0,
              productId: product,
              quantity: 2,
              unitPrice: 8,
              total: 16,
              costPrice: const Value(5),
            ),
          ],
        );
        expect((await w.db.getSalesInvoiceById(id))!.paid, 16.0);
        final bad = await w.db.customSelect(
          'SELECT e.id FROM journal_entries e JOIN journal_entry_lines l ON l.entry_id=e.id '
          'GROUP BY e.id HAVING SUM(ROUND(l.debit*1000)) != SUM(ROUND(l.credit*1000))',
        ).get();
        expect(bad, isEmpty);
      });
    }

    test('عميل مسجَّل: لا رصيد دائن ولا مدين (الإنشاء لا يكتب سالباً)', () async {
      final c = await w.addCustomer('overpay reg');
      await w.sell([w.line(product, 2, 8)], customerId: c, paid: 16.5);
      expect((await w.db.getPartyById(c))!.balance, 0);
    });
  });

  group('التعديل: نقد أكبر من الإجمالي', () {
    for (final paid in _overpaid) {
      test('paid=$paid ⇒ نفسُ نتيجة الإنشاء (16.0، متوازن، بلا تقريب)', () async {
        final sale = await w.sell([w.line(product, 2, 8)]);
        final id = sale.invoiceId!;
        await edit(id, paid: paid);
        expect((await w.db.getSalesInvoiceById(id))!.paid, 16.0);
        await expectBalancedNoRounding(id);
        expect(await activeCashDebit(id), 16.0);
      });
    }

    test('عميل مسجَّل: التعديل بدفع زائد لا يُنزل الرصيد تحت صفر', () async {
      final c = await w.addCustomer('overpay edit');
      final sale = await w.sell([w.line(product, 2, 8)], customerId: c);
      await edit(sale.invoiceId!, customerId: c, paid: 16.5);
      expect((await w.db.getPartyById(c))!.balance, 0);
      await expectBalancedNoRounding(sale.invoiceId!);
    });

    test('تعديلان متتاليان بدفع زائد: يبقى القيد الفعّال واحداً متوازناً', () async {
      final sale = await w.sell([w.line(product, 2, 8)]);
      final id = sale.invoiceId!;
      // بعد أول إعادة ترحيل تُقفل الفاتورة؛ الثانية تلزمها صلاحية المقفلة.
      await w.grant(PermissionCodes.modifyLockedInvoice);
      await edit(id, paid: 16.011);
      await edit(id, paid: 20);
      await expectBalancedNoRounding(id);
      expect(await activeCashDebit(id), 16.0);
    });
  });

  group('ما لا يُعالَج فكّةً يبقى مرفوضاً بصوتٍ عالٍ (لا حجز صامت)', () {
    test('إنشاء: دفع بنكي أكبر من الإجمالي مرفوض ولا فاتورة', () async {
      final before = (await w.db.customSelect('SELECT COUNT(*) n FROM sales_invoices')
              .getSingle())
          .read<int>('n');
      try {
        final r = await w.sellRaw([w.line(product, 2, 8)],
            method: 'transfer', paid: 16.01);
        expect(r.isFailure, isTrue);
      } on Object {
        // الرفض باستثناء مقبول أيضاً.
      }
      final after = (await w.db.customSelect('SELECT COUNT(*) n FROM sales_invoices')
              .getSingle())
          .read<int>('n');
      expect(after, before, reason: 'لم تُحفظ فاتورة');
    });

    test('إنشاء: مدفوع سالب صغير على بيع مرفوض', () async {
      try {
        final r = await w.sellRaw([w.line(product, 2, 8)], paid: -0.001);
        expect(r.isFailure, isTrue);
      } on Object {
        // مقبول.
      }
      final n = (await w.db.customSelect('SELECT COUNT(*) n FROM journal_entries WHERE reference_type IN (\'sale\',\'sales_invoice\')')
              .getSingle())
          .read<int>('n');
      expect(n, 0);
    });

    test('تعديل: مدفوع سالب صغير مرفوض ولا قيد جديد', () async {
      // CASH-1: بلا عميل يسبق رفضُ البيع النقدي الناقص رفضَ الموازِن المقيس هنا.
      final c = await w.addCustomer('negative paid edit');
      final sale = await w.sell([w.line(product, 2, 8)], customerId: c);
      final id = sale.invoiceId!;
      final before = (await w.db.customSelect('SELECT COUNT(*) n FROM journal_entries').getSingle())
          .read<int>('n');
      await expectLater(
          edit(id, customerId: c, paid: -0.001),
          throwsA(predicate((e) => e.toString().contains('لا يساوي الدائن'),
              'رفض الموازِن لا حجز صامت')));
      final after = (await w.db.customSelect('SELECT COUNT(*) n FROM journal_entries').getSingle())
          .read<int>('n');
      expect(after, before);
      expect((await w.db.getSalesInvoiceById(id))!.paid, 16.0);
    });
  });
}
