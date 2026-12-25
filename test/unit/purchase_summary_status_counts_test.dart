// عدّاداتُ حالةِ فواتير المشتريات ومرتجعاتُها في `getPurchaseInvoiceSummary`.
//
// شرائحُ الحالة في شريط ترشيح المشتريات تعرض عدّاداً بجانب كلّ حالة، ومصدرُه
// لا بدّ أن يكون تجميعَ SQL على **كلّ** المطابق: `watchAllPurchases` يسقّف
// بـ٥٠٠ صفّ، فالعدُّ من القائمة المحمَّلة يعطي رقماً أقلَّ من الحقيقة بلا ما
// يشي بذلك — وهو أسوأُ من غياب العدّاد لأنه يبدو دقيقاً.
//
// ⚠️ **وهذا الملفُّ ليس نسخةً من توأمِ المبيعات** — يقيس ما تباعد فيه:
//
//  ‏١) **العدُّ من المتبقي المفتوح لا من عمود `status`** (FROZ-2): صفرٌ ⇒
//     مدفوع، موجبٌ دُفع منها شيءٌ ⇒ جزئي، وإلّا غير مدفوع — وهو ما تعرضه
//     الشارةُ ويرشّح به `_applyFilters`. فالعدّادُ لا يكذب على مرشِّحه.
//
//  ‏٢) **حالةٌ مجهولةٌ أو فارغةٌ لا تُسقط الصفَّ من العدّ.** والملغاةُ
//     والمسودةُ وحدَهما خارجَ الشرائح.
//
//  ‏٣) **المرتجعاتُ تُنسَب لنافذةِ الفاتورة الأصليّة** لا لتاريخِ المرتجع —
//     لأن `_applyFilters` يجمعها هكذا بالضبط، فلو نُسبت لتاريخِ حدوثها
//     لخالفت البطاقةُ مجموعَ الصفوفِ تحتها.
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting();
    // ‏`forTesting()` يُنفِذ المفاتيح الأجنبية ولا يزرع شيئاً، فالتجهيزةُ
    // تزرع الطرفَين الذين تشير إليهما كلُّ فاتورة.
    await db.into(db.warehouses).insert(
          WarehousesCompanion.insert(name: 'مخزن الاختبار'),
        );
    await db.into(db.parties).insert(
          PartiesCompanion.insert(name: 'مورد الاختبار'),
        );
  });

  // ⚠️ لا `db.close()` في tearDown — يعلّق مؤقّتَ drift في المنطقة الوهميّة
  // فيتجمّد الاختبار (درسٌ موثَّقٌ في المستودع).
  tearDown(() async {});

  final day = DateTime(2026, 8, 10);
  var seq = 0;

  Future<int> seedInvoice({
    required double total,
    required double paid,
    String? status,
    DateTime? on,
  }) async {
    seq++;
    return db.into(db.purchaseInvoices).insert(
          PurchaseInvoicesCompanion.insert(
            invoiceNumber: 'PINV-$seq',
            supplierId: 1,
            warehouseId: 1,
            invoiceDate: on ?? day,
            total: Value(total),
            paid: Value(paid),
            status: status == null ? const Value.absent() : Value(status),
          ),
        );
  }

  Future<PurchaseInvoiceSummary> summarize({
    DateTime? from,
    DateTime? to,
  }) =>
      db.getPurchaseInvoiceSummary(
        from: from ?? DateTime(2026, 8, 1),
        to: to ?? DateTime(2026, 8, 31),
      );

  group('عدّاداتُ الحالة', () {
    test('التقسيمُ الثلاثيُّ لا يتداخل ولا يُسقط صفّاً', () async {
      await seedInvoice(total: 100, paid: 100, status: 'paid');
      await seedInvoice(total: 100, paid: 40, status: 'partial');
      await seedInvoice(total: 100, paid: 0, status: 'pending');

      final s = await summarize();

      expect(s.paidCount, 1);
      expect(s.partialCount, 1);
      expect(s.unpaidCount, 1);
      expect(s.paidCount + s.partialCount + s.unpaidCount, s.invoiceCount,
          reason: 'مجموعُ الحالات = العدُّ الكلّيُّ حين تكون كلُّها من '
              'الثلاثة — التداخلُ يعُدُّ صفّاً مرّتين والفجوةُ تُخفيه');
    });

    test('العدُّ يتبع المتبقيَ المفتوح لا عمودَ status', () async {
      // ⭐ الاختبارُ الحاسم: عمودٌ متخلِّفٌ عن المال في الاتجاهين. مسدَّدةٌ
      // بالكامل وعمودُها `pending` (المفتوح 0 ⇒ مدفوع)، وأخرى لم يُدفع منها
      // شيءٌ وعمودُها `paid` (المفتوح 100 و paid = 0 ⇒ غير مدفوع).
      await seedInvoice(total: 100, paid: 100, status: 'pending');
      await seedInvoice(total: 100, paid: 0, status: 'paid');

      final s = await summarize();

      expect(s.paidCount, 1, reason: 'المفتوحُ صفر');
      expect(s.unpaidCount, 1, reason: 'المفتوحُ كاملٌ ولم يُدفع شيء');
      expect(s.partialCount, 0);
    });

    test('حالةٌ مجهولةٌ تقع في «غير مدفوع» ولا تسقط من العدّ', () async {
      // لم يُدفع منها شيءٌ ⇒ المفتوحُ كاملٌ مهما كان نصُّ العمود.
      await seedInvoice(total: 100, paid: 0, status: 'weird_unknown_state');
      await seedInvoice(total: 100, paid: 0, status: '');

      final s = await summarize();

      expect(s.unpaidCount, 2,
          reason: 'وإلّا سقط صفٌّ من الثلاثة وهو معروضٌ في القائمة');
      expect(s.invoiceCount, 2);
    });

    test('completed المسدَّدةُ تُعَدُّ مدفوعةً', () async {
      await seedInvoice(total: 100, paid: 100, status: 'completed');

      final s = await summarize();

      expect(s.paidCount, 1);
      expect(s.unpaidCount, 0);
    });

    test('الملغاةُ والمسودةُ خارجَ الشرائح؛ والمرتجَعةُ تتبع مفتوحَها', () async {
      // المرتجَعةُ كلّياً لا دينَ عليها (المفتوح 0 ⇒ مدفوع). والمرتجَعةُ
      // جزئياً ‏100 − 50 = 50 ودُفع منها ⇒ جزئي. والملغاةُ والمسودةُ لا تُعَدّان،
      // فالمجموعُ **أقلُّ** من الكلّيّ.
      await seedInvoice(total: 100, paid: 0, status: 'cancelled');
      await seedInvoice(total: 100, paid: 100, status: 'returned');
      await seedInvoice(total: 100, paid: 50, status: 'partial_return');
      await seedInvoice(total: 100, paid: 0, status: 'draft');

      final s = await summarize();

      expect(s.invoiceCount, 4);
      expect(s.paidCount, 1);
      expect(s.partialCount, 1);
      expect(s.unpaidCount, 0);
    });

    test('لا فواتيرَ ⇒ أصفارٌ لا أخطاء', () async {
      final s = await summarize();
      expect(s.invoiceCount, 0);
      expect(s.totalAmount, 0);
      expect(s.totalReturns, 0);
      expect(s.paidCount, 0);
    });
  });

  group('الإجمالياتُ والمرتجعات', () {
    Future<void> seedReturn(int invoiceId, double qty, double cost) async {
      await db.into(db.products).insert(
            ProductsCompanion.insert(name: 'صنف الاختبار', code: 'T-1'),
          );
      await db.into(db.stockMovements).insert(
            StockMovementsCompanion.insert(
              productId: 1,
              warehouseId: 1,
              movementType: 'return',
              quantity: -qty,
              balanceAfter: 0,
              unitCost: Value(cost),
              referenceType: const Value('purchase_return'),
              referenceId: Value(invoiceId),
            ),
          );
    }

    /// صفُّ تسوية الرصيد كما يكتبه مسارُ المرتجع: ما نزل على حساب المورّد.
    /// المتبقي المفتوح يطرحه وحدَه؛ حركةُ المخزون بلا هذا الصفّ لا تُنقص ديناً.
    Future<void> seedOnAccount(int invoiceId, double amount) async {
      final safeId = await db
          .into(db.safes)
          .insert(SafesCompanion.insert(name: 'صندوق الاختبار'));
      await db.into(db.safeTransactions).insert(
            SafeTransactionsCompanion.insert(
              voucherNumber: 'PRET-$invoiceId',
              safeId: safeId,
              transactionType: 'memo',
              category: 'purchase_return_balance',
              amount: amount,
              balanceAfter: 0,
              referenceType: const Value('purchase_return'),
              referenceId: Value(invoiceId),
            ),
          );
    }

    test('المتبقي = الإجمالي − المسدَّد − المرتجعات', () async {
      final id = await seedInvoice(total: 1000, paid: 400);
      await seedReturn(id, 2, 50); // ‏١٠٠ مرتجعاً
      await seedOnAccount(id, 100); // كلُّها على الحساب ⇒ 1000 − 400 − 100

      final s = await summarize();

      expect(s.totalAmount, 1000);
      expect(s.totalPaid, 400);
      expect(s.totalReturns, 100);
      expect(s.totalRemaining, 500,
          reason: 'نفسُ معادلةِ _applyFilters حرفاً بحرف — وإلّا خالفت '
              'البطاقةُ مجموعَ الصفوفِ تحتها');
    });

    test('المرتجعُ يتبع نافذةَ الفاتورة الأصليّة لا تاريخَ حدوثه', () async {
      // فاتورةٌ خارجَ النافذة ومرتجعُها — لا الفاتورةُ ولا مرتجعُها يدخلان،
      // لأن الصفَّ نفسَه لا يُعرَض فلا يُطرَح مرتجعُه.
      final outside =
          await seedInvoice(total: 500, paid: 0, on: DateTime(2026, 7, 5));
      await seedReturn(outside, 1, 200);

      final s = await summarize();

      expect(s.invoiceCount, 0, reason: 'الفاتورةُ خارجَ المدى');
      expect(s.totalReturns, 0,
          reason: 'مرتجعُ فاتورةٍ غيرِ معروضةٍ لا يُخصَم من بطاقةٍ لا تعرضها');
    });
  });
}
