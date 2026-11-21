// عميلٌ/هاتفٌ يرسل ضريبةً محسوبةً على الإجماليّ مع خصم مستند يُرفَض 422 **برسالةٍ
// عربيّةٍ واضحة** تذكر سببَ الاختلاف (الخصمُ قبل الضريبة) وما المتوقَّع — لا
// «أعد المعاينة» العامّة وحدَها (قرارُ المالك 2026-11-20).
import 'dart:convert';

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
      code: 'SRV-MSG-1',
      name: 'صنف الرسالة',
      salePrice: const Value(1),
      costPrice: const Value(1),
      taxRate: const Value(16),
    ));
  });

  tearDown(() async => db.close());

  Future<ServerPurchaseTotals> derive(
      Map<String, dynamic> line, double discount) {
    return deriveServerPurchaseTotals(
      db,
      data: {'discount': discount},
      rawItems: [line],
      items: [
        PurchaseInvoiceItemsCompanion.insert(
          invoiceId: 0,
          productId: productId,
          quantity: (line['quantity'] as num).toDouble(),
          unitCost: (line['unitCost'] as num).toDouble(),
          total: 0,
        ),
      ],
    );
  }

  test('ضريبةٌ على الإجماليّ مع خصم مستند: رسالةٌ تذكر السببَ والمتوقَّعَ', () async {
    final r = await derive(
        {'quantity': 1, 'unitCost': 100, 'taxAmount': 16, 'total': 116}, 10);
    expect(r.mismatch, contains('items[0].taxAmount'));
    final msg = purchaseTotalsMismatchMessage(r);
    expect(msg, contains('قبل'), reason: 'لا يذكر أنّ الخصم قبل الضريبة');
    expect(msg, contains('ضريبة السطر 1'));
    expect(msg, contains('المرسَل 16.000'));
    expect(msg, contains('المتوقَّع 14.400'));
    expect(msg, contains('إجمالي السطر 1'));
    expect(msg, contains('104.400'));
    expect(msg, isNot(contains('أعد المعاينة')));
  });

  test('الاستجابةُ 422 totals_mismatch بالرسالة والقيم المتوقَّعة', () async {
    final r = await derive(
        {'quantity': 1, 'unitCost': 100, 'taxAmount': 16, 'total': 116}, 10);
    final res = purchaseTotalsMismatchResponse(r);
    expect(res.statusCode, 422);
    final body = jsonDecode(await res.readAsString()) as Map<String, dynamic>;
    expect(body['code'], 'totals_mismatch');
    expect(body['message'], contains('14.400'));
    expect((body['expected'] as Map)['items[0].taxAmount'], closeTo(14.4, 0.0005));
    expect(body['fields'], contains('items[0].taxAmount'));
  });

  test('بلا خصم مستند: الرسالةُ لا تدّعي خصماً', () async {
    final r = await derive(
        {'quantity': 1, 'unitCost': 100, 'taxAmount': 5, 'total': 105}, 0);
    final msg = purchaseTotalsMismatchMessage(r);
    expect(msg, contains('المتوقَّع 16.000'));
    expect(msg, isNot(contains('الخصم على المستند')));
  });
}
