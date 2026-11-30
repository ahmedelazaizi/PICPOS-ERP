// P-1 بند ٦: `customer_refund` لا يملكها مدير النظام ضمناً (قرار الإدارة refund).
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/permissions/role_grant_matrix_v201.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/customer_refund_service.dart';

import '../scenarios/scenario_world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ScenarioWorld w;
  late AppDatabase db;
  late int adminRole;
  late int admin;
  late int customer;

  setUp(() async {
    w = await ScenarioWorld.create();
    db = w.db;
    // دور مدير النظام المبذور (إن لم يوجد يُنشأ).
    final seeded = await (db.select(db.roles)
          ..where((r) => r.name.equals('مدير النظام'))
          ..orderBy([(r) => OrderingTerm.asc(r.id)])
          ..limit(1))
        .getSingleOrNull();
    adminRole = seeded?.id ??
        await db.into(db.roles).insert(RolesCompanion.insert(
            name: 'مدير النظام', isSystemRole: const Value(true)));
    admin = await db.createUser(
        username: 'sys_admin_p1',
        password: 'admin-pw-1',
        displayName: 'مدير',
        roleId: adminRole);
    customer = await w.addCustomer('عميل');
    await db.adjustPartyBalance(customer, -1000);
  });
  tearDown(() async => w.dispose());

  Future<int> refund() => db.createPaymentVoucher(
        amount: 100,
        category: kCustomerRefundCategory,
        partyId: customer,
        safeId: w.cashSafeId,
        userId: admin,
        reason: 'استرداد عربون',
      );

  test('customer_refund حرجة وليست في منح مدير النظام الافتراضي', () {
    expect(PermissionCodes.criticalFinancialOps,
        contains(PermissionCodes.customerRefund));
    expect(kV201GrantsAdmin, isNot(contains('customer_refund')));
    expect(kV201SeededCodes, contains('customer_refund'));
  });

  test('مدير النظام بلا منح صريح ⇒ سند الاسترداد مرفوض ولا كتابة', () async {
    expect(await db.userHasPermission(admin, PermissionCodes.customerRefund),
        isFalse);
    await expectLater(refund(), throwsA(isA<PermissionDeniedException>()));
    expect((await db.getPartyById(customer))!.balance, -1000);
  });

  test('بمنح صريح ⇒ يمر', () async {
    final perm = await (db.select(db.permissions)
          ..where((p) => p.code.equals(PermissionCodes.customerRefund)))
        .getSingle();
    await db.addPermissionToRole(adminRole, perm.id);
    await refund();
    expect((await db.getPartyById(customer))!.balance, closeTo(-900, 0.0005));
  });

  test('الترقية: تُسحب من مدير النظام مرة واحدة ثم تبقى أي منحة صريحة لاحقة',
      () async {
    final perm = await (db.select(db.permissions)
          ..where((p) => p.code.equals(PermissionCodes.customerRefund)))
        .getSingle();
    await db.addPermissionToRole(adminRole, perm.id); // ورثها قبل الترقية
    await db.setSetting('p1_customer_refund_admin_revoked', '');
    await db.customStatement(
        "DELETE FROM settings WHERE key = 'p1_customer_refund_admin_revoked'");
    await db.syncAllPermissions();
    expect(await db.userHasPermission(admin, PermissionCodes.customerRefund),
        isFalse,
        reason: 'سُحبت بالترقية');
    expect(await db.getSettingValue('p1_customer_refund_admin_revoked'),
        contains('revoked=1'));
    await db.addPermissionToRole(adminRole, perm.id); // منحة صريحة بعد الختم
    await db.syncAllPermissions();
    expect(await db.userHasPermission(admin, PermissionCodes.customerRefund),
        isTrue,
        reason: 'لا تُسحب ثانيةً');
  });
}
