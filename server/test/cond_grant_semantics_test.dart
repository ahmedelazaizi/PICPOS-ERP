// اختبار توصيف: يثبّت المعنى الموحَّد للمنح المشروط (قرار 9-12-2026).
//
// الطبقة (د): الخادم السحابي — `AdminUser.has` (قراءة/دخول: كامل أو مشروط)
// و`AdminUser.canExecute` (تنفيذ: كامل فقط) و`AdminService.canRead` و`canUseApp`.
// أوامر الإدارة عن بعد (`admin_commands.dart`) تستعمل `canExecute`: المشروط ⇒
// `approval_required` (لا آلية موافقة عن بعد بعد)، بلا منح ⇒ `permission_denied`.
// الدوال نقية: لا قاعدة بيانات.
//
// ما يصل إلى السحابة فعلاً: الحاسوب يدفع `getUserPermissionCodes` كما هي
// (admin_user_mirror.dart:42,53)؛ والمنح المشروط يحمل الكود **و** `cond:<code>`
// معاً. فنُثبت الشكلين: [X, cond:X] (الواقعي) و[cond:X] وحدها (اصطناعي).
import 'dart:io';

import 'package:picpos_cloud/src/service/admin_commands.dart';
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
      test('canExecute: كامل فقط يُنفِّذ؛ المشروط بكلا شكليه لا', () {
        expect(userWith([code]).canExecute(code), isTrue);
        expect(userWith([code, 'cond:$code']).canExecute(code), isFalse);
        expect(userWith(['cond:$code']).canExecute(code), isFalse);
        expect(userWith(const []).canExecute(code), isFalse);
        expect(userWith([code, 'cond:other']).canExecute(code), isTrue,
            reason: 'علامة كودٍ آخر لا تؤثر');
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

    group('أوامر الإدارة عن بعد — كل الأوامر العشرة', () {
    for (final e in AdminCommands.commandPermissions.entries) {
      test('${e.key}: كامل ينفّذ، مشروط ومشروط+كامل لا، بلا منح لا', () {
        final p = e.value;
        expect(userWith([p]).canExecute(p), isTrue);
        expect(userWith([p, 'cond:$p']).canExecute(p), isFalse);
        expect(userWith(['cond:$p']).canExecute(p), isFalse);
        expect(userWith(const []).canExecute(p), isFalse);
        // الدخول/القراءة للمشروط كما كان.
        expect(userWith([p, 'cond:$p']).has(p), isTrue);
      });
    }
  });

  test('admin_commands.dart يفحص التنفيذ بـcanExecute ويفرّق approval_required', () {
    final src = File('lib/src/service/admin_commands.dart').readAsStringSync();
    expect(src, contains('user.canExecute(permission)'));
    expect(src, contains('if (!user.canExecute(permission))'),
        reason: 'البوّابة تنفيذ لا قراءة/دخول');
    expect(src, contains("'approval_required'"));
  });
  // المسارُ الذي يقرّر **إبطال** أجهزة المستخدم عند مزامنة المستخدمين
  // (admin_service.dart:240) يحتاج PostgreSQL — ممنوح تشغيله هنا.
  test('syncUsers: بلا الكود ولا cond:الكود تُبطَل الأجهزة (يحتاج PG)', () {},
      skip: 'يحتاج قاعدة PostgreSQL (CloudDatabase.query)؛ لا PG في هذه الجلسة '
          '(127.0.0.1:55432 غير شغّال). السطر 240 يستعمل شرط الدخول نفسه '
          '(contains(code)||contains(cond:code)) وهو لم يتغير. '
          'يلزم: harness PG ثم مزامنة مستخدم بـ[cond:mobile_admin_access] '
          'وتأكيد أن admin_devices لا تُبطَل.');

  test('AdminCommands.create بمستخدم مشروط ⇒ 403 approval_required (يحتاج PG)', () {},
      skip: 'يحتاج PostgreSQL (CloudDatabase)؛ لا PG في هذه الجلسة. المغطّى: '
          'canExecute النقية + اختبار المصدر أعلاه؛ يلزم harness PG لتشغيل create.');
}