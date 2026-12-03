# تحليل فجوة مصفوفة الصلاحيات (ملفا الشركة 3-12-2026) مقابل الكود

> المنفِّذ: Avalon. نوع العمل: تحليل قراءة فقط. خط الأساس: commit `cf624889`.
> الأصول الحَكَم: `D:\qa\replies_03_12\Matrices.txt` و`D:\qa\replies_03_12\Detailed_matrix.txt`.
> السكربتات المؤقتة والمخرجات الخام: `D:\qa\perm_map\`.
> الوسم [لم أتحقق] يعني حكماً لم يُتحقق منه بقراءة مباشرة.

الحالة: مكتملة.

## 0. الخلاصة التنفيذية
1. **النظام الحالي أقرب إلى المطلوب مما يوحي به الرقمان 578 مقابل 272:**
   - 279 رمزاً فعلياً، لا 272 (§1-أ).
   - تخصيص فردي لكل مستخدم ولكل فرع **موجود** منذ v201، ويُفرض على الخادم.
   - حارس واجهة يملك أصلاً حالات الإخفاء والتعطيل والموافقة.
   - بوابة صلاحية على كل كتابة في المضيف.
2. **الفجوات الحقيقية خمس:**
   - (أ) «معطّل» مقابل «مخفي» يختاره المطوّر في الكود لا المدير.
   - (ب) التخصيص الفردي منح/منع فقط.
   - (ج) نحو 400–580 إجراء أعمال حياً بلا حارس على مستوى الزر. أغلبها محمي بحراسة الشاشة أو الخادم، لكن **لا يُتحكم فيه مستقلاً**.
   - (د) لا رمز دخول لكل شاشة ولا لكل تقرير، ولا آلية عامة للحقول والأعمدة الحساسة.
   - (هـ) القراءة وتطبيق المندوب السحابي بلا رموز.
3. **ثغرة أمنية قائمة تُعالج فوراً:** المنح «المشروط بموافقة» يُفرض في الواجهة فقط. الخادم يتجاهل `grantMode` ([permissions_dao.dart:117-131](<lib/data/database/daos/permissions_dao.dart#L117-L131>))، والنمط لا يعبر السلك ([auth_repository_impl.dart:556-561](<lib/data/repositories/auth_repository_impl.dart#L556-L561>)).
4. **مطابقة الـ578** (تقديرية بمعايرة يدوية، §4):
   - نحو 130 لها رمز مكافئ.
   - نحو 275 محروسة برمز أعم، وتحتاج رمزاً مستقلاً.
   - نحو 170 بلا رمز، وبعضها ميزات غير مبنية كبطاقات الهدايا والحجوزات المتقاعدة.
   - وبالمقابل نحو 70–85 رمزاً قائماً لم تذكرها المصفوفة.
   - **فالحصر الفعلي يجب أن يُولّد من الكود لا من المصفوفة.**
5. **آلية الشمولية:** ترقية `masterList` إلى سجل إجراءات نوعي يستوعب السجلات المتفرقة، مع اختبار بنيوي «لا زر بلا صلاحية» بسقف لكل ملف «يتقلص ولا يكبر»، ووسوم إعفاء صريحة. لا إعادة تسمية للرموز، فخط الأساس 191 وتوافق عميل 200 سليمان.
6. **الأثر:**
   - **لا جدول جديد في 202**، بشرط حسم «تعدد المجموعات» و«الوحدة لكل فرع» قبل التوليد.
   - موجة «الصلاحيات الكاملة» بـ**25–45 جلسة** في أربع مراحل: ص-0 أمني فوري، وص-1 يندمج مع ن-2 قبل «المطاعم 1»، وص-2 وص-3 متدحرجان.
   - تعارضات تحتاج قراراً: الحجوزات، وM05/M06/M09/M22–26 «خ»، و«دون منح تلقائي» مقابل `syncAllPermissions`، وفروع بأنظمة مختلفة.

## 1. نظام الصلاحيات الحالي بالضبط

### 1-أ. الرموز: كم رمزاً بالضبط؟ (قيس بسكربت `D:\qa\perm_map\master_all.py`)
- [permission_codes.dart](<lib/core/permissions/permission_codes.dart>) فيه **273** `static const String`. منها 3 ليست رموز صلاحيات: `'cond:'` ([:1005](<lib/core/permissions/permission_codes.dart#L1005>)) و`'allow'` و`'conditional'` (أنماط منح). فالصافي **270 رمزاً** في `PermissionCodes`.
- القائمة الحاكمة هي `masterList` ([:1137](<lib/core/permissions/permission_codes.dart#L1137>)): 225 مدخلاً محلياً، تُضاف إليها خمس قوائم بالـspread: `einvoicingToNavigationPermissionEntries` بـ29 ([permission_master_entries_mid.dart:7](<lib/core/permissions/permission_master_entries_mid.dart#L7>))، و`v201PermissionEntries` بـ17 ([permission_master_entries_v201.dart:9](<lib/core/permissions/permission_master_entries_v201.dart#L9>))، و`fiscalClosePermissionEntries` بـ2 ([fiscal_permission_codes.dart:12](<lib/core/permissions/fiscal_permission_codes.dart#L12>))، و`warehouseMobilePermissionEntries` بـ5 ([warehouse_permission_codes.dart:35](<lib/core/permissions/warehouse_permission_codes.dart#L35>))، و`mirrorConsolePermissionEntries` بـ1 ([mirror_permission_codes.dart:19](<lib/core/permissions/mirror_permission_codes.dart#L19>)).
- **الإجمالي المقيس: 279 رمزاً مميزاً في `masterList`** (بلا تكرار)، موزعة على **30 فئة**. أكبرها: `pos` 58، `sales` 26، `products` 16، `hr` 15، `reports` 15. هناك 9 رموز معرّفة خارج `PermissionCodes`، منها `approve_high_value_return` وأكواد المستودع والإقفال المالي. **الرقم 272 في الملخص قريب لكنه غير دقيق.** في هذه الوثيقة: «الرموز الفعلية» = 279 رمزاً.
- لا يوجد ترقيم هرمي (وحدة/شاشة/إجراء). الاسم snake_case ببادئة فئة، مثل `pos_discount` ([:23](<lib/core/permissions/permission_codes.dart#L23>)). اسم الفئة العربي في `categoryNames` ([:1993](<lib/core/permissions/permission_codes.dart#L1993>)، 30 فئة). [permission_categories.dart](<lib/core/permissions/permission_categories.dart>) يعطي 11 فئة عرض فقط، بتسميات عربية ([:15](<lib/core/permissions/permission_categories.dart#L15>)).
- مجموعات خاصة:
  - `criticalFinancialOps`: **7 رموز** ([:1014-1024](<lib/core/permissions/permission_codes.dart#L1014-L1024>)). لا يتجاوزها مدير النظام.
  - `nonToggleable`: **42 رمزاً** مع سبب لكل منها ([:1049-1129](<lib/core/permissions/permission_codes.dart#L1049-L1129>)). هي مكررة اسمياً، أو ميزتها غير مبنية، أو أثر داخلي. **تُستبعد من شاشة المصفوفة.** لا يوجد ملف مستقل باسم `permission_nontoggleable_registry.dart`. الاختبار وحده يحمل هذا الاسم ([:1048](<lib/core/permissions/permission_codes.dart#L1048>)).
  - `PermissionEnforcementRegistry.knownUnenforced` ([permission_enforcement_registry.dart:30](<lib/core/permissions/permission_enforcement_registry.dart#L30>)): قائمة «تتقلص ولا تكبر» للرموز التي لم تُفرض بعد ([:22-24](<lib/core/permissions/permission_enforcement_registry.dart#L22-L24>)). تضم أيضاً `kV201UnenforcedPermissionCodes` ([permission_master_entries_v201.dart:108-126](<lib/core/permissions/permission_master_entries_v201.dart#L108-L126>)). الضامن هو `permission_enforcement_coverage_test`: يفشل إن أضيف رمز إلى `masterList` بلا فرض وبلا قيد في أحد السجلين.

### 1-ب. الجداول والحل (resolution)
- `Roles` ([auth_tables.dart:8](<lib/data/database/tables/auth_tables.dart#L8>)) و`Permissions` ([:23](<lib/data/database/tables/auth_tables.dart#L23>)): رمز واسم وفئة.
- `RolePermissions` ([:31](<lib/data/database/tables/auth_tables.dart#L31>)): له عمود `grantMode` قيمته `allow` أو `conditional` ([:54](<lib/data/database/tables/auth_tables.dart#L54>)). المفتاح هو (دور، صلاحية) ([:57](<lib/data/database/tables/auth_tables.dart#L57>)).
- للمستخدم **دور واحد** فقط: `Users.roleId` ([:71](<lib/data/database/tables/auth_tables.dart#L71>)). يمكن تغيير الدور لكل فرع عبر `UserBranchAccess.roleId` ([:106](<lib/data/database/tables/auth_tables.dart#L106>)).
- **التخصيص لكل مستخدم موجود فعلاً منذ v201:** جدول `UserBranchPermissions` ([user_branch_permission_tables.dart:15-39](<lib/data/database/tables/user_branch_permission_tables.dart#L15-L39>)). أعمدته: `userId` و`branchId` (القيمة 0 = كل الفروع، [:20](<lib/data/database/tables/user_branch_permission_tables.dart#L20>)) و`permissionCode` ([:23](<lib/data/database/tables/user_branch_permission_tables.dart#L23>)) و`effect` بقيمة `allow` أو `deny` ([:26](<lib/data/database/tables/user_branch_permission_tables.dart#L26>)). **المنع يغلب** ([permissions_branch_resolver.dart:9](<lib/core/permissions/permissions_branch_resolver.dart#L9>)).
- مسار الحل:
  - `userHasPermission` ([permissions_dao.dart:278-324](<lib/data/database/daos/permissions_dao.dart#L278-L324>)) يحمّل المنح الفردية ودور الفرع (`loadBranchPermissionInputs`، [:220-246](<lib/data/database/daos/permissions_dao.dart#L220-L246>)). إن لم يجدها، يعود إلى دور المستخدم.
  - دور `مدير النظام` يتجاوز كل شيء عدا الرموز الحرجة ([:211-215](<lib/data/database/daos/permissions_dao.dart#L211-L215>) و[:311-318](<lib/data/database/daos/permissions_dao.dart#L311-L318>)).
  - قائمة رموز المستخدم في الواجهة تأتي من `currentUserPermissionsProvider` ([auth_providers.dart:565-586](<lib/data/providers/auth_providers.dart#L565-L586>))، ويحسبها `getUserPermissionCodes` ([permissions_dao.dart:329](<lib/data/database/daos/permissions_dao.dart#L329>)).
- `syncAllPermissions()` ([permissions_dao.dart:559](<lib/data/database/daos/permissions_dao.dart#L559>)) يدرج كل رموز `masterList` الناقصة عند كل إقلاع، ويمنحها لدور `مدير النظام`. يُستدعى من [database_startup.dart:1478](<lib/data/database/database_startup.dart#L1478>).
- `RoleGrantMatrix.defaultGrants` ([role_grant_matrix.dart:56](<lib/core/permissions/role_grant_matrix.dart#L56>)) يحدد المنح الافتراضية لكل دور باسمه العربي. يستعمله `RoleGrantPreflightService` لإصلاح المنح الناقصة ذاتياً.

### 1-ج. الحارس في الواجهة: كم حالة؟
- قيس بسكربت على `lib/`: `PermissionGuard` في **254 موضعاً عبر 111 ملفاً**. وفي `lib/presentation` وحدها 241 موضعاً في 105 ملفات، كما ورد في الطلب.
- معاملات الباني ([permission_guard.dart:142-153](<lib/presentation/widgets/permission_guard.dart#L142-L153>)): `permission` و`fallback` و`showDisabled` و`allOf`/`anyOf` و`allowManagerOverride` و`actionName` و`onGranted`.
- **النتائج الممكنة أربع، والمطوّر هو من يختارها في الكود، لا المدير:**
  1. **مسموح:** يُعرض الزر كما هو ([:221-223](<lib/presentation/widgets/permission_guard.dart#L221-L223>)).
  2. **مشروط بموافقة:** يُعرض الزر، ويفتح نافذة موافقة المدير عند الضغط. يحدث هذا مع `allowManagerOverride` أو منح `conditional` ([:227-237](<lib/presentation/widgets/permission_guard.dart#L227-L237>)).
  3. **معطّل:** يحدث فقط إذا كتب المطوّر `showDisabled: true` ([:239-241](<lib/presentation/widgets/permission_guard.dart#L239-L241>)).
  4. **مخفي:** هو السلوك الافتراضي، أو يُعرض بديل مموّه `fallback` ([:243](<lib/presentation/widgets/permission_guard.dart#L243>)).
- تقدير بسكربت (نافذة 600 حرف بعد كل حارس، تقريبي): `showDisabled: true` في نحو **5** مواضع فقط، و`allowManagerOverride: true` في نحو 149، و`fallback:` في نحو 40.
- **الخلاصة:** «معطّل» مقابل «مخفي» قرار ثابت في الكود لكل زر. لا تحدده قاعدة البيانات، ولا يضبطه المدير لكل مستخدم.
- قبل أول قراءة للصلاحيات يفشل الحارس **مغلقاً** ([:204-210](<lib/presentation/widgets/permission_guard.dart#L204-L210>)).
- أدوات مساندة:
  - `PermissionMaskedText` ([:22](<lib/presentation/widgets/permission_guard.dart#L22>)): يخفي الأرقام بـ`••••`، ويُستعمل في 9 مواضع.
  - `ensurePermission` ([:645-672](<lib/presentation/widgets/permission_guard.dart#L645-L672>)): يُستعمل في 24 موضعاً عبر 18 ملفاً.
  - `requestManagerApproval` ([:591-610](<lib/presentation/widgets/permission_guard.dart#L591-L610>)): يُستعمل في 24 موضعاً عبر 14 ملفاً.
- يكتب الاعتماد سجل تدقيق `manager_approval` ([manager_approval_provider.dart:33-48](<lib/data/providers/manager_approval_provider.dart#L33-L48>)). في وضع العميل يمر عبر الخادم `/api/approvals/grant` ([:19-21](<lib/data/providers/manager_approval_provider.dart#L19-L21>)).
- **حراسة الدخول للشاشة مستقلة عن الأزرار:** `screenPermissionMap` ([auth_providers.dart:996-1092](<lib/data/providers/auth_providers.dart#L996-L1092>)) يحوي **67 مدخلاً** مقابل **101 قيمة** في `enum ScreenId` ([screen_id.dart:26](<lib/core/navigation/screen_id.dart#L26>)). الشاشات غير المدرجة تُحسم بكود مدخل التنقل ([screen_visibility.dart:18](<lib/core/permissions/screen_visibility.dart#L18>)).

### 1-د. شاشة الإدارة الحية في PicPos: ماذا تتيح فعلاً؟
- تُفتح من [settings_picpos_tiles.dart:58](<lib/presentation/settings_picpos/screens/settings_picpos_tiles.dart#L58>) ومن الويب [web_settings_screen.dart:50](<lib/web/web_settings_screen.dart#L50>).
- **الضبط لكل دور فقط:** الأدوار أعمدة والصلاحيات صفوف ([permissions_matrix_picpos.dart:6](<lib/presentation/settings_picpos/widgets/permissions_matrix_picpos.dart#L6>)). التغيير يسري على كل مستخدمي الدور ([:844](<lib/presentation/settings_picpos/widgets/permissions_matrix_picpos.dart#L844>)). الشاشة لا تنشئ أدواراً ولا تسند مستخدمين.
- **ثلاث حالات للخلية، وليست حالات الشركة:** ممنوع (لا صف)، ومسموح (`allow`)، ومشروط بموافقة (`conditional`) ([:86-96](<lib/presentation/settings_picpos/widgets/permissions_matrix_picpos.dart#L86-L96>)). الضغط يدور بينها بالترتيب ([:201-217](<lib/presentation/settings_picpos/widgets/permissions_matrix_picpos.dart#L201-L217>)).
- الرموز غير القابلة للتبديل لا تظهر أصلاً ([:37-40](<lib/presentation/settings_picpos/widgets/permissions_matrix_picpos.dart#L37-L40>) و[:164-166](<lib/presentation/settings_picpos/widgets/permissions_matrix_picpos.dart#L164-L166>)). التجميع حسب الفئة ([:168-186](<lib/presentation/settings_picpos/widgets/permissions_matrix_picpos.dart#L168-L186>)).
- الحفظ عبر `setRolePermissions` ([auth_repository_impl.dart:496](<lib/data/repositories/auth_repository_impl.dart#L496>)). فيه عيبان:
  - **ثغرة قائمة:** نمط `conditional` لا يصل إلى الخادم ولا إلى الأجهزة الأخرى، والكود يسميه «بند مفتوح» ([:556-561](<lib/data/repositories/auth_repository_impl.dart#L556-L561>)).
  - **لا سجل تدقيق** لتغيير مصفوفة الأدوار في الواجهة ولا في `setRolePermissions` ([permissions_dao.dart:179-205](<lib/data/database/daos/permissions_dao.dart#L179-L205>)). [لم أتحقق] من فرع الخادم بعد السطر 563.
- **التخصيص الفردي له شاشة منفصلة:** تُفتح من إدارة المستخدمين ([users_management_picpos_screen.dart:535](<lib/presentation/users_picpos/screens/users_management_picpos_screen.dart#L535>)). تحرسها `user_permissions_manage` ([user_branch_permissions_entry.dart:13-14](<lib/presentation/user_branch_permissions/user_branch_permissions_entry.dart#L13-L14>)). الحالات فيها منح أو منع لكل مستخدم ولكل فرع ([permission_code_list.dart:299-300](<lib/presentation/user_branch_permissions/widgets/permission_code_list.dart#L299-L300>))، ويُطلب سبب لكل منحة ([user_branch_permissions_screen.dart:83-123](<lib/presentation/user_branch_permissions/screens/user_branch_permissions_screen.dart#L83-L123>)).
- الشاشات القديمة تبدو ميتة بلا مستورد، وهذا [لم أتحقق] منه بمسارات نصية:
  - `PermissionsManagementWidget`: مستدعاه الوحيد [settings_screen.dart:618](<lib/presentation/screens/settings_screen.dart#L618>)، و`SettingsScreen` لا يُبنى في أي مكان.
  - `RoleManagementScreen` و`EnhancedRoleManagementScreen`.

### 1-هـ. الفرض على الخادم
- **المضيف (`lib/services/api`):** البوابة هي `ApiUserCtx.requirePermission(request, db, code)` ([api_user_context.dart:49-107](<lib/services/api/api_user_context.dart#L49-L107>)). تمر بهذه الخطوات:
  1. تتحقق من جلسة موقّعة، وإلا 401 ([:66-77](<lib/services/api/api_user_context.dart#L66-L77>)).
  2. تتحقق من أن المستخدم حي ([:80](<lib/services/api/api_user_context.dart#L80>)).
  3. تحسم نطاق الفرع ([:91-93](<lib/services/api/api_user_context.dart#L91-L93>)).
  4. تستدعي `db.userHasPermission`، وهو يحترم المنح الفردية ([:94](<lib/services/api/api_user_context.dart#L94>)).
  5. تقبل إثبات موافقة موقّعاً `X-Approval-Proof` ([:98-99](<lib/services/api/api_user_context.dart#L98-L99>)). وإلا 403.
- قيس: `requirePermission(` في **163 موضعاً عبر 37 ملفاً**.
- الجهاز: `Bearer` + `X-Device-Id`، و`LanDeviceRoutePolicy` يقيّد المسارات بنوع الجهاز ([api_auth_middleware.dart:348-368](<lib/services/api/api_auth_middleware.dart#L348-L368>)).
- **ضامن بنيوي:** [api_handler_perm_gate_grep_test.dart](<test/unit/api_handler_perm_gate_grep_test.dart>) فحص نصي لـ**10 ملفات** فقط ([:28-44](<test/unit/api_handler_perm_gate_grep_test.dart#L28-L44>)):
  - كل معالج `Future<Response>` غير `get*` يجب أن يحتوي `requirePermission(` أو `_m1PosScope(`/`_m1ShiftScope(` ([:144-146](<test/unit/api_handler_perm_gate_grep_test.dart#L144-L146>))، أو وسم `// EXEMPT-PER-USER:` ([:98](<test/unit/api_handler_perm_gate_grep_test.dart#L98>)).
  - المعالجات `get*` مستثناة عمداً ([:127-133](<test/unit/api_handler_perm_gate_grep_test.dart#L127-L133>)).
  - قائمة الإعفاء الصريحة فارغة ([:50-53](<test/unit/api_handler_perm_gate_grep_test.dart#L50-L53>)).
  - في `lib/services/api` **11 وسم إعفاء**: مصافحة، كلمة المرور، الإقران، الضيف، وغيرها. بعضها في ملفات لا يمسحها الاختبار.
- **لا يوجد `sync/push` عام على المضيف.** الموجود: heartbeat وpull وtime فقط ([api_routes_auth_public.dart:29-38](<lib/services/api/routes/api_routes_auth_public.dart#L29-L38>)). الكتابة تمر عبر مسارات المجال المحروسة.
- **الخادم السحابي `server/`** (Dart shelf + postgres):
  - `POST /mobile/sync/push` ([app.dart:137-146](<server/lib/src/http/app.dart#L137-L146>)) يفحص الجهاز (`allowRevoked: true`) والجلسة والنطاق التجاري ([sync_service.dart:553-586](<server/lib/src/service/sync_service.dart#L553-L586>)). **لا يفحص رمز صلاحية لكل مستند.**
  - رموز الصلاحيات لا تُفحص إلا لأوامر الإدارة ([admin_commands.dart:121-131](<server/lib/src/service/admin_commands.dart#L121-L131>)).

**الخلاصة:** النظام اليوم «دور + منح أو منع فردي لكل فرع + منح مشروط بموافقة»، بـ279 رمزاً من مستوى ميزة أو شاشة، ويُفرض على كل كتابة في المضيف. الشكل المرئي (مخفي أو معطّل) يثبّته المطوّر في الكود، والمدير لا يضبطه.

## 2. الفجوات مقابل المتطلبات الخمسة

| المتطلب | الحكم | الكلفة (جلسات) |
|---|---|---|
| (أ) ثلاث حالات لكل إجراء | **جزئي** | 3–5 |
| (ب) التخصيص لكل مستخدم | **موجود جزئياً** (منح/منع فقط) | 1–3 |
| (ج) صلاحية لكل زر/إجراء | **جزئي** (279 رمزاً من مستوى ميزة؛ مئات الأزرار بلا حارس زر) | 12–24 |
| (د) دخول الوحدة/الشاشة + الحقول الحساسة والتقارير | **جزئي** | 4–7 |
| (هـ) المنع بأي طريق وصول | **جزئي** (كتابات المضيف نعم؛ القراءة والسحابة والمشروط لا) | 4–8 |

### (أ) ثلاث حالات (مفعّل/معطّل/مخفي): جزئي
- **الموجود:** الحالات المرئية الأربع مبنية في `PermissionGuard`: مسموح ([:221](<lib/presentation/widgets/permission_guard.dart#L221>))، ومشروط بموافقة ([:227](<lib/presentation/widgets/permission_guard.dart#L227>))، ومعطّل ([:239](<lib/presentation/widgets/permission_guard.dart#L239>))، ومخفي ([:243](<lib/presentation/widgets/permission_guard.dart#L243>)). البيانات فيها منح الدور `allow`/`conditional` ([auth_tables.dart:54](<lib/data/database/tables/auth_tables.dart#L54>)) ومنح المستخدم `allow`/`deny` ([user_branch_permission_tables.dart:26](<lib/data/database/tables/user_branch_permission_tables.dart#L26>)).
- **الفجوة:** الفرق بين «معطّل» و«مخفي» ثابت في الكود عبر `showDisabled`، ومستعمل في نحو 5 مواضع فقط (تقدير بسكربت). **المدير لا يختاره، لا لدور ولا لمستخدم.** في المصفوفة الحية: الرفض = غياب الصف ([permissions_matrix_picpos.dart:86-96](<lib/presentation/settings_picpos/widgets/permissions_matrix_picpos.dart#L86-L96>))، ولا قيمة تخزّن «اعرضه معطّلاً».
- **ما لا يلزم:** جدول جديد. العمودان `grant_mode` و`effect` نصيان **بلا CHECK** ([database.g.dart:136047](<lib/data/database/database.g.dart#L136047>) و[user_branch_permission_tables.dart:25](<lib/data/database/tables/user_branch_permission_tables.dart#L25>)). فقيمة جديدة مثل `disabled` لا تحتاج هجرة.
- **ما يلزم:**
  1. نقطة تغيير مركزية واحدة: يقرأ `PermissionGuard` علامة عرض من قائمة رموز المستخدم، بنفس نمط `cond:` ([permission_codes.dart:1005](<lib/core/permissions/permission_codes.dart#L1005>))، وتتغلب على `showDisabled`. **هذا وحده يجعل كل الحراس الـ254 تحترم اختيار المدير.**
  2. توسيع المحلّل `PermissionsBranchResolver` و`getUserPermissionCodes`.
  3. حالة رابعة في دورة النقر بالمصفوفة ([:201-217](<lib/presentation/settings_picpos/widgets/permissions_matrix_picpos.dart#L201-L217>)).
  4. **نقل النمط عبر السلك**: هو اليوم «بند مفتوح» ([auth_repository_impl.dart:556-561](<lib/data/repositories/auth_repository_impl.dart#L556-L561>)).
  5. حالة «معطّل» لمواضع `ensurePermission` التي ليست ودجت، مثل عناصر القوائم.
- **ملاحظة:** حالة «مشروط بموافقة» غير موجودة في نموذج الشركة. لا تُحذف؛ تُعرض «مفعّلاً بموافقة» (انظر §5).
- **الكلفة:** 3–5 جلسات (المحلّل والحارس والمصفوفة والسلك والاختبارات).

### (ب) التخصيص لكل مستخدم: موجود جزئياً
- **الموجود (v201):**
  - جدول `UserBranchPermissions` لكل (مستخدم، فرع، رمز) بقيمة `allow` أو `deny`، والمنع يغلب ([user_branch_permission_tables.dart:15-39](<lib/data/database/tables/user_branch_permission_tables.dart#L15-L39>)).
  - **يُفرض على الخادم:** `userHasPermission` يحمّل هذه الصفوف ([permissions_dao.dart:291](<lib/data/database/daos/permissions_dao.dart#L291>) و[:225-232](<lib/data/database/daos/permissions_dao.dart#L225-L232>)).
  - يُسحب بالمزامنة ([delta_pull_service.dart:94](<lib/services/delta_pull_service.dart#L94>)، [api_sync_pull_tables.dart:77](<lib/services/api/routes/api_sync_pull_tables.dart#L77>)).
  - يُكتب عبر مسار مضيف محروس `user_permissions_manage` (`api_user_permissions_handler.dart:41`).
  - له شاشة بسبب لكل منحة ([user_branch_permissions_screen.dart:83-123](<lib/presentation/user_branch_permissions/screens/user_branch_permissions_screen.dart#L83-L123>)).
  - «المجموعة» = الدور: دور واحد للمستخدم ([auth_tables.dart:71](<lib/data/database/tables/auth_tables.dart#L71>))، ويمكن تغييره لكل فرع ([:106](<lib/data/database/tables/auth_tables.dart#L106>)).
- **الفجوة:**
  - لا «معطّل/مخفي» ولا «مشروط» على مستوى المستخدم؛ حالتان فقط.
  - لا عضوية في أكثر من مجموعة.
  - شاشة المستخدم منفصلة عن المصفوفة، فلا عرض موحّد «حالة فعّالة = دور ± تخصيص».
  - الخادم السحابي يحمل قائمة صلاحيات JSONB منفصلة لمستخدمي لوحة الإدارة ([admin_service.dart:38-45](<server/lib/src/service/admin_service.dart#L38-L45>))، لا تتصل بهذا الجدول.
- **أثر على المخطط 202:** **لا جدول Drift جديد ولا جدول خام على المضيف** إن اكتُفي بتوسيع قيم `effect` بقيمة مثل `disable`. إن طُلبت عضوية متعددة في مجموعات فيلزم جدول ربط مستخدم↔دور جديد، وهو قرار يُحسم قبل التوليد.
- **أثر على التطبيقات:** تطبيق الكاشير `mobile_pos` يمر بمسارات المضيف المحروسة، فيرث التخصيص تلقائياً ([pos_session.dart:213](<mobile_pos/lib/session/pos_session.dart#L213>)). تطبيق المندوب السحابي لا يرثه (§2-هـ).
- **الكلفة:** 1–3 جلسات. إن طُلبت عضوية متعددة: +2–3.

### (ج) صلاحية لكل زر/إجراء: جزئي (القيس بسكربت)
- **الطريقة:** السكربتان `D:\qa\perm_map\reach.py` و`buttons.py`.
  - الملفات الحية = كل ملف في `lib/presentation` و`lib/web` يمكن الوصول إليه بالاستيراد من `lib/main.dart` و`lib/main_web_entry.dart`، وعددها **939 ملفاً** من 2643 في `lib`.
  - لم أعتمد `rows.json` لأنه يغطي 757 ملفاً مرشّحاً فقط، وقبل حذف الدفعة B1.
  - الوحدة المقيسة = **موضع معالج**: `onPressed:` أو `onTap:` أو `onSelected:` أو `onLongPress:` أو `onDoubleTap:`. هذا يلتقط الأزرار المخصّصة أيضاً، لا الأصناف القياسية فقط.
- **قواعد التصنيف:**
  - «محروس»: داخل نطاق `PermissionGuard`/`PermissionBuilder`/`PermissionMaskedText`، أو في جسمه أو جسم الدالة المحلية التي يستدعيها `ensurePermission`/`requestManagerApproval`/`hasPermission`/`PermissionCodes.`/`canX`.
  - «تمرير»: يمرّر `widget.onTap` إلى الأب، فلا يُعدّ مرتين.
  - «إغلاق/إلغاء»: `Navigator.pop` بلا كتابة، أو نص «إلغاء/إغلاق/رجوع/حسناً».
  - «تنقل/فتح»: `push` أو `showDialog`، فأزرار الحوار تُعدّ داخله.
  - «واجهة محلية»: `setState` أو منتقٍ أو تبديل عرض بلا فعل كتابة.

| الفئة | كل الملفات الحية (939) | مجلدات `*_picpos` + `lib/web` (494) |
|---|---|---|
| مواضع معالج كلها | 2553 | 1395 |
| محروس على مستوى الزر | **189** | **130** |
| إغلاق/إلغاء | 567 | 259 |
| تمرير إلى الأب | 266 | 149 |
| واجهة محلية | 260 | 150 |
| تنقل/فتح | 102 | 60 |
| `null` | 10 | 4 |
| **«إجراء» بلا حارس زر (خام)** | **1159** | **643** |

- **معايرة يدوية:** عيّنة عشوائية من 60 موضعاً «خاماً» (بذرة 7). نحو **40%** منها إجراءات أعمال حقيقية: حفظ أو حذف أو اعتماد أو تصدير أو تفعيل مستودع أو تحويل استلام أو تقديم طلب مطبخ أو إعادة ربط قيود. البقية منتقيات تاريخ ولوحة مفاتيح وخصائص محرر القوالب وتحرير أسطر نموذج.
  - أمثلة إجراء: حذف خطة عمولة [commission_plans_view.dart:108](<lib/presentation/hr_picpos/widgets/commission_plans_view.dart#L108>)، تفعيل/تعطيل مستودع [warehouse_card_picpos_screen.dart:177](<lib/presentation/warehouses_picpos/screens/warehouse_card_picpos_screen.dart#L177>)، تقديم الطلب في المطبخ [kitchen_display_screen.dart:610](<lib/presentation/kitchen/screens/kitchen_display_screen.dart#L610>)، تصدير تقرير المندوبين [rep_reports_picpos_screen.dart:342](<lib/presentation/reports_picpos/screens/rep_reports_picpos_screen.dart#L342>).
  - **التقدير:** نحو **400–580 إجراء أعمال** بلا حارس على مستوى الزر في الملفات الحية، منها نحو **225–320** في مجلدات PicPos.
- **تحفّظات تمنع قراءة الرقم «ثغرة»:**
  1. كثير منها داخل شاشة محروسة بالدخول (`screenPermissionMap`)، أو يُفرض على مستوى المستودع أو الخادم، مثل `PurchaseCostPolicy` في [permission_enforcement_registry.dart:53](<lib/core/permissions/permission_enforcement_registry.dart#L53>)، وكل كتابات المضيف في وضع العميل (§1-هـ). فالخطر الفعلي «غياب تحكم مستقل» لا «تنفيذ بلا صلاحية».
  2. الحارس في ملف أب لا يُرى من ملف الابن.
  3. 939 ملفاً «حياً بالاستيراد» تشمل شاشات UralCash ما زالت مستوردة ولا يصلها التنقل في PicPos؛ لذلك العمود الثاني أدق.
  4. الأعداد تقريبية بنمط نصي لا بمحلل Dart.
- **مقابل الشركة:** 578 إجراء في المصفوفة مقابل 279 رمزاً، لكن المطابقة في §4 تُظهر أن المسألة ليست عدداً فقط.
- **الكلفة:**
  - جرد نهائي بمفتاح لكل موضع وتوليد سجل: 2–3 جلسات.
  - رموز جديدة بنحو 250–350 رمزاً وتسميتها ووضعها في `RoleGrantMatrix`: 2–4.
  - توصيل الحراس بنحو 40–60 موضعاً لكل جلسة: 6–12.
  - مرآة على مسارات المضيف للرموز الجديدة التي تكتب: 2–5.
  - **المجموع 12–24 جلسة.**

### (د) دخول الوحدة/الشاشة مستقل + الحقول الحساسة والتقارير: جزئي
- **الشاشة:** موجود. `screenPermissionMap` فيه 67 مدخلاً ([auth_providers.dart:996](<lib/data/providers/auth_providers.dart#L996>))، والقائمة مرتبطة بها ([screen_access_selectors.dart:33](<lib/data/providers/screen_access_selectors.dart#L33>)). لكنه 67 من 101 `ScreenId`، والباقي يرث كود مدخل التنقل ([screen_visibility.dart:18](<lib/core/permissions/screen_visibility.dart#L18>)). وبعض الشاشات تشترك في رمز واحد: الموردون والعملاء والأطراف كلها `customers_view` ([:1001-1003](<lib/data/providers/auth_providers.dart#L1001-L1003>))، والمشتريات بـ`purchases_create` ([:1004](<lib/data/providers/auth_providers.dart#L1004>)). فلا رمز «دخول» مستقل لكل شاشة كما تطلب الشركة.
- **الوحدة:** ليس رمز صلاحية بل `FeatureKey` يحرس الشاشات فقط، ولا رمز للأصول والتوزيع ([final_alignment_part2.md:11](<.agents/qa/final_alignment_part2.md#L11>)).
- **الحقول الحساسة اليوم:** يدوية لكل موضع.
  - التكلفة `products_cost_view` ([permission_codes.dart:297](<lib/core/permissions/permission_codes.dart#L297>)) تُموّه بـ`••••` في شبكة الأصناف ([products_table_picpos.dart:136](<lib/presentation/products_picpos/widgets/products_table_picpos.dart#L136>)) وبطاقة الصنف ([item_card_header.dart:107](<lib/presentation/item_card_picpos/widgets/item_card_header.dart#L107>)).
  - `FinancialFiguresAccess` ([financial_figures_access.dart:11](<lib/core/permissions/financial_figures_access.dart#L11>)).
  - مبالغ البيع `sales_amounts_view` عبر `PermissionMaskedText`.
  - الربح `dashboard_profit` على بطاقات اللوحة.
  - الرواتب: `hr_payroll_view` و`hr_payroll_edit` و`hr_payroll_approve` و`hr_payroll_post` (من `masterList`). [لم أتحقق] من موضع إخفاء أعمدة الرواتب في كل شاشة.
  - `pos_view_cost` و`pos_view_profit` **محجوزان، والميزة غير مبنية** ([permission_codes.dart:1117-1118](<lib/core/permissions/permission_codes.dart#L1117-L1118>)).
- **التقارير:** رموز التقارير الفردية `reports_customers` و`reports_inventory` و`reports_products` و`reports_profit` و`reports_purchases` **غير قابلة للتبديل لأن الشاشة كلها مبوّبة بـ`reports_view`** ([permission_codes.dart:1102-1108](<lib/core/permissions/permission_codes.dart#L1102-L1108>)). لا صلاحية لكل تقرير اليوم.
- **الأعمدة:** لا آلية عامة. كل عمود يُحرس يدوياً، ولا سجل للأعمدة الحساسة. السحب بالمزامنة يقصّ بالفرع لا بالصلاحية ([api_sync_pull_tables.dart:180-181](<lib/services/api/routes/api_sync_pull_tables.dart#L180-L181>))، فالقيم الحساسة تصل إلى جهاز العميل وتُخفى في الواجهة فقط. [لم أتحقق] من كل جدول على حدة. استثناء: تكلفة فاتورة الشراء في تطبيق المستودع تُقصّ على الخادم (`wh_purchase_invoice_handlers.dart:64`). وسياسة قراءة الويب لكل جدول موجودة ([web_table_policy.dart:211](<lib/core/permissions/web_table_policy.dart#L211>)).
- **الكلفة:** 4–7 جلسات: رمز دخول لكل شاشة بنحو 34 شاشة ناقصة أو مشتركة، ورمز لكل تقرير، وسجل «حقل حساس» بنحو 10–20 حقلاً مع ودجت عامة، وقصّ أعمدة حساسة في السحب.

### (هـ) منع التنفيذ بأي طريق وصول: جزئي
- **واجهة سطح المكتب:** تعتمد على الحارس. ما بلا حارس زر (ج) يعتمد على حراسة الشاشة أو الخادم.
- **API المضيف (كتابة): قوي.**
  - كل كتابة تمر بـ`requirePermission` ([api_user_context.dart:49-107](<lib/services/api/api_user_context.dart#L49-L107>)).
  - الضامن البنيوي [api_handler_perm_gate_grep_test.dart](<test/unit/api_handler_perm_gate_grep_test.dart>) يغطي **10 ملفات** فقط ([:28-44](<test/unit/api_handler_perm_gate_grep_test.dart#L28-L44>)).
  - **الثغرات البنيوية:**
    1. معالجات `get*` مستثناة بالاسم ([:127-133](<test/unit/api_handler_perm_gate_grep_test.dart#L127-L133>))، فالقراءة غير مضمونة.
    2. الملفات خارج القائمة غير مفحوصة: 37 ملفاً تستدعي `requirePermission` مقابل 10 مفحوصة.
    3. 11 وسم إعفاء، بعضها في ملفات غير مفحوصة.
    4. الفحص نصي لا يضمن أن الرمز الصحيح هو المفحوص.
- **ثغرة جوهرية في «المشروط»:**
  - `roleHasPermission` يعيد `true` لمجرد وجود الصف، **ويتجاهل `grantMode`** ([permissions_dao.dart:117-131](<lib/data/database/daos/permissions_dao.dart#L117-L131>)). و`requirePermission` يستدعي `userHasPermission` ([api_user_context.dart:94](<lib/services/api/api_user_context.dart#L94>)).
  - وفي وضع العميل لا يصل النمط إلى الخادم أصلاً ([auth_repository_impl.dart:556-561](<lib/data/repositories/auth_repository_impl.dart#L556-L561>)).
  - **فالمنح «المشروط بموافقة» يُفرض في الواجهة فقط؛ من يستدعي API المضيف مباشرة يمر بلا موافقة.** [لم أتحقق] من مسار المحلّل الفرعي حين توجد منح فردية.
- **المزامنة:**
  - المضيف لا يملك `sync/push` عاماً ([api_routes_auth_public.dart:29-38](<lib/services/api/routes/api_routes_auth_public.dart#L29-L38>))، وهذا جيد.
  - السحب مقيد بقائمة جداول وبالفرع ([api_get_sync_pull.dart:50-69](<lib/services/api/routes/api_get_sync_pull.dart#L50-L69>)) لا بالصلاحية.
  - السحابة `POST /mobile/sync/push` تفحص الجهاز (`allowRevoked: true`) والجلسة والنطاق التجاري ([app.dart:137-146](<server/lib/src/http/app.dart#L137-L146>)، [sync_service.dart:509-586](<server/lib/src/service/sync_service.dart#L509-L586>)). **لا رمز صلاحية لكل مستند.**
- **التطبيقات:**
  - الكاشير `mobile_pos` عبر `/api/m1/pos` المحروس بـ`_m1PosScope`.
  - المستودع عبر `/api/m1/wh` المحروس برموز المستودع ([warehouse_permission_codes.dart:35](<lib/core/permissions/warehouse_permission_codes.dart#L35>)).
  - المندوب: قواعد نطاق (خط سير، عميل، أعلام المندوب) لا رموز صلاحية.
  - الإدارة `mobile_admin`: [لم أتحقق].
  - **لا يوجد سجل يربط إجراء الواجهة بمسار الخادم المقابل**، فلا ضمان آلياً بأن كل زر محروس له فرض مقابل على الخادم.
- **الكلفة:** 4–8 جلسات:
  - فرض `grantMode` على الخادم ونقله عبر السلك: 1–2.
  - توسيع اختبار البوابة ليمسح كل `lib/services/api` ويستعمل سجلاً لا قائمة ملفات: 1–2.
  - قراءات حساسة وقصّ أعمدة: 1–2.
  - رموز في السحابة لمستندات المندوب: 1–2.

## 3. آلية الشمولية للمستقبل

**الهدف كما كتبته الشركة:** «يُضاف كل زر أو إجراء جديد إلى سجل الصلاحيات المركزي، دون منحه تلقائياً لأي مستخدم» (ضوابط الصلاحيات في ختام [Detailed_matrix.txt](<D:/qa/replies_03_12/Detailed_matrix.txt>)). **المبدأ:** نوسّع ما هو موجود ولا نبني من الصفر. أكثر لبنات الآلية قائمة اليوم لكنها متفرقة.

### 3-أ. اللبنات القائمة وما تضمنه
| اللبنة | ما تضمنه اليوم | الدليل |
|---|---|---|
| `masterList` | مصدر واحد للرموز يُزامن إلى القاعدة | [permission_codes.dart:1137](<lib/core/permissions/permission_codes.dart#L1137>)، [permissions_dao.dart:559](<lib/data/database/daos/permissions_dao.dart#L559>) |
| `permission_enforcement_coverage_test` | كل رمز إما له نقطة فرض في `lib`، أو مسجّل في `knownUnenforced` أو `nonToggleable` | [permission_enforcement_coverage_test.dart:1-8](<test/unit/permission_enforcement_coverage_test.dart#L1-L8>) |
| `permission_nontoggleable_registry_test` | لا يقع رمز بين المجموعتين | [permission_codes.dart:1046-1048](<lib/core/permissions/permission_codes.dart#L1046-L1048>) |
| `picpos_permission_baseline_test` | 191 رمزاً محروساً في سطح PicPos حداً أدنى، ورموز كل ملف مثبّتة | [picpos_permission_baseline_test.dart:611-617](<test/structural/picpos_permission_baseline_test.dart#L611-L617>) |
| `api_handler_perm_gate_grep_test` | كل معالج كتابة في 10 ملفات يفحص الصلاحية أو يحمل وسم إعفاء | [api_handler_perm_gate_grep_test.dart:98](<test/unit/api_handler_perm_gate_grep_test.dart#L98>)، [:144-147](<test/unit/api_handler_perm_gate_grep_test.dart#L144-L147>) |
| `screenPermissionMap` + `screen_access_resolver` | دخول الشاشة | [auth_providers.dart:996](<lib/data/providers/auth_providers.dart#L996>)، [screen_access_resolver.dart:39](<lib/core/permissions/screen_access_resolver.dart#L39>) |

**الحلقة المفقودة:** لا شيء يضمن أن **كل زر** مرتبط برمز. الاختبارات كلها تبدأ من الرمز وتسأل «هل له حارس؟»، ولا شيء يبدأ من الزر ويسأل «هل له رمز؟».

### 3-ب. سجل الإجراءات المركزي (`ActionRegistry`)
- **ليس سجلاً جديداً بجوار `masterList`، بل ترقية له.** اليوم مدخل `masterList` خريطة بثلاثة حقول: `code` و`name` و`category`. المقترح مدخل نوعي بحقول إضافية:
  - `code`: **يبقى الرمز الحالي بلا تغيير**.
  - `module`: معرّف الوحدة، وهو نفس قيد ق-5 في [three_systems_foundation.md:183](<.agents/qa/three_systems_foundation.md#L183>) و[:389](<.agents/qa/three_systems_foundation.md#L389>).
  - `screen`: قيمة `ScreenId` أو null.
  - `kind`: دخول وحدة، أو دخول شاشة، أو زر/إجراء، أو حقل حساس، أو عمود، أو تقرير.
  - `labelAr`.
  - `allowedStates`: مجموعة جزئية من {مفعّل، معطّل، مخفي، مشروط}.
  - `defaultPresentation`: مخفي أو معطّل.
  - `toggleable` مع سبب. **يستوعب `nonToggleable`** ([permission_codes.dart:1049](<lib/core/permissions/permission_codes.dart#L1049>)).
  - `enforced`. **يستوعب `knownUnenforced`** ([permission_enforcement_registry.dart:30](<lib/core/permissions/permission_enforcement_registry.dart#L30>)).
  - `serverGate`: رمز أو مسار يُفحص على المضيف أو السحابة.
  - `companyRef`: مثل `M03.01.06`، **حقل ربط لا بديل للرمز**.
  - `defaultRoles`: **يستوعب `RoleGrantMatrix.defaultGrants`** ([role_grant_matrix.dart:56](<lib/core/permissions/role_grant_matrix.dart#L56>)).
- يبقى `masterList` getter مشتقاً من السجل، فلا يتغير `syncAllPermissions` ولا اختبارات العدّ.
- **ما يُولَّد من السجل:**
  1. **شاشة الإدارة:** شجرة وحدة ← شاشة ← إجراء بدل الفئات الثلاثين المسطّحة ([permissions_matrix_picpos.dart:168-186](<lib/presentation/settings_picpos/widgets/permissions_matrix_picpos.dart#L168-L186>))، بحالات `allowedStates`، ولكل دور أو مستخدم.
  2. **فحص الخادم:** اختبار يتحقق أن كل مدخل له `serverGate` يقابله `requirePermission(…code…)` في معالج مسار مسمّى. هذا يحوّل اختبار البوابة من «10 ملفات» إلى «كل ما في السجل».
  3. **الاختبارات:** التغطية والمنح الافتراضي والحد الأدنى.
  4. **ملف تصدير للشركة** بنفس أعمدة مصفوفتها (رمز، شاشة، زر، الحالات الثلاث). هذا هو «الحصر الفعلي» الذي يطلبه معاذ، ويُعاد توليده آلياً بعد كل إضافة.

### 3-ج. الاختبار البنيوي «لا زر بلا صلاحية» (`ui_action_guard_coverage_test`)
- **النطاق:** ملفات `lib/presentation` و`lib/web` الواصلة بالاستيراد من نقاط الدخول. يُعاد استعمال محلل الاستيراد الموجود في [picpos_permission_baseline_test.dart:431](<test/structural/picpos_permission_baseline_test.dart#L431>) و[:463](<test/structural/picpos_permission_baseline_test.dart#L463>)، الذي عولج فيه عيب `part` و`show` (DEFECT-188، [uralcash_wave3_b0_report.md:33](<.agents/qa/uralcash_wave3_b0_report.md#L33>)).
- **الوحدة:** كل `onPressed:` و`onTap:` و`onSelected:` و`onLongPress:`. وهي نفس وحدة السكربت المرفق `D:\qa\perm_map\buttons.py`، الذي يصلح نواة أولى للاختبار.
- **يمر الموضع إن تحقق واحد مما يلي:**
  - داخل `PermissionGuard`، أو داخل ودجت `ActionGate(code)` جديدة، وهي غلاف رقيق على الحارس.
  - جسمه أو الدالة المحلية التي يستدعيها تمر بـ`ensurePermission` أو `ActionGate.run(code, …)`.
  - تمرير صريح لمعامل الأب، مثل `onTap: widget.onTap`.
  - **وسم إعفاء صريح** بنفس صيغة المضيف `// EXEMPT-PER-USER:` ([api_handler_perm_gate_grep_test.dart:98](<test/unit/api_handler_perm_gate_grep_test.dart#L98>)): `// PERM-EXEMPT(close|nav|ui): سبب`. الأنواع الثلاثة فقط: إغلاق أو إلغاء، أو تنقّل إلى شاشة محروسة بالدخول، أو حالة واجهة محلية بلا كتابة. **«إجراء» لا يُعفى.**
- **التدرّج بلا انفجار:** خط أساس «سقف لكل ملف» لعدد المواضع غير المحروسة وغير المعفاة اليوم (نحو 1159 خاماً، §2-ج). الاختبار يفشل إن **زاد** العدد في أي ملف، أو ظهر ملف جديد بموضع غير محروس. السقف «يتقلص ولا يكبر»، بنفس عقد [permission_enforcement_registry.dart:22-24](<lib/core/permissions/permission_enforcement_registry.dart#L22-L24>). **فكل زر مستقبلي يولد محروساً من أول يوم**، والقديم يُستنزف بدفعات.
- **فحص الحالات:** كل `code` في حارس أو `ensurePermission` يجب أن يكون في السجل بـ`kind` = إجراء أو حقل. وكل مدخل `kind=button` يجب أن يكون له موضع واحد على الأقل في الواجهة؛ وهذا هو `permission_enforcement_coverage_test` نفسه مقيداً بالنوع.

### 3-د. الاتساق مع الموجود
- **خط الأساس 191:**
  - الآلية **تضيف ولا تعيد تسمية**، فكل رمز مثبّت في `_forkBaseline` و`_liveSharedGuards` يبقى ([picpos_permission_baseline_test.dart:71](<test/structural/picpos_permission_baseline_test.dart#L71>)، [:331](<test/structural/picpos_permission_baseline_test.dart#L331>)).
  - الحد الأدنى 191 يرتفع طبيعياً مع الرموز الجديدة. يُقترح تحديث الرقم بعد كل دفعة، كما يُعاد حساب البوابة بعد ع-1 ([three_systems_foundation.md:359](<.agents/qa/three_systems_foundation.md#L359>)).
  - **خطر:** تحويل حارس قائم إلى رموز أدق، مثل `purchases_edit` إلى «تعديل سعر» و«تعديل تاريخ» و«تغيير مورد»، يُسقط ذكر الرمز القديم من الملف فيفشل خط الأساس. **العلاج:** الرمز العام يبقى شرطاً إضافياً (`allOf`: القديم + الجديد)، أو يُوثّق الانتقال في خط الأساس صراحة.
- **`permission_enforcement_registry` و`nonToggleable`:** يصبحان حقلين في السجل، `enforced` و`toggleable`+السبب. يبقى الثابتان getterين مشتقين حتى لا تنكسر الاختبارات الثلاثة التي تقرؤهما.
- **`older_client_200_compat`** ([older_client_200_compat_test.dart:1-9](<test/security/older_client_200_compat_test.dart#L1-L9>)): لا يتأثر ما دامت الرموز لا تُعاد تسميتها. الرموز الجديدة تُضاف فقط. عميل 200 لا يعرفها، فيبقى زره محروساً بالرمز القديم ويفرض المضيف الجديد. **وهذا سبب إضافي لرفض اعتماد ترقيم M..S..A رموزاً رسمية بديلة (§7).**
- **«دون منح تلقائي»:** يتعارض اليوم مع `syncAllPermissions`، الذي يمنح كل رمز جديد لـ`مدير النظام` ([permissions_dao.dart:599-629](<lib/data/database/daos/permissions_dao.dart#L599-L629>))، ومع تجاوز المدير الشامل ([:311-318](<lib/data/database/daos/permissions_dao.dart#L311-L318>)). الحل الأدنى: حقل `autoGrantAdmin` في السجل افتراضه true للقديم وfalse للجديد، بنفس منطق `criticalFinancialOps` ([permission_codes.dart:1014](<lib/core/permissions/permission_codes.dart#L1014>)). **وهو قرار إداري (§7).**
- **الوحدة والترخيص:** حقل `module` يربط السجل بـ`FeatureKey` والترخيص. «الصلاحية الفعّالة = منح الرمز ∧ تفعيل الوحدة» هي القاعدة المعتمدة ن-ق-5 ([three_systems_foundation.md:375](<.agents/qa/three_systems_foundation.md#L375>)).

### 3-هـ. كلفة الآلية وحدها (بلا استنزاف الأزرار القديمة)
- السجل النوعي واشتقاق `masterList` والسجلين منه: 2–3 جلسات.
- اختبار «لا زر بلا صلاحية» بسقف لكل ملف ووسوم الإعفاء: 1–2.
- توليد شاشة الإدارة الشجرية بثلاث حالات لكل دور أو مستخدم: 3–5.
- اختبار السجل ↔ مسارات الخادم: 1–2.
- **المجموع 7–12 جلسة.** يضاف إليها استنزاف الأزرار القديمة في §2-ج.

## 4. مطابقة الـ578 صلاحية مع الرموز الفعلية

### 4-أ. الطريقة (السكربت `D:\qa\perm_map\match.py`)
- **قراءة المصفوفة:** صفوف `Mxx.yy.zz || الشاشة || الإجراء` من [Detailed_matrix.txt](<D:/qa/replies_03_12/Detailed_matrix.txt>). الناتج المقيس: **578 صفاً فريداً، 32 وحدة، 86 شاشة**، وهو مطابق لأرقام الشركة.
- **قراءة الرموز:** 279 رمزاً من `masterList` بأسمائها العربية وفئاتها (§1-أ). أُسقطت الرموز الـ42 غير القابلة للتبديل من عدّ «القائم غير المذكور»، لأنها مكررة أو غير مبنية.
- **حصر المرشحين:** خريطة يدوية من الوحدة إلى فئاتنا، مثل M09 إلى `pos` وM23 إلى `hr` وM29 إلى `reports`. هي في رأس السكربت (`MODMAP`).
- **التسجيل:** تطبيع عربي (همزات، تاء مربوطة، «ال») ثم قاموس مرادفات للأفعال والأشياء، مثل «إنشاء/إضافة» = add، و«عكس/إلغاء» = void، و«فاتورة/فواتير» = invoice. يُضاف فعل الرمز من لاحقته (`_view`، `_create`، `_print`…). الدرجة = 0.45 تطابق الشيء + 0.25 تطابق شيء الإجراء + 0.30 تطابق الفعل.
- **العتبات:** «قوي» ≥ 0.62، و«ضعيف» 0.45–0.62، و«لا مقابل» < 0.45.
- **معايرة يدوية:** عيّنة طبقية من 52 صفاً (بذرة 11): 20 قوي و20 ضعيف و12 بلا مقابل، في `match_strat.txt`. صُنّف كل صف يدوياً في واحدة من ثلاث فئات:
  - **مكافئ:** رمز بنفس الدقة، حتى لو اختار السكربت رمزاً آخر.
  - **مغطّى برمز أعم:** مثل «تعديل سعر الشراء»، الذي يحرسه اليوم `purchases_edit` العام.
  - **لا رمز.**

### 4-ب. النتيجة الخام (آلي)
| النطاق | العدد من 578 |
|---|---|
| قوي | 202 |
| ضعيف | 146 |
| لا مقابل | 230 |

| الوحدة | قوي/ضعيف/لا | ملاحظة |
|---|---|---|
| M03 المشتريات | 22/8/0 | أفضل تغطية |
| M07 المبيعات بالمستندات | 24/10/2 | |
| M29 التقارير التشغيلية | 20/5/0 | تقابل `reports_view`/`reports_export` العامين غالباً |
| M09 نقطة البيع | 21/7/11 | |
| M06 المحاسبة المتقدمة | 0/0/22 | لا رموز لمراكز التكلفة والموازنات والتسويات البنكية |
| M18 بطاقات الهدايا | 0/0/6 | **الميزة غير موجودة**: صفر ملف يذكر `gift_card` في `lib` (بحث) |
| M20 الميزان | 0/0/9 | رمزا `pos_weight_dialog`/`settings_scale` فقط |
| M25 الكاش فان | 1/0/17 | رمزان عامان للتوزيع فقط |
| M32 المخزون المتقدم | 0/0/10 | لا رموز للدفعات والأرقام التسلسلية |
| M10 طلبات المطاعم والوصفات | 5/0/17 | |

### 4-ج. النتيجة بعد المعايرة (تقديرية بحدّين)
- نسب العيّنة:
  - صفوف «قوي»: 45% مكافئ، 40% مغطّى برمز أعم، 15% لا رمز.
  - صفوف «ضعيف»: 15% مكافئ، 55% أعم، 30% لا رمز.
  - صفوف «لا مقابل»: نحو 8% مكافئ فاتَ السكربت (مثل «بيانات الموظفين/عرض» ↔ `hr_view`)، ونحو 50% أعم، ونحو 42% لا رمز.

| الجواب المطلوب | التقدير |
|---|---|
| **من الـ578: يقابل رمزاً قائماً بنفس الدقة** | **نحو 130 (100–160)** |
| **من الـ578: محروس اليوم برمز أعم** (يحتاج رمزاً مستقلاً ليتحكم المدير فيه وحده) | **نحو 275 (230–320)** |
| **من الـ578: إجراء بلا أي رمز** (رمز جديد، وأحياناً ميزة جديدة) | **نحو 170 (140–210)** |
| **رموز قائمة قابلة للتبديل (237) غير مذكورة في المصفوفة** | **نحو 70–85** (عكسياً: 99 بلا مقابل آلياً، ونحو ربعها له مقابل فاتَ السكربت، مثل `pos_payment_card` ↔ «بيع بالبطاقة») |
| رموز غير قابلة للتبديل (42) | خارج المقارنة (مكررة أو غير مبنية) |

- **أمثلة على رموز قائمة لم تذكرها المصفوفة.** هذا ما يطلب معاذ إدراجه، والقائمة الآلية في `codes_not_in_matrix.txt`:
  - في البيع السريع: `pos_tax_toggle` و`pos_clear_cart` و`pos_expense`/`pos_expense_delete`/`pos_expense_type_select` و`pos_grid_toggle` و`pos_keyboard` و`pos_shift_force_close` و`approve_high_value_return`.
  - في الشريط الجانبي: `system_sidebar_open/hide/show/collapse`.
  - في الإعدادات: `settings_printer` و`settings_tax` و`settings_scale` و`settings_pos_edit` و`settings_zero_cost_policy_edit`.
  - في الخدمات والتطبيقات: `customer_message_send` (واتساب) و`mirror_console` و`devices_pair_manage` ورموز تطبيق المستودع الخمسة.
  - في المحاسبة: `delivery_notes_confirm`/`cancel` و`customer_refund` و`modify_closed_period` و`override_credit_limit` و`inventory_reclassify` و`commercial_papers_manage` و`landed_cost_apply`.
  - في المطبخ والطاولات: `modifiers_manage` و`tables_split_bill` و`tables_discount`.
  - **ولا شاشة تصنيفات في المصفوفة أصلاً**، بينما عندنا `categories_add/edit/delete`.
- **أمثلة على إجراءات في المصفوفة بلا رمز عندنا:**
  - «تعديل الحد الائتماني» (M01.05.06).
  - «نسخ الصلاحيات» (M01.03.06).
  - «إيقاف مستخدم» (M01.03.04)، وهو داخل `users_manage`.
  - كل M18 (بطاقات الهدايا).
  - M06.02 (الموازنات) وM06.04 (التسويات البنكية)، وكود الموازنات والتسويات موجود في `lib` بنحو 44 و26 ملفاً، لكن بلا رمز مستقل [لم أتحقق من كل شاشة].
  - M11.02 الحجوزات بستة إجراءات (**مقاعدة في PicPos**، انظر §5).
  - M32.02 الأرقام التسلسلية.
  - «إعادة الطباعة» منفصلة عن «الطباعة» في كل المستندات.
  - «تصدير» لكل شاشة.
- **دقة الحكم:** المطابقة نصية تقريبية بعيّنة معايرة صغيرة، فالأرقام **حدود تخطيط لا جرد**. الجرد النهائي يُبنى من سجل الإجراءات المقترح (§3)، لا من هذا السكربت.

### 4-د. ما يعنيه هذا لطلب معاذ
- المصفوفة تغطي جزءاً مما في النظام: فيه نحو 70–85 رمزاً قائماً غير مذكور، ومئات الأزرار بلا رمز (§2-ج). والنظام يغطي جزءاً مما في المصفوفة: نحو 170 إجراء بلا رمز، بعضها ميزات غير مبنية.
- **«الحصر الفعلي» لا يمكن أن يأتي من المصفوفة؛ يجب أن يُولّد من الكود** (§3).
- الإجراءات الـ275 «المغطاة برمز أعم» هي قلب الكلفة: الحماية موجودة، لكن الاستقلال المطلوب لكل زر غير موجود.

## 5. تعارضات مع القرارات المعتمدة

المرجع: [Matrices.txt](<D:/qa/replies_03_12/Matrices.txt>) برقم السطر، مقابل وثائقنا.

| # | الشركة | قرارنا | الحكم والتوصية |
|---|---|---|---|
| 1 | M05 المحاسبة الأساسية **«خ»** (اختياري بالترخيص) للمطاعم والتجزئة، و«أ» للأعمال ([Matrices.txt:83](<D:/qa/replies_03_12/Matrices.txt>)) | ✓ ظاهرة في الثلاثة ([three_systems_foundation.md:264](<.agents/qa/three_systems_foundation.md#L264>)، [build_w8.py:24](<D:/qa/company_request_w8/build_w8.py>)) | **تعارض ترخيص لا تقني.** المحرك المحاسبي الداخلي يعمل في الحالتين، والشركة نفسها تقول إن الاعتماد على المحرك لا يستلزم إظهار الواجهة (سطر 161، وT01 سطر 236). **التوصية:** نقبل «خ» للواجهة، فيصبح M05 مفتاح ترخيص يخفي واجهة المحاسبة لا محركها. يمس جدول §2-ز فقط |
| 2 | M06 المتقدمة «خ» للثلاثة، حتى الأعمال (سطر 84) | ✗+ للأولين و✓ للأعمال ([three_systems_foundation.md:265](<.agents/qa/three_systems_foundation.md#L265>)) | تعارض في الأعمال فقط: عندنا مضمّنة وعند الشركة تُرخّص. **قرار تجاري للإدارة** |
| 3 | M22–M26 (تصنيع، موارد بشرية، مناديب، توزيع، أصول) «خ» للثلاثة (سطور 106-110) | ✗ أو ✗+ للأولين، و✓ للأعمال ([three_systems_foundation.md:275-281](<.agents/qa/three_systems_foundation.md#L275-L281>)) | الشركة تسمح بالتصنيع والمناديب للمطاعم والتجزئة بترخيص، ونحن ✗ قطعاً (م-2، [build_w8.py:58](<D:/qa/company_request_w8/build_w8.py>)). **يلزم حسم** |
| 4 | M09 نقطة البيع «خ» في الأعمال (سطر 87) | ✗ في الأعمال (م-3، [build_w8.py:59](<D:/qa/company_request_w8/build_w8.py>)) | تعارض. **التوصية:** «خ» ممكن تقنياً، فالنواة واحدة. قرار تجاري |
| 5 | M11 الصالة والطاولات **والحجوزات** «ف» للمطاعم (سطر 89)، ومصفوفة التفصيل فيها M11.02 «الحجوزات» بستة إجراءات | **الحجوزات متقاعدة نهائياً بقرار المالك**: `kBookingsRetired = true` ([picpos_bookings_retirement.dart:15](<lib/core/config/picpos_bookings_retirement.dart#L15>))، ومساراتها ترد 410 `bookings_retired` ([older_client_200_compat_test.dart:8](<test/security/older_client_200_compat_test.dart#L8>)) | **تعارض صريح.** **التوصية:** نرد بأن الحجوزات مُلغاة بقرار المالك، وتُحذف M11.02 من المصفوفة، أو تُوسم «غ» حتى يعيد المالك فتحها. الشركة نفسها تقول إن الطاولات والحجوزات «يمكن إخفاؤهما منفصلتين» (سطر 133) |
| 6 | «تخصيص فرع مطعم وآخر تجزئة ومقر محاسبي ضمن نفس العميل عند دعم ذلك» (سطر 230) | **نظام واحد لكل شركة الآن** (م-6، [build_w8.py:62](<D:/qa/company_request_w8/build_w8.py>)). `system_profile` مفتاح إعداد واحد للشركة لا للفرع ([three_systems_foundation.md:9](<.agents/qa/three_systems_foundation.md#L9>)، [:310-311](<.agents/qa/three_systems_foundation.md#L310-L311>)) | **تعارض مؤجّل لا فوري:** الشركة تقيّده بـ«عند دعم ذلك». لكن «مفعّلة للفرع» شرط في قاعدة السماح (#8). **التوصية:** نُبقي م-6، ونصمم `modules` بحيث تقبل لاحقاً نطاق فرع بلا هجرة |
| 7 | «لا حاجة لتثبيت نظامين على جهاز واحد» (سطر 230)، و«تهيئة واحدة لكل جهاز» (سطر 267) | س-2/م-5 = **لا** ([three_systems_foundation.md:214](<.agents/qa/three_systems_foundation.md#L214>)، [:513](<.agents/qa/three_systems_foundation.md#L513>)) | **متوافق، لا تعارض** |
| 8 | **قاعدة السماح بستة شروط** (سطر 213) | ما يفحصه المضيف اليوم (§1-هـ وتقرير الخادم): الإصدار **جزئي** (426 على السحب فقط، [api_get_sync_pull.dart:56-69](<lib/services/api/routes/api_get_sync_pull.dart#L56-L69>))؛ الترخيص للشركة **غائب لكل طلب**؛ التفعيل للفرع **نطاق فرع المستخدم فقط**، بلا «وحدة مفعّلة للفرع»؛ الجهاز **نعم** (`LanDeviceRoutePolicy`، [api_auth_middleware.dart:348-368](<lib/services/api/api_auth_middleware.dart#L348-L368>))؛ المستخدم **نعم للكتابة**؛ الاعتماديات **غائب** | فجوة لا تعارض. ن-ق-5 «رمز ∧ وحدة على المسارات» ([three_systems_foundation.md:375](<.agents/qa/three_systems_foundation.md#L375>)) يغطي الشرطين 2 و5. ويبقى: فحص الإصدار على كل مسار، وفحص الاعتماديات عند تفعيل وحدة (T06 وT19، سطور 241 و254). T09 «رفض حتى للمدير» يتعارض مع تجاوز `مدير النظام` الشامل ([permissions_dao.dart:311-318](<lib/data/database/daos/permissions_dao.dart#L311-L318>)) **إن لم يُفحص الترخيص قبل الصلاحية** |
| 9 | ثلاث حالات لكل إجراء (مفعّل/معطّل/مخفي) | لدينا حالة «**مشروط بموافقة المدير**» ([permissions_matrix_picpos.dart:25-27](<lib/presentation/settings_picpos/widgets/permissions_matrix_picpos.dart#L25-L27>)) و`requestManagerApproval` | **لا تعارض حقيقي:** الشركة نفسها تذكر «محدود» في مثال المقارنة («منح خصم = محدود»، ختام Detailed_matrix)، و«طلب موافقة مسؤول مخوّل عند تجاوز الحد» (ضوابط الصلاحيات). **الربط المقترح:** «معطّل» = ظاهر ومرفوض بلا مسار موافقة. «مشروط» = ظاهر، **ويُنفّذ** بموافقة مدير له الرمز. «محدود» = مفعّل ضمن حد من الإعداد، مثل `maxDiscountPercent` ([auth_tables.dart:79](<lib/data/database/tables/auth_tables.dart#L79>))، وفوقه موافقة. **فـ`requestManagerApproval` لا يتصل بـ«معطّل»** بل بالحالة الرابعة. يلزم إبلاغ الشركة بها كي لا تُلغى |
| 10 | قرارات المحاسب: **الاعتماد بصلاحية مستقلة** (ن-5: التسويات لا تُرحّل إلا باعتماد المدير المالي بصلاحية مستقلة وحدود من الإعداد، [legacy_features_study.md:13](<.agents/qa/legacy_features_study.md#L13>)، [:32](<.agents/qa/legacy_features_study.md#L32>))؛ وس-8 فصل احتساب العمولة عن اعتمادها وصرفها ([:34](<.agents/qa/legacy_features_study.md#L34>))؛ وس-1 اعتماد المدير المالي والعام معاً ([:106](<.agents/qa/legacy_features_study.md#L106>)) | المصفوفة تجعل «اعتماد» زراً مستقلاً في كل مستند (مثل M03.01.14 وM04.04.05)، وهذا **يوافق ن-5 وس-8** | **متوافق ومُعزِّز.** فجوتان: (أ) س-1 «معتمدان معاً» لا تعبّر عنه ثلاث حالات لزر واحد، فيلزم شرط «اعتماد ثانٍ» في محرك الاعتماد. أما أن يكون النظام قادراً على اشتراط معتمدَين محددين فهو [لم يُتحقق منه] في [legacy_features_study.md:106](<.agents/qa/legacy_features_study.md#L106>). (ب) «تُعالج تعارضات الأدوار وفق قاعدة واضحة» (ضوابط الصلاحيات) **أقرب إلى SoD** الذي صنّفناه «داعماً لا شرط تسليم» ([legacy_features_study.md:83-85](<.agents/qa/legacy_features_study.md#L83-L85>)). القاعدة الحالية عندنا «المنع يغلب» ([permissions_branch_resolver.dart:9](<lib/core/permissions/permissions_branch_resolver.dart#L9>)). نسأل المحاسب: منع أم تحذير؟ |
| 11 | ح-5 | ح-5 في وثائقنا = **التقريب**: «صفر فرق» بأصغر وحدة عملة ([final_alignment_part2.md:297-302](<.agents/qa/final_alignment_part2.md#L297-L302>)) | **لا صلة بالصلاحيات، ولا تعارض** |
| 12 | «يُضاف كل زر جديد… **دون منحه تلقائياً لأي مستخدم**»، و«لا تُمنح جميع الصلاحيات تلقائياً مع الترخيص» (سطر 158) | `syncAllPermissions` يمنح كل رمز جديد لـ`مدير النظام` ([permissions_dao.dart:559-629](<lib/data/database/daos/permissions_dao.dart#L559-L629>))، والمدير يتجاوز كل شيء عدا 7 رموز حرجة | **تعارض فعلي مع السلوك القائم.** **التوصية:** يبقى المدير مستثنى للرموز القائمة (توافق خلفي)، والرموز الجديدة لا تُمنح تلقائياً، مع حقل `autoGrantAdmin` (§3-د). قرار إدارة |
| 13 | «تُسجّل تعديلات الصلاحيات… في سجل الرقابة» (ضوابط الصلاحيات) | التخصيص الفردي مسبّب ([user_branch_permissions_screen.dart:83-123](<lib/presentation/user_branch_permissions/screens/user_branch_permissions_screen.dart#L83-L123>))، **لكن تعديل مصفوفة الأدوار بلا تدقيق** في الواجهة والـDAO ([permissions_dao.dart:179-205](<lib/data/database/daos/permissions_dao.dart#L179-L205>)) | فجوة: 0.5–1 جلسة، تُضم إلى الموجة |
| 14 | 32 وحدة / 86 شاشة بترقيم ثابت | 30 فئة رموز ([permission_codes.dart:1993](<lib/core/permissions/permission_codes.dart#L1993>)) و101 `ScreenId`، ووحدات §2-ز بأسماء أخرى | **لا تعارض قيمي، بل مفرداتان.** شرط الفصل التجاري «مفردات موحّدة لأسماء الوحدات» ([final_alignment_part2.md:217-222](<.agents/qa/final_alignment_part2.md#L217-L222>)) يقتضي جدول ربط واحداً: M01..M32 ↔ `FeatureKey` ↔ وحدات §2-ز |

## 6. الأثر على الخطط

### 6-أ. المخطط 202 (الجداول والأعمدة)
- **لا يلزم جدول ولا عمود جديد للمتطلبات الأساسية:**
  - الحالة الثالثة «معطّل» قيمة جديدة في عمودين نصيين قائمين بلا CHECK: `role_permissions.grant_mode` و`user_branch_permissions.effect` ([database.g.dart:136047](<lib/data/database/database.g.dart#L136047>)، [user_branch_permission_tables.dart:25](<lib/data/database/tables/user_branch_permission_tables.dart#L25>)).
  - التخصيص الفردي قائم منذ v201.
  - سجل الإجراءات كود وليس جدولاً.
  - تدقيق تعديل الأدوار يكتب في `ActivityLogs` القائم ([auth_tables.dart:133](<lib/data/database/tables/auth_tables.dart#L133>)).
  - فيبقى عدّ v8 كما هو ([three_systems_foundation.md:9](<.agents/qa/three_systems_foundation.md#L9>)).
- **قراران يُحسمان قبل التوليد لأنهما قد يضيفان جدولاً:**
  1. عضوية المستخدم في أكثر من مجموعة. يلزمها جدول ربط مستخدم↔دور، لأن `Users.roleId` مفرد ([auth_tables.dart:71](<lib/data/database/tables/auth_tables.dart#L71>)).
  2. «وحدة مفعّلة لكل فرع» إن طُلبت الآن لا لاحقاً (§5 #6). تحتاج إما مفتاح إعداد لكل فرع (بلا جدول) أو عموداً. **التوصية: إعداد بلا جدول.**
- **تغيير بروتوكول لا مخطط:** نقل `grant_mode` في رسالة `setRolePermissions` إلى الخادم ([auth_repository_impl.dart:556-561](<lib/data/repositories/auth_repository_impl.dart#L556-L561>)). يجب أن يتسامح مع عميل 200: الحقل اختياري، وغيابه = `allow`.

### 6-ب. قرارات الأنظمة الثلاثة (`system_profile` ثم `modules`)
- **لا تتغير البنية، لكن «قاعدة السماح» تصبح التعريف الرسمي لما نسميه ن-ق-5.** الصيغة المقترحة لمسار مضيف واحد:
  `مسموح = إصدارٌ مدعوم ∧ module(code) ∈ license.modules ∩ system.modules(branch) ∧ LanDeviceRoutePolicy(device, path) ∧ userHasPermission(user, code, branch) ∧ deps(module) مكتملة`.
- **الوحدة تأتي من الرمز عبر السجل** (حقل `module`، §3-ب). فـ`requirePermission(code)` القائم ([api_user_context.dart:49](<lib/services/api/api_user_context.dart#L49>)) يُوسّع إلى بوابة واحدة تفحص الشروط بالترتيب: **الترخيص والوحدة أولاً**، فلا يتجاوزها `مدير النظام` (T09)، **ثم** الصلاحية.
- هذا يطابق بند ن-2 «كل مسار مضيف يصرّح بوحدته ويرفض حين تُعطّل» ([three_systems_foundation.md:394](<.agents/qa/three_systems_foundation.md#L394>)). **فلا قرار جديد، بل يندمج تنفيذ ن-2 مع موجة الصلاحيات.**
- **أرقام يلزم تحديثها في جدول §2-ز** إن قُبلت توصيات §5: M05 «خ» للواجهة، والحجوزات «غ».

### 6-ج. موجة جديدة «الصلاحيات الكاملة»: الحجم والموقع
| المرحلة | المحتوى | الجلسات | الموقع |
|---|---|---|---|
| ص-0 أمني عاجل | فرض `grantMode` على المضيف (`roleHasPermission` يتجاهله، [permissions_dao.dart:117-131](<lib/data/database/daos/permissions_dao.dart#L117-L131>)) ونقله عبر السلك، وتدقيق تعديل مصفوفة الأدوار، وتوسيع اختبار بوابة المضيف ليمسح كل `lib/services/api` | 2–4 | **فوراً**، مستقل عن 202 وعن التوليد |
| ص-1 الأساس | السجل النوعي (§3-ب) بحقل `module` (هو نفسه ق-5 في ن-2)، واختبار «لا زر بلا صلاحية» بسقف لكل ملف (§3-ج)، وجدول ربط M01..M32 ↔ وحداتنا | 3–5 | **قبل التوليد أو بالتوازي معه** (لا يمس Drift)، و**قبل «المطاعم 1» حتماً**: المطاعم أول وحدة تُبنى على النموذج ([three_systems_foundation.md:493](<.agents/qa/three_systems_foundation.md#L493>))، فتولد شاشاتها مسجّلة |
| ص-2 الحالات والإدارة | ثلاث حالات + مشروط في الحارس والمحلّل (§2-أ)، وحالات المستخدم (§2-ب)، وشاشة إدارة شجرية مولّدة لكل دور أو مستخدم، وتصدير «الحصر الفعلي» للشركة | 5–9 | بعد التوليد، قبل «المطاعم 1» أو بالتوازي |
| ص-3 الاستنزاف | رموز مستقلة للإجراءات المغطاة برمز أعم والإجراءات الجديدة، نحو 250–350 رمزاً (§4)، وتوصيل الحراس (§2-ج)، ودخول الشاشات والتقارير والحقول الحساسة (§2-د)، ومرآة على المضيف والسحابة (§2-هـ) | 15–27 | **متدحرج مع موجات الوحدات:** كل موجة وحدة تستنزف أزرار وحدتها، والسقف في اختبار ص-1 يمنع التراجع |
| **المجموع** | | **25–45** | |

- **الأثر على الترتيب المعتمد:** ص-0 لا يزاحم شيئاً. ص-1 يندمج مع ن-2، الذي كلفته 3–6 ([three_systems_foundation.md:457](<.agents/qa/three_systems_foundation.md#L457>))، فالزيادة الصافية نحو 1–2. ص-2 وص-3 جديدان على تقدير 22.5–44 جلسة للأنظمة الثلاثة ([three_systems_foundation.md:18](<.agents/qa/three_systems_foundation.md#L18>)).
- **لا شيء من هذا يدخل نافذة التوليد الحصرية**، بشرط حسم قراري 6-أ قبلها.
- **ما يُحجب إن لم تُحسم أسئلة §7:** ص-2 يحجبه سؤال 1 (المستخدم أم الدور) وسؤال 4 (المشروط). ص-3 يحجبه سؤال 2 (الترقيم) وسؤال 3 (من يملك القائمة). ص-0 وص-1 لا يحجبهما شيء.

## 7. أسئلة للشركة/الإدارة/المحاسب

| # | إلى | السؤال | التوصية | ما يحجبه |
|---|---|---|---|---|
| 1 | الشركة | هل حالة «مفعّل/معطّل/مخفي» تُضبط **لكل مستخدم** أيضاً أم لكل مجموعة (دور) فقط؟ وهل يحتاج المستخدم أكثر من مجموعة؟ | **نعم لكل مستخدم كتخصيص فوق الدور** (موجود اليوم منحاً/منعاً، ويُوسّع). **لا لتعدد المجموعات الآن**، فهو جدول جديد قبل التوليد | ص-2، وقرار جدول في 202 |
| 2 | الشركة + الإدارة | هل يُعتمد ترقيم المصفوفة `M09.01.01` رموزاً رسمية بديلة عن رموزنا؟ | **لا. خريطة ربط فقط** (حقل `companyRef`). 279 رمزاً قائماً مرتبطة بالخادم (163 استدعاء `requirePermission`) وبخط أساس 191 وبتوافق عميل 200 (`older_client_200_compat_test`). إعادة التسمية تكسرها كلها، والترقيم الثابت يُعرض للمستخدم من الخريطة | ص-3 |
| 3 | الإدارة | من يملك قائمة الأزرار النهائية؟ | **الكود هو المصدر:** يُولّد «الحصر الفعلي» من السجل (§3-ب) ويُرسل للشركة لتسمية الإجراءات وتحديد المسموح من الحالات، لا لتأليف القائمة. والمصفوفة الحالية بإقرار الشركة «لا تمثل جرداً مؤكداً» | ص-3 |
| 4 | الشركة | لدينا حالة رابعة «مفعّل بموافقة مدير» (وهي «محدود» في مثالكم). هل تُبقى؟ | **نعم.** لا تُدمج في «معطّل»: المعطّل لا يُنفّذ أبداً، والمشروط يُنفّذ بموافقة مسجّلة | ص-2 |
| 5 | الإدارة | الرموز الجديدة: هل تُمنح تلقائياً لمدير النظام؟ نص الشركة: «دون منحه تلقائياً لأي مستخدم» | **لا للجديد، ونعم للقائم** (توافق خلفي)، بحقل `autoGrantAdmin` | ص-1 |
| 6 | المالك | الحجوزات (M11.02) في مصفوفة الشركة «ف» للمطاعم، وهي متقاعدة بقرارك | **تُحذف من المصفوفة أو تُوسم «غ»**، ونرد بذلك على الشركة | الرد على الشركة |
| 7 | الإدارة | M05 «خ» وM06 وM09 وM22–M26 «خ» عند الشركة، مقابل جدولنا | **نقبل M05 «خ» للواجهة دون المحرك.** البقية قرار تجاري (§5 #2–4) | تحديث §2-ز وبذور النظام |
| 8 | الإدارة | «فرع مطعم وآخر تجزئة ضمن نفس العميل»: هل الآن أم لاحقاً؟ | **لاحقاً** (م-6)، مع تصميم `modules` قابلاً لنطاق الفرع | قرار 202 إن كان «الآن» |
| 9 | المحاسب | تعارض الأدوار (SoD): منع منح متعارضات لشخص واحد أم تحذير فقط؟ وهل «اعتماد مزدوج» (س-1) شرط لكل مستند أم لما فوق حد؟ | **تحذير الآن، ومنع لاحقاً.** والاعتماد المزدوج فوق حد من الإعداد | محرك الاعتماد، لا موجة الصلاحيات |
| 10 | الشركة | الحقول الحساسة: ما القائمة المغلقة (التكلفة، الربح، الرواتب، حد الائتمان…)؟ وهل يكفي الإخفاء في الواجهة أم يلزم حجبها عن جهاز العميل في المزامنة؟ | **قائمة مغلقة بنحو 10–20 حقلاً، وحجب على الخادم** للتكلفة والرواتب على الأقل (نص الشركة: «لا يكفي إخفاء القوائم»، Matrices سطر 231) | جزء من ص-3 |
| 11 | الشركة | بطاقات الهدايا (M18) غير موجودة في النظام. هل هي مطلوبة ميزةً أم يكفي حجز رموزها؟ | **تُستبعد من الحصر الحالي** حتى تُطلب ميزةً | لا شيء |

---

## ملحق: المخرجات الخام والسكربتات (`D:\qa\perm_map\`)
- `master_all.py` → `master_all.json`: 279 رمزاً وأسماؤها وفئاتها، و42 رمزاً غير قابل للتبديل.
- `reach.py` → `reach.json`: الوصولية بالاستيراد من نقطتي الدخول (2314 من 2643 ملفاً).
- `buttons.py` → `buttons.json`: تصنيف مواضع المعالجات لكل ملف، وعيّنة «الإجراء بلا حارس».
- `match.py` → `match.json`، `match_strat.txt` (عيّنة المعايرة)، `codes_not_in_matrix.txt`.
- لم يُشغَّل أي اختبار من اختبارات المشروع. الأحكام عليها من قراءة مصادرها فقط.
