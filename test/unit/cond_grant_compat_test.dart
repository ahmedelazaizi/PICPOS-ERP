// اختبار توصيف: يثبّت المعنى الموحَّد للمنح المشروط (قرار 9-12-2026).
//
// اختبار توافق (الطبقة أ: سطح المكتب): الجدول `condCompatCases` مطابق حرفياً
// لجدولَي `server/test/cond_grant_compat_test.dart` (السحابة) و
// `mobile_pos/test/cond_grant_semantics_test.dart` (الكاشير)؛ يحرس التطابقَ
// الاختبارُ الأخير هنا. الطبقات الثلاث تُصدر الحكم نفسه لكل صف:
// «ينفّذ مباشرة» و«يقرأ/يدخل».

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/permission_grant_mode.dart';

// BEGIN COND_COMPAT_TABLE
// (الاسم، أكواد المستخدم كما يصدرها الحاسوب، ينفّذ مباشرة؟، يقرأ/يدخل؟)
const condCompatCases = <(String, List<String>, bool, bool)>[
  ('كامل [X]', ['X'], true, true),
  ('مشروط واقعي [X,cond:X]', ['X', 'cond:X'], false, true),
  ('مشروط وحدَه [cond:X]', ['cond:X'], false, true),
  ('بلا منح []', [], false, false),
  ('كامل مع علامة كودٍ آخر [X,cond:Y]', ['X', 'cond:Y'], true, true),
];
// END COND_COMPAT_TABLE

String _tableOf(String path) {
  final src = File(path).readAsStringSync().replaceAll('\r\n', '\n');
  final s = src.indexOf('// BEGIN COND_COMPAT_TABLE');
  final e = src.indexOf('// END COND_COMPAT_TABLE');
  expect(s, greaterThanOrEqualTo(0), reason: path);
  expect(e, greaterThan(s), reason: path);
  return src.substring(s, e);
}

void main() {
  const code = PermissionCodes.accountingJournalApprove;
  List<String> expand(List<String> g) =>
      [for (final c in g) c.replaceAll('X', code).replaceAll('Y', PermissionCodes.posDiscount)];

  group('قائمة الأكواد (isConditionalIn): حكم الطبقة على قائمة نصّية', () {
    for (final (name, grants, direct, readable) in condCompatCases) {
      test('$name ⇒ ينفّذ=$direct، يقرأ=$readable', () {
        final list = expand(grants);
        final has = list.contains(code) || PermissionCodes.isConditionalIn(list, code);
        final dir = list.contains(code) && !PermissionCodes.isConditionalIn(list, code);
        expect(dir, direct);
        expect(has, readable);
      });
    }
  });

  group('قاعدة بيانات حقيقية: الأشكال التي يصدرها الحاسوب', () {
    late AppDatabase db;
    var n = 0;

    Future<int> userWith(String? mode) async {
      db = AppDatabase.forTesting();
      final perms = await db.getAllPermissions();
      int id(String c) => perms.firstWhere((p) => p.code == c).id;
      final ids = [id(PermissionCodes.posAccess)];
      final modes = <int, String>{ids.first: PermissionCodes.grantAllow};
      if (mode != null) {
        ids.add(id(code));
        modes[id(code)] = mode;
      }
      final role = await db.insertRole(name: 'compat_${n++}');
      await db.setRolePermissions(role, ids, modes: modes);
      return db.createUser(
          username: 'compat_$n', password: 'compat-pw-$n-Kd9', displayName: 'u', roleId: role);
    }

    // (الصف، النمط): الصفوف التي يصدرها الحاسوب فعلاً.
    final real = {
      'كامل [X]': PermissionCodes.grantAllow,
      'مشروط واقعي [X,cond:X]': PermissionCodes.grantConditional,
      'بلا منح []': null,
    };
    for (final (name, grants, direct, readable) in condCompatCases) {
      if (!real.containsKey(name)) continue;
      test('$name ⇒ القائمة والبوّابات تطابق الجدول', () async {
        final uid = await userWith(real[name]);
        final codes = await db.getUserPermissionCodes(uid);
        final expected = expand(grants);
        expect(codes.where((c) => c == code || c.startsWith('cond:')).toList()..sort(),
            (expected..sort()));
        expect(await db.userHasUnconditionalPermission(uid, code), direct);
        expect(await db.userHasPermission(uid, code), readable);
      });
    }
  });

  test('جدول التوافق مطابق حرفياً في الطبقات الثلاث', () {
    final desktop = _tableOf('test/unit/cond_grant_compat_test.dart');
    expect(_tableOf('server/test/cond_grant_compat_test.dart'), desktop);
    expect(_tableOf('mobile_pos/test/cond_grant_semantics_test.dart'), desktop);
  });
}
