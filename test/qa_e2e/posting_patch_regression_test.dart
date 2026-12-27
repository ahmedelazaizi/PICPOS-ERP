// ═══════════════════════════════════════════════════════════════════════════
// Posting patch regression — WP1a/WP1b (golden), WP2 (R1+N3), WP2b (R2+N1).
// DEFECT-014 / 015 / 016 / 017 (see .agents/qa/defects_register.md).
//
// A recipe meal (BOM, always_auto_deplete) sold on the server path must book
// the consumed materials' frozen cost ONCE; a recipe item deducts only its
// components; a mixed return reverses ordinary lines + materials (summed).
//
// Ordinary-item goldens pin entries that are CORRECT today on both paths so
// the patch cannot regress normal items. Nothing here pins a known-wrong shape.
// ═══════════════════════════════════════════════════════════════════════════
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/drift_product_repository.dart';
import 'package:picpos_erp/data/repositories/returns_repository_impl.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:picpos_erp/services/stock_shortage_policy_service.dart';
import 'package:shelf/shelf.dart';

import '../helpers/grant_sales_flow_permissions.dart';
import '../helpers/shift_drawer_fixture.dart';

const _rawCost = 11.02;
const _mealPrice = 50.0;
const _mealBookCost = 20.0; // deliberately != raw cost (240 vs 132.24)
const _normalPrice = 30.0;
const _normalCost = 10.0;

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late SalesTransactionOrchestrator orch;
  late ReturnsRepositoryImpl returns;
  late ApiSalesHandler api;
  late int roleId;
  late int userId;
  late int warehouseId;
  late int customerId;
  late int rawId;
  late int mealId;
  late int normalId;
  late int salesAcc;
  late int cogsAcc;
  late int invAcc;
  late Set<int> invAccIds;
  late int retAcc;
  var seq = 0;

  Future<int> mkProduct(String code, double price, double cost, double stock,
      {String type = 'general'}) async {
    final id = await db.insertProduct(ProductsCompanion.insert(
      code: code,
      name: code,
      salePrice: Value(price),
      costPrice: Value(cost),
      trackInventory: const Value(true),
      allowNegativeSale: const Value(false),
      productType: Value(type),
    ));
    await db.adjustStock(
        productId: id,
        warehouseId: warehouseId,
        quantity: stock,
        type: 'in',
        unitCost: cost);
    return id;
  }

  setUp(() async {
    seq = 0;
    StockShortagePolicyService.resetCacheForTest();
    db = AppDatabase.forTesting();
    await db.setSetting('pos_default_tax_rate', '0'); // S-TAX: zero-tax fixture (not a tax test)
    AuditLog.configure(ActivityLogger(db));
    await db.syncDefaultAccounts();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    final acc = container.read(accountingServiceProvider);
    orch = SalesTransactionOrchestrator(db, acc);
    returns = ReturnsRepositoryImpl(db, acc);
    api = ApiSalesHandler(db, {});

    roleId = await db.into(db.roles).insert(RolesCompanion.insert(
        name: 'posting-patch', isSystemRole: const Value(false)));
    await grantSalesFlowPermissions(db, roleId);
    for (final code in [
      PermissionCodes.salesCreate,
      PermissionCodes.salesEdit,
      PermissionCodes.salesReturnCreate,
    ]) {
      final p = await (db.select(db.permissions)
            ..where((x) => x.code.equals(code)))
          .getSingle();
      await db.into(db.rolePermissions).insert(
          RolePermissionsCompanion.insert(roleId: roleId, permissionId: p.id));
    }
    userId = await db.createUser(
        username: 'pp-user',
        password: 'pw123456',
        displayName: 'PP',
        roleId: roleId);
    warehouseId = (await db.getDefaultWarehouse())!.id;
    customerId = await db.into(db.parties).insert(
        PartiesCompanion.insert(name: 'PP customer', isCustomer: const Value(true)));
    await giveTill(db, userId);
    await db.openShift(userId, 0);

    rawId = await mkProduct('PP-RAW', 0, _rawCost, 100, type: 'raw_material');
    mealId = await mkProduct('PP-MEAL', _mealPrice, _mealBookCost, 50);
    normalId = await mkProduct('PP-NORMAL', _normalPrice, _normalCost, 100);
    final bomId = await db.createBOM(
      finishedProductId: mealId,
      bomCode: 'PP-BOM',
      expectedQuantity: 1.0,
      components: [
        {'rawMaterialId': rawId, 'quantity': 1.0, 'wastagePercent': 0.0},
      ],
    );
    await (db.update(db.billOfMaterials)..where((b) => b.id.equals(bomId)))
        .write(const BillOfMaterialsCompanion(
      autoDepleteOnSale: Value(true),
      depletionPolicy: Value('always_auto_deplete'),
    ));
    salesAcc = (await db.getLeafAccountByPurpose('sales'))!.id;
    cogsAcc = (await db.getLeafAccountByPurpose('cogs'))!.id;
    invAcc = (await db.getLeafAccountByPurpose('inventory'))!.id;
    // DEFECT-096 / DEFECT-028 (المرحلة B، قرار المحاسب 2026-11): تكلفة المبيعات تُقيَّد
    // على حساب مخزون نوع كل صنف (خام 1131، تام 1134، بضاعة 1136) بدل 1136 لكل
    // الأنواع. هذا الاختبار يقيس إجمالي حركة المخزون (لا توزيعها على الأنواع)، فكل
    // حسابات المخزون تُجمَع تحت «inv»؛ التوزيع بالنوع تثبّته
    // test/integration/cogs_by_inventory_type_test.dart.
    invAccIds = {
      for (final p in const [
        'inventory', 'raw_materials', 'packaging', 'semi_finished', 'finished_goods'
      ])
        if (await db.getLeafAccountByPurpose(p) != null)
          (await db.getLeafAccountByPurpose(p))!.id,
    };
    retAcc = (await db.getLeafAccountByPurpose('sales_return'))!.id;
  });

  tearDown(() async {
    StockShortagePolicyService.resetCacheForTest();
    container.dispose();
    await db.close();
  });

  // ── helpers ────────────────────────────────────────────────────────────
  Future<double> stockOf(int id) async =>
      (await db.getProductById(id))!.currentStock;

  /// Journal of [refTypes]/[refId] reduced to categories, in a fixed order:
  /// `sales:Cr600.000|cogs:Dr132.240|inv:Cr132.240|other:Dr600.000`.
  Future<({int entries, String golden, double dr, double cr, Map<String, double> net})>
      journal(List<String> refTypes, int refId) async {
    final entries = await (db.select(db.journalEntries)
          ..where((e) =>
              e.referenceType.isIn(refTypes) & e.referenceId.equals(refId)))
        .get();
    final dr = <String, double>{};
    final cr = <String, double>{};
    var totalDr = 0.0, totalCr = 0.0;
    String cat(int accountId) {
      if (accountId == salesAcc) return 'sales';
      if (accountId == retAcc) return 'sales_return';
      if (accountId == cogsAcc) return 'cogs';
      if (invAccIds.contains(accountId)) return 'inv';
      return 'other';
    }

    for (final e in entries) {
      for (final l in await (db.select(db.journalEntryLines)
            ..where((x) => x.entryId.equals(e.id)))
          .get()) {
        final c = cat(l.accountId);
        dr[c] = (dr[c] ?? 0) + l.debit;
        cr[c] = (cr[c] ?? 0) + l.credit;
        totalDr += l.debit;
        totalCr += l.credit;
      }
    }
    final parts = <String>[];
    final net = <String, double>{};
    for (final c in const ['sales', 'sales_return', 'cogs', 'inv', 'other']) {
      final d = dr[c] ?? 0, k = cr[c] ?? 0;
      net[c] = d - k;
      if (d > 0.0005) parts.add('$c:Dr${d.toStringAsFixed(3)}');
      if (k > 0.0005) parts.add('$c:Cr${k.toStringAsFixed(3)}');
    }
    return (
      entries: entries.length,
      golden: parts.join('|'),
      dr: totalDr,
      cr: totalCr,
      net: net,
    );
  }

  const saleRefs = ['sale', 'sales_invoice'];

  Future<int> invoiceIdByGid(String gid) async => (await (db.select(
              db.salesInvoices)
            ..where((s) => s.globalId.equals(gid)))
          .getSingle())
      .id;

  Future<Response> postSale({
    required int productId,
    required double qty,
    required double price,
    required double cost,
    required String gid,
    bool credit = false,
  }) {
    final n = ++seq;
    final total = qty * price;
    return api.postSale(Request('POST', Uri.parse('http://localhost/api/sales'),
        body: jsonEncode({
          'invoiceNumber': 'PP-$n',
          'globalId': gid,
          'subtotal': total,
          'discount': 0,
          'tax': 0,
          'total': total,
          'paid': credit ? 0 : total,
          'paymentMethod': credit ? 'credit' : 'cash',
          'customerId': credit ? customerId : null,
          'warehouseId': warehouseId,
          'userId': userId,
          'items': [
            {
              'productId': productId,
              'quantity': qty,
              'unitPrice': price,
              'discount': 0,
              'total': total,
              'costPrice': cost,
            }
          ],
        }),
        headers: {'content-type': 'application/json'},
        context: {ApiUserCtx.userIdKey: userId}));
  }

  Future<int> orchSale(List<(int, double, double)> lines,
      {String method = 'cash'}) async {
    final total = lines.fold<double>(0, (s, l) => s + l.$2 * l.$3);
    final r = await orch.completeSalesTransaction(SaleRequest(
      items: [
        for (final l in lines)
          CartItemEntity(
            productId: l.$1,
            productName: 'p${l.$1}',
            productCode: 'c${l.$1}',
            quantity: l.$2,
            unitPrice: l.$3,
            taxRate: 0,
          ),
      ],
      customerId: method == 'cash' ? null : customerId,
      warehouseId: warehouseId,
      userId: userId,
      paymentMethod: method,
      paidAmount: method == 'cash' ? total : 0,
      taxEnabled: false,
    ));
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    return r.invoiceId!;
  }

  Future<bool> returnLines(int invoiceId, Map<int, double> qtyByProduct,
      {bool full = false}) async {
    final inv = await (db.select(db.salesInvoices)
          ..where((s) => s.id.equals(invoiceId)))
        .getSingle();
    final items = await db.getSalesInvoiceItems(inv.id);
    final cache = {
      for (final p in await DriftProductRepository(db)
          .getProductsByIds([rawId, mealId, normalId]))
        p.id: p,
    };
    return returns.processSalesReturn(
      invoice: inv,
      returnQuantities: {
        for (final i in items)
          if (qtyByProduct.containsKey(i.productId))
            i.id: qtyByProduct[i.productId]!,
      },
      productCache: cache,
      userId: userId,
      userName: 'PP',
      isFullReturn: full,
    );
  }

  Future<double> frozenMaterialsCost(int invoiceId) async {
    final rows = await (db.select(db.saleBomConsumptions)
          ..where((c) => c.saleInvoiceId.equals(invoiceId)))
        .get();
    return rows.fold<double>(0, (s, r) => s + r.consumedQty * r.unitCostAtSale);
  }

  // ═══════════════════ WP1a/WP1b — goldens (correct today) ═══════════════
  group('golden: ordinary item entries stay as they are', () {
    test('standalone POS cash sale of a normal item', () async {
      final id = await orchSale([(normalId, 2, _normalPrice)]);
      final j = await journal(saleRefs, id);
      expect(j.entries, 1);
      expect(j.golden,
          'sales:Cr60.000|cogs:Dr20.000|inv:Cr20.000|other:Dr60.000');
      expect(j.dr, closeTo(j.cr, 0.0005));
    });

    test('server (postSale) cash sale of a normal item', () async {
      final r = await postSale(
          productId: normalId,
          qty: 2,
          price: _normalPrice,
          cost: _normalCost,
          gid: 'pp-g-cash-normal');
      expect(r.statusCode, 200, reason: await r.readAsString());
      final id = await invoiceIdByGid('pp-g-cash-normal');
      final j = await journal(saleRefs, id);
      expect(j.entries, 1);
      expect(j.golden,
          'sales:Cr60.000|cogs:Dr20.000|inv:Cr20.000|other:Dr60.000');
      expect(await stockOf(normalId), closeTo(98, 1e-9));
    });

    test('server (postSale) credit sale of a normal item', () async {
      final r = await postSale(
          productId: normalId,
          qty: 2,
          price: _normalPrice,
          cost: _normalCost,
          gid: 'pp-g-credit-normal',
          credit: true);
      expect(r.statusCode, 200, reason: await r.readAsString());
      final id = await invoiceIdByGid('pp-g-credit-normal');
      final j = await journal(saleRefs, id);
      expect(j.entries, 1);
      expect(j.golden,
          'sales:Cr60.000|cogs:Dr20.000|inv:Cr20.000|other:Dr60.000');
    });

    test('sales return of a normal item', () async {
      final id = await orchSale([(normalId, 2, _normalPrice)]);
      expect(await returnLines(id, {normalId: 2}, full: true), isTrue);
      final j = await journal(['sales_return'], id);
      expect(j.entries, 1);
      expect(j.golden,
          'sales_return:Dr60.000|cogs:Cr20.000|inv:Dr20.000|other:Cr60.000');
      expect(await stockOf(normalId), closeTo(100, 1e-9));
    });
  });

  // ═══════════════════ WP2 — R1 (DEFECT-014) ═════════════════════════════
  group('R1: server path books recipe materials COGS once', () {
    test('API cash sale of 12 recipe meals: COGS = frozen materials cost',
        () async {
      final r = await postSale(
          productId: mealId,
          qty: 12,
          price: _mealPrice,
          cost: _mealBookCost,
          gid: 'pp-r1a');
      expect(r.statusCode, 200, reason: await r.readAsString());
      final id = await invoiceIdByGid('pp-r1a');
      final materials = await frozenMaterialsCost(id);
      expect(materials, closeTo(12 * _rawCost, 0.001));
      final j = await journal(saleRefs, id);
      expect(j.entries, 1, reason: 'one entry per invoice');
      expect(j.golden,
          'sales:Cr600.000|cogs:Dr132.240|inv:Cr132.240|other:Dr600.000',
          reason: 'not 240 (finished book cost) and not 0');
      expect(j.dr, closeTo(j.cr, 0.0005));
    });

    test('API credit sale of 12 recipe meals reads sale_bom_consumptions',
        () async {
      final r = await postSale(
          productId: mealId,
          qty: 12,
          price: _mealPrice,
          cost: _mealBookCost,
          gid: 'pp-r1b',
          credit: true);
      expect(r.statusCode, 200, reason: await r.readAsString());
      final id = await invoiceIdByGid('pp-r1b');
      final j = await journal(saleRefs, id);
      expect(j.entries, 1);
      expect(j.golden,
          'sales:Cr600.000|cogs:Dr132.240|inv:Cr132.240|other:Dr600.000');
      expect(j.dr, closeTo(j.cr, 0.0005));
    });

    test('retrying the same globalId stays one invoice and one entry',
        () async {
      for (var i = 0; i < 2; i++) {
        final r = await postSale(
            productId: mealId,
            qty: 12,
            price: _mealPrice,
            cost: _mealBookCost,
            gid: 'pp-r1-idem');
        expect(r.statusCode, 200, reason: await r.readAsString());
      }
      final invs = await (db.select(db.salesInvoices)
            ..where((s) => s.globalId.equals('pp-r1-idem')))
          .get();
      expect(invs, hasLength(1));
      final j = await journal(saleRefs, invs.single.id);
      expect(j.entries, 1);
      expect(j.golden,
          'sales:Cr600.000|cogs:Dr132.240|inv:Cr132.240|other:Dr600.000');
      expect(await stockOf(rawId), closeTo(100 - 12, 1e-9),
          reason: 'materials consumed exactly once');
    });

    test('exchange sale leg with a recipe meal books materials COGS',
        () async {
      // Original: an ordinary item sold on the server path.
      final o = await postSale(
          productId: normalId,
          qty: 2,
          price: _normalPrice,
          cost: _normalCost,
          gid: 'pp-r1c-orig');
      expect(o.statusCode, 200, reason: await o.readAsString());
      final originalId = await invoiceIdByGid('pp-r1c-orig');
      final lineTotal = 1 * _normalPrice;
      final saleTotal = 2 * _mealPrice;
      final res = await api.postSalesExchange(Request(
          'POST', Uri.parse('http://localhost/api/sales/exchange'),
          body: jsonEncode({
            'exchangeKey': 'pp-r1c-key',
            'originalInvoiceId': originalId,
            'isFullReturn': false,
            'returnLegs': [
              {
                'invoiceNumber': 'PP-R1C-RET',
                'globalId': 'pp-r1c-ret',
                'warehouseId': warehouseId,
                'userId': userId,
                'subtotal': lineTotal,
                'total': lineTotal,
                'paid': lineTotal,
                'paymentMethod': 'cash',
                'items': [
                  {
                    'productId': normalId,
                    'quantity': 1,
                    'unitPrice': _normalPrice,
                    'total': lineTotal,
                    'costPrice': _normalCost,
                  }
                ],
              }
            ],
            'sale': {
              'invoiceNumber': 'PP-R1C-SALE',
              'globalId': 'pp-r1c-sale',
              'warehouseId': warehouseId,
              'userId': userId,
              'subtotal': saleTotal,
              'total': saleTotal,
              'paid': saleTotal,
              'paymentMethod': 'cash',
              'items': [
                {
                  'productId': mealId,
                  'quantity': 2,
                  'unitPrice': _mealPrice,
                  'total': saleTotal,
                  'costPrice': _mealBookCost,
                }
              ],
            },
          }),
          headers: {'content-type': 'application/json'},
          context: {ApiUserCtx.userIdKey: userId}));
      expect(res.statusCode, 200, reason: await res.readAsString());
      final saleId = await invoiceIdByGid('pp-r1c-sale');
      final j = await journal(saleRefs, saleId);
      expect(j.entries, 1);
      expect(j.golden,
          'sales:Cr100.000|cogs:Dr22.040|inv:Cr22.040|other:Dr100.000',
          reason: '2 meals × 11.02 materials, not 2 × 20');
      expect(await stockOf(mealId), closeTo(50, 1e-9));
    });
  });

  // ═══════════════════ WP2 — N3 (DEFECT-017) ═════════════════════════════
  group('N3: deferred posting still requests approval', () {
    Future<void> createWorkflow() async {
      await db.createWorkflowTemplate(
        name: 'pp-sales-approval',
        entityType: 'sales_invoice',
        amountThreshold: 0,
        requiredLevels: 1,
        steps: [
          {'order': 1, 'name': 'step1', 'roleId': roleId},
        ],
      );
    }

    test('API sale (deferAutoPost) creates the approval request', () async {
      await createWorkflow();
      final r = await postSale(
          productId: mealId,
          qty: 1,
          price: _mealPrice,
          cost: _mealBookCost,
          gid: 'pp-n3-api');
      expect(r.statusCode, 200, reason: await r.readAsString());
      final id = await invoiceIdByGid('pp-n3-api');
      final reqs = await (db.select(db.approvalRequests)
            ..where((a) =>
                a.entityType.equals('sales_invoice') & a.entityId.equals(id)))
          .get();
      expect(reqs, hasLength(1));
    });

    test('standalone orchestrator sale (deferAutoPost) creates it too',
        () async {
      await createWorkflow();
      final id = await orchSale([(normalId, 1, _normalPrice)]);
      final reqs = await (db.select(db.approvalRequests)
            ..where((a) =>
                a.entityType.equals('sales_invoice') & a.entityId.equals(id)))
          .get();
      expect(reqs, hasLength(1));
    });
  });

  // ═══════════════════ WP2b — R2 (DEFECT-015) ════════════════════════════
  group('R2: a recipe item deducts only its components', () {
    test('standalone: finished stock untouched, valuation == ledger',
        () async {
      final id = await orchSale([(mealId, 3, _mealPrice)]);
      expect(await stockOf(mealId), closeTo(50, 1e-9),
          reason: 'the finished meal is never stocked/deducted itself');
      expect(await stockOf(rawId), closeTo(97, 1e-9));
      final j = await journal(saleRefs, id);
      // Σ(qty deducted × cost) over inventory == inventory credit.
      final deducted = (100 - await stockOf(rawId)) * _rawCost +
          (50 - await stockOf(mealId)) * _mealBookCost;
      expect(j.net['inv'], closeTo(-deducted, 0.001));
      expect(j.golden,
          'sales:Cr150.000|cogs:Dr33.060|inv:Cr33.060|other:Dr150.000');
    });

    test('server: finished stock untouched, no finished sale movement',
        () async {
      final r = await postSale(
          productId: mealId,
          qty: 12,
          price: _mealPrice,
          cost: _mealBookCost,
          gid: 'pp-r2-api');
      expect(r.statusCode, 200, reason: await r.readAsString());
      expect(await stockOf(mealId), closeTo(50, 1e-9));
      expect(await stockOf(rawId), closeTo(88, 1e-9));
      final id = await invoiceIdByGid('pp-r2-api');
      final j = await journal(saleRefs, id);
      final deducted = (100 - await stockOf(rawId)) * _rawCost;
      expect(j.net['inv'], closeTo(-deducted, 0.001));
    });

    test('return restores exactly what the sale deducted', () async {
      final id = await orchSale([(mealId, 3, _mealPrice)]);
      expect(await returnLines(id, {mealId: 3}, full: true), isTrue);
      expect(await stockOf(mealId), closeTo(50, 1e-9),
          reason: 'finished meal neither deducted nor restocked');
      expect(await stockOf(rawId), closeTo(100, 1e-9));
      final j = await journal(['sales_return'], id);
      expect(j.net['inv'], closeTo(3 * _rawCost, 0.001));
      expect(j.net['cogs'], closeTo(-3 * _rawCost, 0.001));
    });

    test('product average cost is NOT changed by sale or return (owner decision)',
        () async {
      final before = (await db.getProductById(normalId))!.costPrice;
      final mealBefore = (await db.getProductById(mealId))!.costPrice;
      final id = await orchSale([(normalId, 2, _normalPrice), (mealId, 1, _mealPrice)]);
      expect(await returnLines(id, {normalId: 2, mealId: 1}, full: true), isTrue);
      expect((await db.getProductById(normalId))!.costPrice, before);
      expect((await db.getProductById(mealId))!.costPrice, mealBefore);
      expect((await db.getProductById(rawId))!.costPrice, _rawCost);
    });
  });

  // ═══════════════════ WP2b — N1 (DEFECT-016) ════════════════════════════
  group('N1: mixed return = ordinary lines + materials', () {
    test('partial then final return of a mixed invoice sum both costs',
        () async {
      // normal ×2 (cost 10) + meal ×3 (materials 11.02 each).
      final id = await orchSale(
          [(normalId, 2, _normalPrice), (mealId, 3, _mealPrice)]);
      final sale = await journal(saleRefs, id);
      expect(sale.net['inv'], closeTo(-(2 * _normalCost + 3 * _rawCost), 0.001));

      // Partial: 1 normal + 1 meal  →  10 + 11.02.
      expect(await returnLines(id, {normalId: 1, mealId: 1}), isTrue);
      final p1 = await journal(['sales_return'], id);
      expect(p1.net['inv'], closeTo(_normalCost + _rawCost, 0.001),
          reason: 'was only the materials (11.02): the normal line lost');
      expect(p1.net['cogs'], closeTo(-(_normalCost + _rawCost), 0.001));
      expect(p1.dr, closeTo(p1.cr, 0.0005));

      // Final: remaining 1 normal + 2 meals → 10 + 22.04.
      expect(await returnLines(id, {normalId: 1, mealId: 2}, full: true),
          isTrue);
      final all = await journal(['sales_return'], id);
      expect(all.net['inv'], closeTo(2 * _normalCost + 3 * _rawCost, 0.001));

      // Ledger and shelf agree after everything came back.
      expect(await stockOf(normalId), closeTo(100, 1e-9));
      expect(await stockOf(mealId), closeTo(50, 1e-9));
      expect(await stockOf(rawId), closeTo(100, 1e-9));
      expect(sale.net['inv']! + all.net['inv']!, closeTo(0, 0.001));
    });
  });
}
