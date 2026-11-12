import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:picpos_erp/data/providers/providers.dart'
    show databaseProvider, purchasesRepositoryProvider;
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/services/purchase_cost_policy.dart';

import '../helpers/wh_api_harness.dart';

void main() {
  late WhHarness h;
  late int product, supplier;
  setUp(() async {
    h = await WhHarness.create();
    product = await h.product('COST', cost: 10);
    supplier = await h.db
        .into(h.db.parties)
        .insert(
          PartiesCompanion.insert(
            name: 'Supplier',
            isSupplier: const Value(true),
          ),
        );
    final user = await h.db.getUserById(h.clerk);
    final permissions = await h.db.getAllPermissions();
    await h.db.setRolePermissions(
      user!.user.roleId!,
      permissions
          .where(
            (p) => {
              'warehouse_mobile_access',
              'purchases_create',
              'inventory_view',
            }.contains(p.code),
          )
          .map((p) => p.id)
          .toList(),
    );
  });
  tearDown(() => h.dispose());

  Future<WhReply> create(int actor, String gid, String? cost) => h.call(
    'POST',
    '/api/m1/wh/purchase-invoices',
    user: actor,
    body: {
      'globalId': gid,
      'supplierId': supplier,
      'warehouseId': h.a1,
      'lines': [
        {
          'productId': product,
          'quantity': '2',
          if (cost != null) 'unitCost': cost,
        },
      ],
    },
  );

  test(
    'unchanged and omitted costs work without edit permission; changed cost is rejected',
    () async {
      final unchanged = await create(h.clerk, 'cost-same-0001', '10');
      expect(unchanged.status, 200, reason: unchanged.text);
      final rejected = await create(h.clerk, 'cost-edit-0001', '15');
      expect(rejected.status, 422, reason: rejected.text);
      expect(rejected.error, 'cost_edit_forbidden');
      expect(await h.stock(product, h.a1), 2);
      final prefilled = await create(h.clerk, 'cost-auto-0001', null);
      expect(prefilled.status, 200, reason: prefilled.text);
      expect(await h.stock(product, h.a1), 4);
    },
  );

  test(
    'default grant mechanism installs the permission for financial roles',
    () async {
      for (final name in ['مدير مالي', 'محاسب']) {
        final role = (await h.db.select(h.db.roles).get()).firstWhere(
          (r) => r.name == name,
        );
        final actor = await h.db
            .into(h.db.users)
            .insert(
              UsersCompanion.insert(
                username: 'cost-role-${role.id}',
                passwordHash: 'unused',
                displayName: name,
                roleId: Value(role.id),
              ),
            );
        expect(
          await h.db.userHasPermission(actor, 'purchases_cost_edit'),
          isTrue,
          reason: name,
        );
      }
    },
  );

  test(
    'authorized user can change cost and session advertises the permission',
    () async {
      final response = await create(h.admin, 'cost-admin-001', '15');
      expect(response.status, 200, reason: response.text);
      final session = await h.call('GET', '/api/m1/wh/session', user: h.admin);
      expect(session.json['permissions'], contains('purchases_cost_edit'));
      final clerk = await h.call('GET', '/api/m1/wh/session', user: h.clerk);
      expect(clerk.json['permissions'], isNot(contains('purchases_cost_edit')));
    },
  );

  test(
    'desktop repository rejects a changed cost before persisting an invoice',
    () async {
      final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(h.db)],
      );
      addTearDown(container.dispose);
      final repo = container.read(purchasesRepositoryProvider);
      await expectLater(
        repo.createInvoice(
          CreatePurchaseInvoiceParams(
            supplierId: supplier,
            warehouseId: h.a1,
            paid: 0,
            userId: h.clerk,
            items: [
              PurchaseItemParams(
                productId: product,
                quantity: 1,
                unitCost: 99,
                salePrice: 20,
                taxRate: 0,
                taxAmount: 0,
              ),
            ],
          ),
        ),
        throwsA(isA<PurchaseCostEditForbidden>()),
      );
      expect(await h.db.select(h.db.purchaseInvoices).get(), isEmpty);
      expect(await h.stock(product, h.a1), 0);
    },
  );

  test('no known cost: any cost allowed; no actor bypasses; rounding tolerated', () async {
    final fresh = await h.product('FRESH', cost: 0);
    final policy = PurchaseCostPolicy(h.db);
    // (1) first purchase of an item with no reference cost
    await policy.enforce(h.clerk, [(productId: fresh, unitCost: 77)]);
    // (2) internal path without an acting user
    await policy.enforce(null, [(productId: product, unitCost: 999)]);
    // (3) the reference cost unchanged (within tolerance)
    await policy.enforce(h.clerk, [(productId: product, unitCost: 10.0000001)]);
    // a known cost still cannot be changed
    await expectLater(
      policy.enforce(h.clerk, [(productId: product, unitCost: 11)]),
      throwsA(isA<PurchaseCostEditForbidden>()),
    );
  });

  test('purchase-order price is authoritative instead of last cost', () async {
    final po = await h.purchaseOrder(h.a1, {product: 2});
    await PurchaseCostPolicy(
      h.db,
    ).enforce(h.clerk, [(productId: product, unitCost: 40)], sourceOrderId: po);
    await expectLater(
      PurchaseCostPolicy(h.db).enforce(h.clerk, [
        (productId: product, unitCost: 10),
      ], sourceOrderId: po),
      throwsA(isA<PurchaseCostEditForbidden>()),
    );
  });
}
