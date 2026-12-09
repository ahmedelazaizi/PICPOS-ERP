// اختبار توصيف: يثبّت المعنى الموحَّد للمنح المشروط (قرار 9-12-2026).
//
// اختبار توافق (الطبقة د: السحابة): الجدول أدناه مطابق حرفياً لجدولَي
// test/unit/cond_grant_compat_test.dart (سطح المكتب) و
// mobile_pos/test/cond_grant_semantics_test.dart (الكاشير)، ويحرس التطابقَ
// اختبارٌ بنيوي في الأول. الطبقات الثلاث تُصدر الحكم نفسه لكل صف:
// ينفّذ مباشرة = canExecute، ويقرأ/يدخل = has.

import 'package:picpos_cloud/src/service/admin_service.dart';
import 'package:test/test.dart';

AdminUser userWith(List<String> permissions) => AdminUser({
      'id': 1,
      'global_id': 'g1',
      'username': 'u',
      'mobile_enabled': true,
      'permissions': permissions,
      'branch_scope': <int>[],
    });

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

void main() {
  const code = 'approve_journal';
  for (final (name, grants, direct, readable) in condCompatCases) {
    test('السحابة: $name ⇒ ينفّذ=$direct، يقرأ=$readable', () {
      final list = [for (final g in grants) g.replaceAll('X', code).replaceAll('Y', 'pos_discount')];
      final user = userWith(list);
      expect(user.canExecute(code), direct);
      expect(user.has(code), readable);
    });
  }
}