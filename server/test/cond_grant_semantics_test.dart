// اختبار توصيف: يثبّت السلوك الحالي لمعنى المنح المشروط وليس ما يُراد؛ يتغير بقرار موثّق فقط.
//
// الطبقة (د): الخادم السحابي — `AdminUser.has` (admin_service.dart:47)
// و`AdminService.canRead` (:149) و`canUseApp` (:52). نفس `has` يحكم أوامر
// الإدارة (`admin_commands.dart:123`). الدالة نقية: لا قاعدة بيانات.
//
// ما يصل إلى السحابة فعلاً: الحاسوب يدفع `getUserPermissionCodes` كما هي
// (admin_user_mirror.dart:42,53)؛ والمنح المشروط يحمل الكود **و** `cond:<code>`
// معاً. فنُثبت الشكلين: [X, cond:X] (الواقعي) و[cond:X] وحدها (اصطناعي).
// الناتج: allowed / denied. لا مسار needsApproval في هذه الطبقة.

import 'package:picpos_cloud/src/service/admin_service.dart';
import 'package:test/test.dart';

const fin = 'approve_journal'; // مالي — أمر journal.approve
const non = 'pos_discount'; // غير مالي

AdminUser userWith(List<String> permissions, {bool mobile = true}) => AdminUser({
      'id': 1,
      'global_id': 'g1',
      'username': 'u',
      'mobile_enabled': mobile,
      'permissions': permissions,
      'branch_scope': <int>[],
    });

void main() {
  for (final code in [fin, non]) {
    group('السحابة AdminUser.has — $code', () {
      test('كامل [X] ⇒ allowed', () => expect(userWith([code]).has(code), isTrue));
      test('مشروط واقعي [X, cond:X] ⇒ allowed (منح كامل)',
          () => expect(userWith([code, 'cond:$code']).has(code), isTrue));
      test('مشروط وحدَه [cond:X] ⇒ allowed (منح كامل أيضاً)',
          () => expect(userWith(['cond:$code']).has(code), isTrue));
      test('بلا منح ⇒ denied', () {
        expect(userWith(const []).has(code), isFalse);
        expect(userWith(['cond:other']).has(code), isFalse);
      });
    });
  }

  group('canRead — لقطات الموافقات', () {
    test('approvals.journals: كامل/مشروط يقرآن، بلا منح لا', () {
      expect(AdminService.canRead(userWith([fin]), 'approvals.journals', 'all'), isTrue);
      expect(AdminService.canRead(userWith([fin, 'cond:$fin']), 'approvals.journals', 'all'),
          isTrue);
      expect(AdminService.canRead(userWith(['cond:$fin']), 'approvals.journals', 'all'),
          isTrue);
      expect(AdminService.canRead(userWith(const []), 'approvals.journals', 'all'), isFalse);
    });
  });

  group('canUseApp — بوّابة دخول التطبيق', () {
    const access = AdminService.accessCode;
    test('كامل ⇒ allowed؛ مشروط ⇒ allowed؛ بلا منح ⇒ denied', () {
      expect(userWith([access]).canUseApp, isTrue);
      expect(userWith(['cond:$access']).canUseApp, isTrue);
      expect(userWith(const []).canUseApp, isFalse);
    });
    test('mobile_enabled=false يمنع حتى الكامل', () {
      expect(userWith([access], mobile: false).canUseApp, isFalse);
    });
  });

  // المسارُ الذي يقرّر **إبطال** أجهزة المستخدم عند مزامنة المستخدمين
  // (admin_service.dart:240) يحتاج PostgreSQL — ممنوح تشغيله هنا.
  test('syncUsers: بلا الكود ولا cond:الكود تُبطَل الأجهزة (يحتاج PG)', () {},
      skip: 'يحتاج قاعدة PostgreSQL (CloudDatabase.query)؛ لا PG في هذه الجلسة. '
          'السطر 240 يستعمل نفس شرط has: contains(code)||contains(cond:code). '
          'يلزم: harness PG على 127.0.0.1:55432 ثم مزامنة مستخدم بـ[cond:mobile_admin_access] '
          'وتأكيد أن admin_devices لا تُبطَل.');
}
