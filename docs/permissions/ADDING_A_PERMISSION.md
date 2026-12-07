# إضافة صلاحية جديدة

**المصدر الوحيد هو السجل المركزي** `packages/picpos_permissions` (ملفات `lib/src/data/permission_entries_*.dart`). ملفات `lib/core/permissions/permission_codes.dart` و`permission_master_entries_mid.dart` **مولَّدة** من السجل: لا تُعدَّل يدوياً (يفشل `perm_registry_generated_in_sync_test`).

## الخطوات

1. **السجل:** أضف `PermissionEntry` في آخر `permission_entries_N.dart` (أو ملف جديد يُضاف إلى `permission_entries.dart`):
   - `key`: رقم المصفوفة (`M09.01.03`) إن وُجد، وإلا `UNMAPPED.<n>` التالي الحر. **لا يُعاد استعمال رقم متقاعد أبداً.**
   - `legacyCode`: الرمز المخزَّن فعلاً (`pos_discount`)، فريد. **القيمة المخزَّنة لا تتغير** (إعادة التسمية دفعة منفصلة).
   - `ownerClass: 'PermissionCodes'` و`dartName` (اسم الثابت)، `nameAr`/`nameEn`/`category`، و`doc` (اختياري).
   - `masterOrder`: التالي في آخر القائمة (الأرقام متصلة بلا فجوات وتحدد ترتيب `masterList`).
   - `critical: true` فقط لعملية مالية حرجة؛ `nonToggleableReason` + `nonToggleableOrder` فقط لرمز بلا إنفاذ ممكن.
2. **التوليد:** `dart run tool/gen_permission_codes.dart` من جذر المشروع. يكتب الثوابت و`masterList` و`nonToggleable` و`criticalFinancialOps` و`categoryNames`، و`Perm.x` في الحزمة (`packages/picpos_permissions/lib/src/perm.dart`) للخادم السحابي والهواتف و`picpos_api_client` و`tool/`. تحقق بلا كتابة: `--check`.
3. **الإنفاذ:** احرس الزر بـ`PermissionGuard(permission: PermissionCodes.x)`، وإن كان يكتب فأضف `requirePermission(…, PermissionCodes.x)` في معالج المضيف. لا قيمة حرفية جديدة للرمز في أي مكان: `PermissionCodes.x` داخل `lib/`، و`Perm.x` (`import 'package:picpos_permissions/picpos_permissions.dart'`) في `server/` و`mobile_*/` و`packages/picpos_api_client` و`tool/`. يحرس ذلك `test/structural/permission_literal_guard_test.dart` (سقف لا يُرفع إلا بقرار؛ المتجانسات والاستثناءات التاريخية مسماة فيه بسبب لكل ملف).
4. **المنح:** اترك الأدوار فارغة. الرمز الجديد يُمنح تلقائياً لـ`مدير النظام` وحده عبر `syncAllPermissions` (قرار «الجديدة ممنوعة افتراضياً لغير مدير النظام»). إن أردت منحاً افتراضياً لدور فعدّل `role_grant_matrix.dart` (ما زال يدوياً في الدفعة 2) — **وهذا يغيّر بصمة المصفوفة فيُعاد المنح عند كل عميل**: قرار مالك لا إصلاح جانبي، ويُحدَّث الرقم الذهبي في `perm_registry_grant_fingerprint_test.dart` عن قصد.
5. **الاختبارات** (تفشل حتى تُستوفى الخطوات): `perm_registry_generated_in_sync_test` (المولَّد مطابق)، `perm_registry_shape_test` (تفرّد وصيغة؛ حدِّث اللقطة عن قصد)، `perm_registry_equivalence_test`، و`pre_gen_permission_codes_freeze_test`. الأخير **يمنع الإضافة** أثناء نافذة التوليد (يُرفع بقرار بعد إغلاقها).
6. **غير الموجود في السجل:** `knownUnenforced` يدوي في `permission_enforcement_registry.dart`؛ إن كان الرمز بلا إنفاذ بعد فسجّله هناك بسبب.

## ممنوع
- تعديل `permission_codes.dart` أو `permission_master_entries_mid.dart` يدوياً.
- كتابة قيمة الرمز حرفياً خارج السجل والملفات المولَّدة.
- تشغيل `build_runner` لهذا الغرض: المولِّد Dart عادي.
- كتابة قيمة رمز حرفياً في `lib/` أو `server/` أو `mobile*/` أو `picpos_api_client` أو `tool/` (يفشل حارس القيم الحرفية).
