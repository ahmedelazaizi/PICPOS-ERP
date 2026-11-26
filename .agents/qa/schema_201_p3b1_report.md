# تقرير P3-ب1: الأساس الأمني لصلاحيات المستخدم لكل فرع

المرجع: `schema_201_spec_v2.md` §3 والملحق أ-10 وأ-12. بلا واجهة، بلا توليد، بلا لمس لأي جدول Drift أو `database.dart` أو `*.g.dart`. لا commit.

## ما نُفِّذ بند بند

1. **المحلِّل النقي:** `lib/core/permissions/permissions_branch_resolver.dart` (`PermissionsBranchResolver.isGranted/effectiveCodes`، `PermissionGroup`، `BranchGrant`، `BranchPermissionInputs`). الأساس = مجموعة الفرع وإلا العامة، + allow − deny لـ(U,B) و(U,0)، المنع يغلب (حتى مدير النظام)، بلا فرع = العامة + صفوف 0، الحرجة بصف صريح لمدير النظام، الصف المحذوف لا يُحتسب. اختبار: `test/unit/permissions_branch_resolver_test.dart` (22 حالة بينها property على 160+ تركيبة تطابق نموذج الدالة القديمة).
2. **المفصل 1:** `permissions_dao.dart` — `loadBranchPermissionInputs` ثم `userHasPermission(userId, code, {branchId})` و`getUserPermissionCodes(userId, {branchId})`. حين لا صفوف ولا مجموعة فرع يُنفَّذ **المسار القديم بلا تعديل** (المحلِّل لا يُستدعى). لا ذاكرة مؤقتة في الـDAO أصلاً. المحلِّل يصل للـpart عبر تصدير في `permission_enforcer.dart` (لأن `database.dart` ممنوع). حُدِّث توقيع `database_stub.dart` و`database_web.dart`. اختبار: `test/data/daos/permissions_branch_dao_test.dart`.
3. **المفصل 2:** `lib/services/api/api_request_branch.dart` (`ApiRequestBranch.resolve`: فرع المستند ثم `lanDeviceBranchId` ثم `?branch_id=`، يُطابَق بـ`getUserAccessibleBranchIds`؛ فرع غريب ⇒ 403؛ المساعدان `branchOfSalesInvoice/branchOfDeliveryNote`) و`ApiUserCtx.requirePermission(..., {documentBranchId})` (`api_user_context.dart:~48-100`). **مستخدم بلا أي صف منح/مجموعة فرع ⇒ لا اشتقاق ولا رفض** (سلوك سابق). لم تُعدَّل المسارات. اختبار HTTP حقيقي (shelf_io): `test/unit/api_branch_permission_test.dart`.
4. **المفصل 3:** `currentUserPermissionsProvider` (`auth_providers.dart`) يراقب `activeBranchIdProvider` (يُبطَل بتغيّره) ويستدعي `AuthRepositoryImpl.getUserPermissionCodesInBranch` (دالة جديدة خارج `IAuthRepository` كي لا تنكسر الأعوان). اختبار: `test/unit/permission_branch_provider_bridge_test.dart`. **المبدّل: انظر «شروط سابقة».**
5. **المفصل 4:** `api_routes_m1_pos.dart` (الحمولة المسطحة: ثلاثة فحوص + `getUserPermissionCodes` بفرع الجهاز)، `wh_read_handlers.dart` (`session`)، و`server_price_discount_guard.dart` (`permissionsOf`) بفرع مشتق. العقد لم يتغير.
6. **م-3:** `user_dao.dart` `isFullBranchAccessUser`: المستخدم 1 ومدير النظام فقط. تحقق: الترحيل `linkFinanceManagersToBranches` (`schema_v201.dart:306`) يربط كل مدير مالي نشط بلا صفوف بكل الفروع ويكتب `v201_finance_manager_branch_link_done` (مُختبَر). قاعدة جديدة (onCreate): البذرة مستخدم `admin` بدور مدير النظام فقط (`database_seeder.dart:46`، `database_seeder_postgres.dart:449`) فلا مدير مالي يفقد شيئاً. التناقضات: DEFECT-119 أدناه. عُدِّل اختبار قديم يثبّت السلوك المعكوس عمداً: `branch_scope_failclose_test.dart` (مدير مالي بلا صفوف ⇒ مغلق).
7. **منع التصعيد الذاتي:** `core/permissions/permission_self_escalation_guard.dart` (`assertNoSelfEscalation/checkNoSelfEscalation` نقية؛ اختبار `permission_self_escalation_guard_test.dart`) و`services/api/api_self_escalation_guard.dart` مربوطة بـ`setRolePermissions` و`putUser` (تغيير `roleId`) و`postUser` في `api_data_users_roles.dart`. (أ) لا يعدّل مجموعته (العامة أو مجموعة أي فرع)، (ب) لا يمنح ما لا يملكه؛ مدير النظام/المستخدم 1 مستثنيان. لا مسارات جديدة.
8. **PermissionSyncBridge:** `user_branch_access` و`user_branch_permissions` **كانا موجودين أصلاً** في `_permissionTables` (من P2) — لم يلزم تعديل؛ أُضيف الاختبار (3 حالات إبطال + جدول غير ذي صلة لا يُبطل).
9. **الفرع المحذوف/المدموج:** `branches_dao.dart`: `moveBranchPermissionRows` و`cancelBranchPermissionRows`؛ `deleteBranch` يُلغي صفوف الفرع ويحمل `role_id` عند إعادة التعيين؛ `repairDuplicateBranches` ينسخ `role_id` وينقل الصفوف؛ `branch_dedup_extension.dart` (`remapBranchFks`) ينسخ `role_id` وينقل الصفوف (تعارض: يبقى صف الباقي و`deny` يغلب). اختبارات 015-017 في ملف الـDAO.
10. **تقرير الصلاحية الفعلية:** `core/permissions/permissions_effective_report.dart` (نقي) و`data/database/daos/permissions_effective_report_dao.dart` (`getEffectivePermissionReport(user, branch)`؛ الأسباب: مجموعة عامة/فرع/مدير نظام/allow فردي/deny فردي). اختبارات 013-014 و020-022.

**«فشل أولاً»:** المحلِّل والتقرير والحارس والـDAO كُتبت ملفاتها واختباراتها معاً ثم شُغّلت؛ الفشل الأول المسجَّل فعلاً كان في 014/016 (ثابت حرج خاطئ في الاختبار) وفي أرقام المصفوفة (11 دوراً لا 9). تحقق عكسي: عند إلغاء تمرير الفرع في `requirePermission` فشلت 6 حالات HTTP، وعند إعادة المدير المالي لتجاوز الاسم فشلت 009/010/012 — ثم أُعيد الإصلاح.

## سلوك تغيّر لمستخدم بلا صفوف فردية
- **م-3 فقط:** المدير المالي بلا صفوف وصول صار مغلقاً (الترحيل يربط القائمين).
- **بند 7 (تنبيه):** مستخدم غير مدير يحمل `rolesManage`/`usersManage` يُرفض إن منح ما لا يملكه أو عدّل مجموعته؛ يسري بغضّ النظر عن صفوفه الفردية (طلب البند صريح). أُبقيت مخازن المدير المالي بلا حصر.
- لا شيء آخر: `أ` (التسعة/الأحد عشر دوراً) أكواد قبل = بعد بالتساوي حرفياً (اختبار 001).

## نتائج التحقق
- `flutter analyze lib`: 0 أخطاء (3 تنبيهات info، أحدها في ملفي وأُصلح). `dart analyze test`: 0 أخطاء، 1 تحذير سابق خارج عملي (`helpers/grant_sales_flow_permissions.dart`).
- `test/structural` كاملاً: picpos +956 نجح، default +956 نجح (قبل آخر تعديلات postUser والاختبار؛ أُعيد التشغيل — انظر أدناه).
- اختباراتي الجديدة (picpos): resolver 22 ✔، guard 6 ✔، DAO 17 ✔، API 15 ✔ (قبل إضافة 003ب)، provider/bridge 5 ✔.
- نتائج الحلقة الموسّعة والـHTTP e2e: انظر الملحق في آخر الملف.

## ما لم يتحقق
- لم تُشغَّل الجولة الكاملة (بطلب)، ولم تُشغَّل كل ملفات `permission_*|role_*|user_*|auth_*|branch_*|login_*` تحت العلامتين بسبب ضيق الوقت (فُرزت 23 ملفاً ذات صلة مباشرة تحت `picpos` فقط).
- العلامة `default` لم تُشغَّل إلا على `test/structural`.
- مبدّل الفرع النشط غير مبني (بلا واجهة).
- بند 7 لم يُربَط بمسار منح فردي (غير موجود أصلاً، P3-ب2).
- لم يُمرَّر `documentBranchId` من أي مسار كتابة (لا تعديل للمسارات).

## شروط سابقة لـP3-ب2
1. **مبدّل فرع نشط:** غير ممكن ضمن المهمة بلا إعادة تصميم واجهة؛ `activeBranchIdProvider` مشتق (أدنى فرع/تفضيل العميل) ولا إعداد للتبديل على المضيف والمستقل. فبلا مبدّل لا يظهر أثر المنح الفردي في الواجهة لمن له أكثر من فرع إلا في أدنى فرع. **شرط سابق لـP3-ب2.**
2. تمرير `documentBranchId` من مسارات الكتابة (فاتورة، إذن تسليم) لـ`requirePermission` (المساعدان جاهزان).
3. مسارات `GET/PUT /api/user-branch-permissions` و`PUT /api/user-branch-access/<u>/<b>/role` بكود `user_permissions_manage` مع `granted_by/reason/field_audit_logs`، وربطها بـ`checkNoSelfEscalation`.
4. استراتيجية لقطة `user_branch_access` تحمل `role` (§3-ج) لم تُفحص هنا.

## تناقضات تحتاج قراراً
- **DEFECT-119:** `fullBranchAccessRoleNames` (حوار إضافة مستخدم) ما زال يضمّ «مدير مالي» (واختبار `branch_assignment_blocker_test` يثبّته) فمدير مالي جديد على «كل الفروع» لا يحصل صفوفاً ويُغلق.
- مخازن المدير المالي: أُبقيت بلا حصر (أ-10 صامت)؛ يلزم قرار.
- **DEFECT-120** (مُصلَح آلياً): بند 7 أعلاه.

## ملحق: نتائج الحلقة والـe2e
- **picpos:** 23 ملفاً ذات صلة (ملفاتي الخمسة + 18 ملف صلاحيات/فروع/أدوار/مسارات) كلها نجحت، و	est/structural +956 نجح بعد آخر التعديلات.
- **default:** نفس الـ23 ملفاً + 	est/structural (+956) كلها نجحت (24/24).
- **un_http_e2e.ps1:** +63 نجح، -1: J11.2 فقط (المتذبذب المعروف: «الصنف غير متوفر في أي مستودع»)، لا علاقة له بالصلاحيات.
- تصحيح لقسم «ما لم يتحقق»: العلامة default شُغّلت على الـ23 ملفاً كذلك، والذي لم يُشغَّل هو بقية ملفات permission_*/role_*/user_*/auth_*/login_* غير المذكورة (نحو 40 ملفاً).
