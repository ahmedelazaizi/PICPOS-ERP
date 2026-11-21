// قرار المالك: ضبطُ سياسة التكلفة الصفرية (`zero_cost_policy`) صلاحيةٌ مستقلّة
// `settings_zero_cost_policy_edit`. هذا الملفّ يحرس أن الكود:
//   • معرَّفٌ في masterList بفئة settings وظاهرٌ باسمه في شاشة الصلاحيات
//   • مزروعٌ صفّاً في قاعدةٍ جديدة
//   • ممنوحٌ لـ«مدير فرع» وحدَه افتراضياً (والمدير العام بالتجاوز) لا لغيره
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/permissions/role_grant_matrix.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/presentation/screens/role_management/data/permission_categories.dart';

void main() {
  const code = PermissionCodes.settingsZeroCostPolicyEdit;

  test('الاسمُ بنمط الأكواد القائمة', () {
    expect(code, 'settings_zero_cost_policy_edit');
  });

  test('في masterList مرّةً واحدة بفئة settings', () {
    final entries =
        PermissionCodes.masterList.where((e) => e['code'] == code).toList();
    expect(entries, hasLength(1));
    expect(entries.single['category'], 'settings');
  });

  test('ظاهرٌ باسمه في شاشة الصلاحيات بجوار settings_tax', () {
    final group = permissionCategories.values.singleWhere(
      (c) => c.permissions.containsKey(PermissionCodes.settingsTax),
    );
    expect(group.permissions.keys, contains(code));
  });

  group('مصفوفة المنح', () {
    test('«مدير فرع» يملكها', () {
      expect(RoleGrantMatrix.defaultGrants['مدير فرع'], contains(code));
    });

    test('وبقيةُ الأدوار بلا منحٍ لها', () {
      for (final entry in RoleGrantMatrix.defaultGrants.entries) {
        if (entry.key == 'مدير فرع') continue;
        expect(entry.value, isNot(contains(code)),
            reason: '«${entry.key}» ما كان ينبغي أن يملكها افتراضياً');
      }
    });
  });

  group('البذرة', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting());
    tearDown(() => db.close());

    test('مزروعةٌ صفّاً في قاعدةٍ جديدة بفئة settings', () async {
      final row = await (db.select(db.permissions)
            ..where((p) => p.code.equals(code)))
          .getSingleOrNull();
      expect(row, isNotNull);
      expect(row!.category, 'settings');
    });

    test('«مدير فرع» يملكها بعد الزرع وبقيةُ أدوار الكاشير والمحاسب لا', () async {
      Future<int> roleId(String name) async => (await (db.select(db.roles)
                ..where((r) => r.name.equals(name)))
              .getSingle())
          .id;
      expect(await db.roleHasPermission(await roleId('مدير فرع'), code), isTrue);
      for (final name in ['كاشير', 'كاشير متقدم', 'محاسب', 'مخزني']) {
        expect(await db.roleHasPermission(await roleId(name), code), isFalse,
            reason: name);
      }
    });
  });
}
