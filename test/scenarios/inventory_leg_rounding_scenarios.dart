// قيود المخزون متعددة الأنواع: كلُّ ساقٍ تُقرَّب وحدها عند الكاتب، فالطرفُ المقابل
// يجب أن يساوي Σ الأرجل المقرَّبة لا تقريبَ المجموع الخام. صنفان من نوعين بتكلفة [c]:
//   10.0004 ⇒ المجموع 20.001 والأرجل 20.000 · 10.0006 ⇒ المجموع 20.001 والأرجل 20.002
//   10.25 ⇒ متوازنٌ أصلاً (20.500) — لا يتغيّر.
// مشتركة بين SQLite وPostgreSQL؛ كل فحص يبذر عالمه بمخازنه وأصنافه وقيوده
// (فتتشارك فحوصُ PostgreSQL قاعدةً واحدة).
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/stock_audit_warehouse.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/api/m1_wh/wh_doc_store.dart';
import 'package:picpos_erp/services/api/m1_wh/wh_http.dart';
import 'package:picpos_erp/services/api/m1_wh/wh_scope.dart';
import 'package:picpos_erp/services/api/m1_wh/wh_transfer_service.dart';
import 'package:shelf/shelf.dart';

class _World {
  _World(this.db, this.c, this.tag, this.afterEntry);
  final AppDatabase db;
  final double c;
  final int tag;

  /// آخرُ قيدٍ قبل هذا العالم — لا يُحسب ما قبله.
  final int afterEntry;
  late int w1, w2, raw, fin, user;

  /// مبلغُ ساقٍ واحدة كما يخزّنه الكاتب (بالوحدات الصغرى).
  int get leg => FinancialUtils.writerMinorUnits(c);

  Future<int> product(String code, String type, {double stock = 10}) async {
    final id = await db.insertProduct(ProductsCompanion.insert(
      code: '$code-$tag',
      name: code,
      costPrice: Value(c),
      productType: Value(type),
      trackInventory: const Value(true),
    ));
    if (stock > 0) {
      await db.adjustStock(
          productId: id, warehouseId: w1, quantity: stock, type: 'opening_stock', unitCost: c);
    }
    return id;
  }

  /// صافي (مدين − دائن) بالوحدات الصغرى لكل غرض، مع فحص توازن كل قيدٍ وحده.
  Future<Map<String, int>> nets(String refType) async {
    const purposes = [
      'raw_materials', 'packaging', 'finished_goods', 'goods_in_transit', //
      'inventory_shrinkage', 'inventory_surplus', 'wip',
    ];
    final names = <int, String>{};
    for (final p in purposes) {
      names[(await db.getAccountByPurpose(p))!.id] = p;
    }
    expect(names.length, purposes.length, reason: 'لكل غرضٍ حسابه');
    final entries = await (db.select(db.journalEntries)
          ..where((e) => e.referenceType.equals(refType) & e.id.isBiggerThanValue(afterEntry)))
        .get();
    expect(entries, isNotEmpty, reason: 'قيد $refType');
    final out = <String, int>{};
    for (final e in entries) {
      final lines = await (db.select(db.journalEntryLines)
            ..where((l) => l.entryId.equals(e.id)))
          .get();
      var balance = 0;
      for (final l in lines) {
        final v = FinancialUtils.writerMinorUnits(l.debit) -
            FinancialUtils.writerMinorUnits(l.credit);
        balance += v;
        final name = names[l.accountId] ?? 'account ${l.accountId}';
        out[name] = (out[name] ?? 0) + v;
      }
      expect(balance, 0, reason: 'القيد ${e.id} ($refType) متوازن');
    }
    return out;
  }
}

var _worlds = 0;

Future<_World> _seed(AppDatabase db, double c) async {
  await db.syncDefaultAccounts();
  final tag = ++_worlds;
  final last = (await db.select(db.journalEntries).get())
      .fold(0, (int m, e) => e.id > m ? e.id : m);
  final w = _World(db, c, tag, last);
  Future<int> warehouse(String name) => db
      .into(db.warehouses)
      .insert(WarehousesCompanion.insert(name: '$name $tag', isActive: const Value(true)));
  w.w1 = await warehouse('مخزن مصدر');
  w.w2 = await warehouse('مخزن وارد');
  w.raw = await w.product('R-RAW', 'raw_material');
  w.fin = await w.product('R-FIN', 'finished_goods');
  final role = await db.into(db.roles).insert(RolesCompanion.insert(name: 'QA rounding $tag'));
  for (final p in await db.select(db.permissions).get()) {
    await db.addPermissionToRole(role, p.id);
  }
  w.user = await db.createUser(
      username: 'rounding_qa_$tag', password: 'qa-only-password-$tag', displayName: 'QA', roleId: role);
  return w;
}

Future<void> _cycleCount(_World w, double counted) async {
  final db = w.db;
  final plan = await db.createCycleCountPlan(
      name: 'خطة', warehouseId: w.w1, frequency: 'monthly', productsPerTask: 50);
  final task = await db.generateCycleCountTask(planId: plan, warehouseId: w.w1, productsPerTask: 50);
  await db.startCycleCountTask(task);
  for (final i in await db.getCycleCountItems(task)) {
    await db.submitCount(itemId: i.id, countedQty: counted);
  }
  await db.finalizeCycleCountTask(task, surplusUnitCosts: {w.raw: w.c, w.fin: w.c});
}

/// تحويلٌ مرحليّ حتى الإرسال (صنفان، كمية 1 لكلٍّ).
Future<({WhTransferService svc, WhDocStore store, WhCtx ctx, int docId, String gid})> _dispatched(
    _World w) async {
  final store = WhDocStore(w.db);
  final svc = WhTransferService(w.db, store);
  final warehouses = await w.db.select(w.db.warehouses).get();
  final ctx = WhCtx(
      userId: w.user,
      branchId: 0,
      deviceId: 'qa',
      scope: WhScope(branchId: 0, warehouses: warehouses),
      request: Request('POST', Uri.parse('http://lan/wh')));
  final gid = 'transfer-round-${w.tag}';
  var doc = await svc.request(ctx, {
    'globalId': gid,
    'fromWarehouseId': w.w1,
    'toWarehouseId': w.w2,
    'lines': [
      {'lineGlobalId': 'tline-raw-${w.tag}', 'productId': w.raw, 'quantity': '1'},
      {'lineGlobalId': 'tline-fin-${w.tag}', 'productId': w.fin, 'quantity': '1'},
    ],
  });
  doc = await svc.approve(doc, w.user, adminBypass: true);
  doc = await svc.dispatch(doc, ctx);
  return (svc: svc, store: store, ctx: ctx, docId: doc.id, gid: gid);
}

Future<void> _resolveShort(AppDatabase db, double c, String resolution) async {
  final w = await _seed(db, c);
  final t = await _dispatched(w);
  final doc = await t.svc.receive(await t.store.mustGet(t.gid), t.ctx, const {}, adminBypass: true);
  await t.svc.resolve(doc, w.user, resolution, adminBypass: true);
  final back = resolution == 'return_to_source';
  expect(
      await w.nets('wh_transfer_resolve'),
      back
          ? {'raw_materials': w.leg, 'finished_goods': w.leg, 'goods_in_transit': -2 * w.leg}
          : {'inventory_shrinkage': 2 * w.leg, 'goods_in_transit': -2 * w.leg},
      reason: 'المعالجة تصفّي بضاعة الطريق بمبلغ الإرسال نفسه');
}

final Map<String, Future<void> Function(AppDatabase, double)> kInventoryLegRoundingChecks = {
  'تحويل المكتب: صادر ووارد': (db, c) async {
    final w = await _seed(db, c);
    await db.transferStock(fromWarehouseId: w.w1, toWarehouseId: w.w2, items: [
      {'productId': w.raw, 'quantity': 1.0},
      {'productId': w.fin, 'quantity': 1.0},
    ]);
    expect(await w.nets('inventory_transfer_out'),
        {'goods_in_transit': 2 * w.leg, 'raw_materials': -w.leg, 'finished_goods': -w.leg});
    expect(await w.nets('inventory_transfer_in'),
        {'goods_in_transit': -2 * w.leg, 'raw_materials': w.leg, 'finished_goods': w.leg});
  },
  'تحويل مرحليّ: إرسال واستلام': (db, c) async {
    final w = await _seed(db, c);
    final t = await _dispatched(w);
    await t.svc.receive(
        await t.store.mustGet(t.gid), t.ctx,
        {
          'tline-raw-${w.tag}': (ok: 1.0, damaged: 0.0),
          'tline-fin-${w.tag}': (ok: 1.0, damaged: 0.0),
        },
        adminBypass: true);
    expect(await w.nets('wh_transfer_out'),
        {'goods_in_transit': 2 * w.leg, 'raw_materials': -w.leg, 'finished_goods': -w.leg});
    expect(await w.nets('wh_transfer_in'),
        {'goods_in_transit': -2 * w.leg, 'raw_materials': w.leg, 'finished_goods': w.leg});
  },
  'تحويل مرحليّ: عجزٌ كامل يُعاد إلى المصدر': (db, c) => _resolveShort(db, c, 'return_to_source'),
  'تحويل مرحليّ: عجزٌ كامل يُشطب خسارة': (db, c) => _resolveShort(db, c, 'write_off_loss'),
  'جرد: عجز': (db, c) async {
    final w = await _seed(db, c);
    final a = await db.createStockAuditForWarehouse(warehouseId: w.w1, userId: w.user);
    for (final p in [w.raw, w.fin]) {
      await db.saveAuditItem(auditId: a, productId: p, expectedQuantity: 10, actualQuantity: 9);
    }
    await db.finalizeAudit(a);
    expect(await w.nets('inventory_audit'),
        {'inventory_shrinkage': 2 * w.leg, 'raw_materials': -w.leg, 'finished_goods': -w.leg});
  },
  'جرد: فائض': (db, c) async {
    final w = await _seed(db, c);
    final a = await db.createStockAuditForWarehouse(warehouseId: w.w1, userId: w.user);
    for (final p in [w.raw, w.fin]) {
      await db.saveAuditItem(auditId: a, productId: p, expectedQuantity: 10, actualQuantity: 11);
    }
    await db.finalizeAudit(a, surplusUnitCosts: {w.raw: c, w.fin: c});
    expect(await w.nets('inventory_audit'),
        {'inventory_surplus': -2 * w.leg, 'raw_materials': w.leg, 'finished_goods': w.leg});
  },
  'تسوية كمية: عجز': (db, c) async {
    final w = await _seed(db, c);
    await db.applyStockAdjustment(w.w1, {w.raw: 9, w.fin: 9});
    expect(await w.nets('inventory_audit'),
        {'inventory_shrinkage': 2 * w.leg, 'raw_materials': -w.leg, 'finished_goods': -w.leg});
  },
  'تسوية كمية: فائض': (db, c) async {
    final w = await _seed(db, c);
    await db.applyStockAdjustment(w.w1, {w.raw: 11, w.fin: 11});
    expect(await w.nets('inventory_audit'),
        {'inventory_surplus': -2 * w.leg, 'raw_materials': w.leg, 'finished_goods': w.leg});
  },
  'جرد دوري: عجز': (db, c) async {
    final w = await _seed(db, c);
    await _cycleCount(w, 9);
    expect(await w.nets('cycle_count'),
        {'inventory_shrinkage': 2 * w.leg, 'raw_materials': -w.leg, 'finished_goods': -w.leg});
  },
  'جرد دوري: فائض': (db, c) async {
    final w = await _seed(db, c);
    await _cycleCount(w, 11);
    expect(await w.nets('cycle_count'),
        {'inventory_surplus': -2 * w.leg, 'raw_materials': w.leg, 'finished_goods': w.leg});
  },
  'تصنيع: صرف ثم عكس': (db, c) async {
    final w = await _seed(db, c);
    final pack = await w.product('R-PACK', 'packaging');
    final product = await w.product('R-OUT', 'finished_goods', stock: 0);
    final bom = await db.createBOM(
        finishedProductId: product,
        bomCode: 'BOM-ROUND-${w.tag}',
        expectedQuantity: 1,
        components: [
          {'rawMaterialId': w.raw, 'quantity': 1.0},
          {'rawMaterialId': pack, 'quantity': 1.0},
        ]);
    final order = await db.createManufacturingOrder(
        bomId: bom, orderedQty: 1, warehouseId: w.w1, startDate: DateTime.now());
    await db.startProduction(order);
    expect(await w.nets('manufacturing_order'),
        {'wip': 2 * w.leg, 'raw_materials': -w.leg, 'packaging': -w.leg});
    await db.reverseManufacturingOrder(order);
    expect(await w.nets('manufacturing_reverse'),
        {'wip': -2 * w.leg, 'raw_materials': w.leg, 'packaging': w.leg});
  },
  'سند إدخال عبر الخادم': (db, c) async {
    final w = await _seed(db, c);
    final res = await ApiHandler(db).buildRouter().call(Request(
        'POST', Uri.parse('http://lan/api/inventory/bond'),
        context: {ApiUserCtx.userIdKey: w.user},
        body: jsonEncode({
          'type': 'in',
          'warehouseId': w.w1,
          'items': [
            {'productId': w.raw, 'quantity': 1, 'unitCost': c},
            {'productId': w.fin, 'quantity': 1, 'unitCost': c},
          ],
        })));
    expect(res.statusCode, 200, reason: await res.readAsString());
    expect(await w.nets('inventory_bond'),
        {'inventory_surplus': -2 * w.leg, 'raw_materials': w.leg, 'finished_goods': w.leg});
  },
};
