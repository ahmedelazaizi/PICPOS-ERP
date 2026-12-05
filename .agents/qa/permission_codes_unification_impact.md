# أثر توحيد رموز الصلاحيات وفق المصفوفة الجديدة (M01–M32) — وثيقة تحليل قراءة فقط

المنفِّذ: Avalon — التاريخ: 5-12-2026 — النطاق: قراءة فقط (لم يُعدَّل أي ملف في الشجرة عدا هذه الوثيقة).

الحالة: مكتملة.

## 0. الخلاصة التنفيذية
1. **إعادة تسمية كل الرموز ترحيل بيانات لا مخطط.** لا جدول ولا عمود ولا خام ولا Drift. و**عدّ v8 (15 جدولاً/274 عموداً، لا 275) لا يتغير.**
   - المرجع المقيّد الوحيد permissions.code، وole_permissions يربط بالرقم فيتبع تلقائياً بـUPDATE في مكانه.
   - ما يخزّن النص بلا مفتاح أجنبي: user_branch_permissions.permission_code وsod_conflicts، وقائمة 201_known_permission_codes في الإعدادات (§2-ب).
   - السجلات التاريخية في ctivity_logs لا تُعدَّل، وتُترجم في العرض (§2-ج).
2. **الحجم المقيس بسكربت:** 279 رمزاً تظهر في **9319 موضعاً عبر 914 ملفاً** (710 كوداً و204 وثائق).
   - **لكن تغيير القيمة وحدها مع إبقاء أسماء الثوابت يمس 274 ملف كود فقط.** منها 188 اختباراً و44 في lib، و10 في السحابي، و29 في الهاتف والحزم.
   - الواجهة والمضيف شبه محصّنين: 177 من 182 ملف واجهة و43 من 49 ملف مضيف تمر بالثوابت (§1-ج).
3. **أعلى خطر في الانتقال ليس في القاعدة بل في حدّ النشر:** سحابي قديم يستقبل رموزاً جديدة يُبطل أجهزة الإدارة ويمسحها ([admin_service.dart:182-184](<server/lib/src/service/admin_service.dart#L182-L184>)). والعلاج مطبِّع في السحابي وترتيب نشر. **و«جدول الربط المؤقت» يلزم في هذه الحالة ونظائرها فقط** (§3-د).
   - older_client_200_compat_test لا يحرس الرموز ويبقى صالحاً كله (§3-ج).
4. **المصدر الواحد:** حزمة Dart صرفة جديدة packages/picpos_permissions تصل إلى الأطراف الخمسة. لا حزمة قائمة تفعل ذلك.
   - سجل نوعي مفتاحه رقم المصفوفة، ومعه legacy واسم الثابت والوحدة والشاشة والنصوص والحالات والمنح الافتراضية وبوابة الخادم.
   - تُولَّد منه الثوابت والتصدير بأداة عادية لا uild_runner، ويُشتق منه masterList والسجلات وقوائم السحابي والهاتف.
   - وتضمنه 8 اختبارات بنيوية، منها «لا قيمة حرفية خارج السجل» و«اختبار جميع الصلاحيات» (§4).
5. **الخطة خمس دفعات بـ9.5–17 جلسة** (+2–4 لتحويل الاختبارات)، والزيادة الصافية على خطة الصلاحيات السابقة **6–12**.
   - ثلاث دفعات بلا تغيير سلوك تسبق قلب القيم.
   - الدفعتان 2 و4 تنتظران نهاية موجة حذف الواجهات الميتة، لأنها تعدّل سجل الإنفاذ وحارس التكافؤ في كل دفعة، وسكربتاتها تقرأ الرموز بتعبير سيعمى عن صيغة M09.01.03 (§5).
6. **لا شيء يحجب التوليد.** المقترح ثلاثة بنود لفحوص ما قبل التوليد، أهمها **البند 14: تجميد خريطة الـ279 رمزاً باختبار** طوال النافذة الحصرية (§6-ب).
   - والأسئلة التي تحجب **الدفعة 4 وحدها**: س-1 (ترقيم الرموز غير الموجودة في المصفوفة)، وس-2 (ثبات الترقيم)، وس-4 (رقم الرمز العام)، وس-5 (أجهزة المالك وترتيب النشر) (§8).
7. **تقاطع واحد يُحسم الآن بلا كلفة:** معرّف الوحدة في إعدادات «الوحدة لكل فرع» يكون M09 لا FeatureKey (§7).

## 1. جرد «أين يظهر رمز الصلاحية»

**الطريقة:** السكربت `D:\qa\coord\scripts\permunif\inventory.py`، ومخرجاته في `out\inventory.json` و`out\inventory.txt`، والتلخيص في `summary.py` → `out\summary.txt`.
- **مصدر الرموز:** يقرأ مدخلات `masterList` الست بنفس طريقة تحليل الفجوة. الناتج **279 مدخلاً، 279 رمزاً مميزاً، منها 42 غير قابل للتبديل** (مطابق لـ[permissions_matrix_gap_analysis.md:40](<.agents/qa/permissions_matrix_gap_analysis.md#L40>)).
- في `PermissionCodes` يوجد **273** `static const String`، منها ثلاثة ليست رموزاً: `cond:` و`allow` و`conditional`. كل الـ270 الباقية داخلة في `masterList`.
- **نطاق المسح:** كل ملفات `.dart/.json/.sql/.md/.yaml/.txt/.ts/.js/.py/.ps1/.csv/.arb/.html` في الشجرة، وعددها **6477 ملفاً**. استُثنيت مجلدات النسخ والبناء: `.git` و`.dart_tool` و`build` و`coverage` و`dist` و`backups` و`logs` و`windows` و`android`، ونسخ العمل `worktrees` و`.claude`.
- **ما يُعدّ موضعاً في الكود:** إما **قيمة حرفية** بين علامتي اقتباس مثل `'pos_discount'`، أو **مرجع ثابت** مثل `PermissionCodes.posDiscount` أو `WarehousePermissionCodes.x` أو `FiscalPermissionCodes.x` أو `MirrorPermissionCodes.x`.
- **ما يُعدّ موضعاً في الوثائق** (`.md/.txt`): الكلمة كاملة بحدود.
- **تصنيف السياق:** نافذة من خمسة أسطر قبل الموضع. إن وُجد فيها `requirePermission(` فالموضع «بوابة خادم». وإن وُجد `PermissionGuard` أو `ensurePermission` أو `can(` أو `hasPermission` أو `requestManagerApproval` أو `PermissionMaskedText` فهو «حارس واجهة». موضع داخل `lib/core/permissions` يُعدّ «سجلاً»، وما عدا ذلك «آخر».

### 1-أ. الإجمالي حسب المنطقة (مقيس)
| المنطقة | المواضع | الملفات | منها قيمة حرفية (مواضع/ملفات) | منها مرجع ثابت (مواضع/ملفات) |
|---|---|---|---|---|
| `lib/core/permissions` (السجلات) | 1213 | 14 | 1163 / 13 | 50 / 3 |
| `lib/data/database` (بذور، هجرات، DAO) | 579 | 31 | 506 / 9 | 73 / 23 |
| `lib/presentation` | 455 | 182 | 26 / 8 | 429 / 177 |
| `lib/data` الأخرى (مزوّدات، مستودعات) | 244 | 25 | 137 / 2 | 107 / 25 |
| `lib/services/api` (المضيف) | 242 | 49 | 19 / 6 | 223 / 43 |
| `lib` الأخرى (`domain` و`services`) | 59 | 15 | 8 / 6 | 51 / 10 |
| `lib/web` | 0 | 0 | — | — |
| `test/` و`integration_test/` | 2337 | 351 | 1427 / 188 | 910 / 203 |
| `server/lib` و`bin` (السحابي) | 25 | 2 | 25 / 2 | 0 |
| `server/test` | 47 | 8 | 47 / 8 | 0 |
| `mobile_warehouse` (lib/test) | 23 / 40 | 7 / 8 | كلها حرفية | 0 |
| `mobile_pos` (lib/test) | 11 / 21 | 2 / 2 | كلها حرفية | 0 |
| `mobile_admin` (lib/test) | 5 / 17 | 1 / 2 | كلها حرفية | 0 |
| `mobile` (المندوب السحابي) | 0 | 0 | — | — |
| `packages/picpos_api_client` | 23 | 8 (2 في `lib`، و6 اختبارات) | كلها حرفية | 0 |
| `packages` الأخرى | 0 | 0 | — | — |
| `tool/` | 23 | 3 | 11 / 2 | 12 / 1 |
| `invoice_templates` (تصميم HTML) | 1 | 1 | 1 / 1 | 0 |
| **الوثائق** (`.agents` و`docs` وكل `.md/.txt`) | 3954 | 203 | — | — |
| **المجموع** | **9319** | **914** (710 كود + 204 وثيقة تقريباً) | — | — |

- **لا رمز في الملفات المولّدة:** صفر في `*.g.dart`، ومنها [database.g.dart](<lib/data/database/database.g.dart>).
- **سياق المواضع في `lib`:**
  - في `lib/presentation`: 285 «حارس واجهة» و170 «آخر». الآخر: قوائم رموز، ومعاملات `permission:` على سطر بعيد، ودوال `canX`.
  - في `lib/services/api`: 153 «بوابة خادم» و89 «آخر»، مثل `server_price_discount_guard.dart` ونطاقات `_m1PosScope`.
  - في `lib/core/permissions`: 1195 «سجل».
  - [لم أتحقق] من دقة التصنيف موضعاً موضعاً، فهو نمط نصي.
- **لا تركيب ديناميكي للرموز في `lib`:** البحث عن قوالب `'…$x_view'` و`'pos_$…'` لم يجد إلا `'hr_$operation'` في [log_operations.dart:79](<lib/services/logging/log_operations.dart#L79>)، وهو اسم فعل تدقيق لا رمز صلاحية. فالجرد النصي كامل، بشرط أن تبقى هذه القاعدة.
- **علامات `cond:<code>` تُحسب في الذاكرة ولا تُخزَّن:** تُبنى في `_conditionalMarkers` من `role_permissions.grant_mode` ([permissions_dao.dart:402-417](<lib/data/database/daos/permissions_dao.dart#L402-L417>))، وتُعرَّف في [permission_codes.dart:1005-1012](<lib/core/permissions/permission_codes.dart#L1005-L1012>). فهي تتبع الرمز تلقائياً.

### 1-ب. عيّنة ممثّلة (عدد المواضع حسب المنطقة؛ «ملفات» = كل الملفات بما فيها الوثائق)
| الرمز | الفئة | ملفات | lib (سجلات/بذور/واجهة/مضيف/أخرى) | اختبارات | سحابي | هاتف/حزم | وثائق |
|---|---|---|---|---|---|---|---|
| `pos_access` | pos | 79 | 5/6/1/6/4 | 150 | 0 | 0 | 55 |
| `pos_discount` | pos | 60 | 4/3/12/10/2 | 55 | 0 | 2 | 37 |
| `sales_create` | sales | 63 | 6/3/1/5/2 | 54 | 0 | 0 | 38 |
| `purchases_edit` | purchases | 30 | 3/2/3/4/1 | 13 | 0 | 0 | 8 |
| `reports_view` | reports | 41 | 9/11/0/0/13 | 6 | 2 | 2 | 65 |
| `hr_payroll_post` | hr | 15 | 2/4/1/0/0 | 8 | 1 | 0 | 9 |
| `user_permissions_manage` | users | 22 | 5/0/0/1/2 | 6 | 0 | 0 | 19 |
| `stock_count_submit` | warehouse_mobile | 14 | 5/0/0/0/0 | 6 | 0 | 6 | 22 |
| `fiscal_year_close` | accounting | 4 | 1/0/0/0/1 | 0 | 0 | 0 | 3 |
| `pos_view_cost` (غير قابل للتبديل) | pos | 14 | 3/1/0/0/0 | 0 | 0 | 0 | 14 |

- **توزيع الملفات غير الوثائقية لكل رمز:** الأدنى 1، والوسيط 9، والمئين 90 يساوي 21، والأقصى 52. مجموع أزواج (رمز، ملف) **3201**.
- **حضور الرموز حسب المنطقة:** الـ279 كلها في `lib`. منها 250 في الاختبارات، و87 في `lib/services/api`، و179 في `lib/presentation`. **12 فقط في السحابي و29 في الهاتف والحزم**، وقوائمها في `out\summary.txt`.
- **الأكثر انتشاراً:** `pos_access` في 79 ملفاً، ثم `sales_create` 63، و`purchases_create` و`pos_payment_credit` 62 لكل منهما، ثم `pos_discount` 60.

### 1-ج. كم ملفاً يتأثر بإعادة تسمية كل الرموز؟ (الجواب المقيس)
الأثر يتوقف على **ما** يُعاد تسميته. لكل رمز اليوم اسمان: قيمة نصية تُخزَّن وتعبر السلك، مثل `pos_discount`، واسم ثابت في Dart، مثل `posDiscount`.

| السيناريو | ملفات الكود | ملفات الوثائق | الملاحظة |
|---|---|---|---|
| **(أ) تغيير القيمة النصية فقط** وإبقاء أسماء الثوابت، فتصير `PermissionCodes.posDiscount = 'M09.xx.yy'` | **274** ملفاً فيها قيمة حرفية: 13 سجلاً، و9 بذور وهجرات، و8 واجهة، و6 مضيف، و2 مزوّد، و6 أخرى في `lib`، و188 اختباراً، و10 في السحابي (2 كود + 8 اختبار)، و29 في الهاتف والحزم، و2 أداة، و1 قالب HTML | ~204 | **الواجهة والمضيف شبه محصّنين:** 177 من 182 ملف واجهة و43 من 49 ملف مضيف تمر بالثوابت. ويتركّز العمل في السجلات والبذور والاختبارات والهاتف والسحابي |
| **(ب) تغيير القيمة واسم الثابت معاً** | **710** ملفاً: 274 حرفية و485 بالثوابت، والتداخل 49 | ~204 | يمس كل الواجهة والمضيف بلا فائدة تشغيلية |
| **(ج) لا تغيير للقيمة، والترقيم حقل عرض** | 0 | 0 | هذا ما رفضته الشركة في ص-3 ([hr_perm_answers.txt:13](<D:/qa/replies_05_12/hr_perm_answers.txt>)) |

- **التوصية للتنفيذ هي (أ):** القيمة النصية تتوحّد وفق المصفوفة لأنها المرجع المخزَّن والعابر للسلك، وهذا جوهر «منع ازدواج المرجع». أما اسم الثابت في Dart فيصير **مولَّداً** من السجل المركزي (§4).
- يجوز توليد أسماء الثوابت لاحقاً بصيغة المصفوفة، مثل `PermissionCodes.m09_01_01`، أو بصيغة وصفية مع الرقم. هذا قرار شكلي بكلفة (ب)، ويُنصح بتأجيله أو تنفيذه آلياً بإعادة تسمية الرموز في المحلل لا يدوياً.
- **أرقام الاختبارات:** في الشجرة **2395** ملف `_test.dart` فيها **16800** حالة `test(`/`testWidgets(` بعدّ نصي لبدايات الأسطر. منها **364 ملفاً** تذكر رمزاً وفيها **3062** حالة، أي نحو 18% من الحالات تقع في ملفات معرّضة. [لم أتحقق] من الرقم «19 ألفاً»؛ الفرق محتمل من الحالات المولّدة داخل حلقات أو من `group`.

### 1-د. تحذير مقيس: رموز تتطابق نصياً مع قيم ليست صلاحيات
بعض قيم الرموز تُستعمل أيضاً **أسماءَ أفعال تدقيق أو فئات حركة**، فالاستبدال النصي الأعمى يكسرها:
- `'pos_discount'` اسم فعل في سجل النشاط ([activity_log_picpos_screen.dart:171](<lib/presentation/activity_log_picpos/screens/activity_log_picpos_screen.dart#L171>) و[:309](<lib/presentation/activity_log_picpos/screens/activity_log_picpos_screen.dart#L309>) و[:321](<lib/presentation/activity_log_picpos/screens/activity_log_picpos_screen.dart#L321>)).
- `'fiscal_year_close'` فعل تدقيق ([log_financial.dart:20](<lib/services/logging/log_financial.dart#L20>)).
- `'stock_audit'` فعل تدقيق ([log_inventory.dart:39](<lib/services/logging/log_inventory.dart#L39>)).
- `'customer_refund'` فئة حركة خزينة ([treasury_reports_dao.dart:339](<lib/data/database/daos/treasury_reports_dao.dart#L339>)).
- **فإعادة التسمية تُنفَّذ من السجل المركزي وبمحلل يعرف المرجع**، أي يستبدل مراجع `PermissionCodes.x` وقيم السجلات فقط، **لا باستبدال نصي أعمى على القيم**. والقيم الحرفية الـ19 في المضيف و26 في الواجهة تُراجع يدوياً واحدة واحدة.
- العدد الكلي لهذه المتجانسات [لم أتحقق]. السكربت يعدّها «مواضع رمز» فيرفع الأرقام قليلاً، والأمثلة أعلاه هي ما راجعته يدوياً.

## 2. أين تُخزَّن الرموز في قاعدة البيانات

### 2-أ. جرد مواضع التخزين (مقروء من المصادر)
| الموضع | ماذا يخزّن | نوع الربط | الدليل |
|---|---|---|---|
| `permissions.code` | **القيمة النصية لكل رمز**، وهي المرجع الوحيد للرمز | `UNIQUE`، بلا CHECK. وعلى PG يضيف الإقلاع `permissions_code_unique` إن غاب | [auth_tables.dart:25](<lib/data/database/tables/auth_tables.dart#L25>)، [database_startup.dart:445-450](<lib/data/database/database_startup.dart#L445-L450>) |
| `role_permissions` | **لا رمز نصي**: `permission_id` رقمي مع `grant_mode` | مفتاح أجنبي إلى `permissions.id`، والمفتاح الأساسي (دور، صلاحية) | [auth_tables.dart:33](<lib/data/database/tables/auth_tables.dart#L33>)، [:54](<lib/data/database/tables/auth_tables.dart#L54>)، [:57](<lib/data/database/tables/auth_tables.dart#L57>) |
| `user_branch_permissions.permission_code` | **رمز نصي**، عمداً لا `permissions.id` لأن «المعرّفات تختلف بين الأجهزة» | بلا مفتاح أجنبي ولا CHECK. فهرس فريد جزئي خام (مستخدم، فرع، رمز) | [user_branch_permission_tables.dart:22-23](<lib/data/database/tables/user_branch_permission_tables.dart#L22-L23>)، [schema_v201.dart:400](<lib/data/database/schema_v201.dart#L400>) |
| `sod_conflicts.permission1/permission2` | رمزان نصيان، مثل `'approve_journal'` في البذرة | بلا مفتاح أجنبي، ومتزامن (`globalId`) | [enterprise_tables.dart:191-192](<lib/data/database/tables/enterprise_tables.dart#L191-L192>)، [sod_matrix_dao.dart:15](<lib/data/database/daos/sod_matrix_dao.dart#L15>) |
| `sod_violations.detected_action` | نص الفعل المكتشف، وقد يكون رمزاً [لم أتحقق من القيم الفعلية] | نص حر | [enterprise_tables.dart:213](<lib/data/database/tables/enterprise_tables.dart#L213>)، [sod_matrix_dao.dart:173](<lib/data/database/daos/sod_matrix_dao.dart#L173>) |
| `activity_logs.description` | نص حر يحمل الرمز. اعتماد المدير يكتب `permission=$permission`، واستعمال إثبات الموافقة يكتب `op=${c.permission}` | نص حر بلا عمود رمز | [auth_tables.dart:133](<lib/data/database/tables/auth_tables.dart#L133>)، [manager_approval_provider.dart:40-48](<lib/data/providers/manager_approval_provider.dart#L40-L48>)، [approval_proof.dart:224-241](<lib/services/api/approval_proof.dart#L224-L241>) |
| `settings['v201_known_permission_codes']` | قائمة JSON بكل الرموز المعروفة، محلية لا تُزامن | قيمة إعداد | [schema_v201.dart:101](<lib/data/database/schema_v201.dart#L101>)، [setting_sync_strategy.dart:111](<lib/services/sync/strategies/setting_sync_strategy.dart#L111>) |
| إثبات الموافقة `X-Approval-Proof` | الحمولة الموقّعة فيها `'op': permission`، ويُطابَق حرفياً `c.permission != permission` ← `mismatch` | **عابر، لا يُخزَّن جدولاً**. لكنه يُنسخ في حمولات صندوق الصادر `approvalProof`، و[لم أتحقق] من بقائه على القرص | [approval_proof.dart:101-130](<lib/services/api/approval_proof.dart#L101-L130>)، [:292-295](<lib/services/api/approval_proof.dart#L292-L295>)، [approval_proof_carrier.dart:7](<lib/services/api/approval_proof_carrier.dart#L7>) |
| السحابي `admin_users.permissions` | قائمة رموز JSONB لمستخدمي لوحة الإدارة، تُدفع من سطح المكتب | `JSONB NOT NULL DEFAULT '[]'`. يُفحص الشكل لا القيم | [migrations.dart:585-595](<server/lib/src/db/migrations.dart#L585-L595>)، [admin_service.dart:45](<server/lib/src/service/admin_service.dart#L45>)، [admin_user_mirror.dart:42-53](<lib/services/admin_snapshots/admin_user_mirror.dart#L42-L53>) |
| الهاتف `mobile_admin` (تخزين آمن) | `admin.permissions`، نسخة من دخول السحابة | تُمسح عند الخروج أو الإبطال | [admin_session.dart:552-557](<mobile_admin/lib/admin_session.dart#L552-L557>) |

**لا تخزين للرمز في:**
- `approval_workflows/steps/requests/decisions`: تربط بالكيان والدور والمستخدم ([enterprise_tables.dart:94-181](<lib/data/database/tables/enterprise_tables.dart#L94-L181>)).
- `user_branch_access`: دور رقمي ([auth_tables.dart:106](<lib/data/database/tables/auth_tables.dart#L106>)).
- مفاتيح `settings`: لا مفتاح مبني من رمز. `maxDiscountPercent` عمود على `users` ([auth_tables.dart:79](<lib/data/database/tables/auth_tables.dart#L79>)).
- **لا جدول باسم `branch_permission_groups`** في الشجرة. البحث عن `class \w*PermissionGroup\w* extends Table` لا يجد شيئاً، و`PermissionGroup` صنف ذاكرة في [permissions_branch_resolver.dart:19](<lib/core/permissions/permissions_branch_resolver.dart#L19>).
- **علامات `cond:`** محسوبة لا مخزّنة (§1-أ).
- `RoleGrantMatrix` كود لا جدول. يُطبَّق منحاً في `role_permissions` بالأرقام ([role_grant_matrix.dart:56](<lib/core/permissions/role_grant_matrix.dart#L56>)).

**مواضع تقرأ أو تكتب بالرمز كقيمة ثابتة في الكود** (تتأثر بإعادة التسمية ككود، لا كمخطط):
- بذور سطح المكتب: [database_seeder_permissions.dart:633](<lib/data/database/database_seeder_permissions.dart#L633>)، و399 موضعاً في الملف.
- البذور على PG: [database_seeder_postgres.dart:243-249](<lib/data/database/database_seeder_postgres.dart#L243-L249>).
- الهجرة v126: [epoch_3_v119_v133.dart:211-255](<lib/data/database/migrations/epoch_3_v119_v133.dart#L211-L255>)، بربط الرمز باستعلام فرعي `p.code = ?`.
- الهجرة v157-166: [epoch_3_v157_v166.dart:90](<lib/data/database/migrations/epoch_3_v157_v166.dart#L90>).
- مخططات HR والمرتجعات: تمنح بنسخ «المصدر ← الهدف» بالرمز، مثل [hr_payroll_schema.dart:75-97](<lib/data/database/hr_payroll_schema.dart#L75-L97>) و[return_drafts_schema.dart:395-419](<lib/data/database/return_drafts_schema.dart#L395-L419>).

### 2-ب. الحكم: ترحيل بيانات أم تغيير مخطط؟
- **إعادة تسمية الرمز = ترحيل بيانات (UPDATE) فقط، بلا أي تغيير مخطط: لا جدول، ولا عمود، ولا جدول خام، ولا Drift.**
  - السبب البنيوي: المرجع الوحيد المقيّد هو `permissions.code` (نص `UNIQUE`). و`role_permissions` يربط بالرقم، فيتبع تلقائياً إن حُدِّث النص في مكانه (`UPDATE permissions SET code = :new WHERE code = :old`) بدل الحذف والإدراج.
  - ما يخزّن النص بلا مفتاح أجنبي يُحدَّث بـUPDATE مقابل: `user_branch_permissions.permission_code` و`sod_conflicts.permission1/2`. وكذلك قيمة `v201_known_permission_codes`، أو تُعاد كتابتها من السجل.
  - **لا CHECK ولا enum على القيم** (§2-أ)، فطول القيمة الجديدة مثل `M09.01.01` (9 أحرف) يقع داخل `withLength(max: 100)`. والنقطة مقبولة في عمود نصي.
  - **تحفّظ وحيد:** اختبار أو منطق يفترض صيغة `snake_case` في الرمز، مثل استخراج الرمز من رسالة الخطأ في هاتف الكاشير بالتعبير `(?:permission_denied:|lacks permission: )([a-z_]+)` ([user_facing_error.dart:33](<mobile_pos/lib/l10n/user_facing_error.dart#L33>)). **الصيغة `M09.01.01` لا تطابقه**، فيلزم تحديثه (§3).
- **لا يمسّ عدّ v8:** العدّ المعتمد هو **15 جدولاً و274 عموداً** ([schema_202_design_v8.md:9](<.agents/qa/schema_202_design_v8.md#L9>) و[:274](<.agents/qa/schema_202_design_v8.md#L274>))، لا 275 كما ورد في الطلب.
  - لا أحد من الجداول الخمسة عشر جدول صلاحيات ([:240-254](<.agents/qa/schema_202_design_v8.md#L240-L254>)).
  - و«لا شيء من §2 (…والصلاحيات…) يضيف جدولاً أو عموداً Drift» ([:319](<.agents/qa/schema_202_design_v8.md#L319>)).
  - **وإعادة التسمية لا تضيف شيئاً.**
- **سابقة قائمة لنفس النوع من الترحيل:** `applyV201Permissions` يحذف رموزاً متقاعدة (`kV201RetiredPermissionCodes`) ومنحها بـSQL بيانات، على كل عقدة، قبل فحص وضع العميل ([schema_v201.dart:250-262](<lib/data/database/schema_v201.dart#L250-L262>)). **ترحيل إعادة التسمية يُبنى على نفس النمط** مع «UPDATE في مكانه» بدل الحذف. ويُحرس بعلم في `settings` لمرة واحدة، كما في `p1_customer_refund_admin_revoked` ([permissions_dao.dart:636](<lib/data/database/daos/permissions_dao.dart#L636>)). **لا رفع لـ`schemaVersion` يلزمه.**
- **تنبيه إن كان الترحيل «إدراج جديد ثم حذف قديم» بدل UPDATE:**
  - `syncAllPermissions` يدرج كل رمز ناقص من `masterList` عند كل إقلاع، ولا يحذف شيئاً ([permissions_dao.dart:559](<lib/data/database/daos/permissions_dao.dart#L559>)، [:582-586](<lib/data/database/daos/permissions_dao.dart#L582-L586>)).
  - فلو تغيّرت القيم في الكود قبل تشغيل الترحيل، **سيُدرج 279 رمزاً جديداً بجوار القدامى، ويُمنح الجديد كله لـ`مدير النظام`** ([:599-629](<lib/data/database/daos/permissions_dao.dart#L599-L629>))، **بينما تفقد بقية الأدوار منحها** لأن منحها على المعرّفات القديمة.
  - **فالترتيب الإلزامي: الترحيل (UPDATE بالخريطة) يسبق `syncAllPermissions` في الإقلاع نفسه.** ويُختبر بقاعدة بذرة من النسخة السابقة.

### 2-ج. سجلات التدقيق التاريخية التي تحمل الرمز القديم
- **لا تُعدَّل.** `activity_logs` سجل رقابي، والرمز فيه داخل `description` نصاً حراً ([manager_approval_provider.dart:40-48](<lib/data/providers/manager_approval_provider.dart#L40-L48>)). وتعديله يُفسد قيمته الإثباتية ويتطلب تحليل نص حر.
- **العرض:** شاشة السجل تعرض النص كما هو. فيُضاف في طبقة العرض فقط ترجمة «رمز قديم ← رمز جديد واسمه» من جدول الربط المؤقت (§3-د)، **وهذا الاستعمال الدائم الوحيد المبرّر لجدول الربط بعد الانتقال**، بوصفه قاموس قراءة لا مرجع تنفيذ.
- **ذاكرة منع إعادة استعمال الإثبات:** `fingerprintOf` يقرأ `activity_logs` بالبادئة `nid=$nonce` لا بالرمز ([approval_proof.dart:209-216](<lib/services/api/approval_proof.dart#L209-L216>)). فإعادة التسمية لا تكسر منع الإعادة.
  - **أثر عابر:** إثبات موافقة صُكّ قبل الترحيل برمز قديم يُرفض بعده (`mismatch`). المدة قصيرة لأن الإثبات لعملية واحدة. [لم أتحقق] من مدة صلاحيته بالضبط.
- **`sod_violations.detected_action`:** يُعامل كسجل تاريخي فلا يُعدَّل. أما `sod_conflicts` فهو **تعريف حي**، فيُرحَّل.

## 3. المزامنة والتوافق

### 3-أ. كيف تنزل الرموز (مقروء)
| القناة | الآلية | المطابقة | الدليل |
|---|---|---|---|
| `permissions` ← فرع عميل سطح مكتب | `PermissionSyncStrategy` | **بالرمز** (`byCode[code]`). الرمز الجديد يُدرج، والقائم يُحدَّث اسمه وفئته. **لا حذف أبداً**، فالرمز الذي أسقطه الخادم يبقى عند العميل | [permission_sync_strategy.dart:44-78](<lib/services/sync/strategies/permission_sync_strategy.dart#L44-L78>) |
| `role_permissions` ← عميل | `RolePermissionSyncStrategy` | **بالرمز** (`permissionCode` و`roleName` بجانب المعرّفات، [api_get_system.dart:162-175](<lib/services/api/routes/api_get_system.dart#L162-L175>)). **الخادم يغلب**: إدراج ثم حذف كل صف محلي ليس في قائمة الخادم. و`grant_mode` لا يعبر | [role_permission_sync_strategy.dart:124-136](<lib/services/sync/strategies/role_permission_sync_strategy.dart#L124-L136>) |
| `user_branch_permissions` ← عميل | السحب العام بالفرع، بالمعرّف `globalId`. والرمز نص يعبر كما هو | بالصف، لا بالرمز | [api_sync_pull_tables.dart:77](<lib/services/api/routes/api_sync_pull_tables.dart#L77>)، [delta_pull_service.dart:94](<lib/services/delta_pull_service.dart#L94>) |
| بذر الصلاحيات على العميل | **يُتخطّى في وضع العميل**: لا `syncAllPermissions` محلياً | — | [database_startup.dart:1468-1478](<lib/data/database/database_startup.dart#L1468-L1478>) |
| الكاشير `mobile_pos` | قائمة رموز المستخدم في `policy.permissions` ضمن bootstrap | يُستعمل للعرض فقط: لاحقة «يحتاج موافقة» لأربعة رموز دفع مكتوبة حرفياً | [api_routes_m1_pos.dart:154](<lib/services/api/routes/api_routes_m1_pos.dart#L154>)، [pos_payment_dialog.dart:44-54](<mobile_pos/lib/screens/pos_payment_dialog.dart#L44-L54>) |
| المستودع `mobile_warehouse` | `GET /api/m1/wh/session`، مرشّحة بالقائمة البيضاء `kWhVisiblePermissions` (9 رموز) | `can(code)` حرفي، مثل `info.can('stock_count_submit')` | [wh_read_handlers.dart:29-39](<lib/services/api/m1_wh/wh_read_handlers.dart#L29-L39>)، [:102-105](<lib/services/api/m1_wh/wh_read_handlers.dart#L102-L105>)، [home_page.dart:86-90](<mobile_warehouse/lib/screens/home_page.dart#L86-L90>) |
| الإدارة `mobile_admin` ← السحابي | سطح المكتب يدفع رموز المستخدم إلى `admin_users.permissions`، والهاتف يقرأها من دخول السحابة | مطابقة حرفية. السحابي يكتب رموزه ثابتة: `accessCode` و`kindCodes` و`approvalCodes` و`commandPermissions` | [admin_user_mirror.dart:42-53](<lib/services/admin_snapshots/admin_user_mirror.dart#L42-L53>)، [admin_service.dart:96](<server/lib/src/service/admin_service.dart#L96>)، [admin_commands.dart:32-42](<server/lib/src/service/admin_commands.dart#L32-L42>)، [approvals_page.dart:69-88](<mobile_admin/lib/screens/approvals_page.dart#L69-L88>) |
| المندوب `mobile` | **لا رموز إطلاقاً** (صفر موضع، §1-أ) | — | — |
| الويب | يُخدَم من بناء المضيف نفسه (`lib/web` بلا أي رمز مباشر، §1-أ)، والدخول يعيد رموز المستخدم | نفس إصدار المضيف دائماً | [api_web_session_handler.dart:194](<lib/services/api/api_web_session_handler.dart#L194>) |

### 3-ب. سلوك جهاز بنسخة قديمة بعد تغيّر الرموز على الخادم
**المبدأ الحاكم:** القرار النهائي على المضيف أو السحابي دائماً (`requirePermission`، و`AdminUser.has`). فالجهاز القديم **يفشل مغلقاً** في الواجهة ولا يكتسب صلاحية. الخطر تشغيلي (قفل)، لا أمني، **عدا حالة واحدة** هي السحابي (الصف الأخير أدناه).

| الجهاز القديم | ما يحدث | الخطورة |
|---|---|---|
| **عميل سطح مكتب قديم مع مضيف جديد** | يسحب الرموز الجديدة فتُدرج بجوار القديمة، لأن الحذف غير موجود. ويُعاد ربط `role_permissions` على الجديدة ويُحذف ربط القديمة لأن الخادم يغلب. **حرّاسه تسأل عن القيم القديمة، فتُرفض كلها**: الأزرار تختفي، والشاشات تُغلق، ما عدا تجاوز `مدير النظام` | قفل شبه كامل، آمن. العلاج: ترقية العميل؛ لا عملاء حاليون |
| **الكاشير القديم مع مضيف جديد** | الكتابات تمر بمسارات محروسة بالرمز الجديد على المضيف، فتعمل. الأثر التجميلي: لاحقة «يحتاج موافقة» تظهر على كل طرق الدفع الأربعة لأن الرمز غير موجود في القائمة. ورسائل خطأ الرمز تسقط إلى النص العام، لأن التعبير `([a-z_]+)` لا يطابق `M09.01.01` ([user_facing_error.dart:33](<mobile_pos/lib/l10n/user_facing_error.dart#L33>)، [:64](<mobile_pos/lib/l10n/user_facing_error.dart#L64>)) | منخفضة |
| **المستودع القديم مع مضيف جديد** | المضيف يرشّح بالقائمة الجديدة ويرسل قيماً جديدة. و`can('stock_count_submit')` القديم يفشل، **فتختفي بلاطات الاستلام والجرد والاعتماد**. والكتابات محروسة على المضيف | قفل وظيفي في الهاتف، آمن |
| **الإدارة القديم مع سحابي جديد** | أزرار الاعتماد تختفي ([approvals_page.dart:368-383](<mobile_admin/lib/screens/approvals_page.dart#L368-L383>)) | قفل، آمن |
| **⚠️ سحابي قديم مع سطح مكتب جديد** | المرآة تدفع القيم الجديدة إلى `admin_users.permissions`. والسحابي القديم يبحث عن `'mobile_admin_access'` الحرفي، **و«من فقد `mobile_admin_access` تُبطَل كل أجهزته الإدارية»** ([admin_service.dart:182-184](<server/lib/src/service/admin_service.dart#L182-L184>)): 401 `device_revoked` ثم مسح التطبيق. **فهاتف إدارة المالك الحقيقي يُبطَل ويُمسح ويحتاج إعادة إقران** | **أعلى خطر في الانتقال**: إجراء هدّام لا رجعة فيه عبر حدّ نشر منفصل |

**الأجهزة الفعلية اليوم:** لا عملاء، بحسب جواب ص-3. يبقى جهاز التطوير والمضيف، وهاتف المالك الحقيقي الذي تذكره خطط `phone_e2e`، والخادم السحابي بنشر مستقل. [لم أتحقق] من أي التطبيقات مثبّت على هاتف المالك الآن، ولا من إصدار السحابي المنشور. **السحابي وهاتف المالك هما حدّا النشر الوحيدان اللذان قد يعملان بإصدار مختلف عن المضيف.**

### 3-ج. `older_client_200_compat_test`: هل يحرس الرموز القديمة؟
- **لا.** يقيس ثلاثة أشياء: (1) تجريد الأعمدة الأحدث عند سحب عميل 200؛ (2) قبول كتابة عميل 200 بحمولة قديمة؛ (3) رد 410 `bookings_retired` ([older_client_200_compat_test.dart:1-12](<test/security/older_client_200_compat_test.dart#L1-L12>)).
- يذكر ثلاثة رموز فقط لتجهيز دور اختبار، **بالثوابت**: `PermissionCodes.salesCreate/posPaymentCredit/salesEdit` ([:45-55](<test/security/older_client_200_compat_test.dart#L45-L55>)). **فالسيناريو (أ) في §1-ج لا يمسّه إطلاقاً**: الثابت يحمل القيمة الجديدة، والبذرة تزرعها.
- **ما يبقى منه صالحاً:** كله، حتى يُنفَّذ قرار v8 بإسقاط توافق 200/201 من الكود. وهذا القرار «بعد التوليد» ([schema_202_design_v8.md:51](<.agents/qa/schema_202_design_v8.md#L51>)، [:366](<.agents/qa/schema_202_design_v8.md#L366>)) ومستقل عن الرموز.
- **وحجة «رفض إعادة التسمية لحماية عميل 200»** في [permissions_matrix_gap_analysis.md:288](<.agents/qa/permissions_matrix_gap_analysis.md#L288>) و[:431](<.agents/qa/permissions_matrix_gap_analysis.md#L431>) **سقطت بسقوط موضوعها** («لا عملاء»).
- **`api_handler_perm_gate_grep_test`** لا يقرأ رمزاً: يفحص وجود `requirePermission(` لا قيمته ([api_handler_perm_gate_grep_test.dart:28-44](<test/unit/api_handler_perm_gate_grep_test.dart#L28-L44>)). فلا يتأثر.

### 3-د. متى يفيد «جدول الربط المؤقت أثناء الانتقال»؟
**الشكل المقترح:** ليس جدول قاعدة بيانات بل **ثابت كود مولَّد**: `legacyCodeAliases: Map<String old, String new>`، مشتق من حقل `legacyCodes` في السجل المركزي (§4). يُستعمل في أربعة مواضع محددة فقط، ويُحذف بموعد:
1. **عند استقبال قائمة رموز من طرف أقدم** (السحابي: `upsertUsers`): تُطبَّع القديمة إلى الجديدة قبل الحفظ. **وهو الحل المباشر لخطر الإبطال** في §3-ب، شرط أن يُنشر السحابي الجديد **قبل** سطح المكتب الجديد.
2. **عند إرسال رموز إلى طرف أقدم** (bootstrap الكاشير وجلسة المستودع ومرآة الإدارة): **إرسال الاثنين معاً**، القديم والجديد، في نافذة الانتقال. فيفهمها الهاتف القديم والجديد. والكلفة سطر في كل من ثلاث نقاط إرسال (§3-أ).
3. **عند التحقق من إثبات موافقة صُكّ برمز قديم**: تطبيع قبل المقارنة ([approval_proof.dart:293](<lib/services/api/approval_proof.dart#L293>)). أو يُقبل رفض قصير المدى بدل ذلك.
4. **في عرض سجل التدقيق** (§2-ج): **الاستعمال الدائم الوحيد**، قاموس قراءة.

**متى لا يلزم:** المضيف والويب وعميل سطح المكتب تُرقّى معاً بنفس البناء. والمندوب بلا رموز. فإن رُقّي هاتف المالك والسحابي في نفس يوم المضيف، يكفي البند 4 وحده، ويُختصر الجدول إلى قاموس عرض.

**التوصية:** يُبنى البند 1 حتماً، فهو رخيص ويمنع إجراءً هدّاماً. ويُبنى البند 2 لنافذة واحدة. **ويُحذف كلاهما في الدفعة 5** (§5) باختبار يفشل إن بقي استعمال لـ`legacyCodeAliases` خارج عرض السجل بعد تاريخ محدد.

## 4. تصميم «المصدر المركزي الواحد»

### 4-أ. المصادر المتفرقة اليوم (كلها تحمل الرمز نفسه مكرراً)
| الملف | ماذا يكرر | مواضع الرمز (مقيس) |
|---|---|---|
| [permission_codes.dart](<lib/core/permissions/permission_codes.dart>) | الثوابت، و`masterList`، و`nonToggleable`، و`criticalFinancialOps`، و`categoryNames` | 312 |
| [role_grant_matrix.dart](<lib/core/permissions/role_grant_matrix.dart>) و[role_grant_matrix_v201.dart](<lib/core/permissions/role_grant_matrix_v201.dart>) | المنح الافتراضية لكل دور، **بقيم حرفية** | 282 + 43 |
| [permission_categories.dart](<lib/core/permissions/permission_categories.dart>) | 11 فئة عرض، بقيم حرفية | 218 |
| [web_table_policy.dart](<lib/core/permissions/web_table_policy.dart>) | سياسة قراءة الويب لكل جدول | 96 |
| [permission_enforcement_registry.dart](<lib/core/permissions/permission_enforcement_registry.dart>) | `knownUnenforced` | 93 |
| [screen_access_resolver.dart](<lib/core/permissions/screen_access_resolver.dart>) و[financial_figures_access.dart](<lib/core/permissions/financial_figures_access.dart>) | رموز الشاشات والأرقام المالية | 72 + 31 |
| ملحقات `masterList` الخمسة (`mid`، `v201`، `fiscal`، `warehouse`، `mirror`) | مدخلات بأسماء فئات مختلفة | — |
| [auth_providers.dart](<lib/data/providers/auth_providers.dart>) (`screenPermissionMap`) | دخول الشاشة | 133 |
| [database_seeder_permissions.dart](<lib/data/database/database_seeder_permissions.dart>) و[database_seeder_postgres.dart](<lib/data/database/database_seeder_postgres.dart>) | البذور | 399 + 70 |
| `kWhVisiblePermissions` ([wh_read_handlers.dart:29-39](<lib/services/api/m1_wh/wh_read_handlers.dart#L29-L39>)) | قائمة بيضاء للهاتف، نصفها حرفي | — |
| السحابي `accessCode/kindCodes/approvalCodes/commandPermissions` | رموز ثابتة حرفية | 25 |
| الهواتف (المستودع، الكاشير، الإدارة) | رموز حرفية | 39 |

**هذا هو «ازدواج المرجع» الذي تمنعه الشركة:** نفس القيمة مكتوبة حرفياً في 274 ملفاً (§1-ج).

### 4-ب. البنية المقترحة: سجل نوعي في حزمة Dart صرفة مشتركة
- **المكان:** حزمة جديدة صغيرة `packages/picpos_permissions` بلا أي تبعية، بنفس نمط الحزمتين الصرفتين القائمتين.
- **لماذا حزمة جديدة لا ملف مولَّد منسوخ ولا حزمة قائمة؟**
  - `picpos_rules` يستعملها السحابي والمندوب والكاشير والمستودع، **لكن لا سطح المكتب ولا الإدارة** ([picpos_rules/pubspec.yaml:1-6](<packages/picpos_rules/pubspec.yaml#L1-L6>)).
  - `picpos_api_client` يستعملها سطح المكتب وكل الهواتف، **لكن لا السحابي** ([pubspec.yaml:51-52](<pubspec.yaml#L51-L52>)). وتجرّ `http` و`cryptography`.
  - فلا حزمة قائمة تصل إلى الأطراف الخمسة.
  - **والملف المنسوخ إلى كل تطبيق هو بعينه ازدواج المرجع.**
  - الحزمة الجديدة تُضاف بخمسة أسطر `path:`، في الجذر و`server` و`mobile_pos` و`mobile_warehouse` و`mobile_admin`. والمندوب لا يحتاجها.
- **المدخل (`PermissionAction`)**، وهو ترقية `ActionRegistry` في [permissions_matrix_gap_analysis.md:250-269](<.agents/qa/permissions_matrix_gap_analysis.md#L250-L269>) مع تعديل جوهري واحد: **`ref` هو المفتاح والقيمة المخزّنة، لا حقل ربط**.

  | الحقل | المعنى | يستوعب |
  |---|---|---|
  | `ref` | `M09.01.03`: **الرمز المخزَّن والعابر للسلك والمفتاح الوحيد** | `code` الحالي |
  | `legacy` | قائمة الرموز السابقة، مثل `['pos_discount']` | مصدر `legacyCodeAliases` (§3-د) |
  | `dartName` | `posDiscount`، اسم الثابت المولَّد. يبقى كما هو اليوم فلا تتغير 485 ملفاً (§1-ج) | أسماء ثوابت `PermissionCodes` |
  | `module` و`screen` | `M09` و`M09.01`، مع `ScreenId?` المقابلة | `screenPermissionMap`، وقيد ق-5 |
  | `labelAr` و`labelEn` | نص الإجراء. `labelAr` يبقى مفتاح `tr()` في سطح المكتب | `name` في `masterList` |
  | `kind` | دخول وحدة، أو دخول شاشة، أو إجراء، أو حقل حساس، أو تقرير | — |
  | `allowedStates` و`defaultPresentation` | من {مفعّل، معطّل، مخفي، مشروط} | `showDisabled` المثبّت في الكود |
  | `group` | فئة العرض | `category` و`categoryNames` و`permission_categories.dart` |
  | `toggleable` مع السبب، و`enforcement` مع السبب | — | `nonToggleable` و`knownUnenforced` |
  | `critical` و`autoGrantAdmin` | — | `criticalFinancialOps`، وقرار ص-2 «الجديدة ممنوعة افتراضياً لغير مدير النظام» |
  | `defaultRoles` | الأدوار الافتراضية | `RoleGrantMatrix.defaultGrants` |
  | `serverGate` | مسار المضيف أو أمر السحابي الذي يفحصه | قوائم السحابي الثابتة |
  | `surfaces` | {سطح مكتب، ويب، كاشير، مستودع، إدارة} | `kWhVisiblePermissions` |

- **ما يُولَّد وما يُشتق:**
  - **مولَّد بسكربت Dart عادي** `tool/gen_permissions.dart`، **لا `build_runner`**، فلا يتقاطع مع نافذة التوليد الحصرية:
    1. ثوابت `PermissionCodes` (`static const posDiscount = 'M09.01.03';`).
    2. ملف التصدير للشركة بأعمدة مصفوفتها، وهو «الحصر الفعلي» (ص-2 معتمد).
    3. صفحة توثيق الرموز.
    - اختبار «المولَّد مطابق للمصدر» يفشل إن عُدّل السجل بلا إعادة توليد.
  - **مشتق وقت التشغيل كـgetters، بلا توليد:** `masterList` (فلا يتغير `syncAllPermissions` ولا البذور)، و`nonToggleable`، و`knownUnenforced`، و`criticalFinancialOps`، و`RoleGrantMatrix.defaultGrants`، وفئات العرض، و`kWhVisiblePermissions` (`surfaces ∋ warehouse`)، وقوائم السحابي (`serverGate`)، وشجرة شاشة الإدارة (وحدة ← شاشة ← إجراء).
  - **يُستعمل في الهاتف والويب والسحابي بالاستيراد المباشر** من الحزمة: `Perm.stockCountSubmit` بدل `'stock_count_submit'`. والويب يُخدَم من بناء المضيف فيرثه تلقائياً.

### 4-ج. ما يضمن «لا ازدواج، لا تعارض، لا تكرار» (اختبارات بنيوية في الحزمة والجذر)
1. **تفرّد:** `ref` فريد، و`dartName` فريد، وكل رمز قديم في `legacy` يظهر مرة واحدة فقط في السجل كله، فلا رمزان جديدان لرمز قديم واحد بلا قرار صريح.
2. **الصيغة:** `^M(0[1-9]|[12]\d|3[0-2])\.\d{2}\.\d{2}$`، و`module`/`screen` يطابقان بادئة `ref`.
3. **لا قيمة حرفية خارج السجل (حارس «المصدر الواحد»):**
   - يفشل إن ظهرت قيمة رمز بين علامتي اقتباس في `lib/` أو `server/lib` أو `mobile*/lib` أو `packages/*/lib` خارج الحزمة.
   - اليوم **274 ملفاً** تحمل قيماً حرفية (§1-ج). فيبدأ الاختبار بسقف «يتقلص ولا يكبر»، بنفس عقد [permission_enforcement_registry.dart:22-24](<lib/core/permissions/permission_enforcement_registry.dart#L22-L24>)، ويصل إلى الصفر في الدفعة 4.
   - الاختبارات (`test/`) مستثناة من السقف في البداية، ويُشجَّع فيها `Perm.x`.
4. **التكافؤ مع القاعدة:** مجموعة `masterList` المشتقة = مجموعة `permissions.code` بعد البذر = مجموعة `ref`. وكل `legacy` غائب عن القاعدة بعد الترحيل.
5. **التغطية والإنفاذ:** يبقى `permission_enforcement_coverage_test` كما هو، ويقرأ الحقول بدل القائمتين.
6. **«لا زر بلا صلاحية»:** `ui_action_guard_coverage_test` بسقف لكل ملف ووسوم `PERM-EXEMPT(close|nav|ui)`، كما في [permissions_matrix_gap_analysis.md:271-280](<.agents/qa/permissions_matrix_gap_analysis.md#L271-L280>). نواته موجودة: الأداة [permission_audit.dart](<tool/permission_audit.dart>) تمسح `lib/` و`test/` نصياً بلا Flutter، ويستوردها اختبار ثوابت ([permission_audit.dart:1-7](<tool/permission_audit.dart#L1-L7>)).
7. **الخادم:** كل مدخل له `serverGate` مسار مضيف يقابله `requirePermission(…Perm.x…)` في معالج مسمّى، فيتوسّع اختبار البوابة من 10 ملفات إلى السجل كله ([api_handler_perm_gate_grep_test.dart:28-44](<test/unit/api_handler_perm_gate_grep_test.dart#L28-L44>)). وكل `serverGate` سحابي يقابله مدخل في `commandPermissions`/`approvalCodes` المشتقة.
8. **«اختبار جميع الصلاحيات» (نص الشركة):** اختبار جدولي واحد يمر على كل `ref`: يُنشئ مستخدماً بلا منح فيتوقع الرفض، ثم يمنح `ref` فيتوقع السماح. يجري عبر `userHasPermission`، وعبر `requirePermission` لما له `serverGate`، وعبر `PermissionGuard` لما له `kind=action` بحزمة الاختبار القائمة [permission_gate_runtime_harness_test.dart](<test/widget/permission_gate_runtime_harness_test.dart>). [لم أتحقق] من قدرة الحزمة على التوسّع لـ279 رمزاً دون بطء.

### 4-د. توثيق آلية الإضافة مستقبلاً (محتوى الوثيقة المقترحة `docs/permissions/ADDING_A_PERMISSION.md`)
1. أضف مدخلاً في ملف الوحدة داخل الحزمة، مثل `catalog/m09_pos.dart`، برقم الإجراء التالي الحر في شاشته. **لا يُعاد استعمال رقم متقاعد أبداً.**
2. شغّل `dart run tool/gen_permissions.dart`، فيتحدّث `PermissionCodes` وملف التصدير.
3. احرس الزر بـ`PermissionGuard(permission: PermissionCodes.x)` أو `ActionGate`. وإن كان يكتب، أضف `requirePermission(…, PermissionCodes.x)` في معالج المضيف.
4. اترك `defaultRoles` فارغة، فالرمز يُمنح تلقائياً لـ`مدير النظام` وحده (`autoGrantAdmin: true` ما لم يكن `critical`)، تطبيقاً لـص-2: «الصلاحيات الجديدة ممنوعة افتراضياً لغير مدير النظام حتى منحها رسمياً» ([hr_perm_answers.txt:12](<D:/qa/replies_05_12/hr_perm_answers.txt>)). وهذا يوافق سلوك `syncAllPermissions` القائم، فيُلغي «التعارض #12» في تحليل الفجوة.
5. الاختبارات البنيوية تفشل حتى تُستوفى البنود 1–3 (§4-ج). لا تسجيل يدوي في أي قائمة أخرى.
6. أرسل ملف التصدير المولَّد للشركة.

## 5. خطة الانتقال بدفعات صغيرة آمنة

**المبدأ:** كل ما يمكن عمله **والقيم ثابتة** يُعمل أولاً، لأن صحّته تُثبَت بأن الاختبارات القائمة لا تتغير. ثم يأتي «قلب القيم» في دفعة واحدة صغيرة نسبياً: سجل، وترحيل، وتحديث حرفي آلي.

**هذا يعدّل ترتيب الطلب:** يُقدَّم تحويل القيم الحرفية إلى ثوابت في الهاتف والسحابي على إعادة التسمية، بدل أن يأتي بعدها. والسبب §3-ب: السحابي القديم يُبطل أجهزة الإدارة.

### 5-أ. هل يلزم شيء قبل التوليد؟
**لا شيء من الدفعات يمسّ Drift أو المخطط** (§2-ب)، فلا شيء منها شرط للتوليد ولا يدخل نافذته الحصرية. **ويلزم قبل التوليد أمران فقط:**
1. بند «تجميد» في فحوص ما قبل التوليد (§6-ب)، كي لا تتغير قيم الرموز داخل النافذة.
2. قرار ألّا تبدأ الدفعة 4 (قلب القيم) داخل النافذة.

الدفعتان 1 و2 يمكن أن تسبقا التوليد أو توازيه، لأنهما ملفات جديدة وكود صلاحيات لا يمسّ قاعدة البيانات.

### 5-ب. الدفعات
| # | المحتوى | الملفات/المواضع (مقيس) | الجلسات | ما يخاطر به | السلوك |
|---|---|---|---|---|---|
| **1** | **السجل المركزي + التكافؤ.** حزمة `picpos_permissions` بـ279 مدخلاً: `ref` المقترح من المصفوفة، و`legacy` = الرمز الحالي، و**قيمة التشغيل ما زالت القديمة** (حقل `ref` غير مستعمل بعد). مع اختبار تكافؤ يثبت أن مجموعة `legacy` = مجموعة `masterList` الحالية **بالضبط**، وفئاتها وأسماؤها واحدة. ومعه اختبارات التفرّد والصيغة (§4-ج 1-2)، وملف التصدير للشركة لمراجعة الترقيم | ملفات جديدة فقط: الحزمة (نحو 33 ملفاً، واحد لكل وحدة مع ملف مركزي) واختباران. **صفر ملف قائم**، عدا `pubspec.yaml` الجذر (سطران) | **2–4**. الجهد الحقيقي في ربط 279 رمزاً برقم: نحو 130 مكافئاً مباشراً، ونحو 70–85 بلا صف في المصفوفة تحتاج سياسة ترقيم (§8 س-1)، و42 غير قابل للتبديل يُقترح تقاعدها بدل ترقيمها (§8 س-3) | لا شيء تنفيذياً. الخطر الوحيد ترقيم خاطئ، ويصححه رد الشركة قبل الدفعة 4 | **بلا تغيير** |
| **2** | **الاشتقاق والتوليد.** يصير `masterList` و`nonToggleable` و`knownUnenforced` و`criticalFinancialOps` و`RoleGrantMatrix.defaultGrants` وفئات العرض getters مشتقة من السجل. وتُولَّد `PermissionCodes` بالأداة. **القيم ما زالت القديمة** | 14 ملفاً في `lib/core/permissions` (1213 موضعاً تختفي من الملفات اليدوية)، وأداة توليد، واختبار «المولَّد مطابق». تُقرأ الاختبارات الثلاثة التي تقرأ السجلين ([permissions_matrix_gap_analysis.md:287](<.agents/qa/permissions_matrix_gap_analysis.md#L287>)) | **2–3** | (أ) **بصمة المصفوفة** `kRoleGrantMatrixFingerprint` ([schema_v201.dart:281](<lib/data/database/schema_v201.dart#L281>)): إن تغيّر ترتيب المنح المشتقة تغيّرت البصمة فيُعاد المنح. **يُختبر أن البصمة ثابتة.** (ب) يتعارض مع مسار حذف الواجهات الميتة، الذي يعدّل `permission_enforcement_registry.dart` في كل دفعة (§5-ج) | **بلا تغيير** (يثبته أن البوابة الكاملة خضراء بلا تعديل اختبار) |
| **3** | **من القيم الحرفية إلى المرجع الواحد.** كل قيمة حرفية في الكود تصير `PermissionCodes.x`، أو `Perm.x` من الحزمة. ويعتمد السحابي والهواتف الحزمة. ويُنشر سحابي يطبّع الرموز القديمة إلى الجديدة عند `upsertUsers` (§3-د بند 1)، وهو خامل ما دامت القيم واحدة. ويُفعَّل حارس «لا قيمة حرفية» بسقف | في `lib`: 31 ملفاً (9 بذور وهجرات، و8 واجهة، و6 مضيف، و2 مزوّد، و6 أخرى). وفي السحابي ملفان. وفي الهواتف 9 ملفات `lib` (6 مستودع، 2 كاشير، 1 إدارة). وفي `picpos_api_client/lib` ملفان. وأداتان. **المجموع نحو 46 ملفاً**، مع 5 ملفات `pubspec.yaml`. **اختياري في نفس الدفعة أو تالية:** 188 ملف اختبار حرفي (1427 موضعاً) | **3–5**، و+2–4 إن شملت الاختبارات | المتجانسات (§1-د): أفعال التدقيق وفئات الحركة **لا تُحوَّل**. والهجرات القديمة (`epoch_3_*`) تبقى بقيمها التاريخية أو تُحوَّل؛ انظر الملاحظة تحت الجدول | **بلا تغيير** |
| **4** | **قلب القيم (إعادة التسمية الفعلية).** قيمة التشغيل تصير `ref`. ومعها خطوة ترحيل `applyPermissionCodeUnification` في نفس موضع خطوة v201 ([database_startup.dart:102-106](<lib/data/database/database_startup.dart#L102-L106>))، **قبل** `syncAllPermissions`، بعلم لمرة واحدة. الترحيل يجري `UPDATE permissions.code` في مكانه، و`UPDATE user_branch_permissions.permission_code` **مع رفع `last_modified_at`/`row_version`** كي يعيد السحب إرسالها، ويحدّث `sod_conflicts` ويعيد كتابة `v201_known_permission_codes`. ثم إرسال القيمتين معاً إلى الهواتف (§3-د بند 2)، وتحديث تعبير استخراج الرمز في الكاشير ([user_facing_error.dart:33](<mobile_pos/lib/l10n/user_facing_error.dart#L33>))، وتحديث آلي للقيم الحرفية الباقية في الاختبارات من خريطة السجل، وإعادة توليد خط الأساس | ملف ترحيل واحد مع اختباره (قاعدة بذرة من الإصدار السابق تثبت بقاء كل منح الأدوار والمنح الفردية)، والسجل (قيمة واحدة لكل مدخل)، والاختبارات الحرفية الباقية: **188 ملفاً** إن لم تُحوَّل في 3، **وإلا أقل من 20**، ومنها [picpos_permission_baseline_test.dart](<test/structural/picpos_permission_baseline_test.dart>) بـ461 موضعاً | **2–4**، مع تشغيل `phone_e2e` على هاتف المالك | (أ) **ترتيب النشر:** السحابي أولاً (المطبِّع من الدفعة 3)، ثم المضيف، ثم الهواتف. وإلا أُبطلت أجهزة الإدارة (§3-ب). (ب) إثباتات موافقة معلّقة تُرفض مرة واحدة. (ج) **205 ملف اختبار فيها 1836 حالة** تحمل قيماً حرفية، وهي المعرّضة إن لم تُحوَّل في الدفعة 3. أما الـ3062 حالة في 364 ملفاً تذكر رمزاً فأغلبها بالثوابت ولا يتأثر | **تغيّر القيم فقط**؛ المنح والسلوك محفوظان باختبار الترحيل |
| **5** | **التنظيف.** حذف إرسال القيمتين والمطبِّع السحابي وحقل `legacy` من مسار التنفيذ، مع إبقائه قاموس عرض لسجل التدقيق (§2-ج). وسقف «لا قيمة حرفية» = 0. وحذف علم الترحيل بعد نسخة | 5–8 ملفات | **0.5–1** | هاتف لم يُحدَّث بعد يُقفل (آمن) | بلا تغيير |
| | **المجموع** | | **9.5–17** (+2–4 لتحويل الاختبارات) | | |

**ملاحظات:**
- **الهجرات التاريخية:** `epoch_3_v119_v133.dart:211-255` ومخططات HR والمرتجعات تمنح بالرمز في ترقيات قديمة. هي تجري قبل خطوة التوحيد على قاعدة قديمة، فيجب أن **تبقى بقيمها القديمة الحرفية** لأنها تعمل على بيانات ما قبل الترحيل. **وهي الاستثناء الموثّق الوحيد من حارس «لا قيمة حرفية» في `lib`.** ويُحتمل أن يسقط بعضها مع قرار v8 بإسقاط مسارات توافق 200/201، [لم أتحقق] من أيها.
- **العلاقة بخطة الصلاحيات السابقة (25–45 جلسة):** الدفعتان 1 و2 هما نفس «السجل النوعي» في ص-1 ([permissions_matrix_gap_analysis.md:417](<.agents/qa/permissions_matrix_gap_analysis.md#L417>))، فلا تُحسبان مرتين. **الزيادة الصافية بسبب ص-3 نحو 6–12 جلسة** (الدفعات 3–5 مع تحويل الاختبارات).
- **الرموز الجديدة لاستنزاف الأزرار** (ص-3 القديمة، نحو 250–350 رمزاً) تولد بأرقام المصفوفة مباشرة بعد الدفعة 1، فلا تحتاج إعادة تسمية لاحقاً.

### 5-ج. التوازي مع حذف الواجهات الميتة (مسار `deadcode`)
**المقيس:**
- كل دفعة حذف عدّلت `permission_enforcement_registry.dart` و/أو `picpos_permission_parity_test.dart`. يظهر ذلك في `git log` للملفين: B2 (`5ef5aa59`، +33/-33 في السجل و65 في الاختبار)، وB3 (`c3540141`)، وB4 (`5547af4b`).
- والتقرير يتوقع إعادة توجيه سجل الإنفاذ في كل حذف يُسقط نقطة الفرض الوحيدة لرمز ([uralcash_wave3_b0_report.md:139](<.agents/qa/uralcash_wave3_b0_report.md#L139>)).
- والمسار نشط اليوم: سكربتات `_b5_*` في `D:\qa\coord\scripts\deadcode` معدّلة صباح 5-12، وتعمل على `D:\PICPOS-lanes\deadcode`.

**التضاربات المحددة:**
1. **تضارب نصي:** الدفعة 2 تعيد كتابة `permission_enforcement_registry.dart` إلى getter مشتق، والحذف يحرّره يدوياً. أي دفعة حذف بعد الدفعة 2 تتعارض دمجاً.
2. **تضارب أدوات:** سكربتات مسار الحذف تستخرج الرموز بالتعبير `static const String (\w+) = '([a-z0-9_]+)';` (`_b5_codes.py`، السطر 6). **بعد الدفعة 2** يصير الملف مولَّداً، و**بعد الدفعة 4** لا تطابق `M09.01.03` الحروف `[a-z0-9_]`، **فتعمى السكربتات صامتة** وتعدّ صفر رمز، لا خطأ.
3. **تضارب خط الأساس:** الحذف قد يُسقط رمزاً من خط الأساس (191)، والدفعة 4 تعيد توليد كل قيمه. فلو جرى الاثنان معاً لاختلط سبب أي فشل.

**التجنّب:**
- **الدفعة 1 آمنة بالتوازي** لأنها ملفات جديدة فقط.
- **الدفعتان 2 و4 تنتظران نهاية موجة الحذف الحالية** (B5 وما بعدها)، أو على الأقل نقطة توقف متفق عليها بين دفعتي حذف.
- **فائدة جانبية للترتيب:** كل ملف ميت يُحذف أولاً ملفٌ أقل يحتاج إعادة تسمية. B5 وحده يستهدف شاشات الأصناف والمخزون والتصنيع القديمة، وفيها رموز (`_b5_codes.py`).
- **في الدفعة 2:** يُحفظ `knownUnenforced` ملفاً يدوياً تقرؤه الحزمة، لا حقلاً في السجل، حتى تنتهي موجة الحذف. وبعدها يُنقل إلى السجل.
- **يُبلَّغ مسار الحذف** بتحديث تعبير سكربته ليقرأ السجل، أو يقبل `[A-Za-z0-9_.]`، قبل الدفعة 4.

## 6. الأثر على v8 وعلى فحوص ما قبل التوليد

### 6-أ. الأثر على v8
- **العدّ لا يتغير:** 15 جدولاً و274 عموداً ([schema_202_design_v8.md:9](<.agents/qa/schema_202_design_v8.md#L9>)). إعادة التسمية ترحيل بيانات (§2-ب). والحزمة المشتركة كود. وجدول الربط المؤقت ثابت كود لا جدول (§3-د).
- **لا يتغير `columnsAddedAt[202]`** (23)، ولا الحدّان ([:10](<.agents/qa/schema_202_design_v8.md#L10>)).
- **§2-ب من v8 يبقى صحيحاً كما هو:**
  - «لا Drift لقراري الصلاحيات» ([:108](<.agents/qa/schema_202_design_v8.md#L108>)).
  - و«معطّل» بلا عمود ([:129](<.agents/qa/schema_202_design_v8.md#L129>)).
  - **يُضاف إليه سطر واحد:** «ص-3 (توحيد الرموز) = ترحيل بيانات بلا مخطط، خارج النافذة».
- **§4-أ:** لا يُلغى بند ولا يتغير. البند 3 (أرقام خط الأساس 201/201/165/165/{201}، [:332](<.agents/qa/schema_202_design_v8.md#L332>)) غير متأثر لأنه عن المخطط. **تُقترح إضافات أدناه.**
- **ملاحظة:** «لا يدخل نافذة التوليد: … إسقاط مسارات توافق 200/201 … وحالة معطّل» ([:366](<.agents/qa/schema_202_design_v8.md#L366>)). **يُضاف إليها «قلب قيم الرموز (الدفعة 4)»** للسبب نفسه.

### 6-ب. بنود مقترحة لقائمة فحوص ما قبل التوليد (§4-أ في v8)
| # مقترح | الفحص | الأمر/الأداة | النتيجة المتوقعة |
|---|---|---|---|
| **0 (توسعة)** | يضاف إلى الاختيارات المعتمدة في البند 0: «ص-3 بلا Drift: إعادة التسمية ترحيل بيانات خارج النافذة» (هذه الوثيقة) | — | قبول مكتوب أو صمت بالمهلة نفسها |
| **14** | **تجميد خريطة الرموز:** اختبار `permission_codes_freeze_test` يثبّت مجموعة (قيمة الرمز ← اسم الثابت ← الفئة) لـ**279** رمزاً كما هي عند فتح النافذة، **حرفياً من نص الاختبار لا من الكود**، على نمط البند 12. يفشل عند أي إضافة أو حذف أو تغيير قيمة داخل النافذة، ويُرفع بعدها | `python D:\qa\coord\scripts\permunif\inventory.py` يعطي `masterList entries 279 distinct 279 nonToggleable 42`، ثم الاختبار الجديد أخضر | أخضر عند الفتح وثابت حتى الإغلاق |
| **15** | **لا ترحيل صلاحيات معلّق:** لا خطوة `applyPermissionCodeUnification` في [database_startup.dart:102-106](<lib/data/database/database_startup.dart#L102-L106>)، ولا فرق في `lib/core/permissions/*` أو `packages/picpos_permissions` غير مدمج | `git diff --stat <base> -- lib/core/permissions packages/picpos_permissions`، و`Select-String` على `database_startup.dart` | فارغ |
| **16** | **حالة مسار الحذف ونقطة التوقف:** لا دفعة حذف مفتوحة تعدّل `permission_enforcement_registry.dart` أو `picpos_permission_parity_test.dart` | `git log` للملفين منذ آخر دمج، وسؤال صاحب المسار | لا تعديل معلّق (هذا يخص البند 1 «شجرة نظيفة» أصلاً، وتسميته صراحة تمنع الالتباس) |

**التبرير:** البند 14 يمنع تحديداً أن تبدأ الدفعة 2 أو 4 (§5-ب) أثناء النافذة الحصرية فتختلط إعادة توليد البذور مع توليد Drift. كلاهما يمس [database.dart](<lib/data/database/database.dart>) والبذور. وكلفته أقل من نصف جلسة.

## 7. العلاقة بالقرارات الحاجبة السابقة و«معطّل» و`grant_mode`

| القرار | هل يتقاطع؟ | التفصيل والدليل |
|---|---|---|
| **تعدد المجموعات** (`user_role_memberships`) | **لا تقاطع في القيم** | العضوية تربط مستخدماً بدور (أرقام)، لا برمز ([schema_202_design_v8.md:89-97](<.agents/qa/schema_202_design_v8.md#L89-L97>)). والتوصية «لا الآن، ولا يحجب التوليد» قائمة. إن بُني لاحقاً فلا يحمل رمزاً، فلا يتأثر بالترحيل |
| **تفعيل الوحدة لكل فرع** (إعداد بلاحقة فرع: `branch_modules_<id>` أو `system_profile@b<id>`) | **تقاطع في المفردات، لا في المخطط** | v8 يقرر إعداداً بلا Drift ([:99-106](<.agents/qa/schema_202_design_v8.md#L99-L106>))، والملحق يقرر `system_profile@b<branch_id>` ([schema_202_v8_addendum_branches.md:332](<.agents/qa/schema_202_v8_addendum_branches.md#L332>)). **هذه الإعدادات ستخزّن معرّفات وحدات.** فإن خُزّنت بأسماء `FeatureKey` الحالية ثم صار المرجع الموحّد `M01..M32`، تكرّر ازدواج المرجع. **التوصية:** معرّف الوحدة في هذه الإعدادات = بادئة `module` في السجل (`M09`) من أول كتابة. وهو لم يُكتب بعد، لأنه يُبنى «مع ص-1/ن-2»، فالكلفة صفر إن قُرّر الآن |
| **حالة «معطّل»** | **لا تقاطع إن احتُرم الترتيب** | «معطّل» قيمة في `role_permissions.grant_mode` و`user_branch_permissions.effect` ([schema_202_design_v8.md:110-129](<.agents/qa/schema_202_design_v8.md#L110-L129>)). الترحيل بـ`UPDATE … SET code` في مكانه لا يمس `grant_mode`، فيحفظ أي «معطّل» مكتوب. وفي `user_branch_permissions` يُحدَّث الرمز وحده ويبقى `effect`. **اشتراط:** اختبار الترحيل في الدفعة 4 يغطي الصفوف المشروطة والمعطّلة والممنوعة، لا الممنوحة فقط |
| **ص-0 `grant_mode`** | **منفَّذ على المضيف ومستقل عن القيم، مع بند مفتوح يتقاطع** | المضيف يفرض النمط عند الإجراء ([api_user_context.dart:100-114](<lib/services/api/api_user_context.dart#L100-L114>)، [permission_grant_mode.dart:1-14](<lib/data/database/permission_grant_mode.dart#L1-L14>)). وعلامات `cond:<code>` محسوبة (§1-أ). والسحابي يقبل `cond:$code` لأي قيمة ([admin_service.dart:45](<server/lib/src/service/admin_service.dart#L45>)). **البند المفتوح:** رسالة `setRolePermissions` من العميل تحمل `permissionCodes` وحدها بلا النمط ([auth_repository_impl.dart:556-561](<lib/data/repositories/auth_repository_impl.dart#L556-L561>))، ومزامنة الأدوار لا تنقله. **هذه الرسالة تحمل رموزاً عبر السلك من العميل إلى المضيف.** فحين يُصلَح البند المفتوح يُصمَّم الحقل الجديد بالمرجع الموحّد من البداية، ويُختبر مع الترحيل. وعميل قديم يرسل رموزاً قديمة بعد الدفعة 4 يُطبَّع على المضيف بـ`legacyCodeAliases` في نافذة الانتقال، أو يُرفض. ومنح المستخدم الفردي يرفض الرمز غير المعروف أصلاً بـ422 `unknown_permission_code` ([user_branch_permissions_service.dart:148](<lib/services/user_branch_permissions_service.dart#L148>))، فيفشل مغلقاً |
| **ص-2** (الحصر من النظام، والجديد ممنوع لغير مدير النظام) | **يتكامل** | ملف التصدير المولَّد (§4-ب) هو قناة «الإرسال بدفعات». و`autoGrantAdmin` الافتراضي يطابق النص ([hr_perm_answers.txt:12](<D:/qa/replies_05_12/hr_perm_answers.txt>)) |
| **ص-4** (الموافقة لعملية واحدة) | **تماس عابر** | إثبات الموافقة يحمل الرمز ويُطابَق حرفياً (§2-أ). فالترحيل يرفض إثباتاً معلّقاً مرة واحدة، والمنع من إعادة الاستعمال لا يتأثر لأنه بالمعرّف `nonce` |

## 8. مخاطر وأسئلة للشركة/المالك

### 8-أ. المخاطر (مرتبة بالخطورة)
| # | الخطر | الدفعة | العلاج | الدليل |
|---|---|---|---|---|
| خ-1 | **إبطال أجهزة الإدارة ومسح التطبيق** إن سبق سطح المكتب الجديد السحابي | 4 | المطبِّع في السحابي (الدفعة 3) وترتيب النشر | [admin_service.dart:182-184](<server/lib/src/service/admin_service.dart#L182-L184>) |
| خ-2 | **ازدواج 279 رمزاً وفقدان منح الأدوار** إن جرى `syncAllPermissions` قبل الترحيل، أو استُعمل «إدراج ثم حذف» | 4 | UPDATE في مكانه، في خطوة قبل البذر، مع اختبار بقاعدة الإصدار السابق | [permissions_dao.dart:582-586](<lib/data/database/daos/permissions_dao.dart#L582-L586>)، [database_startup.dart:102-133](<lib/data/database/database_startup.dart#L102-L133>) |
| خ-3 | **الربط الخاطئ لرمز عام بإجراء أضيق** فيتغير معنى المنح، كأن يصير `purchases_edit` «تعديل سعر الشراء» وحده | 1، 4 | يراجع الشركة ملف التصدير قبل الدفعة 4. والرمز العام يأخذ رقم إجراء الشاشة الرئيسي لا إجراءً فرعياً | [permissions_matrix_gap_analysis.md:341](<.agents/qa/permissions_matrix_gap_analysis.md#L341>) |
| خ-4 | **المتجانسات** تُستبدل خطأً في الاستبدال النصي (أفعال تدقيق وفئات حركة) | 3، 4 | الاستبدال من السجل وبالمراجع، ومراجعة الحرفي يدوياً | §1-د |
| خ-5 | **تضارب مع مسار الحذف**، وعمى سكربتاته بعد تغيّر صيغة القيمة | 2، 4 | التسلسل ونقطة التوقف وتحديث التعبير | §5-ج |
| خ-6 | **إعادة المنح الذاتي** إن تغيّرت بصمة `RoleGrantMatrix` بالاشتقاق | 2 | اختبار ثبات البصمة | [schema_v201.dart:281](<lib/data/database/schema_v201.dart#L281>) |
| خ-7 | **منح فردي لا يصل إلى العملاء** إن لم يُرفع `row_version`/`last_modified_at` مع UPDATE الرمز | 4 | رفعهما في الترحيل، أو تشغيل الخطوة على العميل أيضاً، كما تفعل خطوة v201 قبل فحص وضع العميل | [schema_v201.dart:250-262](<lib/data/database/schema_v201.dart#L250-L262>) |
| خ-8 | رسائل خطأ الكاشير ولواحق الدفع تسقط إلى العام | 4 | تحديث التعبير وقائمة الرموز من الحزمة | [user_facing_error.dart:33](<mobile_pos/lib/l10n/user_facing_error.dart#L33>) |
| خ-9 | الهجرات التاريخية تُحوَّل إلى القيم الجديدة خطأً فتنكسر ترقية قاعدة قديمة | 3 | استثناء موثّق: تبقى حرفية بالقيم القديمة | [epoch_3_v119_v133.dart:211-255](<lib/data/database/migrations/epoch_3_v119_v133.dart#L211-L255>) |
| خ-10 | **الوثائق تتقادم:** 204 ملفات و3954 موضعاً | بعد 4 | لا تُعدَّل بأثر رجعي. يُنشر جدول الربط المولَّد مرجعاً للقراءة | §1-أ |

### 8-ب. أسئلة بتوصية
| # | إلى | السؤال | التوصية | ما يحجبه |
|---|---|---|---|---|
| س-1 | الشركة | **الرموز القائمة غير الموجودة في المصفوفة (نحو 70–85)**، مثل الشريط الجانبي وتطبيق المستودع ووحدة المرآة وشاشة التصنيفات الغائبة عن المصفوفة: بأي رقم؟ | تضيفها الشركة صفوفاً في المصفوفة ضمن مراجعة دفعات ص-2. وحتى ذلك يُستعمل نطاق مؤقت محجوز لكل شاشة، مثل `.90–.99`، يُستبدل قبل الدفعة 4 | الدفعة 4 فقط |
| س-2 | الشركة | **ثبات الترقيم:** هل الرقم نهائي لا يُعاد ترقيمه إذا أُدرجت شاشة أو إجراء لاحقاً، ولا يُعاد استعمال رقم متقاعد؟ | **نعم إلزامياً.** الرقم صار المفتاح المخزَّن، وإعادة ترقيمه ترحيل جديد كل مرة. الإدراج يأخذ الرقم التالي الحر لا موضعاً وسطاً | الدفعة 4 |
| س-3 | الإدارة | **الرموز الـ42 غير القابلة للتبديل** (مكررة أو غير مبنية): ترقيم أم تقاعد؟ | **تقاعد** ما كان مكرراً أو ميزته غير مبنية، بنمط `kV201RetiredPermissionCodes` ([schema_v201.dart:72](<lib/data/database/schema_v201.dart#L72>)). ويُرقَّم ما كان أثراً داخلياً حقيقياً. فيقل عدد ما يُعاد تسميته | لا شيء (يحسّن الدفعة 1) |
| س-4 | الشركة | **الرمز العام الذي يغطي عدة صفوف** (نحو 275 صفاً): أي رقم يأخذ؟ | رقم الإجراء الأساسي للشاشة (العرض أو الحفظ)، والصفوف الأخرى تولد رموزاً جديدة في موجة الاستنزاف | الدفعة 4 |
| س-5 | المالك | **الأجهزة وترتيب النشر:** ما المثبّت على هاتفك الآن، وإصدار السحابي المنشور، وموعد الدفعة 4؟ | نشر السحابي أولاً ثم المضيف ثم الهواتف في يوم واحد، مع `phone_e2e` على هاتفك | تنفيذ الدفعة 4 |
| س-6 | الإدارة | أسماء ثوابت Dart: وصفية (`posDiscount`) أم رقمية (`m09_01_03`)؟ | **وصفية، مولَّدة من السجل.** الرقم هو القيمة، والاسم للمبرمج. والرقمية تمس 485 ملفاً إضافياً بلا فائدة تشغيلية | لا شيء |
| س-7 | الإدارة | معرّف الوحدة في إعدادات «الوحدة لكل فرع»: `M09` أم `FeatureKey`؟ | **`M09`** من أول كتابة (§7) | لا شيء الآن، ويُحسم قبل ن-2 |
| س-8 | الشركة والمحاسب | سجلات التدقيق القديمة تبقى بالرمز القديم مع ترجمة عرض. هل يكفي؟ | نعم. تعديل السجل الرقابي يُفسد قيمته الإثباتية | لا شيء |

**ما يحجب التوليد منها: لا شيء يحجب التوليد.** الشرطان: إضافة البند 14، وعدم تنفيذ الدفعتين 2 و4 داخل النافذة (§6-ب). والأسئلة س-1 وس-2 وس-4 وس-5 تحجب **الدفعة 4 وحدها**.

## 9. [لم أتحقق]
- الرقم «19 ألف اختبار»: عددتُ 16800 حالة `test(`/`testWidgets(` في 2395 ملفاً بنمط بداية السطر، ولم أشغّل أي اختبار.
- دقة تصنيف السياق (حارس واجهة، بوابة خادم، آخر) موضعاً موضعاً، فهو نافذة نصية من خمسة أسطر.
- العدد الكلي للمتجانسات (قيم رموز مستعملة أسماءَ أفعال أو فئات). راجعتُ خمسة ملفات يدوياً فقط.
- `sod_violations.detected_action`: هل يحمل رموز صلاحيات فعلاً.
- هل يُكتب `approvalProof` داخل حمولات صندوق الصادر على القرص، ومدة صلاحية الإثبات.
- إصدار السحابي المنشور، وما المثبّت على هاتف المالك.
- قدرة حزمة اختبار الحراس على المرور بكل الرموز الـ279 دون بطء.
- أي الهجرات التاريخية ذات القيم الحرفية سيسقط مع إسقاط مسارات توافق 200/201.
- ملفات `.sql` تحت `server/`: المسح شملها نصياً ولم يجد رمزاً، ولم أقرأ هجرات السحابي إلا `admin_users`.
- أرقام الأسطر المنقولة من قراءة أولية: تحققتُ مباشرة من الأسطر المستشهد بها في §2 و§3 ([user_branch_permission_tables.dart:22-26](<lib/data/database/tables/user_branch_permission_tables.dart#L22-L26>)، [role_permission_sync_strategy.dart:124-136](<lib/services/sync/strategies/role_permission_sync_strategy.dart#L124-L136>)، [permission_sync_strategy.dart:44-78](<lib/services/sync/strategies/permission_sync_strategy.dart#L44-L78>)، [approval_proof.dart:288-296](<lib/services/api/approval_proof.dart#L288-L296>)، [admin_service.dart:44-46](<server/lib/src/service/admin_service.dart#L44-L46>) و[:182-184](<server/lib/src/service/admin_service.dart#L182-L184>)، [schema_v201.dart:248-264](<lib/data/database/schema_v201.dart#L248-L264>)، [wh_read_handlers.dart:28-40](<lib/services/api/m1_wh/wh_read_handlers.dart#L28-L40>)، [pos_payment_dialog.dart:42-56](<mobile_pos/lib/screens/pos_payment_dialog.dart#L42-L56>)، [database_startup.dart:1464-1481](<lib/data/database/database_startup.dart#L1464-L1481>)، و`enterprise_tables.dart:94-228`). أما الأسطر التالية فنُقلت من تلك القراءة ولم أفتحها سطراً سطراً، ومنها: [migrations.dart:585-595](<server/lib/src/db/migrations.dart#L585-L595>)، و[admin_session.dart:552-557](<mobile_admin/lib/admin_session.dart#L552-L557>)، و[approvals_page.dart:69-88](<mobile_admin/lib/screens/approvals_page.dart#L69-L88>)، و[admin_commands.dart:32-42](<server/lib/src/service/admin_commands.dart#L32-L42>)، و[database_startup.dart:445-450](<lib/data/database/database_startup.dart#L445-L450>)، و[approval_proof.dart:101-130](<lib/services/api/approval_proof.dart#L101-L130>) و[:209-241](<lib/services/api/approval_proof.dart#L209-L241>)، و[api_get_system.dart:162-175](<lib/services/api/routes/api_get_system.dart#L162-L175>).
- لم أشغّل `flutter` ولا `dart` ولا PG ولا الهاتف ولا أي اختبار. السكربتات قراءة فقط.

## ملحق: السكربتات
كلها في `D:\qa\coord\scripts\permunif\`، ومخرجاتها في `out\`، وتعمل قراءة فقط على `D:\PICPOS-ERP`:
- `inventory.py`: يستخرج الرموز من `masterList`، ويمسح الشجرة، فيبني خريطة رمز ← مواضعه حسب المنطقة والسياق (حرفي أو ثابت). ويعدّ الاختبارات. المخرجات: `out\inventory.json` و`out\lit_files.json` و`out\inventory.txt`.
- `summary.py`: حضور الرموز حسب المنطقة، والعيّنة الممثلة، وتوزيع الملفات لكل رمز. المخرج: `out\summary.txt`.
- `ctx.py`: يطبع أسطر القيم الحرفية في ملفات محددة، واستُعمل لكشف المتجانسات (§1-د).
- `tests_literal.py`: يعدّ حالات الاختبار في ملفات `_test.dart` التي تحمل قيمة رمز حرفية. الناتج: 205 ملفات و1836 حالة (§5-ب).
