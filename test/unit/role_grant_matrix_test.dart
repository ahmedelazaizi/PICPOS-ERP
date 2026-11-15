import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/role_grant_matrix.dart';

void main() {
  test('purchase cost editing defaults only to admin and accounting roles', () {
    final granted = RoleGrantMatrix.defaultGrants.entries
        .where((role) => role.value.contains('purchases_cost_edit'))
        .map((role) => role.key)
        .toSet();
    expect(granted, {'مدير النظام', 'مدير مالي', 'محاسب'});
  });
  test('credit sales default only to branch manager among cashier roles', () {
    expect(
      RoleGrantMatrix.defaultGrants['مدير فرع'],
      contains('pos_payment_credit'),
    );
    expect(
      RoleGrantMatrix.defaultGrants['كاشير'],
      isNot(contains('pos_payment_credit')),
    );
    expect(
      RoleGrantMatrix.defaultGrants['كاشير متقدم'],
      isNot(contains('pos_payment_credit')),
    );
  });

  test('DEFECT-055: return-capable supervisory roles hold sales_return_create',
      () {
    // الخادم يشترط الكود في POST /api/sales/return؛ بدونه 403.
    for (final role in ['كاشير متقدم', 'مدير فرع']) {
      expect(
        RoleGrantMatrix.defaultGrants[role],
        contains('sales_return_create'),
        reason: '$role يملك pos_return فيلزمه كود الخادم',
      );
    }
    // الكاشير الأساسي بموافقة مسؤول (قرار تصميمي).
    expect(
      RoleGrantMatrix.defaultGrants['كاشير'],
      isNot(contains('sales_return_create')),
    );
  });

  test('branch manager alone among POS roles manages others holds', () {
    expect(
      RoleGrantMatrix.defaultGrants['مدير فرع'],
      contains('pos_manage_held_orders'),
    );
    expect(
      RoleGrantMatrix.defaultGrants['كاشير'],
      isNot(contains('pos_manage_held_orders')),
    );
    expect(
      RoleGrantMatrix.defaultGrants['كاشير متقدم'],
      isNot(contains('pos_manage_held_orders')),
    );
    expect(
      RoleGrantMatrix.defaultGrants['مدير فرع'],
      containsAll({'pos_access', 'pos_hold_order'}),
    );
  });
}
