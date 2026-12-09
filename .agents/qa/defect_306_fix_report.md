# تقرير: إصلاح DEFECT-306 — المنح المشروط `cond:<code>` (قرار 9-12-2026)

الشجرة: `D:\PICPOS-lanes\fix-306` (فرع `lane/fix-306`، الأساس `742f08c3`). لا commit/push. الحالة: مكتمل ضمن حدود §7.

## 1. المعنى الموحَّد المطبَّق

`cond:X` = «ممنوح بشرط موافقة مدير وقت التنفيذ»:
- **التنفيذ** (أمر يغيّر الحالة): لا يُنفَّذ بلا موافقة. حيث لا آلية موافقة عن بعد (السحابة، منفّذ الأوامر المستلِم من الهاتف، تطبيق الكاشير) ⇒ رفض برمز `approval_required`.
- **القراءة/الدخول/فتح الشاشة**: كما كانت (المشروط يفتح). لم تُضيَّق `canRead` ولا `canUseApp` ولا `userHasPermission`.
- كامل `[X]` وبلا منح: سلوكهما لم يتغير (بلا منح ⇒ `permission_denied`).
- المشروط الواقعي يصل كـ`[X, cond:X]` (الكود نفسه مع العلامة).

## 2. ما غُيّر في كل طبقة

| الطبقة | الملف | التغيير |
|---|---|---|
| منفّذ الأوامر (سطح المكتب) | `lib/services/admin_commands/admin_command_executor.dart` | فحص الأمر عبر `db.userGrantMode`: `none` ⇒ `permission_denied`؛ `conditional` ⇒ `approval_required` (ثابت محلي `_approvalRequired`)؛ `allow` ⇒ يمضي. فحص الدخول (`mobile_admin_access`، `dashboard_access`) بقي `userHasPermission`. التدوين: المسار القائم (`remote_command_rejected` في `activity_logs` داخل معاملة الأمر) يحمل السبب الجديد. |
| السحابة | `server/lib/src/service/admin_service.dart` | `AdminUser.isConditional(code)` و`canExecute(code)` (كامل فقط) إلى جانب `has` (دخول/قراءة، دون تغيير). |
| السحابة | `server/lib/src/service/admin_commands.dart` | البوّابة `user.canExecute(permission)`؛ الرفض `approval_required` إن كان `has` صحيحاً وإلا `permission_denied`، ويُدوَّن في `_audit` بالسبب نفسه (HTTP 403). |
| الكاشير | `mobile_pos/lib/screens/pos_payment_dialog.dart` | `_directGrant`: الكود موجود **ولا** `cond:code` ⇒ بلا وسم؛ غير ذلك ⇒ وسم «طلب موافقة». `[X]` لا يتأثر. |
| تطبيق الإدارة | `mobile_admin/lib/l10n/command_strings.dart` و`screens/approvals_page.dart` | نص عربي/إنجليزي `cmd_approval_required`. كان رفض 403 السحابي يظهر دائماً «لا صلاحية» (فرع `forbidden`)؛ صار `approval_required` يعرض النص الخاص. رمز مجهول لم يكن ينهار أصلاً (`commandReasonKey` ⇒ `approvalRejected`). |
| مضيف LAN (`api_user_context.dart`) | دالة جديدة `ApiUserCtx.hasUnconditional` (غلاف لـ`userHasUnconditionalPermission`) **دون تغيير `requirePermission`** (مرجع الصياغة). |
| مضيف LAN (`api_routes_m1_pos_holds.dart`) | موضعان لفحص `keepOldPrice` (سطرا ~319 و~522): `userHasPermission(posPriceEdit)` ⇒ `ApiUserCtx.hasUnconditional(...)`. انظر §4. |

## 3. من يتأثر — أوامر الإدارة العشرة

كلها تمرّ الآن بالبوّابة نفسها (السحابة `admin_commands.dart` والمنفّذ). مستخدم بمنح **مشروط** للكود صار يُرفض أمره (`approval_required`)، وكان يُنفَّذ بلا موافقة:

| الأمر | الكود |
|---|---|
| `journal.approve`, `journal.reject` | `approve_journal` |
| `approve.sales_return_draft`, `reject.sales_return_draft` | `sales_return_approve` |
| `approve.purchase_return_draft`, `reject.purchase_return_draft` | `purchases_return_approve` |
| `leave.approve`, `leave.reject` | `hr_leave_approve` |
| `payroll.approve`, `payroll.reject` | `hr_payroll_approve` |

لا تغيير لمن يملك منحاً كاملاً أو لا يملك منحاً. المشروط على `mobile_admin_access` وحده (دخول) لا يتغير: يدخل، لكن أوامره التنفيذية تتطلب منحاً كاملاً لكودها. أي مستخدم كان يعتمد فعلياً من الهاتف بمنح مشروط فقط يحتاج ترقية المنح إلى كامل أو التنفيذ على الحاسوب بموافقة مدير.

## 4. بند (7): مضيف LAN — حارس السعر والخصم

القراءة المباشرة:
- `server_price_discount_guard.dart`: `permissionsOf()` يبني القائمة بـ`userHasUnconditionalPermission` (يفحص `pos_price_edit`/`pos_discount`/`pos_return_price_edit`)، لا بـ`permissions.contains` على قائمة `cond:`. أي أن `evaluateSalePriceDiscount(permissions.contains)` يرى مجموعة نظيفة. **الحارس سليم ولم يُغيَّر**؛ اختبار التوصيف الذي يثبت ذلك: انظر §6 (الحالة).
- `api_routes_m1_pos_holds.dart` (إعادة تسعير المعلّقات `keepOldPrice`): كان `userHasPermission(user, posPriceEdit)` ⇒ مستخدم بمنح مشروط يحتفظ بالسعر القديم بسبب نصي بلا موافقة. هذا ثغرة من الفئة نفسها (تنفيذ بمنح مشروط)، فعُدِّل الموضعان إلى منح كامل فقط، **محتفظاً برمز الرفض القائم** `price_edit_permission_or_reason_required` (403) لعدم كسر العملاء.
- `api_user_context.dart`: إضافة دالة مساعدة فقط (لتفادي إضافة import إلى `api_handler.dart`، الجزء `part of`). `requirePermission` لم يُلمس.
- لم يُغيَّر: `canEditPrice`/`canDiscount` في `bootstrap` (`api_routes_m1_pos.dart:139-148`): أعلام عرض للواجهة، والإنفاذ في الحارس.

## 5. قرار الحزمة المشتركة

أُبقيت **نسخ محلية** (لا تغيير في `packages/picpos_permissions`): الحزمة بيانات/ثوابت (`Perm`، سجل) بلا منطق، وإضافة دالة فيها تمسّ ملفاً قد يرتبط باختبارات بنيوية مع `permission_codes.dart`، والمنطق سطر واحد في كل طبقة. بدلاً منها: جدول حالات موحَّد (كامل / مشروط واقعي / مشروط وحدَه / بلا منح / كامل مع علامة كود آخر) مكرَّر حرفياً بين `mobile_pos/test/cond_grant_semantics_test.dart` و`server/test/cond_grant_compat_test.dart` و`test/unit/cond_grant_compat_test.dart` (سطح المكتب)، ويحرس تطابقه اختبار بنيوي.

## 6. الاختبارات

محدَّثة إلى «اختبار توصيف: يثبّت المعنى الموحَّد للمنح المشروط (قرار 9-12-2026)» (لم تُحذف حالة): الملفات السبعة القائمة (`test/unit/cond_grant_semantics_test.dart` و`..._lan_test.dart` — العنوان فقط لأن سلوكهما لم يتغير —، `test/integration_devices/cond_grant_semantics_executor_test.dart` و`cond_grant_mitigations_test.dart`، `server/test/cond_grant_semantics_test.dart` و`cond_grant_mitigations_test.dart`، `mobile_pos/test/cond_grant_semantics_test.dart`).
- في `cond_grant_mitigations_test.dart`: حالات المشروط صارت تتوقع `approval_required` + سطر `remote_command_rejected` بالمستخدم والجهاز، وقياسات المخفِّفات (صانع/حدّ/جهاز) تبقى للمنح الكامل؛ وحالة SoD الثانية انتقلت من `cond` إلى `full` (لأن المشروط لم يعد يصل للاعتماد).
- جديدة: `test/integration_devices/cond_grant_lan_pos_guard_test.dart` (مضيف LAN)، `test/unit/cond_grant_compat_test.dart` (سطح المكتب + حارس تطابق الجدول بين الطبقات الثلاث)، `server/test/cond_grant_compat_test.dart`، وجدول الكاشير داخل `mobile_pos/test/cond_grant_semantics_test.dart`. إضافة: اختبار لكل أمر من الأوامر العشرة في المنفّذ (مشروط ⇒ `approval_required`؛ كامل ⇒ يتجاوز البوّابة؛ بلا منح ⇒ `permission_denied`) وفي السحابة، وحالة «دخول مشروط لا يضيَّق» (`mobile_admin_access` مشروط + كود الأمر كامل ⇒ يمرّ البوّابة).

## 7. ما شُغِّل فعلاً

| الفحص | النتيجة |
|---|---|
| `run_full_gate.ps1 -Target` لكل من: `cond_grant_semantics_test` (13)، `cond_grant_semantics_lan_test` (5)، `cond_grant_semantics_executor_test` (27)، `cond_grant_mitigations_test` (37)، `cond_grant_compat_test` (9)، `cond_grant_lan_pos_guard_test` (6) | exit=0 لكلٍّ (الاختبارات المعدَّلة بعد ذلك بتحويل EOL فقط أُعيد منها compat ونجح) |
| `run_full_gate.ps1 -Target test/structural` | exit=0 |
| `dart test` في `server/` للملفات الثلاثة (semantics + mitigations + compat) | 41 ناجحاً، 3 `skip` (PG) |
| `flutter test test/cond_grant_semantics_test.dart` في `mobile_pos/` | 10 ناجحة |
| `dart analyze lib` | 0 أخطاء (4 ملاحظات سابقة info) |
| `dart analyze test` | 0 أخطاء (338 info سابقة؛ ملفاتي: No issues) |
| `dart analyze` في `server/` | No issues found |
| `dart analyze` لملفات `mobile_pos` و`mobile_admin` المعدّلة | No issues found (بعد `pub get`) |
| `verify_delivery.ps1` بلا `-Fix` | أول مرة FAIL=11 (CRLF في ملفاتي فقط، لا غيرها)؛ حوّلتها يدوياً إلى LF ⇒ FAIL=0، WARN=1 (عمليات dart/flutter لجلسات أخرى تعمل) |

### mutation (SHA-256 مطابق بعد كل استرجاع)

| الطبقة | التعديل المؤقت | النتيجة |
|---|---|---|
| السحابة | `canExecute` ⇒ `has(code)` | سقط 25 اختباراً (semantics + mitigations) — SHA `FF3231CC…19D2` |
| المنفّذ | `if (grantMode != allow)` ⇒ `if (false)` | سقط 12 (المشروط للأوامر العشرة وغيرها) — SHA `EDCAE07C…A316` |
| الكاشير | `_directGrant` ⇒ `grants.contains(permission)` | سقط 2 (`[X,cond:X]` في التوصيف والتوافق) — SHA `C9179D47…5279` |
| LAN (keepOldPrice) | `ApiUserCtx.hasUnconditional` ⇒ `userHasPermission` | سقط «منح مشروط ⇒ 403» (fail-first لتغيير المعلّقات) — SHA `695B1C75…8B` |

### مراجعة تعديلات مضيف LAN (طلبٌ صريح)
- `api_user_context.dart`: الإضافة دالة `hasUnconditional` (5 أسطر) فقط؛ `requirePermission` (مرجع الصياغة) غير ملموس. مسوَّغة باختبار `cond_grant_lan_pos_guard_test` (ب) الذي يفشل أولاً عند إعادة السلوك القديم (mutation أعلاه).
- `api_routes_m1_pos_holds.dart`: موضعان فقط (فحص `keepOldPrice`)، والباقي من الملف لم يتغير؛ رمز الرفض والحالة 403 كما هما. اختبارات الكاشير/المعلّقات القائمة `m1_pos_holds_contract_test.dart` **لم أشغّلها** (لم أثبت عدم تأثرها بالتشغيل؛ الحالة الكاملة `[pos_price_edit]` مغطّاة بحالة 200 في الاختبار الجديد).
- حارس السعر والخصم `server_price_discount_guard.dart`: لم يُغيَّر؛ الاختبار (أ) يثبت بالتشغيل أنه يرفض `[pos_discount, cond:pos_discount]` ويمرّر الكامل (السليم القائم).
- لم يُغيَّر: `canEditPrice/canDiscount` في bootstrap (أعلام عرض)، `permissions_dao.roleHasPermission` (القراءة العامة؛ لا يلزم تغييره)، `canRead/canUseApp`.

## 8. ما لم يتحقق / ملاحظات

- مسار السحابة الكامل (`AdminCommands.create` برفض 403 `approval_required` وتدوين `_audit`) وأثر `syncUsers` يحتاجان PostgreSQL (127.0.0.1:55432 غير شغّال): `skip` موثَّق؛ المغطّى: `canExecute` النقية لكل أمر + اختبار مصدر يثبّت أن البوّابة `canExecute`.
- لم تُشغَّل اختبارات `mobile_admin` (لا اختبار قائم لنصوص الرفض؛ حُلّل بالقراءة: `commandReasonKey` يعيد null لرمز مجهول ⇒ `approvalRejected` بلا انهيار، وأُضيف تعيين `approval_required`) ولا `m1_pos_holds_contract_test` ولا `test/` كاملاً.
- `mobile_rep` (المندوب القديم) لا يستعمل أوامر الإدارة؛ لم يُلمس.
- لا تعديل لـ`packages/**` ولا رموز صلاحية جديدة ولا آلية موافقة عن بعد.
- أثر تشغيلي: مستخدم كان يعتمد من الهاتف بمنح مشروط فقط يُرفض الآن (§3)؛ يحتاج منحاً كاملاً أو التنفيذ على الحاسوب بموافقة مدير.
- عيب مُلاحَظ خارج النطاق (لم يُعالَج): `PermissionEnforcer.requireCode` يمرّ المشروط (ث-3 في تقرير الدلالات)، و`ث-4` (المنفّذ يفحص بلا `branchId`).
- بيئة: نُسخ `sqlite3.dll` بقراءة فقط من `D:\PICPOS-ERP\build\...`، وشُغِّل `flutter pub get` في الجذر و`mobile_pos` و`mobile_admin` عبر `flutter_serial.ps1` (ملفات غير متتبَّعة/مُتجاهَلة).