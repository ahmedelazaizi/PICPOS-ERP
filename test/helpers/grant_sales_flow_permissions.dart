// DEFECT-001/002/006/007 — the service layer enforces pos_discount /
// pos_price_edit / pos_return / pos_exchange. Legacy fixtures create a bare
// role for the acting user; this grants the sales-flow codes to such a role.
import 'package:drift/drift.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';

Future<void> grantSalesFlowPermissions(AppDatabase db, int roleId) async {
  for (final code in const [
    PermissionCodes.posDiscount,
    PermissionCodes.posPriceEdit,
    PermissionCodes.posReturn,
    PermissionCodes.posExchange,
  ]) {
    final p = await (db.select(db.permissions)
          ..where((x) => x.code.equals(code))
          ..limit(1))
        .getSingleOrNull();
    if (p != null) await db.addPermissionToRole(roleId, p.id);
  }
}