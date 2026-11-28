// P5-أ (خ-11): DAO العرض المحلي `updateQuotationStatus` يرفض الانتقال غير المسموح
// بنفس خريطة `quotationTransitionAllowed` (اختبار تكافؤ على كل الأزواج).
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/quotation_flow.dart';

import '../scenarios/scenario_world.dart';

void main() {
  late ScenarioWorld w;
  late int product;
  late int invoice;

  setUp(() async {
    w = await ScenarioWorld.create();
    product = await w.addProduct('QD', stock: 20);
    invoice = (await w.sell([w.line(product, 1, 100)])).invoiceId!;
  });
  tearDown(() => w.dispose());

  Future<int> quotation(String status) => w.db.insertQuotation(
        QuotationsCompanion.insert(
          quotationNumber: 'QD-${DateTime.now().microsecondsSinceEpoch}',
          warehouseId: w.warehouseId,
          userId: w.userId,
          quotationDate: DateTime.now(),
          total: const Value(100),
          status: Value(status),
        ),
        [
          QuotationItemsCompanion.insert(
              quotationId: 0, productId: product, quantity: 1, unitPrice: 100, total: 100),
        ],
      );

  test('001 تكافؤ الـDAO مع الدالة النقية على كل أزواج الحالات الأربع (16)', () async {
    const states = ['draft', 'approved', 'converted', 'cancelled'];
    var accepted = 0;
    var rejected = 0;
    for (final f in states) {
      for (final t in states) {
        final q = await quotation(f);
        final link = t == 'converted' ? invoice : null;
        var threw = false;
        try {
          await w.db.updateQuotationStatus(q, t, convertedInvoiceId: link);
        } on Exception {
          threw = true;
        }
        final expectedOk = quotationTransitionAllowed(f, t) &&
            // converted→converted بلا رابط جديد: تطابق بلا أثر مسموح.
            !(t == 'converted' && f != 'converted' && link == null);
        expect(threw, !expectedOk, reason: '$f→$t');
        threw ? rejected++ : accepted++;
        if (threw) {
          expect((await w.db.getQuotationById(q))!.status, f, reason: '$f→$t بلا أثر');
        }
      }
    }
    expect(accepted, 9);
    expect(rejected, 7);
  });

  test('002 الرسالة عربية وتذكر الحالتين؛ والعرض غير الموجود رسالة عربية', () async {
    final q = await quotation('cancelled');
    await expectLater(
      w.db.updateQuotationStatus(q, 'approved'),
      throwsA(predicate((e) =>
          e.toString().contains('لا يمكن نقل عرض السعر من «cancelled» إلى «approved»'))),
    );
    await expectLater(
      w.db.updateQuotationStatus(99999, 'approved'),
      throwsA(predicate((e) => e.toString().contains('عرض السعر غير موجود'))),
    );
  });

  test('003 رابط الفاتورة مع حالة غير converted مرفوض؛ converted بلا رابط مرفوض', () async {
    final a = await quotation('draft');
    await expectLater(w.db.updateQuotationStatus(a, 'approved', convertedInvoiceId: invoice),
        throwsException);
    await expectLater(w.db.updateQuotationStatus(a, 'converted'), throwsException);
    final r = (await w.db.getQuotationById(a))!;
    expect(r.status, 'draft');
    expect(r.convertedToInvoiceId, isNull);
  });

  test('004 المسار المشروع: approved→converted برقم الفاتورة يكتب الحالة والرابط', () async {
    final a = await quotation('approved');
    await w.db.updateQuotationStatus(a, 'converted', convertedInvoiceId: invoice);
    final r = (await w.db.getQuotationById(a))!;
    expect(r.status, 'converted');
    expect(r.convertedToInvoiceId, invoice);
  });
}
