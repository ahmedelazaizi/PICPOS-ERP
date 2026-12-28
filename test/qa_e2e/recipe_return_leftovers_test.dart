// ═══════════════════════════════════════════════════════════════════════════
// Recipe / return posting leftovers — DEFECT-022 … 025
// (see .agents/qa/defects_register.md).
//
//  022  server-path return legs (POST /api/sales/return and the exchange return
//       leg) posted the return entry BEFORE reverseSaleConsumption, so a recipe
//       meal came back at the finished book cost (and restocked a finished unit
//       that never left). The entry must reverse the frozen consumption rows.
//  023  damaged return of a recipe meal restored the raw materials and booked
//       NO loss. A damaged prepared meal does not restock; the materials'
//       frozen cost is booked to the existing shrinkage account.
//  024  SalesOrder → invoice conversion never consumed recipe components.
//  025  client mode: the non-POS invoice kept the local finished-unit deduction
//       while the server consumes the components.
//
// Non-damaged returns of meals keep their CURRENT behaviour (materials restored
// at frozen cost) — recipes spec §12 is a PENDING decision.
// ═══════════════════════════════════════════════════════════════════════════
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/drift_product_repository.dart';
import 'package:picpos_erp/data/repositories/returns_repository_impl.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/models/exchange_sync_payload.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/stock_shortage_policy_service.dart';
import 'package:shelf/shelf.dart';

import '../helpers/grant_sales_flow_permissions.dart';
import '../helpers/shift_drawer_fixture.dart';

const _rawCost = 11.02;
const _mealPrice = 50.0;
const _mealBookCost = 20.0; // deliberately != raw cost
const _normalPrice = 30.0;
const _normalCost = 10.0;

class _ClientInterceptor implements SyncInterceptor {
  @override
  bool get isClientModeImpl => true;
  @override
  bool get isMirrorModeImpl => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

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
  late int cogsAcc;
  late int invAcc;
  late Set<int> invAccIds;
  late int shrinkAcc;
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
    SyncInterceptor.instance = null;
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
        name: 'rr-leftovers', isSystemRole: const Value(false)));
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
        username: 'rr-user',
        password: 'pw123456',
        displayName: 'RR',
        roleId: roleId);
    warehouseId = (await db.getDefaultWarehouse())!.id;
    customerId = await db.into(db.parties).insert(
        PartiesCompanion.insert(name: 'RR customer', isCustomer: const Value(true)));
    await giveTill(db, userId);
    await db.openShift(userId, 0);

    rawId = await mkProduct('RR-RAW', 0, _rawCost, 100, type: 'raw_material');
    mealId = await mkProduct('RR-MEAL', _mealPrice, _mealBookCost, 50);
    normalId = await mkProduct('RR-NORMAL', _normalPrice, _normalCost, 100);
    final bomId = await db.createBOM(
      finishedProductId: mealId,
      bomCode: 'RR-BOM',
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
    shrinkAcc = (await db.getLeafAccountByPurpose('inventory_shrinkage'))!.id;
  });

  tearDown(() async {
    SyncInterceptor.instance = null;
    StockShortagePolicyService.resetCacheForTest();
    container.dispose();
    await db.close();
  });

  // ── helpers ────────────────────────────────────────────────────────────
  Future<double> stockOf(int id) async =>
      (await db.getProductById(id))!.currentStock;

  /// Net (debit − credit) of [accountId] over the entries of [refTypes]/[refId].
  Future<double> net(List<String> refTypes, int refId, int accountId) async {
    final entries = await (db.select(db.journalEntries)
          ..where((e) =>
              e.referenceType.isIn(refTypes) & e.referenceId.equals(refId)))
        .get();
    var total = 0.0;
    for (final e in entries) {
      for (final l in await (db.select(db.journalEntryLines)
            ..where((x) =>
                x.entryId.equals(e.id) &
                // invAcc = «كل حسابات المخزون» (انظر قرار المرحلة B أعلاه).
                (accountId == invAcc
                    ? x.accountId.isIn(invAccIds)
                    : x.accountId.equals(accountId))))
          .get()) {
        total += l.debit - l.credit;
      }
    }
    return total;
  }

  Future<int> entryCount(List<String> refTypes, int refId) async =>
      (await (db.select(db.journalEntries)
                ..where((e) =>
                    e.referenceType.isIn(refTypes) &
                    e.referenceId.equals(refId)))
              .get())
          .length;

  Future<int> invoiceIdByGid(String gid) async => (await (db.select(
              db.salesInvoices)
            ..where((s) => s.globalId.equals(gid)))
          .getSingle())
      .id;

  Future<Response> postSale({
    required int productId,
    required double qty,
    required String gid,
  }) {
    final n = ++seq;
    final total = qty * (productId == mealId ? _mealPrice : _normalPrice);
    return api.postSale(Request('POST', Uri.parse('http://localhost/api/sales'),
        body: jsonEncode({
          'invoiceNumber': 'RR-$n',
          'globalId': gid,
          'subtotal': total,
          'discount': 0,
          'tax': 0,
          'total': total,
          'paid': total,
          'paymentMethod': 'cash',
          'warehouseId': warehouseId,
          'userId': userId,
          'items': [
            {
              'productId': productId,
              'quantity': qty,
              'unitPrice': productId == mealId ? _mealPrice : _normalPrice,
              'discount': 0,
              'total': total,
              'costPrice':
                  productId == mealId ? _mealBookCost : _normalCost,
            }
          ],
        }),
        headers: {'content-type': 'application/json'},
        context: {ApiUserCtx.userIdKey: userId}));
  }

  Future<int> orchSale(List<(int, double, double)> lines) async {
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
      customerId: null,
      warehouseId: warehouseId,
      userId: userId,
      paymentMethod: 'cash',
      paidAmount: total,
      taxEnabled: false,
    ));
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    return r.invoiceId!;
  }

  Future<bool> returnLines(int invoiceId, Map<int, double> qtyByProduct,
      {bool full = false, bool damaged = false}) async {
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
      userName: 'RR',
      isFullReturn: full,
      isDamaged: damaged,
    );
  }

  Future<List<SaleBomConsumptionData>> consumptionRows(int invoiceId) =>
      (db.select(db.saleBomConsumptions)
            ..where((c) => c.saleInvoiceId.equals(invoiceId)))
          .get();

  Map<String, dynamic> retItem(int productId, double qty) => {
        'productId': productId,
        'quantity': qty,
        'unitPrice': productId == mealId ? _mealPrice : _normalPrice,
        'total': qty * (productId == mealId ? _mealPrice : _normalPrice),
        'costPrice': productId == mealId ? _mealBookCost : _normalCost,
      };

  // ═══════════════════ 022 — server return legs ══════════════════════════
  group('DEFECT-022: server return legs reverse the frozen consumption rows',
      () {
    test('POST /api/sales/return of a recipe meal', () async {
      final r = await postSale(productId: mealId, qty: 3, gid: 'rr-022-orig');
      expect(r.statusCode, 200, reason: await r.readAsString());
      final origId = await invoiceIdByGid('rr-022-orig');
      expect(await stockOf(rawId), closeTo(97, 1e-9));

      final total = 1 * _mealPrice;
      final res = await api.postSalesReturn(Request(
          'POST', Uri.parse('http://localhost/api/sales/return'),
          body: jsonEncode({
            'globalId': 'rr-022-ret',
            'invoiceNumber': 'RR-022-RET',
            'originalInvoiceId': origId,
            'originalInvoiceGlobalId': 'rr-022-orig',
            'isFullReturn': false,
            'warehouseId': warehouseId,
            'userId': userId,
            'subtotal': total,
            'total': total,
            'paid': total,
            'paymentMethod': 'cash',
            'items': [retItem(mealId, 1)],
          }),
          headers: {'content-type': 'application/json'},
          context: {ApiUserCtx.userIdKey: userId}));
      expect(res.statusCode, 200, reason: await res.readAsString());
      final retId = await invoiceIdByGid('rr-022-ret');

      expect(await stockOf(mealId), closeTo(50, 1e-9),
          reason: 'the finished meal never left, so it must not come back');
      expect(await stockOf(rawId), closeTo(98, 1e-9));
      expect(await entryCount(['sales_return'], retId), 1);
      expect(await net(['sales_return'], retId, invAcc),
          closeTo(_rawCost, 0.001),
          reason: 'reverses the materials (11.02), not the book cost (20)');
      expect(await net(['sales_return'], retId, cogsAcc),
          closeTo(-_rawCost, 0.001));
    });

    test('exchange return leg of a recipe meal + normal line', () async {
      final r = await postSale(productId: mealId, qty: 2, gid: 'rr-022x-orig');
      expect(r.statusCode, 200, reason: await r.readAsString());
      final origId = await invoiceIdByGid('rr-022x-orig');
      final retTotal = _mealPrice;
      final saleTotal = _normalPrice;
      final res = await api.postSalesExchange(Request(
          'POST', Uri.parse('http://localhost/api/sales/exchange'),
          body: jsonEncode({
            'exchangeKey': 'rr-022x-key',
            'originalInvoiceId': origId,
            'originalInvoiceGlobalId': 'rr-022x-orig',
            'isFullReturn': false,
            'returnLegs': [
              {
                'invoiceNumber': 'RR-022X-RET',
                'globalId': 'rr-022x-ret',
                'warehouseId': warehouseId,
                'userId': userId,
                'subtotal': retTotal,
                'total': retTotal,
                'paid': retTotal,
                'paymentMethod': 'cash',
                'items': [retItem(mealId, 1)],
              }
            ],
            'sale': {
              'invoiceNumber': 'RR-022X-SALE',
              'globalId': 'rr-022x-sale',
              'warehouseId': warehouseId,
              'userId': userId,
              'subtotal': saleTotal,
              'total': saleTotal,
              'paid': saleTotal,
              'paymentMethod': 'cash',
              'items': [retItem(normalId, 1)],
            },
          }),
          headers: {'content-type': 'application/json'},
          context: {ApiUserCtx.userIdKey: userId}));
      expect(res.statusCode, 200, reason: await res.readAsString());
      final retId = await invoiceIdByGid('rr-022x-ret');
      expect(await stockOf(mealId), closeTo(50, 1e-9));
      expect(await stockOf(rawId), closeTo(99, 1e-9));
      expect(await net(['sales_return'], retId, invAcc),
          closeTo(_rawCost, 0.001));
      expect(await net(['sales_return'], retId, cogsAcc),
          closeTo(-_rawCost, 0.001));
    });

    test('return of an ordinary line stays at its frozen line cost', () async {
      final r = await postSale(productId: normalId, qty: 2, gid: 'rr-022n-orig');
      expect(r.statusCode, 200, reason: await r.readAsString());
      final origId = await invoiceIdByGid('rr-022n-orig');
      final res = await api.postSalesReturn(Request(
          'POST', Uri.parse('http://localhost/api/sales/return'),
          body: jsonEncode({
            'globalId': 'rr-022n-ret',
            'invoiceNumber': 'RR-022N-RET',
            'originalInvoiceId': origId,
            'originalInvoiceGlobalId': 'rr-022n-orig',
            'isFullReturn': false,
            'warehouseId': warehouseId,
            'userId': userId,
            'subtotal': _normalPrice,
            'total': _normalPrice,
            'paid': _normalPrice,
            'paymentMethod': 'cash',
            'items': [retItem(normalId, 1)],
          }),
          headers: {'content-type': 'application/json'},
          context: {ApiUserCtx.userIdKey: userId}));
      expect(res.statusCode, 200, reason: await res.readAsString());
      final retId = await invoiceIdByGid('rr-022n-ret');
      expect(await stockOf(normalId), closeTo(99, 1e-9));
      expect(await net(['sales_return'], retId, invAcc),
          closeTo(_normalCost, 0.001));
    });
  });

  // ═══════════════════ 023 — damaged return of a meal ════════════════════
  group('DEFECT-023: damaged recipe meal is written off, not restocked', () {
    test('full damaged return: no restock, materials cost → shrinkage',
        () async {
      final id = await orchSale([(mealId, 3, _mealPrice)]);
      expect(await stockOf(rawId), closeTo(97, 1e-9));
      expect(await returnLines(id, {mealId: 3}, full: true, damaged: true),
          isTrue);
      expect(await stockOf(rawId), closeTo(97, 1e-9),
          reason: 'a spoiled prepared meal does not restock its materials');
      expect(await stockOf(mealId), closeTo(50, 1e-9));
      // Return entry reverses what the sale posted (materials 33.06) …
      expect(await net(['sales_return'], id, cogsAcc),
          closeTo(-3 * _rawCost, 0.001));
      // … and the loss lands on the shrinkage account, inventory is neutral.
      expect(await net(['sales_return_damaged'], id, shrinkAcc),
          closeTo(3 * _rawCost, 0.001));
      final invNet = await net(['sale', 'sales_invoice', 'sales_return',
        'sales_return_damaged'], id, invAcc);
      expect(invNet, closeTo(-3 * _rawCost, 0.001),
          reason: 'ledger inventory == shelf: only the 3 consumed units left');
      // The rows are closed so a void/second return cannot restore them.
      expect((await consumptionRows(id)).every((c) => c.reversedByReturnId != null),
          isTrue);
    });

    // BUGS-1: the same return sent by a client device (the host path).
    test('damaged on the host path: a meal and a normal line, one loss entry',
        () async {
      final id = await orchSale([
        (mealId, 3, _mealPrice),
        (normalId, 2, _normalPrice),
      ]);
      final total = 3 * _mealPrice + _normalPrice;
      final res = await api.postSalesReturn(Request(
          'POST', Uri.parse('http://localhost/api/sales/return'),
          body: jsonEncode({
            'globalId': 'rr-023h-ret',
            'invoiceNumber': 'RR-023H-RET',
            'originalInvoiceId': id,
            'isFullReturn': false,
            'isDamaged': true,
            'warehouseId': warehouseId,
            'userId': userId,
            'subtotal': total,
            'total': total,
            'paid': total,
            'paymentMethod': 'cash',
            'items': [retItem(mealId, 3), retItem(normalId, 1)],
          }),
          headers: {'content-type': 'application/json'},
          context: {ApiUserCtx.userIdKey: userId}));
      expect(res.statusCode, 200, reason: await res.readAsString());
      final retId = await invoiceIdByGid('rr-023h-ret');
      expect(await stockOf(rawId), closeTo(97, 1e-9));
      expect(await stockOf(mealId), closeTo(50, 1e-9));
      expect(await stockOf(normalId), closeTo(98, 1e-9));
      const loss = 3 * _rawCost + _normalCost;
      expect(await net(['sales_return'], retId, cogsAcc), closeTo(-loss, 0.001));
      expect(await net(['sales_return_damaged'], retId, shrinkAcc),
          closeTo(loss, 0.001));
      expect(
          await net(['sales_return', 'sales_return_damaged'], retId, invAcc),
          closeTo(0, 0.001));
      expect((await consumptionRows(id)).every((c) => c.reversedByReturnId != null),
          isTrue);
    });

    test('partial damaged return, then a normal return of the rest', () async {
      final id = await orchSale([(mealId, 3, _mealPrice)]);
      expect(await returnLines(id, {mealId: 1}, damaged: true), isTrue);
      expect(await stockOf(rawId), closeTo(97, 1e-9));
      expect(await net(['sales_return_damaged'], id, shrinkAcc),
          closeTo(_rawCost, 0.001));
      // Non-damaged returns keep the CURRENT behaviour: materials restored.
      expect(await returnLines(id, {mealId: 2}, full: true), isTrue);
      expect(await stockOf(rawId), closeTo(99, 1e-9));
      expect(await net(['sales_return_damaged'], id, shrinkAcc),
          closeTo(_rawCost, 0.001),
          reason: 'only the damaged unit is a loss');
    });

    test('damaged ordinary line is unchanged (loss = line cost)', () async {
      final id = await orchSale([(normalId, 2, _normalPrice)]);
      expect(await returnLines(id, {normalId: 2}, full: true, damaged: true),
          isTrue);
      expect(await net(['sales_return_damaged'], id, shrinkAcc),
          closeTo(2 * _normalCost, 0.001));
      expect(await stockOf(normalId), closeTo(98, 1e-9));
    });

    test('non-damaged meal return keeps restoring the materials (pending §12)',
        () async {
      final id = await orchSale([(mealId, 3, _mealPrice)]);
      expect(await returnLines(id, {mealId: 3}, full: true), isTrue);
      expect(await stockOf(rawId), closeTo(100, 1e-9));
      expect(await entryCount(['sales_return_damaged'], id), 0);
    });
  });

  // A cancelled damaged return never happened: nothing moves on the shelf, the
  // loss is taken back, and the meal can be returned again at its real cost.
  group('cancelling a damaged return of a meal', () {
    Future<void> cancel(int id) async => returns.cancelSalesReturn(
        invoice: (await db.getSalesInvoiceById(id))!,
        userId: userId,
        userName: 'RR');

    Future<void> expectUndone(int id, int returnRef) async {
      expect(await stockOf(rawId), closeTo(97, 1e-9));
      expect(await stockOf(mealId), closeTo(50, 1e-9));
      const refs = ['sales_return', 'sales_return_damaged', 'return_cancel'];
      for (final account in [shrinkAcc, invAcc, cogsAcc]) {
        expect(await net(refs, returnRef, account), closeTo(0, 0.001));
      }
      expect((await consumptionRows(id)).map((c) => c.reversedByReturnId),
          everyElement(isNull));
    }

    test('office return', () async {
      final id = await orchSale([(mealId, 3, _mealPrice)]);
      await returnLines(id, {mealId: 3}, full: true, damaged: true);
      await cancel(id);
      await expectUndone(id, id);

      await returnLines(id, {mealId: 3}, full: true);
      expect(await stockOf(rawId), closeTo(100, 1e-9));
      expect(await net(['sales_return', 'return_cancel'], id, cogsAcc),
          closeTo(-3 * _rawCost, 0.001));
    });

    test('host path', () async {
      final id = await orchSale([(mealId, 3, _mealPrice)]);
      const total = 3 * _mealPrice;
      final res = await api.postSalesReturn(Request(
          'POST', Uri.parse('http://localhost/api/sales/return'),
          body: jsonEncode({
            'globalId': 'rr-cancel-ret',
            'invoiceNumber': 'RR-CANCEL-RET',
            'originalInvoiceId': id,
            'isFullReturn': true,
            'isDamaged': true,
            'warehouseId': warehouseId,
            'userId': userId,
            'subtotal': total,
            'total': total,
            'paid': total,
            'paymentMethod': 'cash',
            'items': [retItem(mealId, 3)],
          }),
          headers: {'content-type': 'application/json'},
          context: {ApiUserCtx.userIdKey: userId}));
      expect(res.statusCode, 200, reason: await res.readAsString());
      await cancel(id);
      await expectUndone(id, await invoiceIdByGid('rr-cancel-ret'));
    });

    test('a sound return keeps its consumption rows closed, as before',
        () async {
      final id = await orchSale([(mealId, 3, _mealPrice)]);
      await returnLines(id, {mealId: 3}, full: true);
      await cancel(id);
      expect((await consumptionRows(id)).map((c) => c.reversedByReturnId),
          everyElement(id));
    });
  });
  // ═══════════════════ 024 — sales order conversion ══════════════════════
  group('DEFECT-024: sales order → invoice consumes recipe components', () {
    test('order with a meal and a normal item', () async {
      final so = await db.createSalesOrder(
        customerId: customerId,
        warehouseId: warehouseId,
        orderDate: DateTime.now(),
        userId: userId,
        items: [
          SalesOrderItemsCompanion.insert(
              orderId: 0,
              productId: mealId,
              quantity: 2,
              unitPrice: _mealPrice,
              total: 2 * _mealPrice),
          SalesOrderItemsCompanion.insert(
              orderId: 0,
              productId: normalId,
              quantity: 1,
              unitPrice: _normalPrice,
              total: _normalPrice),
        ],
      );
      await db.updateSalesOrderStatus(so, 'confirmed'); // P3-ج3: التحويل الكلي يشترط الاعتماد
      final invId = await db.convertSOToInvoice(so);

      expect(await stockOf(mealId), closeTo(50, 1e-9),
          reason: 'finished meal is never deducted itself');
      expect(await stockOf(rawId), closeTo(98, 1e-9),
          reason: 'components consumed');
      expect(await stockOf(normalId), closeTo(99, 1e-9));
      final rows = await consumptionRows(invId);
      expect(rows, hasLength(1));
      expect(rows.single.consumedQty, closeTo(2, 1e-9));

      const refs = ['sale', 'sales_invoice'];
      expect(await entryCount(refs, invId), 1, reason: 'one entry, after consumption');
      expect(await net(refs, invId, cogsAcc),
          closeTo(2 * _rawCost + _normalCost, 0.001));
      expect(await net(refs, invId, invAcc),
          closeTo(-(2 * _rawCost + _normalCost), 0.001));
      // Idempotent: converting again returns the same invoice, no second draw.
      expect(await db.convertSOToInvoice(so), invId);
      expect(await stockOf(rawId), closeTo(98, 1e-9));
    });
  });

  // ═══════════════════ 025 — client mode ═════════════════════════════════
  group('DEFECT-025: client mode does not deduct locally what the server consumes',
      () {
    test('non-POS invoice with a recipe meal leaves the local finished stock',
        () async {
      SyncInterceptor.instance = _ClientInterceptor();
      final collector = ExchangeLegCollector();
      final id = await ClientWriteInterceptor.runWithExchangeCollector(
        collector,
        () => orch.createSalesInvoice(
          customerId: null,
          warehouseId: warehouseId,
          userId: userId,
          subtotal: 2 * _mealPrice,
          discount: 0,
          tax: 0,
          total: 2 * _mealPrice,
          paid: 2 * _mealPrice,
          paymentMethod: 'cash',
          items: [
            CartItemEntity(
              productId: mealId,
              productName: 'meal',
              productCode: 'c',
              quantity: 2,
              unitPrice: _mealPrice,
              taxRate: 0,
            ),
          ],
        ),
      );
      expect(await stockOf(mealId), closeTo(50, 1e-9),
          reason: 'the server never deducts the finished unit of a recipe');
      expect(await stockOf(rawId), closeTo(100, 1e-9),
          reason: 'materials are the SERVER\'s to consume (pull refreshes)');
      expect(
          await entryCount(['sale', 'sales_invoice'], id), 0,
          reason: 'the server posts the one authoritative entry');
    });

    test('client mode keeps deducting ordinary items exactly as before',
        () async {
      SyncInterceptor.instance = _ClientInterceptor();
      final collector = ExchangeLegCollector();
      await ClientWriteInterceptor.runWithExchangeCollector(
        collector,
        () => orch.createSalesInvoice(
          customerId: null,
          warehouseId: warehouseId,
          userId: userId,
          subtotal: _normalPrice,
          discount: 0,
          tax: 0,
          total: _normalPrice,
          paid: _normalPrice,
          paymentMethod: 'cash',
          items: [
            CartItemEntity(
              productId: normalId,
              productName: 'n',
              productCode: 'c',
              quantity: 1,
              unitPrice: _normalPrice,
              taxRate: 0,
            ),
          ],
        ),
      );
      expect(await stockOf(normalId), closeTo(99, 1e-9));
    });
  });
}
