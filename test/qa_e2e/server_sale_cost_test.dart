// DEFECT-063: thin clients must never decide inventory valuation.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:picpos_erp/services/stock_shortage_policy_service.dart';
import 'package:shelf/shelf.dart';

import '../helpers/grant_sales_flow_permissions.dart';
import '../helpers/shift_drawer_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late ApiSalesHandler api;
  late int userId,
      warehouseId,
      customerId,
      stockId,
      serviceId,
      cogsId,
      inventoryId;
  var sequence = 0;

  setUp(() async {
    sequence = 0;
    StockShortagePolicyService.resetCacheForTest();
    db = AppDatabase.forTesting();
    await db.setSetting('pos_default_tax_rate', '0'); // S-TAX: zero-tax fixture (not a tax test)
    AuditLog.configure(ActivityLogger(db));
    await db.syncDefaultAccounts();
    api = ApiSalesHandler(db, {});
    final roleId = await db
        .into(db.roles)
        .insert(
          RolesCompanion.insert(
            name: 'cost-qa',
            isSystemRole: const Value(false),
          ),
        );
    await grantSalesFlowPermissions(db, roleId);
    for (final code in [
      PermissionCodes.salesCreate,
      PermissionCodes.salesReturnCreate,
    ]) {
      final permission = await (db.select(
        db.permissions,
      )..where((p) => p.code.equals(code))).getSingle();
      await db.addPermissionToRole(roleId, permission.id);
    }
    userId = await db.createUser(
      username: 'cost-qa',
      password: 'pw123456',
      displayName: 'QA',
      roleId: roleId,
    );
    warehouseId = (await db.getDefaultWarehouse())!.id;
    customerId = await db
        .into(db.parties)
        .insert(
          PartiesCompanion.insert(
            name: 'Cost customer',
            isCustomer: const Value(true),
          ),
        );
    await giveTill(db, userId);
    await db.openShift(userId, 0);
    stockId = await db.insertProduct(
      ProductsCompanion.insert(
        code: 'C063',
        name: 'Stock',
        salePrice: const Value(20),
        costPrice: const Value(6),
        trackInventory: const Value(true),
      ),
    );
    // The host takes a unit factor from its own units only.
    for (final factor in [2.0, 3.0]) {
      await db.into(db.productUnits).insert(ProductUnitsCompanion.insert(
          productId: stockId,
          unitName: 'pack of $factor',
          quantityInBase: Value(factor),
          salePrice: Value(20 * factor)));
    }
    serviceId = await db.insertProduct(
      ProductsCompanion.insert(
        code: 'S063',
        name: 'Service',
        salePrice: const Value(20),
        costPrice: const Value(90),
        trackInventory: const Value(false),
      ),
    );
    await db.adjustStock(
      productId: stockId,
      warehouseId: warehouseId,
      quantity: 100,
      type: 'in',
      unitCost: 6,
    );
    cogsId = (await db.getLeafAccountByPurpose('cogs'))!.id;
    inventoryId = (await db.getLeafAccountByPurpose('inventory'))!.id;
  });

  tearDown(() async {
    StockShortagePolicyService.resetCacheForTest();
    await db.close();
  });

  Map<String, dynamic> line(
    int productId, {
    double quantity = 2,
    double factor = 1,
    double? cost,
  }) => {
    'productId': productId,
    'quantity': quantity,
    'quantityInBase': factor,
    'unitPrice': 20.0 * factor,
    'total': quantity * 20 * factor,
    if (cost != null) 'costPrice': cost,
  };

  Map<String, dynamic> invoice(
    List<Map<String, dynamic>> lines, {
    String method = 'cash',
  }) {
    final total = lines.fold<double>(
      0,
      (sum, row) => sum + (row['total'] as num).toDouble(),
    );
    final n = ++sequence;
    return {
      'invoiceNumber': 'C063-$n',
      'globalId': 'cost-063-$n',
      'warehouseId': warehouseId,
      'userId': userId,
      'customerId': customerId,
      'subtotal': total,
      'tax': 0,
      'discount': 0,
      'total': total,
      'paid': method == 'credit' ? 0 : total,
      'paymentMethod': method,
      'items': lines,
    };
  }

  Request request(String path, Map<String, dynamic> payload) => Request(
    'POST',
    Uri.parse('http://localhost$path'),
    body: jsonEncode(payload),
    headers: {'content-type': 'application/json'},
    context: {ApiUserCtx.userIdKey: userId},
  );

  Future<int> accepted(Response response) async {
    final body = await response.readAsString();
    expect(response.statusCode, 200, reason: body);
    return (jsonDecode(body) as Map<String, dynamic>)['serverId'] as int;
  }

  Future<void> expectJournal(
    int invoiceId,
    double cost, {
    String type = 'sale',
  }) async {
    final entries =
        await (db.select(db.journalEntries)..where(
              (e) =>
                  e.referenceId.equals(invoiceId) &
                  e.referenceType.equals(type),
            ))
            .get();
    expect(entries, hasLength(1));
    final legs = await (db.select(
      db.journalEntryLines,
    )..where((l) => l.entryId.equals(entries.single.id))).get();
    double net(int accountId) => legs
        .where((l) => l.accountId == accountId)
        .fold(0.0, (sum, l) => sum + l.debit - l.credit);
    expect(net(cogsId), closeTo(cost, 0.001));
    expect(net(inventoryId), closeTo(-cost, 0.001));
    expect(
      legs.fold<double>(0, (sum, l) => sum + l.debit - l.credit),
      closeTo(0, 0.001),
    );
  }

  for (final method in ['cash', 'credit']) {
    for (final supplied in <double?>[null, 0, 999999, -50]) {
      test(
        'DEFECT-063 $method ignores client cost $supplied on every line',
        () async {
          final id = await accepted(
            await api.postSale(
              request(
                '/api/sales',
                invoice([
                  line(stockId, cost: supplied),
                  line(stockId, quantity: 1, factor: 3, cost: supplied),
                  line(serviceId, quantity: 1, cost: supplied),
                ], method: method),
              ),
            ),
          );
          final saved = await db.getSalesInvoiceItems(id);
          expect(saved, hasLength(3));
          expect(
            saved.where((l) => l.productId == stockId).map((l) => l.costPrice),
            everyElement(6),
          );
          expect(
            saved.singleWhere((l) => l.productId == serviceId).costPrice,
            0,
          );
          expect((await db.getProductById(stockId))!.currentStock, 95);
          await expectJournal(id, 30);
        },
      );
    }
  }

  test('DEFECT-063 each product uses its own global cost, not warehouse average', () async {
    final otherId = await db.insertProduct(ProductsCompanion.insert(
      code: 'OTHER063', name: 'Other stock', salePrice: const Value(20),
      costPrice: const Value(4), trackInventory: const Value(true),
    ));
    await db.adjustStock(productId: otherId, warehouseId: warehouseId,
        quantity: 50, type: 'in', unitCost: 4);
    await (db.update(db.inventoryBalances)..where((b) => b.productId.equals(stockId)))
        .write(const InventoryBalancesCompanion(averageCost: Value(17)));
    final id = await accepted(await api.postSale(request('/api/sales', invoice([
      line(stockId), line(otherId, quantity: 3),
    ]))));
    final saved = await db.getSalesInvoiceItems(id);
    expect(saved.singleWhere((l) => l.productId == stockId).costPrice, 6);
    expect(saved.singleWhere((l) => l.productId == otherId).costPrice, 4);
    await expectJournal(id, 24);
  });

  test(
    'DEFECT-063 linked return uses frozen cost and never changes average',
    () async {
      final originalId = await accepted(
        await api.postSale(request('/api/sales', invoice([line(stockId)]))),
      );
      await (db.update(db.products)..where((p) => p.id.equals(stockId))).write(
        const ProductsCompanion(costPrice: Value(11)),
      );
      final payload = invoice([line(stockId, quantity: 1, cost: 999)]);
      payload['originalInvoiceId'] = originalId;
      final returnId = await accepted(
        await api.postSalesReturn(request('/api/sales/return', payload)),
      );
      expect((await db.getSalesInvoiceItems(returnId)).single.costPrice, 6);
      expect((await db.getProductById(stockId))!.costPrice, 11);
      expect((await db.getProductById(stockId))!.currentStock, 99);
      await expectJournal(returnId, -6, type: 'sales_return');
    },
  );

  test(
    'DEFECT-063 original global identity wins over a stale numeric id',
    () async {
      final original = invoice([line(stockId)]);
      await accepted(await api.postSale(request('/api/sales', original)));
      await (db.update(db.products)..where((p) => p.id.equals(stockId))).write(
        const ProductsCompanion(costPrice: Value(11)),
      );
      final payload = invoice([line(stockId, quantity: 1)]);
      payload['originalInvoiceId'] = 999999;
      payload['originalInvoiceGlobalId'] = original['globalId'];
      final returnId = await accepted(
        await api.postSalesReturn(request('/api/sales/return', payload)),
      );
      expect((await db.getSalesInvoiceItems(returnId)).single.costPrice, 6);
      await expectJournal(returnId, -6, type: 'sales_return');
    },
  );

  test(
    'DEFECT-063 an original zero-cost snapshot stays zero on return',
    () async {
      // The facility default is now `block` (owner decision 2026-11-20); this
      // case needs a zero-cost original sale, so the policy is set explicitly.
      await db.setSetting('zero_cost_policy', 'warn');
      await (db.update(db.products)..where((p) => p.id.equals(stockId))).write(
        const ProductsCompanion(costPrice: Value(0)),
      );
      final originalId = await accepted(
        await api.postSale(request('/api/sales', invoice([line(stockId)]))),
      );
      expect((await db.getSalesInvoiceItems(originalId)).single.costPrice, 0);
      await (db.update(db.products)..where((p) => p.id.equals(stockId))).write(
        const ProductsCompanion(costPrice: Value(11)),
      );
      final payload = invoice([line(stockId, quantity: 1, cost: 11)]);
      payload['originalInvoiceId'] = originalId;
      final returnId = await accepted(
        await api.postSalesReturn(request('/api/sales/return', payload)),
      );
      expect((await db.getSalesInvoiceItems(returnId)).single.costPrice, 0);
      expect((await db.getProductById(stockId))!.costPrice, 11);
      await expectJournal(returnId, 0, type: 'sales_return');
    },
  );

  test(
    'DEFECT-063 legacy sale endpoint return reads its frozen note link',
    () async {
      final originalId = await accepted(
        await api.postSale(request('/api/sales', invoice([line(stockId)]))),
      );
      await (db.update(db.products)..where((p) => p.id.equals(stockId))).write(
        const ProductsCompanion(costPrice: Value(11)),
      );
      final payload = invoice([line(stockId, quantity: 1, cost: 999)]);
      payload['saleType'] = 'return';
      payload['notes'] = 'Return for invoice #$originalId';
      final returnId = await accepted(
        await api.postSale(request('/api/sales', payload)),
      );
      expect((await db.getSalesInvoiceItems(returnId)).single.costPrice, 6);
      expect((await db.getProductById(stockId))!.costPrice, 11);
      await expectJournal(returnId, -6, type: 'sales_return');
    },
  );

  test('DEFECT-063 no-invoice return uses current server cost', () async {
    final payload = invoice([line(stockId, quantity: 1, cost: -20)]);
    payload['originalInvoiceId'] = 0;
    final returnId = await accepted(
      await api.postSalesReturn(request('/api/sales/return', payload)),
    );
    expect((await db.getSalesInvoiceItems(returnId)).single.costPrice, 6);
    expect((await db.getProductById(stockId))!.costPrice, 6);
    await expectJournal(returnId, -6, type: 'sales_return');
  });

  test(
    'DEFECT-063 exchange freezes returned cost but refreshes replacement cost',
    () async {
      final originalId = await accepted(
        await api.postSale(request('/api/sales', invoice([line(stockId)]))),
      );
      await (db.update(db.products)..where((p) => p.id.equals(stockId))).write(
        const ProductsCompanion(costPrice: Value(9)),
      );
      final returned = invoice([line(stockId, quantity: 1, cost: 0)]);
      final replacement = invoice([
        line(stockId, quantity: 1, factor: 2, cost: -999),
      ]);
      final saleId = await accepted(
        await api.postSalesExchange(
          request('/api/sales/exchange', {
            'exchangeKey': 'cost-exchange',
            'originalInvoiceId': originalId,
            'returnLegs': [returned],
            'sale': replacement,
          }),
        ),
      );
      final returnInvoice =
          await (db.select(db.salesInvoices)..where(
                (s) => s.globalId.equals(returned['globalId'] as String),
              ))
              .getSingle();
      expect(
        (await db.getSalesInvoiceItems(returnInvoice.id)).single.costPrice,
        6,
      );
      expect((await db.getSalesInvoiceItems(saleId)).single.costPrice, 9);
      expect((await db.getProductById(stockId))!.costPrice, 9);
      await expectJournal(returnInvoice.id, -6, type: 'sales_return');
      await expectJournal(saleId, 18);
    },
  );
}
