import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/role_grant_matrix.dart';

void main() {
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
