// test/unit/finance_dashboard_permission_seed_test.dart
//
// `dashboard_finance_view` (شاشة «الأداء المالي» + كل أرقام الفلوس الحسّاسة).
// قرار المالك Q1: مدير النظام و«مدير مالي» فقط — لا دورَ تشغيليّ ولا محاسب
// (نفس قاعدة «أكواد الفلوس لا تُمنح لدورٍ تشغيلي»). والتركيباتُ القائمة
// تصلها بلا ترحيل: `syncAllPermissions` للمدير، ومصفوفةُ المنح الافتراضية
// (`grantMissingDefaults`) لـ«مدير مالي».
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/permissions/role_grant_matrix.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/role_grant_preflight_service.dart';

const _code = PermissionCodes.dashboardFinanceView;
const _admin = 'مدير النظام';
const _financeManager = 'مدير مالي';
const _notGranted = [
  'كاشير',
  'كاشير متقدم',
  'مخزني',
  'محاسب',
  'محاسب متقدم',
  'مدير فرع',
  'مدير مخزون',
];

Future<bool> _roleHas(AppDatabase db, String roleName, String code) async {
  final role = await (db.select(db.roles)
        ..where((r) => r.name.equals(roleName))
        ..orderBy([(r) => OrderingTerm.asc(r.id)])
        ..limit(1))
      .getSingle();
  return db.roleHasPermission(role.id, code);
}

void main() {
  test('الكود في masterList تحت فئة dashboard وبصيغته المتّفق عليها', () {
    final entry = PermissionCodes.masterList
        .singleWhere((p) => p['code'] == 'dashboard_finance_view');
    expect(entry['category'], 'dashboard');
    expect(_code, 'dashboard_finance_view');
  });

  test('المصفوفة: مدير النظام و«مدير مالي» فقط', () {
    final holders = [
      for (final e in RoleGrantMatrix.defaultGrants.entries)
        if (e.value.contains(_code)) e.key,
    ]..sort();
    expect(holders, ([_admin, _financeManager]..sort()));
  });

  test('تركيبة جديدة: مدير النظام و«مدير مالي» يملكانه ولا أحد غيرهما',
      () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);

    expect(await _roleHas(db, _admin, _code), isTrue);
    expect(await _roleHas(db, _financeManager, _code), isTrue);
    for (final role in _notGranted) {
      expect(await _roleHas(db, role, _code), isFalse,
          reason: '«$role» لا يجب أن يملك كود الأداء المالي افتراضياً');
    }
  });

  test('تركيبة قديمة (الكود غير موجود): المزامنة تمنحه للمدير والمصفوفة '
      'تمنحه لـ«مدير مالي» بلا ترحيل', () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);

    // نُعيد حالةَ ما قبل الترقية: لا صفَّ للكود ولا منحَ له.
    final perm = await (db.select(db.permissions)
          ..where((p) => p.code.equals(_code)))
        .getSingle();
    await (db.delete(db.rolePermissions)
          ..where((rp) => rp.permissionId.equals(perm.id)))
        .go();
    await (db.delete(db.permissions)..where((p) => p.id.equals(perm.id))).go();
    expect(await _roleHas(db, _admin, _code), isFalse);

    // إقلاعٌ: `syncAllPermissions` يعيد الصفَّ ويمنحه للمدير وحدَه.
    await db.syncAllPermissions();
    expect(await _roleHas(db, _admin, _code), isTrue);
    expect(await _roleHas(db, _financeManager, _code), isFalse);

    // ثم التصحيحُ الذاتيّ للمصفوفة (الإقلاعُ ينادي `…Once`، وهذا زرّ المشغّل).
    await RoleGrantPreflightService(db).grantMissingDefaults();
    expect(await _roleHas(db, _financeManager, _code), isTrue);
    for (final role in _notGranted) {
      expect(await _roleHas(db, role, _code), isFalse,
          reason: '«$role» لا يجب أن يناله التصحيحُ الذاتيّ');
    }
  });
}
