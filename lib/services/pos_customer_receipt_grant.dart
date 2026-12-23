// منحة `pos_customer_receipt` الافتراضية، مرة واحدة لكل قاعدة.
//
// ليست في `RoleGrantMatrix` عمداً: تغيير بصمة المصفوفة يعيد عند الترقية **كل**
// منحة افتراضية نزعها المشغّل. هذه المهمة تمنح الرمز الجديد وحده، ثم لا تعود،
// فنزعه بعدها يبقى.
import 'package:drift/drift.dart';

import '../core/permissions/permission_codes.dart';
import '../data/database/database.dart';

const kPosCustomerReceiptGrantFlag = 'pos_customer_receipt_grant_done';

/// المدير المالي والمحاسب والكاشير المتقدم ومدير الفرع؛ لا «كاشير».
/// (مدير النظام يأخذ كل رمز عبر `syncAllPermissions`.)
const kPosCustomerReceiptDefaultRoles = [
  'مدير مالي',
  'محاسب',
  'كاشير متقدم',
  'مدير فرع',
];

Future<void> grantPosCustomerReceiptOnce(AppDatabase db) async {
  if (await db.getSettingValue(kPosCustomerReceiptGrantFlag) == 'true') return;
  final permission = await (db.select(db.permissions)
        ..where((p) => p.code.equals(PermissionCodes.posCustomerReceipt)))
      .getSingleOrNull();
  // لم تُزرع الرموز بعد: لا يُختم العلَم فتُعاد في الإقلاع التالي.
  if (permission == null) return;
  final roles = await (db.select(db.roles)
        ..where((r) => r.name.isIn(kPosCustomerReceiptDefaultRoles)))
      .get();
  if (roles.isEmpty) return;
  for (final role in roles) {
    await db.into(db.rolePermissions).insert(
          RolePermissionsCompanion.insert(
              roleId: role.id, permissionId: permission.id),
          // `insertOrIgnore` يُسقطه drift على PostgreSQL.
          onConflict: DoNothing(target: []),
        );
  }
  await db.setSetting(kPosCustomerReceiptGrantFlag, 'true');
}
