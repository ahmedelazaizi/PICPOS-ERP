@Tags(['pg'])
library;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import '_support/pg_fixture.dart';
import '../helpers/shift_drawer_fixture.dart';

void main() {
  late PgTestFixture fixture;
  late AppDatabase db;
  late int userId;
  late int warehouseId;
  late int safeId;
  late int productId;

  setUp(() async {
    fixture = await bootPgTestSchema();
    db = fixture.db;
    await db.syncDefaultAccounts();
    final role = await db
        .into(db.roles)
        .insert(
          RolesCompanion.insert(
            name: 'phase1-pg',
            isSystemRole: const Value(false),
          ),
        );
    userId = await db.createUser(
      username: 'phase1-pg',
      password: 'pg-test-only',
      displayName: 'PG test',
      roleId: role,
    );
    warehouseId = (await db.getDefaultWarehouse())!.id;
    safeId = (await db.getDefaultSafeByType('cash'))!.id;
    await giveTill(db, userId);
    await db.openShift(userId, 0);
    productId = await db.insertProduct(
      ProductsCompanion.insert(
        code: 'PHASE1-PG',
        name: 'Phase 1 PG',
        salePrice: const Value(10),
        costPrice: const Value(4),
        trackInventory: const Value(true),
      ),
    );
  });

  tearDown(() async => fixture.tearDown());

  test(
    'AUD-F03 quick cash return credits the same linked safe account on PostgreSQL',
    () async {
      // The no-invoice return cap (_enforceNoInvoiceReturnCap) requires the
      // item to have been sold first, so sell one unit for cash, then return it.
      SalesInvoiceItemsCompanion line() => SalesInvoiceItemsCompanion.insert(
        invoiceId: 0,
        productId: productId,
        quantity: 1,
        unitPrice: 10,
        total: 10,
        costPrice: const Value(4),
      );
      Future<double> linkedAccountBalance(int accountId) async {
        final row = await db
            .customSelect(
              'select balance from accounts where id = ?',
              variables: [Variable<int>(accountId)],
            )
            .getSingle();
        return (row.data['balance'] as num).toDouble();
      }

      await db.createSalesInvoice(
        customerId: null,
        warehouseId: warehouseId,
        userId: userId,
        subtotal: 10,
        discount: 0,
        tax: 0,
        total: 10,
        paid: 10,
        paymentMethod: 'cash',
        cashSafeId: safeId,
        allowNegativeStock: true,
        items: [line()],
      );
      final safeBefore = (await db.getSafeById(safeId))!;
      final linkedBefore = await linkedAccountBalance(
        safeBefore.linkedAccountId!,
      );

      await db.createSalesInvoice(
        customerId: null,
        warehouseId: warehouseId,
        userId: userId,
        subtotal: 10,
        discount: 0,
        tax: 0,
        total: 10,
        paid: 10,
        paymentMethod: 'cash',
        saleType: 'return',
        cashSafeId: safeId,
        items: [line()],
      );
      final safe = (await db.getSafeById(safeId))!;
      final account = await db.getAccountById(safe.linkedAccountId!);
      final linkedAfter = await linkedAccountBalance(safe.linkedAccountId!);
      final genericCash = await db.getAccountByCode('1111');
      // The return takes 10 out of the same linked account / safe that the
      // sale paid into (the original -10 effect, as a delta over the sale).
      expect(linkedAfter - linkedBefore, closeTo(-10, 0.005));
      expect(account!.code, '111-00001');
      expect((genericCash!.balance), closeTo(0, 0.005));
      expect(safe.balance - safeBefore.balance, closeTo(-10, 0.005));
    },
  );
}
