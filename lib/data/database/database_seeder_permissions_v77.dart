// v77 sales/purchase-order permission seeding, split out of
// database_seeder_permissions.dart (file-size ratchet). Pure extraction.
part of 'database.dart';

extension DatabaseSeederPermissionsV77 on AppDatabase {
  /// v77: Seed sales/purchase order permissions
  Future<void> seedV77Permissions() async {
    final newPerms = [
      // ── Sales Orders ──
      {
        'code': 'sales_orders_view',
        'name': 'عرض طلبات البيع',
        'category': 'sales',
      },
      {
        'code': 'sales_orders_create',
        'name': 'إنشاء طلب بيع',
        'category': 'sales',
      },
      {
        'code': 'sales_orders_edit',
        'name': 'تعديل طلب بيع',
        'category': 'sales',
      },
      {
        'code': 'sales_orders_delete',
        'name': 'حذف طلب بيع',
        'category': 'sales',
      },
      {
        'code': 'sales_orders_convert',
        'name': 'تحويل طلب بيع لفاتورة',
        'category': 'sales',
      },

      // ── Purchase Orders ──
      {
        'code': 'purchase_orders_view',
        'name': 'عرض أوامر الشراء',
        'category': 'purchases',
      },
      {
        'code': 'purchase_orders_create',
        'name': 'إنشاء أمر شراء',
        'category': 'purchases',
      },
      {
        'code': 'purchase_orders_edit',
        'name': 'تعديل أمر شراء',
        'category': 'purchases',
      },
      {
        'code': 'purchase_orders_delete',
        'name': 'حذف أمر شراء',
        'category': 'purchases',
      },
      {
        'code': 'purchase_orders_convert',
        'name': 'تحويل أمر شراء لفاتورة',
        'category': 'purchases',
      },

      // ── Treasury Management ──
      {
        'code': 'treasury_safes_manage',
        'name': 'إدارة الصناديق والبنوك',
        'category': 'treasury',
      },

      // ── Critical Financial Operations (عمليات مالية حرجة) ──
      // These require explicit assignment — admin bypass is NOT applied
      {
        'code': 'delete_posted_journal',
        'name': 'حذف قيد يومية مرحّل',
        'category': 'critical_financial',
      },
      {
        'code': 'void_paid_invoice',
        'name': 'إلغاء فاتورة مدفوعة بالكامل',
        'category': 'critical_financial',
      },
      {
        'code': 'modify_locked_invoice',
        'name': 'تعديل فاتورة مقفلة/مرحّلة',
        'category': 'critical_financial',
      },
      {
        'code': 'delete_fiscal_year',
        'name': 'حذف سنة مالية',
        'category': 'critical_financial',
      },
      {
        'code': 'modify_closed_period',
        'name': 'تعديل فترة محاسبية مغلقة',
        'category': 'critical_financial',
      },
      {
        'code': 'override_credit_limit',
        'name': 'تجاوز حد الائتمان للعميل',
        'category': 'critical_financial',
      },
    ];

    for (final perm in newPerms) {
      await into(permissions).insert(
        PermissionsCompanion.insert(
          code: perm['code']!,
          name: perm['name']!,
          category: perm['category']!,
        ),
        mode: InsertMode.insertOrIgnore,
      );
    }

    // Add all new permissions to admin role — EXCEPT criticalFinancialOps
    // (Spec 062 / D1-004: segregation of duties). ده كان باج حقيقي: التعليق
    // فوق بالظبط بيقول "these require explicit assignment — admin bypass is
    // NOT applied"، لكن اللوب ده كان بيمنح كل الصلاحيات لمدير النظام من غير
    // استثناء — يعني `modify_closed_period` (وباقي الأكواد الحرجة زي
    // `delete_fiscal_year` و`void_paid_invoice`) كانت بتتمنح تلقائياً لمدير
    // النظام لأي حد بيرقّي قاعدة بياناته لإصدار V77. syncAllPermissions
    // (permissions_dao.dart) وseedRolesAndPermissions فوق كانوا بيستثنوا
    // الأكواد دي صح؛ اللوب ده كان الاستثناء المنسي.
    final adminRole = await (select(
      roles,
    )..where((r) => r.name.equals('مدير النظام'))).getSingleOrNull();
    if (adminRole != null) {
      final allPerms = await select(permissions).get();
      for (final p in allPerms) {
        if (PermissionCodes.criticalFinancialOps.contains(p.code)) {
          continue;
        }
        await into(rolePermissions).insert(
          RolePermissionsCompanion.insert(
            roleId: adminRole.id,
            permissionId: p.id,
          ),
          mode: InsertMode.insertOrIgnore,
        );
      }
    }
  }
}
