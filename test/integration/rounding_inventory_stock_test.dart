// ═══════════════════════════════════════════════════════════════════════════
// جرد التقريب (ح-5 الخطوة أ) — التصنيع وتحويل المخزون والجرد: «الباقي صفر
// قبل الكاتب».
// ═══════════════════════════════════════════════════════════════════════════
//
// المرجع: .agents/qa/rounding_inventory_report.md. هذه المسارات تبني طرفاً
// مدينياً واحداً من مجموع خام (WIP، بضاعة في الطريق، عجز) وتبني الطرف الدائن
// من مجاميع حسب نوع الصنف (ثلاثة حسابات مخزون: 1131 خام · 1134 تام · 1136
// بضاعة) فيُقرِّب الكاتب كل ساق على حدة. القياس كما في بقية ملفات الجرد.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/services/inventory_service.dart';

import '../helpers/rounding_inventory_probe.dart';

class _SettingsStub implements ISettingsRepository {
  @override
  Future<String?> getSetting(String key) async => null;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

const _types = ['raw_material', 'finished_goods', 'general'];

void main() {
  late AppDatabase db;
  late RoundingProbe probe;
  late int wh;
  late int wh2;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    probe = RoundingProbe(db);
    wh = (await db.getDefaultWarehouse())!.id;
    wh2 = await db
        .into(db.warehouses)
        .insert(WarehousesCompanion.insert(name: 'مستودع تقريب ثانٍ'));
  });
  tearDown(() => db.close());

  void expectZero(PathProbe p, String label) {
    // ignore: avoid_print
    print(p.describe(label));
    expect(p.zeroResidual, isTrue, reason: p.describe(label));
  }

  /// صنف بنوع وتكلفة كسرية ورصيد افتتاحي.
  Future<int> product(String code, String type, double cost,
      {double qty = 100}) async {
    final id = await db.insertProduct(ProductsCompanion.insert(
      code: code,
      name: 'صنف $code',
      salePrice: const Value(50),
      costPrice: Value(cost),
      trackInventory: const Value(true),
      productType: Value(type),
    ));
    await db.adjustStock(
        productId: id,
        warehouseId: wh,
        quantity: qty,
        type: 'opening',
        unitCost: cost);
    return id;
  }

  group('M1 التصنيع: بدء الإنتاج وإتمامه (manufacturing_dao)', () {
    test('ثلاثة مكوّنات بثلاثة أنواع وتكاليف كسرية وهدر 3%', () async {
      final r1 = await product('RM-1', _types[0], 0.3337);
      final r2 = await product('RM-2', _types[1], 1.1113);
      final r3 = await product('RM-3', _types[2], 2.2227);
      final fin = await db.insertProduct(ProductsCompanion.insert(
        code: 'FG-1',
        name: 'منتج تام',
        salePrice: const Value(50),
        costPrice: const Value(0),
        trackInventory: const Value(true),
        productType: const Value('finished_goods'),
      ));
      final bom = await db.createBOM(
        finishedProductId: fin,
        bomCode: 'BOM-RND',
        expectedQuantity: 1,
        components: [
          for (final (id, q) in [(r1, 0.333), (r2, 1.111), (r3, 0.777)])
            {
              'rawMaterialId': id,
              'quantity': q,
              'unit': 'قطعة',
              'quantityInBase': 1.0,
              'wastagePercent': 3.0,
            },
        ],
      );
      final order = await db.createManufacturingOrder(
        bomId: bom,
        orderedQty: 3,
        warehouseId: wh,
        startDate: DateTime.now(),
      );
      final start = await probe.run(() => db.startProduction(order));
      expectZero(start, 'M1 startProduction 3 types');
      await db.addMfgOrderCost(
          orderId: order, costType: 'labor', description: 'عمالة', amount: 7.7777);
      final done = await probe.run(() => db.completeProduction(order));
      expectZero(done, 'M1b completeProduction + overhead 7.7777');
    });
  });

  group('M2 تحويل المخزون بين مستودعين (inventory_transfers_dao)', () {
    test('ثلاثة أصناف بثلاثة أنواع وتكاليف كسرية وكميات كسرية', () async {
      final a = await product('TR-1', _types[0], 0.3337);
      final b = await product('TR-2', _types[1], 1.1113);
      final c = await product('TR-3', _types[2], 2.2227);
      final p = await probe.run(() => db.transferStock(
            fromWarehouseId: wh,
            toWarehouseId: wh2,
            items: [
              {'productId': a, 'quantity': 3.333},
              {'productId': b, 'quantity': 1.111},
              {'productId': c, 'quantity': 0.777},
            ],
          ));
      expectZero(p, 'M2 transferStock 3 types fractional');
    });
  });

  group('M4 سندات المخزون (inventory_service): إضافة وإخراج بثلاثة أنواع', () {
    Future<List<int>> three() async {
      final out = <int>[];
      for (final (i, t) in _types.indexed) {
        out.add(await db.insertProduct(ProductsCompanion.insert(
          code: 'BD-$i',
          name: 'صنف سند $i',
          costPrice: const Value(0),
          trackInventory: const Value(true),
          productType: Value(t),
        )));
      }
      return out;
    }

    test('سند إضافة: كميات كسرية × تكاليف كسرية', () async {
      final ids = await three();
      final svc = InventoryService(db, _SettingsStub());
      final p = await probe.run(() => svc.createAddingBond(
            warehouseId: wh,
            items: [
              for (final (i, c) in [0.3337, 1.1113, 2.2227].indexed)
                InventoryBondItemsCompanion.insert(
                    bondId: 0,
                    productId: ids[i],
                    quantity: const [3.333, 1.111, 0.777][i],
                    unitCost: Value(c)),
            ],
          ));
      expectZero(p, 'M4 adding bond 3 types fractional');
    });

    test('سند إخراج: كميات كسرية بتكلفة المتوسط', () async {
      final ids = await three();
      final svc = InventoryService(db, _SettingsStub());
      await svc.createAddingBond(warehouseId: wh, items: [
        for (final (i, c) in [0.3337, 1.1113, 2.2227].indexed)
          InventoryBondItemsCompanion.insert(
              bondId: 0, productId: ids[i], quantity: 50, unitCost: Value(c)),
      ]);
      final p = await probe.run(() => svc.createIssueBond(
            warehouseId: wh,
            notes: 'تالف',
            items: [
              for (final (i, q) in [3.333, 1.111, 0.777].indexed)
                InventoryBondItemsCompanion.insert(
                    bondId: 0, productId: ids[i], quantity: q),
            ],
          ));
      expectZero(p, 'M5 issue bond 3 types fractional');
    });
  });

  group('M3 الجرد (finalizeAudit): عجز وفائض بثلاثة أنواع', () {
    test('عجز كسري على صنفين من نوعين مختلفين', () async {
      final a = await product('AU-1', _types[0], 0.3337);
      final b = await product('AU-2', _types[1], 1.1113);
      final c = await product('AU-3', _types[2], 2.2227);
      final audit = await db.into(db.stockAudits).insert(
          StockAuditsCompanion.insert(
              warehouseId: Value(wh), status: const Value('open')));
      for (final (id, counted) in [(a, 96.667), (b, 98.889), (c, 101.123)]) {
        await db.into(db.stockAuditItems).insert(StockAuditItemsCompanion.insert(
              auditId: audit,
              productId: id,
              expectedQuantity: 100,
              actualQuantity: counted,
              difference: counted - 100,
            ));
      }
      final p = await probe.run(() => db.finalizeAudit(audit));
      expectZero(p, 'M3 finalizeAudit shortage+surplus 3 types');
    });
  });
}
