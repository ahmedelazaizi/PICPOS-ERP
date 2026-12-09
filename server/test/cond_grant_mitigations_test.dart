// اختبار توصيف: يثبّت السلوك الحالي وليس ما يُراد؛ يتغير بقرار موثّق فقط.
//
// DEFECT-306 — الطبقة السحابية لمسار «اعتماد من تطبيق الإدارة»: ما الذي تفحصه
// السحابة (`AdminCommands.create`، admin_commands.dart:55-241) قبل أن تُرحِّل الأمر
// إلى سطح المكتب؟ هذه الطبقة وسيط غير موثوق بالتصميم (لا تتحقق من التوقيع، ولا تعرف
// منشئ القيد أو المسودة): فلا مخفِّف maker-checker فيها ولا حدّ مبلغ.
// المقاس هنا بلا PostgreSQL: جدول الأوامر→الصلاحيات و`AdminUser.has` على كل أمر.
// ما يحتاج PostgreSQL موسوم `skip` بسبب موثَّق.

import 'package:picpos_cloud/src/service/admin_commands.dart';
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

void main() {
  const expected = <String, String>{
    'approve.sales_return_draft': 'sales_return_approve',
    'reject.sales_return_draft': 'sales_return_approve',
    'approve.purchase_return_draft': 'purchases_return_approve',
    'reject.purchase_return_draft': 'purchases_return_approve',
    'leave.approve': 'hr_leave_approve',
    'leave.reject': 'hr_leave_approve',
    'payroll.approve': 'hr_payroll_approve',
    'payroll.reject': 'hr_payroll_approve',
    'journal.approve': 'approve_journal',
    'journal.reject': 'approve_journal',
  };

  test('أوامر الإدارة الموافق عليها سحابياً: عشرة أوامر بأكوادها', () {
    expect(AdminCommands.commandPermissions, expected);
  });

  group('بوّابة السحابة `user.has` (admin_commands.dart:123) لكل أمر', () {
    for (final e in expected.entries) {
      test('${e.key}: كامل ⇒ يمرّ؛ مشروط [X,cond:X] ⇒ يمرّ؛ [cond:X] ⇒ يمرّ؛ بلا منح ⇒ يُرفض', () {
        final code = AdminCommands.commandPermissions[e.key]!;
        expect(userWith([code]).has(code), isTrue);
        expect(userWith([code, 'cond:$code']).has(code), isTrue,
            reason: 'السحابة لا تميّز المشروط: لا مخفِّف هنا');
        expect(userWith(['cond:$code']).has(code), isTrue);
        expect(userWith(const []).has(code), isFalse);
      });
    }
  });

  test('قرار السحابة دالّة في أكواد المستخدم وحدها: لا ربط بين المعتمِد وصانع القيد', () {
    // بُنية: `AdminUser` تحمل id/global_id/username/mobile_enabled/permissions/
    // branch_scope فقط؛ وparams الأمر = معرّف المورد + reason (admin_commands.dart:103-121).
    // فلا ما يقارَن بمنشئ القيد ولا بمبلغ (قراءة كود، لا قياس بتشغيل PG).
    final a = userWith(['approve_journal', 'cond:approve_journal']);
    expect(a.has('approve_journal'), isTrue);
    expect(a.has('create_journal'), isFalse, reason: 'create_journal ليس رمز صلاحية أصلاً');
  });

  test('إدخال الأمر في الطابور بكل مخفِّفاته السحابية (جهاز/نطاق فرع/PIN/انتهاء/تكرار)', () {},
      skip: 'يحتاج PostgreSQL (CloudDatabase.query في AdminCommands.create)؛ لا PG في هذه '
          'الجلسة (127.0.0.1:55432 غير شغّال والمنفذان 5432/5433 ممنوعان). '
          'المغطّى بـserver/test/m3_admin_commands_test.dart (وسم postgres) بلا حالة مشروط. '
          'يلزم: مستخدم [mobile_admin_access, cond:approve_journal] ⇒ POST /manage/commands '
          'لـjournal.approve ثم تأكيد 2xx وبقاء الأمر queued.');
}
