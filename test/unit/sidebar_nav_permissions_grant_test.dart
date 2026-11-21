// قرار المالك (2026-11-20): لكلٍّ من طيّ القائمة الجانبية وإخفائها وإظهارها
// صلاحيةٌ مستقلّة. هذا الملفّ يحرس أن الأكواد الثلاثة:
//   • معرَّفةٌ في masterList وفي فئة «النظام» وبأسماءٍ ظاهرة في شاشة الصلاحيات
//   • مزروعةٌ صفّاً في قاعدةٍ جديدة
//   • ممنوحةٌ لـ«مدير فرع» وحدَه افتراضياً (والمدير العام بالتجاوز) لا لغيره
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/permissions/role_grant_matrix.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/presentation/screens/role_management/data/permission_categories.dart';

const _codes = [
  PermissionCodes.systemSidebarCollapse,
  PermissionCodes.systemSidebarHide,
  PermissionCodes.systemSidebarShow,
];

void main() {
  test('الأكواد الثلاثة بأسماء الأنماط القائمة', () {
    expect(PermissionCodes.systemSidebarCollapse, 'system_sidebar_collapse');
    expect(PermissionCodes.systemSidebarHide, 'system_sidebar_hide');
    expect(PermissionCodes.systemSidebarShow, 'system_sidebar_show');
  });

  test('كلٌّ منها في masterList بفئة system', () {
    for (final code in _codes) {
      final entries =
          PermissionCodes.masterList.where((e) => e['code'] == code).toList();
      expect(entries, hasLength(1), reason: code);
      expect(entries.single['category'], 'system', reason: code);
    }
  });

  test('وكلٌّ منها ظاهرٌ باسمه في شاشة الصلاحيات بجوار system_sidebar_open', () {
    // أكواد فئة `system` تُعرض تحت مجموعة «settings» في الواجهة.
    final group = permissionCategories.values.singleWhere(
      (c) => c.permissions.containsKey(PermissionCodes.systemSidebarOpen),
    );
    for (final code in _codes) {
      expect(group.permissions.keys, contains(code), reason: code);
    }
  });

  group('مصفوفة المنح', () {
    test('«مدير فرع» يملكها كلَّها', () {
      for (final code in _codes) {
        expect(RoleGrantMatrix.defaultGrants['مدير فرع'], contains(code));
      }
    });

    test('وبقيةُ الأدوار بلا منحٍ لها', () {
      for (final entry in RoleGrantMatrix.defaultGrants.entries) {
        if (entry.key == 'مدير فرع') continue;
        for (final code in _codes) {
          expect(
            entry.value,
            isNot(contains(code)),
            reason: '«${entry.key}» ما كان ينبغي أن يملك $code افتراضياً',
          );
        }
      }
    });
  });

  group('البذرة', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting());
    tearDown(() => db.close());

    test('الأكوادُ مزروعةٌ صفوفاً في قاعدةٍ جديدة', () async {
      for (final code in _codes) {
        final row = await (db.select(db.permissions)
              ..where((p) => p.code.equals(code)))
            .getSingleOrNull();
        expect(row, isNotNull, reason: code);
        expect(row!.category, 'system', reason: code);
      }
    });

    test('«مدير فرع» يملكها بعد الزرع و«كاشير» لا يملكها', () async {
      Future<int> roleId(String name) async => (await (db.select(db.roles)
                ..where((r) => r.name.equals(name)))
              .getSingle())
          .id;
      final manager = await roleId('مدير فرع');
      final cashier = await roleId('كاشير');
      for (final code in _codes) {
        expect(await db.roleHasPermission(manager, code), isTrue, reason: code);
        expect(await db.roleHasPermission(cashier, code), isFalse,
            reason: code);
      }
    });
  });
}
