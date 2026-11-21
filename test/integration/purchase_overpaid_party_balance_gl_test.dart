// INV-03 (synthetic_db): رصيدُ المورّد المحفوظ في الطرف = مجموعُ قيوده في الأستاذ.
//
// العيب: `createPurchaseInvoice` يحدّث رصيدَ الطرف بـ`remaining` فقط حين يكون
// موجباً، بينما دفعةُ الفاتورة تُرحَّل إلى الأستاذ بكامل `paid`. فمنادٍ يدفع
// بالإجماليّ **القديم** (الضريبةُ قبل خصم المستند: 106) فيما المحفوظ 104.400 —
// يترك الأستاذ بمدينٍ 1.600 على المورّد والرصيدَ المحفوظ صفراً. وفي القاعدة
// الاصطناعية small كان الفرقُ 0.117 للطرف 41 (فاتورة PINV-21 مدفوعة 2050.337
// مقابل إجماليّ محفوظ 2050.221).
//
// الأرقام مكتوبةٌ باليد (ثلاث خانات)، والمقارنةُ بمجموع قيود حساب المورّد.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

void main() {
  late AppDatabase db;
  late int warehouseId;
  late int supplierId;
  var seq = 0;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    warehouseId = (await db.getDefaultWarehouse())!.id;
    supplierId = await db.into(db.parties).insert(
        PartiesCompanion.insert(name: 'مورد الدفع', isSupplier: const Value(true)));
  });

  tearDown(() async => db.close());

  Future<int> product({double rate = 0}) => db.insertProduct(
        ProductsCompanion.insert(
          code: 'OVP-${seq++}',
          name: 'صنف $seq',
          salePrice: const Value(1),
          costPrice: const Value(1),
          currentStock: const Value(0),
          trackInventory: const Value(true),
          taxRate: Value(rate),
        ),
      );

  PurchaseInvoiceItemsCompanion line(int productId, double qty, double cost,
          {double rate = 0, double discount = 0}) =>
      PurchaseInvoiceItemsCompanion.insert(
        invoiceId: 0,
        productId: productId,
        quantity: qty,
        unitCost: cost,
        taxRate: Value(rate),
        discount: Value(discount),
        total: qty * cost,
      );

  Future<double> partyBalance() async => (await (db.select(db.parties)
            ..where((p) => p.id.equals(supplierId)))
          .getSingle())
      .balance;

  /// دائن − مدين على حساب المورّد الفرعيّ (= ما نَدينُ به؛ يطابق رصيد الطرف).
  Future<double> glOwed() async {
    // طرفٌ مُدرَج خاماً بلا حسابٍ فرعيّ ⇒ القيودُ على حساب الذمم الدائنة 2111
    // (وفروعه)، والمورّدُ الوحيدُ في القاعدة.
    final rows = await db.customSelect(
      'SELECT COALESCE(SUM(l.credit - l.debit),0) v FROM journal_entry_lines l '
      'JOIN journal_entries e ON e.id = l.entry_id '
      'JOIN accounts a ON a.id = l.account_id '
      "WHERE a.code LIKE '2111%' AND e.is_deleted = 0 AND e.deleted_at IS NULL",
    ).getSingle();
    return rows.read<double>('v');
  }

  Future<void> expectBalanced() async {
    final r = await db.customSelect(
      'SELECT ROUND(SUM(l.debit),3) d, ROUND(SUM(l.credit),3) c '
      'FROM journal_entry_lines l JOIN journal_entries e ON e.id=l.entry_id '
      "WHERE e.reference_type = 'purchase_invoice'",
    ).getSingle();
    expect(r.read<double>('d'), closeTo(r.read<double>('c'), 0.0005));
  }

  test('مدفوعٌ بالإجماليّ القديم 106 والمحفوظ 104.400 ⇒ رصيد المورّد = الأستاذ (−1.600)', () async {
    final p = await product(rate: 16);
    final id = await db.createPurchaseInvoice(
      supplierId: supplierId,
      warehouseId: warehouseId,
      paid: 106,
      paymentMethod: 'cash',
      discount: 10,
      items: [line(p, 1, 100, rate: 16)],
    );
    final h = (await db.getPurchaseInvoiceById(id))!;
    expect(h.total, closeTo(104.4, 0.0005));
    expect(await glOwed(), closeTo(-1.6, 0.0005), reason: 'الأستاذ: دفعنا زيادة');
    expect(await partyBalance(), closeTo(-1.6, 0.0005),
        reason: 'رصيدُ الطرف = مجموع قيوده');
    await expectBalanced();
  });

  test('كمياتٌ كسرية وضرائب 0/14/16 وخصمُ سطرٍ ومستند ثم دفعٌ كامل ⇒ الرصيد = الأستاذ = 0.000', () async {
    final a = await product(rate: 14);
    final b = await product(rate: 16);
    final c = await product();
    // الدفعُ كاملاً بإجماليّ المحرّك نفسه (يُقرأ بعد الحفظ لنتأكد أنّه لا فرق).
    final id = await db.createPurchaseInvoice(
      supplierId: supplierId,
      warehouseId: warehouseId,
      paid: 0,
      paymentMethod: 'credit',
      discount: 7.777,
      items: [
        line(a, 3.5, 1.333, rate: 14, discount: 0.333),
        line(b, 2.25, 4.777, rate: 16),
        line(c, 10.125, 0.999),
      ],
    );
    final total = (await db.getPurchaseInvoiceById(id))!.total;
    expect(await partyBalance(), closeTo(total, 0.0005));
    expect(await glOwed(), closeTo(total, 0.0005));
    await expectBalanced();
  });
}
