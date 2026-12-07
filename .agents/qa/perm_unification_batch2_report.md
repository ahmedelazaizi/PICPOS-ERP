# تقرير الدفعة 2 من توحيد رموز الصلاحيات — الاشتقاق والتوليد من السجل المركزي

المنفِّذ: Avalon · القاعدة: HEAD `5f40ac24` · لا commit ولا push (الشجرة جاهزة للالتزام).
**الحالة: أُنجز (أ) و(د) و(هـ) و(ز) وتوليد `PermissionCodes` مع `masterList` و`nonToggleable` و`criticalFinancialOps` و`categoryNames`. لم يُنجَز (ب) كاملاً: `RoleGrantMatrix.defaultGrants` وفئات العرض (`permission_categories.dart`) بقيا يدويين (انظر §7).** والشجرة خضراء والمولَّد مطابق.

## 1. الاتجاه القديم والجديد
- **قبل:** ملفات `lib/core/permissions/*` اليدوية هي المصدر؛ المولِّد `tool/gen_perm_registry.dart` (الدفعة 1) يقرؤها نصّاً ويكتب نسخة الحزمة.
- **بعد:** السجل `packages/picpos_permissions/lib/src/data/*.dart` هو المصدر المعدَّل يدوياً؛ `tool/gen_permission_codes.dart` يكتب منه `permission_codes.dart` و`permission_master_entries_mid.dart`. حُذف `tool/gen_perm_registry.dart` لأن تشغيله بعد الآن يعكس الاتجاه ويمحو الحقول الجديدة (لقطة `perm_registry_map.snapshot.txt` والـCSV ما عادا يُولَّدان؛ اللقطة يحرسها `perm_registry_shape_test` بلا تعديل).

## 2. قرار تصميمي: التوليد نصّاً لا getters وقت التشغيل
البند (ب) طلب getters مشتقة. **قيس** أن حرّاساً تقرأ **نص** `permission_codes.dart` ولا يجوز تعديلها: `tool/permission_audit.dart` (يلتقط `'code': X, 'name': tr('..'), 'category':` ثم `nonToggleable =>`)، و`permission_enforcement_coverage_test` و`picpos_permission_baseline_test` (regex `static const String x = 'y';` سطراً واحداً)، و`pre_gen_permission_codes_freeze_test` (273 ثابتاً). كما أن ملفات جديدة تذكر الرموز داخل `lib/core/permissions` خارج قوائم «ملفات التعريف» الثابتة في هذه الاختبارات تُحتسب «إنفاذاً» وتُعمي حارس التغطية. فلو اشتُقّ `masterList` وقت التشغيل لاختفى النص. لذلك **تُولَّد القيم نصّاً بالشكل نفسه** (ثوابت، صفوف `masterList` بأسماء الثوابت، `nonToggleable`، `criticalFinancialOps`، `categoryNames`) من السجل، ويفرض الاختبار تطابقها. النتيجة: لا كتابة يدوية للرمز، مصدر واحد، وسلوك وقت التشغيل مطابق (القيم والترتيب).

## 3. ما اشتُقّ (مولَّد من السجل) وما بقي يدوياً ولماذا
| العنصر | الحالة |
|---|---|
| ثوابت `PermissionCodes` (270 + 3 علامات منح) | مولَّدة. التعليقات `///` على الثوابت انتقلت إلى حقل `doc` في السجل (249 ثابتاً) |
| `masterList` (279 صفاً، الترتيب حرفياً) | مولَّدة؛ الحقل `masterOrder` يثبّت الترتيب (ترتيب `PermissionRegistry.all` المحروس باللقطة يختلف عنه من الموضع 219) |
| `nonToggleable` (42، الترتيب والأسباب) | مولَّدة من `nonToggleableOrder`/`nonToggleableReason` |
| `criticalFinancialOps` (7، الترتيب نفسه) | مولَّدة من `critical` |
| `categoryNames` (30) | مولَّدة من `permission_category_names.dart` في الحزمة |
| `permission_master_entries_mid.dart` (29 صفاً) | مولَّد بالاسم والـgetter نفسيهما (غير مدرج في قوائم «التعريف» في الاختبارات فبقاؤه ملفاً مستقلاً يحفظ دلالتها) |
| صفوف fiscal/warehouse/mirror/v201 | أُدرجت داخل `masterList` المولَّد؛ حُذفت قوائمها من ملفاتها (الأصناف المحتوية على الثوابت الحرفية بقيت: `FiscalPermissionCodes` و`WarehousePermissionCodes` و`MirrorPermissionCodes`) |
| `knownUnenforced` و`kV201UnenforcedPermissionCodes` | **يدوي بقرار (و)**. التوصية: يُنقل إلى السجل (حقل `enforcement`) بعد الدفعة 2، ومعه شطب `sales_invoice_correct_payment` (انظر DEFECT-252) وحذف `_wrappedConstants` من المولِّد |
| `RoleGrantMatrix.defaultGrants` و`role_grant_matrix_v201.dart` | **يدوي** (انظر §7) |
| فئات العرض `permission_categories.dart` | **يدوي** (انظر §7) |
| الثوابت داخل `WarehousePermissionCodes`/`MirrorPermissionCodes`/`FiscalPermissionCodes` (8 رموز) + `approve_high_value_return` (حرفي) | بقيت يدوية: 9 رموز «خارج PermissionCodes»؛ الدفعة 3 تقرر |

## 4. المولِّد وأمر التشغيل
- كتابة: `dart run tool/gen_permission_codes.dart` · تحقق بلا كتابة: `dart run tool/gen_permission_codes.dart --check` (exit 1 عند الاختلاف). Dart عادي، لا `build_runner`.
- ترويسة الملفين `GENERATED CODE - DO NOT MODIFY BY HAND` (فيُستثنى `permission_codes.dart` من `file_size_ratchet` بحسب نص الاختبار نفسه؛ **لم يُعدَّل `file_size_baseline.txt`**، وحجم الملف نزل من 91958 إلى 73538 بايت فلا نمو).
- **استثناءان واعيان من `dart format`** (مقيسان): كل ثابت على سطر واحد ولو تجاوز 80 عموداً (وإلا سقط `settings_zero_cost_policy_edit` من خريطة خط الأساس وفشل 3 اختبارات)، و`salesInvoiceCorrectPayment` يبقى ملفوفاً كما كان (توحيده يجعل `permission_enforcement_coverage_test` يعلن إدخال `knownUnenforced` قديماً فيفشل). سُجّل كـDEFECT-252. بالتحقق نفسه: مجموعات الـregex الثلاثة (baseline/freeze/audit) على الملف المولَّد **مطابقة للأصلي** (271/273/272 زوجاً متطابقة).

## 5. جدول الملفات قبل/بعد (بايت)
| الملف | قبل | بعد |
|---|---|---|
| `lib/core/permissions/permission_codes.dart` | 91958 | 73538 (مولَّد) |
| `.../permission_master_entries_mid.dart` | 5699 | 4647 (مولَّد) |
| `.../permission_master_entries_v201.dart` | 5099 | 2204 (بقيت مجموعة `kV201UnenforcedPermissionCodes` اليدوية) |
| `.../fiscal_permission_codes.dart` · `mirror_...` · `warehouse_...` | 833 · 1095 · 2745 | 370 · 696 · 1566 |
| `packages/picpos_permissions/lib/src/data/permission_entries*.dart` | 5 ملفات (423 + نحو 30–32KB × 4) | 8 ملفات (622 + 23.7–24.1KB × 6 + 12.5KB) + `permission_category_names.dart` 1250 |
| `permission_entry.dart` · `permission_registry.dart` | 2421 · 1044 | 3578 · 1914 |
| `tool/gen_permission_codes.dart` (جديد) | — | ~12KB |
| `tool/gen_perm_registry.dart` | موجود | محذوف |
| `pubspec.yaml` (+سطران) · `pubspec.lock` (+7 أسطر، من `flutter pub get` الخدمي) | | |
مجموع ما يتغير: 6 ملفات `lib` + الحزمة + أداة + 3 اختبارات (1 معدَّل عمداً، 2 جديدان) + `docs/permissions/ADDING_A_PERMISSION.md` + DEFECT-252.

## 6. ثبات البصمة (خطر خ-6)
- **القياس قبل أي تعديل** (الاختبار المؤقت يطبع `computeRoleGrantMatrixFingerprint()` على المصفوفة الأصلية): `f5a4e9ae83e7684c51c5b8ec746651e152d8214e98936d25aaee0944cb7c8c2b`، و11 دوراً بأعداد منح: مدير النظام 72، كاشير 24، مخزني 24، موظف مخزن 4، مشرف مخزن 10، محاسب 21، مدير مالي 26، كاشير متقدم 29، مدير فرع 62، محاسب متقدم 19، مدير مخزون 31.
- `perm_registry_grant_fingerprint_test.dart` (جديد) يثبّت الرقم والأعداد، وهو أخضر بعد التغيير. **ولأن `defaultGrants` لم يُشتقّ في هذه الدفعة فالبصمة ثابتة بالبناء** (الملف لم يُمَس). عند اشتقاقه لاحقاً يبقى الاختبار هو الحَكَم (البصمة تفرز الأدوار والرموز فلا يهم ترتيب المنح داخل الدور؛ سيحتاج الاشتقاق إلى حفظ ترتيب الأدوار فقط إن أُريد مطابقة مفاتيح الخريطة).

## 7. ما لم يُنجَز من (ب) ولماذا، وماذا يلزم
- **`RoleGrantMatrix.defaultGrants`:** `role_grant_matrix.dart` (30KB) نصفه تعليلات قرارات المالك والعيوب لكل منحة. اشتقاقه نصّاً يمحوها، وقيدٌ آخر: `permission_enforcement_coverage_test` و`tool/permission_audit.dart` يقرآن نصّه لتحديد «الدور الافتراضي». المطلوب: حقل `defaultRoles` + `grantNote` في السجل، وتوسيع المولِّد، **مع** اختبار البصمة أعلاه. قدّرته جلسة مستقلة (بعد حسم مصير التعليلات).
- **فئات العرض:** `permission_categories.dart` يحمل أيقونات وألواناً (Flutter) وأسماء عرض تختلف عن أسماء `masterList` (مثل «تطبيق خصم على الفاتورة»). المطلوب: حقلا `displayGroup`/`displayLabelAr` في السجل (قيس: 11 مجموعة، كل رمز في مجموعة واحدة، وكلها في السجل) وبقاء الأيقونة واللون جدولاً يدوياً بالمفتاح. أثره على اختبار `picpos_bookings_retired_surfaces` و`hr_payroll_nav_wiring` (يقرآن الملف نصّاً) يحتاج فحصاً.
- **`RoleGrantMatrix` v201:** `role_grant_matrix_v201.dart` يستعمله ترحيل `schema_v201` ويجب أن يبقى حرفياً (تاريخي).

## 8. الاختبارات
- **fail-first:** (1) `perm_registry_independence_test` المعدَّل عمداً (الحزمة مستقلة + الجذر يعتمدها بالمسار ويستوردها `tool/gen_permission_codes.dart` + الخادم والهواتف لا تستوردها بعد) فشل قبل إضافة `pubspec`: +4 -1 ثم أخضر +6. (2) `perm_registry_generated_in_sync_test` (جديد: يعيد التوليد في الذاكرة ويقارن بالملفين، ويفحص الترويسة، ويتحقق أن `masterList`/`nonToggleable`/`criticalFinancialOps`/`categoryNames` وقت التشغيل = السجل بالترتيب) فشل قبل التوليد: +9 -2 ثم **+11 أخضر**.
- **بلا أي تعديل** على: `pre_gen_permission_codes_freeze_test` (+6)، `picpos_permission_baseline_test` (+58)، `permission_nontoggleable_registry_test`، `picpos_permission_parity_test`، وكل اختبار آخر (التعديل الوحيد: بند الاستقلال).
- `dart analyze lib`: 0 أخطاء (3 info سابقة). `dart analyze test`: 0 أخطاء (336 info/warning كما قبل). `dart analyze tool/gen_permission_codes.dart packages/picpos_permissions`: No issues.
- `run_full_gate.ps1 -Target test/structural` كاملاً: **+1096 ~6 All other tests passed، exit 0** (قبل: +1032 ~7؛ الفرق اختباراتي الجديدة وتحويل بند الاستقلال). `-Target test/core/permissions`: +9 exit 0.
- كل ملف يذكر `PermissionCodes|masterList|RoleGrantMatrix|kRoleGrantMatrixFingerprint|knownUnenforced|criticalFinancialOps|nonToggleable` في `test/**`: **256 ملفاً (245 `*_test.dart` + 11 مساعداً)**؛ شُغّل منها غير `structural` (225) مع 5 ملفات إضافية `unit/*permission*` و`core/permissions` = **230 ملفاً** في 10 دفعات بالبيئة نفسها (SQLCipher + PG QA 55432)، **كلها خضراء**: +68 ~30، +191 ~1، +233 ~6، +372، +273، +251 (دفعة 5 فشل فيها اختبار واحد ثم أُصلح، انظر أدناه)، +147، +361، +169، +105. وملفات `structural` الـ20 ضمن تشغيل structural الكامل. وأُعيد بعد الإصلاح النهائي للمولِّد: structural كاملاً (+1096)، `unit/*permission*` (33 ملفاً: +262)، `core/permissions`، ودفعة 5 بتركيبها نفسه (+252 أخضر).
- **إخفاق واحد وُجد وأُصلح أثناء العمل:** (أ) وحدة السطر الواحد للثوابت (فشل baseline في 3 اختبارات)، (ب) `salesInvoiceCorrectPayment` (فشل `permission_enforcement_coverage_test`). كلاهما في المولِّد لا في اختبار.
- غير مشغَّل: `test/` كاملاً (بطلبك)، `tool/pg/*`، `build_runner`.

## 9. Mutation (على السجل؛ كل مرة أُعيد الملف بالبايت وتأكد SHA-256 مطابقاً لقبله لأربعة ملفات)
| الطفرة | النتيجة |
|---|---|
| M1: تغيير فئة `pos_discount` من `pos` إلى `sales` **دون إعادة توليد** | `perm_registry_generated_in_sync_test` فشل (+9 -2)، و`perm_registry_equivalence_test` فشل (+6 -1). (`freeze` أخضر لأن `masterList` لم يُعَد توليده) |
| M2: الطفرة نفسها **مع** إعادة التوليد | `pre_gen_permission_codes_freeze_test` فشل (+5 -1: «no category changed»)، و`perm_registry_shape_test` فشل (اللقطة)، و`generated_in_sync` أخضر (بعد التوليد)، **و`picpos_permission_baseline_test` أخضر** (لا يتحقق من الفئات) |
| M3: إعادة تسمية `pos_access` إلى `pos_accessx` + توليد | `freeze` فشل (+4 -2: حذف/إضافة)؛ baseline أخضر (`pos_access` ليس في الـ191) |
| M4: إضافة رمز `zz_mutation_code` + توليد | `freeze` فشل (+3 -3: 280 رمزاً وإضافة)؛ baseline أخضر (إضافة) |
| M5: إعادة تسمية `settings_zero_cost_policy_edit` (من الـ191) + توليد | **baseline فشل (+55 -3)** |
الخلاصة: كل تغيير في السجل بلا توليد يكشفه «المولَّد مطابق»؛ وكل تغيير بعد التوليد يكشفه `freeze` (إضافة/حذف/إعادة تسمية/فئة) و`baseline` (رموزه الـ191) و`shape` (اللقطة).

## 10. ما لم يتحقق / حدود
- `verify_delivery.ps1`: **يتوقع الفشل على `pubspec.lock`** («forbidden path touched») لأنه ممنوع في القاعدة، بينما المهمة نفسها تطلب تحديثه. التعديل مقيس: +7 أسطر `picpos_permissions` فقط. النتيجة الفعلية في §11.
- قيد «لا Drift»: لم يُمَس `database.dart` ولا `*.g.dart` ولا `schemaVersion` ولا ترحيل ولا `lib/presentation/**` ولا `server/` ولا `mobile*/`. و`build_runner` لم يُشغَّل.
- لم أحوّل أي قيمة حرفية خارج `lib/core/permissions` (الدفعة 3). حقل `key`/`ref` غير مستعمل وقت التشغيل.
- فقدان تعليقات: ثوابت `PermissionCodes` احتفظت بـ`///` (حقل `doc`) لكن **سقطت** لافتات `// ═══` والتعليقات `//` الحرة بين الثوابت وفي `nonToggleable` (شرح مفصَّل لعشرة رموز كان مرجعها ملفاً ميتاً) و`// ── POS ──` في `masterList`، وبقيت في سجل git. حُفظ في المولِّد وصف `nonToggleable` مختصراً. إن أُريدت أُعيدت حقلاً `note` في السجل.
- لم أتحقق من اختبارات `integration_pg`/`pg_e2e` ضد PG حقيقي بعيداً عن حاوية QA 55432 المستعملة هنا.

## 11. توصية لترتيب الدفعة 3 (القيم الحرفية → المرجع الواحد)
1. أنجز أولاً بند §7 (اشتقاق `defaultGrants` وفئات العرض) كجلسة قصيرة، لأن الدفعة 3 تحوّل مواضع الاستهلاك وستلمس `role_grant_matrix.dart` أيضاً.
2. انقل `knownUnenforced` إلى السجل قبل بدء الدفعة 3 (يُنهي `_wrappedConstants` وDEFECT-252)، وأبلغ مسار الحذف (deadcode) بأن سكربتاته تقرأ الثوابت بـregex `static const String (\w+) = '([a-z0-9_]+)'`: المولِّد يكتب الصيغة نفسها فلا تعمى الآن، لكنها تعمى في الدفعة 4.
3. حوّل بالترتيب: السحابي، ثم الهواتف، ثم `lib` (البذور والهجرات تبقى حرفية)، مع حارس «لا قيمة حرفية» بسقف يتقلص. وأضف الحزمة إلى `pubspec.yaml` للخادم والهواتف قبل أي استيراد (الاختبار الجديد `server and phones do not import...` يجب أن يُعدَّل عمداً حينها).
4. لا تبدأ الدفعة 4 قبل ردود الشركة؛ المولِّد يدعم تغيير القيمة بتعديل حقل واحد (`legacyCode`) في السجل، لكن الترحيل خارج نطاقه.
