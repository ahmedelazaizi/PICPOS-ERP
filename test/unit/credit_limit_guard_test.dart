// الحدّ الائتماني الموحَّد (عملاء + موردون): كلُّ مسارات الإصدار والتعديل.
// الدلالات: الحدّ 0 = بلا حدّ · التعرّض = الرصيد + الجزء الآجل · override بصلاحية.
import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/credit_limit_guard.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.setSetting('invoice_edit_policy', 'open'); // P3-أ: الاختبار يغطي منطق الـDAO لا سياسة القفل
    await db.into(db.warehouses).insert(
        WarehousesCompanion.insert(name: 'WH', isDefault: const Value(true)));
  });
  tearDown(() async => db.close());

  Future<int> party({
    required double balance,
    required double limit,
    bool supplier = false,
  }) =>
      db.into(db.parties).insert(PartiesCompanion.insert(
            name: supplier ? 'مورد' : 'عميل',
            isCustomer: Value(!supplier),
            isSupplier: Value(supplier),
            balance: Value(balance),
            creditLimit: Value(limit),
          ));

  Future<int> sale(int customerId, double total, double paid) =>
      db.createSalesInvoice(
        customerId: customerId,
        warehouseId: 1,
        userId: 1,
        subtotal: total,
        discount: 0,
        tax: 0,
        total: total,
        paid: paid,
        paymentMethod: 'cash',
        items: const [],
      );

  Future<void> grantOverride() async {
    final perm = await (db.select(db.permissions)
          ..where((p) => p.code.equals(PermissionCodes.overrideCreditLimit)))
        .getSingle();
    await db.addPermissionToRole(1, perm.id);
  }

  Future<List<ActivityLog>> logs(String action) => (db.select(db.activityLogs)
        ..where((a) => a.action.equals(action)))
      .get();

  group('customers — sales invoice', () {
    test('blocked beyond limit with a message showing limit/balance/new/exceed',
        () async {
      final c = await party(balance: 800, limit: 1000);
      await expectLater(
        sale(c, 500, 0),
        throwsA(predicate((e) {
          final s = e.toString();
          return s.contains('الحد الائتماني') &&
              s.contains('1000.00') &&
              s.contains('800.00') &&
              s.contains('500.00') &&
              s.contains('300.00');
        })),
      );
    });

    test('allowed within limit (equal to limit is allowed)', () async {
      final c = await party(balance: 500, limit: 1000);
      expect(await sale(c, 500, 0), greaterThan(0));
    });

    test('limit 0 means unlimited', () async {
      final c = await party(balance: 999999, limit: 0);
      expect(await sale(c, 50000, 0), greaterThan(0));
    });

    test('partial payment reduces the exposure', () async {
      final c = await party(balance: 800, limit: 1000);
      await expectLater(sale(c, 500, 250), throwsA(isA<Exception>()));
      expect(await sale(c, 500, 300), greaterThan(0)); // credit part 200
    });

    test('fully paid invoice never triggers the check', () async {
      final c = await party(balance: 5000, limit: 1000);
      expect(await sale(c, 300, 300), greaterThan(0));
    });

    test('override permission passes AND leaves an audit entry', () async {
      final c = await party(balance: 800, limit: 1000);
      await grantOverride();
      expect(await sale(c, 500, 0), greaterThan(0));
      final l = await logs('credit_limit_override');
      expect(l, hasLength(1));
      expect(l.single.entityId, c);
    });

    test('policy warn allows and logs a warning; off allows silently',
        () async {
      final c = await party(balance: 800, limit: 1000);
      await db.setSetting('credit_limit_policy', 'warn');
      expect(await sale(c, 500, 0), greaterThan(0));
      expect(await logs('credit_limit_warning'), hasLength(1));
      await db.setSetting('credit_limit_policy', 'off');
      expect(await sale(c, 500, 0), greaterThan(0));
      expect(await logs('credit_limit_warning'), hasLength(1));
    });

    test('EDIT that raises the debt is checked (was an unguarded bypass)',
        () async {
      final c = await party(balance: 0, limit: 500);
      final id = await sale(c, 100, 100);
      // الفاتورة المرحَّلة مقفلة: يلزم صلاحية تعديل المقفلة لبلوغ فحص الحدّ.
      final lockPerm = await (db.select(db.permissions)
            ..where((p) => p.code.equals(PermissionCodes.modifyLockedInvoice)))
          .getSingle();
      await db.addPermissionToRole(1, lockPerm.id);
      await expectLater(
        db.updateSalesInvoice(
          invoiceId: id,
          subtotal: 800,
          discount: 0,
          tax: 0,
          total: 800,
          paid: 100,
          paymentMethod: 'cash',
          items: [],
          userId: 1,
        ),
        throwsA(isA<CreditLimitExceededException>()),
      );
      // within the limit → fine
      await db.updateSalesInvoice(
        invoiceId: id,
        subtotal: 400,
        discount: 0,
        tax: 0,
        total: 400,
        paid: 100,
        paymentMethod: 'cash',
        items: [],
        userId: 1,
      );
      expect((await db.getPartyById(c))!.balance, 300);
    });
  });

  group('suppliers — purchase invoice', () {
    Future<(int, int)> setup(double balance, double limit) async {
      final s = await party(balance: balance, limit: limit, supplier: true);
      final p = await db.into(db.products).insert(ProductsCompanion.insert(
            code: 'P1',
            name: 'P1',
            trackInventory: const Value(true),
          ));
      return (s, p);
    }

    Future<int> buy(int s, int p, double total, double paid) =>
        db.createPurchaseInvoice(
          supplierId: s,
          warehouseId: 1,
          userId: 1,
          items: [
            PurchaseInvoiceItemsCompanion.insert(
              invoiceId: 0,
              productId: p,
              quantity: 1,
              unitCost: total,
              total: total,
              taxRate: const Value(0),
            ),
          ],
          paid: paid,
          paymentMethod: 'cash',
        );

    test('blocked beyond the supplier limit', () async {
      final (s, p) = await setup(800, 1000);
      await expectLater(
        buy(s, p, 500, 0),
        throwsA(predicate((e) =>
            e.toString().contains('المورد') &&
            e.toString().contains('الحد الائتماني') &&
            e.toString().contains('300.00'))),
      );
    });

    test('allowed within the limit / unlimited at 0 / paid part reduces', () async {
      final (s, p) = await setup(500, 1000);
      expect(await buy(s, p, 500, 0), greaterThan(0));
      final (s0, p0) = await setup(99999, 0);
      expect(await buy(s0, p0, 5000, 0), greaterThan(0));
    });

    test('override permission passes with an audit entry', () async {
      final (s, p) = await setup(800, 1000);
      await grantOverride();
      expect(await buy(s, p, 500, 0), greaterThan(0));
      expect(await logs('credit_limit_override'), hasLength(1));
    });

    test('supplier policy is independent (own setting key)', () async {
      final (s, p) = await setup(800, 1000);
      await db.setSetting('credit_limit_policy', 'off'); // customers only
      await expectLater(buy(s, p, 500, 0), throwsA(isA<Exception>()));
      await db.setSetting('supplier_credit_limit_policy', 'off');
      expect(await buy(s, p, 500, 0), greaterThan(0));
    });

    test('EDIT that raises the payable is checked', () async {
      final (s, p) = await setup(0, 600);
      final id = await buy(s, p, 100, 100);
      await expectLater(
        db.updatePurchaseInvoice(
          invoiceId: id,
          supplierId: s,
          warehouseId: 1,
          items: [
            PurchaseInvoiceItemsCompanion.insert(
              invoiceId: 0,
              productId: p,
              quantity: 1,
              unitCost: 900,
              total: 900,
              taxRate: const Value(0),
            ),
          ],
          paid: 100,
          paymentMethod: 'cash',
          userId: 1,
        ),
        throwsA(isA<CreditLimitExceededException>()),
      );
    });
  });

  test('policy parser defaults to block', () {
    expect(parseCreditLimitPolicy(null), CreditLimitPolicy.block);
    expect(parseCreditLimitPolicy('garbage'), CreditLimitPolicy.block);
    expect(parseCreditLimitPolicy('WARN'), CreditLimitPolicy.warn);
    expect(parseCreditLimitPolicy('off'), CreditLimitPolicy.off);
  });
}
