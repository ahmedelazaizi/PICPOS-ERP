# CON-AD — الدفعة 6 (تطبيقات الهاتف)

الحالة: قيد التنفيذ (يُحدَّث تدريجياً).

## ما تغيّر
1. `mobile/lib/app.dart`: زر الرأس `headerSyncNow` يُخفى في تبويب المزامنة (يبقى `syncNow` في المتن).
2. `mobile_pos`: زر «تسجيل الخروج» (كان «شاشة الربط» وهو فعلياً خروج من الجلسة) + حوار تأكيد (`signout.*`)؛ مفاتيح جديدة `cashierAccount/signOut/signOutConfirmBody`؛ حذف `pairing/openPairing`. المفتاح `settings.openPairing` صار `settings.signOut` (حُدّثت 3 اختبارات تستعمله). حوار فك الربط لم يُمسّ.
3. `mobile_warehouse`: تأكيد الخروج (`signOutBody`)؛ إخفاء «اعتماد» التحويل عن منشئه. **ملاحظة**: `WhDoc` في `packages/` لا يحمل `createdBy` (الخادم يرسله)، ولا أستطيع لمس `packages/**`، فأضفت `screens/transfer_creators.dart` يقرأ الاستجابة نفسها ويستخرج `createdBy`. إن لم يرسل المكتب `createdBy` يبقى الزر ظاهراً. «رفض» و«اطلب اعتماد مشرف» لم يتغيرا.
4. `mobile_admin`: `dashboard_page`/`reports_page`/`onboarding_screen`/`app.dart` و(زيادة) `operations_controller`/`operations_page` تمرّر الأخطاء عبر `S.errorText`؛ الاستثناء غير المعروف صار الرمز `unknown_error` ⇒ نص `unknownError`.
5. `mobile_pos`: حُذف `screens/placeholder_page.dart` (لا استعمال له: لا import ولا استدعاء) ومفاتيح `comingTitle/heldComing/returnsComing` (غير مستعملة).

## الحراس (ملفات جديدة في `test/` لكل تطبيق)
- `no_raw_error_in_text_test.dart` (الأربعة): لا `$error`/`$e`/`error.code` داخل `Text(`/`SnackBar(`. على الشيفرة الحالية: لا مخالفات بعد إصلاحات admin؛ قائمة السماح فارغة. (الإصلاحات الأصلية كانت `'$_error'` في dashboard/reports/onboarding/operations.)
- `no_coming_soon_strings_test.dart` (الأربعة): قائمة سماح فارغة إلا admin: `comingTitle, approvalsComing, reportsComing, operationsComing, notificationsComing, previewOnly` — ميتة (كل التبويبات حقيقية) ومثبّتة باختبار قائم `user_facing_strings_test`؛ لم أحذفها لأن الحذف غير مطلوب.
- `status_labels_test.dart` (mobile، admin، warehouse). `mobile_pos` لا يطبع `status.name` للمستخدم (عدّادات فقط) فلا حارس هناك.
- `sync_tab_single_button_test.dart` (mobile)، `sign_out_confirm_test.dart` (pos)، `transfer_creator_signout_test.dart` (warehouse: الخروج + الاعتماد).

## لم يتحقق / ملاحظات
- لا هاتف ولا فحص بصري.
- `mobile/lib/screens/sync_screen.dart:112` يعرض `e.error` خاماً للمرفوض (في `meta:` لا `Text(` مباشرة) — لم يُلمس.
