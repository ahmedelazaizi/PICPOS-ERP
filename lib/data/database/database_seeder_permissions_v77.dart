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

/// علَم المنحة في `settings`: تعمل مرة واحدة لكل قاعدة، فنزعُ رمز بعدها يبقى.
const kReportCodesGrantFlag = 'report_center_codes_grant_done';

/// رموز يطلبها مركز التقارير لتقارير كانت مفتوحة لكل من له `reports_view`.
const kReportCodesForViewers = <String>[
  PermissionCodes.reportsSales,
  PermissionCodes.reportsProducts,
  PermissionCodes.reportsProfit,
  PermissionCodes.reportsCategoryProfit,
  PermissionCodes.reportsPurchases,
  PermissionCodes.reportsInventory,
  PermissionCodes.reportsCustomers,
  PermissionCodes.reportsShifts,
  PermissionCodes.reportsTreasury,
  PermissionCodes.reportsTaxes,
  PermissionCodes.reportsOrderType,
  PermissionCodes.productsCostView,
  PermissionCodes.auditView,
];

/// قرار المالك 28-12: من كان يرى هذه التقارير يحتفظ بها بعد الترقية.
///
/// ليست في `RoleGrantMatrix`: تغيير بصمتها يعيد كل منحة نزعها المشغّل،
/// ولا تشمل الأدوار المخصصة.
extension ReportCodesGrant on AppDatabase {
  Future<void> grantReportCodesToViewersOnce() async {
    if (await getSettingValue(kReportCodesGrantFlag) == 'true') return;
    await transaction(() async {
      final rows = await (select(permissions)
            ..where((p) => p.code.isIn([
                  PermissionCodes.reportsView,
                  ...kReportCodesForViewers,
                ])))
          .get();
      final ids = {for (final p in rows) p.code: p.id};
      // قاعدة لم تُزرع بعد: بلا ختم، فتُعاد في الإقلاع التالي.
      if (ids.length <= kReportCodesForViewers.length) return;
      if ((await (select(roles)..limit(1)).get()).isEmpty) return;

      final viewers = await (select(rolePermissions)
            ..where((g) =>
                g.permissionId.equals(ids[PermissionCodes.reportsView]!)))
          .get();
      for (final viewer in viewers) {
        for (final code in kReportCodesForViewers) {
          await into(rolePermissions).insert(
            RolePermissionsCompanion.insert(
              roleId: viewer.roleId,
              permissionId: ids[code]!,
              // المشروط يبقى مشروطاً.
              grantMode: Value(viewer.grantMode),
            ),
            onConflict: DoNothing(target: []),
          );
        }
      }
      await _grantReportCodesToIndividuals();
      await setSetting(kReportCodesGrantFlag, 'true');
    });
  }

  /// منح `reports_view` الفردية (مستخدم وفرع). الصف القائم، ومنه المنع
  /// الصريح، لا يُمس.
  Future<void> _grantReportCodesToIndividuals() async {
    final live = await (select(userBranchPermissions)
          ..where((g) => g.deletedAt.isNull()))
        .get();
    final taken = {
      for (final g in live) (g.userId, g.branchId, g.permissionCode),
    };
    final now = DateTime.now();
    for (final g in live) {
      if (g.permissionCode != PermissionCodes.reportsView ||
          g.effect != BranchGrant.allowEffect) {
        continue;
      }
      for (final code in kReportCodesForViewers) {
        if (taken.contains((g.userId, g.branchId, code))) continue;
        await into(userBranchPermissions).insert(
          UserBranchPermissionsCompanion.insert(
            userId: g.userId,
            branchId: Value(g.branchId),
            permissionCode: code,
            effect: const Value(BranchGrant.allowEffect),
            grantedBy: Value(g.grantedBy),
            reason: const Value('ترقية: يحتفظ بتقارير كان يراها'),
            globalId: Value(UuidV7.generate()),
            createdAt: Value(now),
            lastModifiedAt: Value(now),
          ),
        );
      }
    }
  }
}
