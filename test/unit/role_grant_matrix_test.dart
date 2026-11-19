import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/role_grant_matrix.dart';

void main() {
  test('DEFECT-086 force close defaults only to system admin and branch manager', () {
    final granted = RoleGrantMatrix.defaultGrants.entries
        .where((role) => role.value.contains('pos_shift_force_close'))
        .map((role) => role.key).toSet();
    expect(granted, {'مدير النظام', 'مدير فرع'});
  });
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

  test('all cashier roles hold transfer/split payments', () {
    for (final role in ['كاشير', 'كاشير متقدم', 'مدير فرع']) {
      expect(
        RoleGrantMatrix.defaultGrants[role],
        containsAll({'pos_payment_card', 'pos_payment_transfer',
          'pos_payment_multiple'}),
        reason: role,
      );
    }
  });

  test('owner 2026-11-15: sales_return_create NOT default for basic cashier',
      () {
    // الكاشير الأساسي يطلب موافقة مدير (X-Approval-Proof)؛ المتقدم والمدير
    // يملكانه. هذه منحة افتراضية فقط — لا تُسحب منحة مدير موجودة.
    expect(RoleGrantMatrix.defaultGrants['كاشير'],
        isNot(contains('sales_return_create')));
    for (final role in ['كاشير متقدم', 'مدير فرع']) {
      expect(RoleGrantMatrix.defaultGrants[role],
          contains('sales_return_create'), reason: role);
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
