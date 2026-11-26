# تقرير P3-ب2: واجهة وإدارة الصلاحيات الفردية لكل مستخدم ولكل فرع

المرجع: `schema_201_spec_v2.md` §3 وأ-12 وأ-10. بلا build_runner ولا لمس لأي `*.g.dart` أو كلاس جدول أو `database.dart` أو ترحيل. لا commit. ملفات المالك غير المتعقَّبة وpdf الميزان لم تُمَس.

## ما نُفِّذ بند بند

1. **DEFECT-119 (م-3):** `fullBranchAccessRoleNames = {'مدير النظام'}` (`lib/domain/models/branch_assignment_scope.dart:113`)، ورسالة المنع صارت «متاحة لمدير النظام وحدَه». حوار الإضافة يستعمل الثابت نفسه فيُجبَر المدير المالي على فرع أو أكثر. الحارسان: `test/unit/branch_assignment_blocker_test.dart` (ثابت = مدير النظام وحده؛ مدير مالي بلا فروع/«كل الفروع» يُمنَع برسالة؛ بفرعين يمر؛ مدير النظام يقدر «كل الفروع») و`test/static/settings_panels_test.dart` (سطر تعريف الثابت لا يضم «مدير مالي»). السجل: DEFECT-119 مُصلَح.
2. **مسارات المضيف:** `lib/services/api/routes/api_routes_user_permissions.dart` (تسجيل بـ`part` وسطر نداء واحد + import في `api_handler.dart`، بعد `_registerAdminWriteRoutes`)، والمعالج `lib/services/api/api_user_permissions_handler.dart`، والقواعد في `lib/services/user_branch_permissions_service.dart` (مصدر واحد للمضيف وللمستودع المحلي). golden `test/golden/api_routes.txt` +4 أسطر بالترتيب الفعلي.
   - `GET /api/user-branch-permissions?userId=` (المنح غير المحذوفة + `access` مجموعات الفروع)، `PUT /api/user-branch-permissions` (userId, branchId (0=كل الفروع), permissionCode, effect, reason, و`revoke:true` للإلغاء)، `PUT /api/user-branch-access/<user>/<branch>/role` (roleId فارغ = العامة)، `GET /api/user-effective-permissions?userId=&branchId=`.
   - كلها بـ`user_permissions_manage` عبر `ApiUserCtx.requirePermission` (معرَّف P1، يملكه مدير النظام وحده افتراضاً: `role_grant_matrix_v201.dart:31`).
   - `granted_by` و`reason` إلزامي (422)، التبديل يعدّل الصف نفسه ويزيد `row_version`، الإلغاء `deleted_at`، `field_audit_logs` (`user_branch_permission`/`effect` و`user_branch_access`/`role_id`)، بلا صف في الصندوق الصادر (مُختبَر).
   - منع التصعيد: لا يعدّل المستخدم منحه ولا مجموعته (**حتى مدير النظام**)؛ لا يمنح أحدٌ ما لا يملكه في ذلك الفرع (مدير النظام مستثنى)؛ وإلغاء `deny` يُعامَل منحاً؛ غير المدير: لا «كل الفروع» ولا فرع خارج فروعه وقراءته مقصورة على فروعه.
   - الحدود: 100 حرف للكود (400)، effect ∈ {allow,deny}، المستخدم/الفرع موجودان وغير محذوفين (أو 0)، الكود في `PermissionCodes.masterList` وإلا 422، السبب ≤500.
   - **الحرج:** `allow` على `criticalFinancialOps` بصف صريح من مدير النظام وحده (§3-أ.3)؛ `deny` عليه متاح لحامل الصلاحية.
   - **حارس الميزات:** `userBranchGrantsDisabledReasonProvider` يستعمل `HostSchemaFeatureGuard` («تتطلب ترقية الخادم إلى 201») والشاشة لا تستدعي المضيف حينئذٍ (مُختبَر بإبدال المزوّد؛ لم يُختبَر تحويل `NetworkService.isClient` فعلياً).
3. **المستودع والمزوّدات (بلا استيراد data/database في الواجهة):** نماذج ومنطق نقي `lib/domain/models/user_branch_permissions.dart`، واجهة `lib/domain/repositories/user_branch_permissions_repository.dart`، وتنفيذ `lib/data/repositories/user_branch_permissions_repository_impl.dart` (عميل الشبكة: `ServerProxy.getJson/put` — أُضيفت `getJson` في `server_proxy_admin.dart`؛ المضيف/المستقل: الخدمة المحلية بعد بوابة `user_permissions_manage`)، ومزوّدات `lib/data/providers/user_branch_permissions_providers.dart` (+ تصدير في `providers.dart`).
4. **مبدّل الفرع:** لم يوجد مبدّل قائم إلا `MirrorBranchSelector` (للمرآة فقط)؛ ما سواه فلاتر محلية. أُضيف `lib/data/providers/permission_branch_provider.dart` و`lib/presentation/user_branch_permissions/widgets/permission_branch_switcher.dart` (سطر في `app_shell.dart:~851`). **القرار:** المبدّل يغيّر **فرع حساب الصلاحيات فقط** (`permissionBranchIdProvider` الذي يستهلكه `currentUserPermissionsProvider` وهو ما زال يُبطَل بتغيّر `activeBranchIdProvider`)، ولا يغيّر `activeBranchIdProvider` لأن ~35 موضعاً تقرؤه (ترقيم السندات وفرع التشغيل المالي، مستودع البيع الافتراضي، فئات الـPOS، فلاتر التقارير). الحالة في الجلسة منسوبة لمستخدمها؛ لا يظهر لمن له فرع واحد ولا على المرآة والعميل. اسمه «فرع الصلاحيات».
5. **الشاشة:** `lib/presentation/user_branch_permissions/` (الشاشة، قائمة الأكواد بتبديل ثلاثي، الحوارات: السبب/الفعلية/النسخ). مدخل «الفروع والصلاحيات» في قائمة كل مستخدم بـ`users_management_picpos_screen.dart` (+5 أسطر، يُخفى بلا `user_permissions_manage`). (أ) تبويب لكل فرع + «كل الفروع» وقائمة المجموعة (الفراغ = العامة)؛ (ب) ~280 كوداً مع بحث وفئة، المعدَّلة فردياً أولاً، شارة «المنع يغلب المنح»، سبب إلزامي؛ (ج) الصلاحية الفعلية؛ (د) نسخ فرع إلى فرع كسلسلة منح مع تقرير (تستمر بعد فشل كود ولا تتراجع، وكل منحة مسجَّلة في التدقيق)؛ (هـ) الإخفاء؛ (و) لا فروع/فرع محذوف/خادم أقدم/خطأ شبكة مع إعادة محاولة/تحميل؛ (ز) RTL بمكوّنات `picpos_shell`. تمت إضافة 53 مفتاحاً في آخر `assets/i18n/en.json`.
6. **إنفاذ مرتبط:** `user_permissions_manage` صار منفَّذاً فخرج من `kV201UnenforcedPermissionCodes` (`permission_master_entries_v201.dart`) وحُدِّث العقد المقابل `permission_nontoggleable_registry_test.dart` (17→16). (اكتشفه `permission_enforcement_coverage_test` في الجولة.)

## الاختبارات الجديدة
- `test/unit/user_permissions_routes_test.dart` — 14 (HTTP حقيقي: الصلاحية، منح/تبديل/إلغاء/row_version، السبب، التدقيق، الحدود، الكود الوهمي، الحرج، التصعيد الذاتي، حصر الفروع، الصلاحية الفعلية، التكامل مع `requirePermission` بفرع الجهاز، لا outbox).
- `test/unit/user_branch_permission_row_state_test.dart` — 13 (منطق الحالة، الفلترة، النسخ).
- `test/unit/user_branch_permissions_repository_impl_test.dart` — 10 (قاعدة حقيقية + سلسلة المبدّل: التبديل يغيّر الصلاحيات ولا يغيّر الفرع النشط).
- `test/widget/user_branch_permissions_screen_test.dart` — 26 (الأقسام، الحالات، التبديل الثلاثي والسبب، الرفض، المجموعة، الفعلية، النسخ، البحث/الفئة، فراغ/محذوف/شبكة/تحميل/خادم أقدم/حجب، إخفاء البند، المبدّل ≥2 وواحد، 1920).
- **الفشل أولاً:** عطّلتُ مؤقتاً فحصي التصعيد الذاتي والسبب في الخدمة فسقطت 005 و008 (ثم أُعيد الكود). باقي الاختبارات كُتبت مع الكود ونجحت من أول تشغيل ما عدا إصلاحات اختبارات (فئة `pos` خارج الإطار، نص «محذوف» مكرر، انتهاء مهلة 009/010 بسبب مزوّد Stream فاستُبدل بقراءة مباشرة).

## اللقطات (`D:\qa\screens\p3b2\`، `P3B2_SNAPSHOTS=1`)
`01_main_3branches_1366.png` (3 فروع بمنح مختلطة) · `11_branch2_group_override_1366.png` · `02_deny_wins_badge_1366.png` · `03_reason_dialog_1366.png` · `04_effective_permissions_1366.png` · `05_empty_no_branches_1366.png` · `06_network_error_1366.png` · `07_host_older_than_201_1366.png` · `08_main_3branches_1920.png` · `09_branch_switcher_1366.png` · `10_branch_switcher_1920.png`. (قبل آخر تعديل ترتيب «المعدَّلة أولاً» أُعيد توليدها في التشغيل الأخير؛ راجعتُ بصرياً 01 و03 فقط.)

## نتائج التحقق
- `flutter analyze lib`: 0 أخطاء/تحذيرات (info سابقتان). `dart analyze test`: 0 أخطاء/تحذيرات، infos فقط (بعضها في اختباراتي: const/dynamic).
- `test/structural` كاملاً: **picpos +956 نجح، default +956 نجح** (بما فيه file_size_ratchet وحارس data/database وi18n).
- الجولة الموسّعة: 74 ملفاً (كل `permission_*|role_*|user_*|auth_*|branch_*|login_*|settings_*|add_user*|users_*|server_proxy*|app_shell|mirror_status|i18n_locale|host_schema|api_routes*` + اختباراتي + حراس P3-ب1): picpos +731 و default +731، فشل واحد في كلتيهما هو `permission_enforcement_coverage_test` (البند 6 أعلاه) وأُصلح؛ أُعيد تشغيله مع `permission_nontoggleable_registry_test` تحت العلامتين: ناجحان. **لم أُعد تشغيل الـ74 كاملة بعد الإصلاح.**
- `tool/pg/run_http_e2e.ps1`: **+64 نجح بلا فشل** (J11.2 نجح هذه المرة).
- اختباراتي كلٌّ على حدة بالبوابة تحت picpos فقط؛ تحت default مرّت ضمن الجولة الموسّعة فقط.
- **انحراف عن الإجراء:** الجولة الموسّعة شُغّلت بأمر `flutter test` واحد لعدة ملفات عبر `flutter_serial` + `with_sqlcipher` بنفس بيئة البوابة (وليس بوابة لكل ملف) لضيق الوقت؛ والبنيوي والاختبارات المفردة بالبوابة الرسمية.

## ما لم يتحقق / ما بقي
- **DEFECT-121 (مفتوح):** مجموعة الفرع لا تصل قاعدة العميل بالمزامنة (`GET /api/user-branch-access` واستراتيجية اللقطة بلا `roleName`)؛ المضيف هو الحكَم وشاشة الإدارة تقرأ من المضيف، لكن حساب الصلاحية المحلي على العميل يتجاهلها.
- شاشة الإدارة لم تُختبر من خلال شاشة المستخدمين الفعلية (اختُبر بند القائمة بمكوّن مساعد)، ولا على عميل شبكة حقيقي (`viaHost`)، ولا مع `isClient` فعلياً في الحارس.
- لم يُمرَّر `documentBranchId` من مسارات الكتابة (بند P3-ب1 الباقي).
- المسارات غير مفتوحة لجلسة الويب (`webWritePrefixes`) عمداً.
- مخازن المدير المالي بلا حصر (قرار معلَّق من P3-ب1).

## تناقضات تحتاج قراراً
1. منع التصعيد الذاتي في المسارات الجديدة يشمل مدير النظام (نص المهمة/§3-ج: المستثنى من القاعدة 2 فقط)، بينما `permission_self_escalation_guard.dart` من P3-ب1 يستثنيه منهما معاً. أبقيتُ المساعد دون تغيير؛ هل يوحَّد؟
2. نطاق المبدّل (الصلاحيات فقط) مقابل «الفرع النشط» الكامل: يحتاج قرار المالك إن أراد توجيه المستندات أيضاً.
3. نسخ الفروع بلا تراجع عند فشل جزئي (يُبلَّغ في التقرير).
