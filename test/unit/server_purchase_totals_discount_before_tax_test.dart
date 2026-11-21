// الخادمُ يطبّق قاعدةَ «الخصمُ قبل الضريبة» على فاتورة المشتريات (قرار المالك
// 2026-11-20): 100 بخصم مستند 10 وضريبة 16% ⇒ ضريبةٌ 14.4 وإجماليٌّ 104.4، وما
// يرسله العميلُ/الهاتفُ ممّا يخالفها (ضريبةٌ 16 محسوبةٌ على الإجماليّ) يُرفَض
// `totals_mismatch` قبل أن يُكتَب شيء — فلا يتجاوز أحدٌ القاعدةَ.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/server_purchase_totals.dart';

void main() {
  late AppDatabase db;
  late int productId;

  setUp(() async {
    db = AppDatabase.forTesting();
    productId = await db.insertProduct(ProductsCompanion.insert(
      code: 'SRV-DBT-1',
      name: 'صنف الخادم',
      salePrice: const Value(1),
      costPrice: const Value(1),
      taxRate: const Value(16),
    ));
  });

  tearDown(() async => db.close());

  Future<ServerPurchaseTotals> derive(
    Map<String, dynamic> line,
    double discount,
  ) {
    final item = PurchaseInvoiceItemsCompanion.insert(
      invoiceId: 0,
      productId: productId,
      quantity: (line['quantity'] as num).toDouble(),
      unitCost: (line['unitCost'] as num).toDouble(),
      total: 0,
    );
    return deriveServerPurchaseTotals(
      db,
      data: {'discount': discount},
      rawItems: [line],
      items: [item],
    );
  }

  test('بلا أرقامٍ مُرسَلة: الخادمُ يشتقّ 14.4 و104.4', () async {
    final r = await derive({'quantity': 1, 'unitCost': 100}, 10);
    expect(r.mismatch, isEmpty);
    expect(r.subtotal, closeTo(90.0, 0.0005));
    expect(r.tax, closeTo(14.4, 0.0005));
    expect(r.total, closeTo(104.4, 0.0005));
    expect(r.items.single.taxAmount.value, closeTo(14.4, 0.0005));
    expect(r.items.single.total.value, closeTo(104.4, 0.0005));
  });

  test('ضريبةٌ مُرسَلةٌ على الإجماليّ (16) تُرفَض', () async {
    final r = await derive(
        {'quantity': 1, 'unitCost': 100, 'taxAmount': 16, 'total': 116}, 10);
    expect(r.mismatch, contains('items[0].taxAmount'));
    expect(r.mismatch, contains('items[0].total'));
  });

  test('الأرقامُ المطابقةُ للقاعدة تُقبَل', () async {
    final r = await derive(
        {'quantity': 1, 'unitCost': 100, 'taxAmount': 14.4, 'total': 104.4},
        10);
    expect(r.mismatch, isEmpty);
  });
}
