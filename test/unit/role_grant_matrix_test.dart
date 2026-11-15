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

  test('RC1: all cashier roles hold sale returns and transfer/split payments',
      () {
    // الخادم يشترط الكود في POST /api/sales/return؛ بدونه 403.
    for (final role in ['كاشير', 'كاشير متقدم', 'مدير فرع']) {
      expect(
        RoleGrantMatrix.defaultGrants[role],
        containsAll({'sales_return_create', 'pos_payment_card',
          'pos_payment_transfer', 'pos_payment_multiple'}),
        reason: '$role يملك pos_return فيلزمه كود الخادم',
      );
    }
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
