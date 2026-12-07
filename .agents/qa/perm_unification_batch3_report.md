# تقرير الدفعة 3 من توحيد رموز الصلاحيات — من القيم الحرفية إلى المرجع الواحد

المنفِّذ: Avalon · القاعدة: HEAD `5cfc7d83` · لا commit ولا push (الشجرة جاهزة للالتزام).
**الحالة: أُنجزت المناطق كلها بنقاط توقف خضراء** (lib، tool، الحزمة والخادم، picpos_api_client، الهواتف). صفر تغيير سلوك: القيم والأسماء والترتيب كما هي. **استثناءات موثّقة أكبر مما توقّعت الوثيقة** (§4): ملفان بذور منع نموّهما سقفُ حجم الملفات، و12 ملفاً في `lib/core/permissions` يدوية الصيانة تقرؤها أدوات نصية.

## 1. الجرد قبل البدء (مقيس)
السكربتات: `D:\qa\coord\scripts\permunif\batch3_inventory.py` (+`dlex.py` محلل نصوص Dart). السجل: 279 رمزاً من `PermissionRegistry`. المستثنى من المسح: `permission_codes.dart` المولَّد و`packages/picpos_permissions` و`*.g.dart`.
**طريقتان:** (أ) مطابقة نص `'code'`/`"code"` (المطلوبة في المهمة)، (ب) محلل Dart يعدّ **نصاً كاملاً** فقط (لا الرمز المقتبس داخل نص أطول كشرط SQL، ولا التعليقات). الحارس يستعمل (ب).

| المنطقة | ملفات (أ) | مواضع (أ) | ملفات (ب) | مواضع (ب) |
|---|---|---|---|---|
| lib/ بذور وDAO وقاعدة | 7 | 485 | 6 | 484 |
| lib/ هجرات ومخطط تاريخي (`epoch_3_*`) | 2 | 21 | 1 | 20 |
| lib/ واجهة | 8 | 26 | 8 | 26 |
| lib/ مضيف/api | 6 | 19 | 6 | 19 |
| lib/ مزوّد/مستودع | 2 | 137 | 2 | 133 |
| lib/ أخرى | 6 | 8 | 4 | 6 |
| lib/core/permissions (سجلات يدوية) | 12 | 851 | 12 | 770 |
| server/ (lib) | 2 | 25 | 2 | 25 |
| mobile*/ (lib) | 9 | 38 | 9 | 38 |
| packages/picpos_api_client (lib) | 2 | 2 | 2 | 2 |
| tool/ | 2 | 11 | 2 | 11 |
| **خارج الدفعة: test/** | 188 | 1427 | 184 | 1396 |
| خارج الدفعة: server/test | 8 | 47 | 8 | 47 |
| خارج الدفعة: mobile*/test | 12 | 78 | 12 | 78 |
| خارج الدفعة: picpos_api_client/test | 6 | 21 | 6 | 19 |

**fail-first:** الحارس بسقف صفر وبلا استثناءات فشل بـ **1535** موضعاً (نصوص كاملة غير تعليقية في النطاق المحروس) قبل أي تحويل.

## 2. الجرد بعد العمل (محلل (ب))
| المنطقة | قبل | بعد | ما بقي |
|---|---|---|---|
| lib/ بذور وDAO وقاعدة | 484 | 483 | بذرتان (399+70) + بذرة v77 (12) استثناءات؛ متجانسان في DAO (2) |
| lib/ هجرات تاريخية | 20 | 20 | استثناء (خ-9) |
| lib/ واجهة | 26 | 20 | 20 متجانساً (أفعال تدقيق) |
| lib/ مضيف/api | 19 | **0** | — |
| lib/ مزوّد/مستودع | 133 | **0** | — |
| lib/ أخرى | 6 | 4 | 4 متجانسات |
| lib/core/permissions | 770 | 770 | 12 ملفاً استثناء (§4) |
| server/ | 25 | **0** | — |
| mobile*/ | 38 | **0** | — |
| picpos_api_client | 2 | **0** | — |
| tool/ | 11 | **0** | — |

حُوِّل **237** موضعاً في 31 ملفاً (lib 161 في 16 ملفاً، الخادم 25، الهواتف 38، العميل 2، tool 11) + ملف الحزمة المولَّد `perm.dart`. `PermissionCodes.x` في lib (سطر `permissions_dao.dart:567` في رسالة تشخيص، وهو امتداد `part of database.dart` بلا مخطط ولا `*.g.dart`: نبّهتُ لأن القيد يذكر `database.dart`؛ مزوّدان، 5 ملفات مضيف، واجهة، e-invoice)، و`Perm.x` في الخادم والهواتف والعميل والأدوات، وفي lib للرمز `approve_high_value_return` الذي لا ثابت له في `PermissionCodes` (3 ملفات: `permission_guard` و`picpos_close_variance_gate` و`m1_shift_variance_policy`).

## 3. المتجانسات المستثناة (لا تُحوَّل أبداً) — 26 موضعاً
| الملف:السطر | السبب |
|---|---|
| `lib/presentation/activity_log_picpos/screens/activity_log_picpos_screen.dart` (17: أسطر 171، 309، 321، 325×4، 326×2، 400، 422، 430–433) | أسماء أفعال `activity_logs.action` في قوائم الترشيح وعناوينها |
| `.../activity_log_items_picpos.dart:48` و`lib/presentation/widgets/activity_timeline.dart:161,307` | `case 'pos_discount':` اسم فعل تدقيق |
| `lib/services/customer_refund_service.dart:47,79` | قيمة `safe_transactions.category` و`entityType` |
| `lib/services/logging/log_financial.dart:20` | فعل تدقيق `fiscal_year_close` |
| `lib/services/logging/log_inventory.dart:39` | فعل تدقيق `stock_audit` |
| `lib/data/database/daos/treasury_reports_dao.dart:339` | `tx.category == 'customer_refund'` فئة حركة خزينة |
| `lib/data/database/daos/sod_matrix_dao.dart:15` | صف بذرة `sod_conflicts`: مفردات SoD مستقلة (`p1: 'create_journal'` ليس رمزاً) ونص مخزَّن؛ يُرحَّل بـUPDATE في الدفعة 4 (§2-أ) |

التمييز السياقي الذي أجريتُه (أُدرجت تحويلاً): `userHasPermission(userId, 'pos_expense_*')` و`userActionGate?.call('einvoice_*')` و`permission: 'reports_category_profit'` و`NavItemDef(permission:)` و`ScreenId.x: 'code'` و`'p'` في المضيف: كلها رموز صلاحية فعلية. وفي `permissions_dao.dart:567` حُوِّل الحرفي `"view_daily_closing_details"` داخل `${}` (مقارنة `p.code ==`).

## 4. الاستثناءات الموثّقة (في الحارس، بسبب لكل ملف) والسقف النهائي
**السقف النهائي `kMaxLiteralHits = 26`** = مجموع المتجانسات (§3) وفرضُ المساواة باختبار. الاستثناءات الكاملة (لا تُعدّ في السقف، وكل مدخل يفشل إن لم يبقَ فيه حرفي):
- **تاريخية (خ-9):** `lib/data/database/migrations/epoch_3_v119_v133.dart` (20)، `database_seeder_permissions_v77.dart` (12، بذرة مرتبطة بالإصدار 77)، `lib/core/permissions/role_grant_matrix_v201.dart` (43). و`epoch_3_v157_v166.dart` لا حرفي فيه أصلاً (الرمز داخل نص SQL).
- **بذرتان تمنع التحويلُ نموَّهما سقفَ `file_size_ratchet`:** `database_seeder_permissions.dart` (399؛ +3379 بايت فوق السقف عند التحويل) و`database_seeder_postgres.dart` (70؛ +645). `PermissionCodes.x` أطول من الحرفي في الغالب، وتعليمتك أن لا يُرفع سقف. حُوِّلا ثم أُعيدا بالبايت (تحقق `git status` نظيف لهما). **لا يُحلّ إلا باشتقاق البذرة من `masterList`** (تكرار صريح لها).
- **سجلات `lib/core/permissions` اليدوية:** `role_grant_matrix` (282)، `permission_categories` (218)، `web_table_policy` (96)، `permission_enforcement_registry` (93)، `screen_access_resolver` (72)، `financial_figures_access` (31)، `permission_master_entries_v201` (7) + تعريف ثوابت `warehouse/fiscal/mirror_permission_codes` (8). السبب: هي «ملفات التعريف» في `permission_enforcement_coverage_test`، وتقرأ نصَّها `tool/permission_audit.dart` وعدة اختبارات (`picpos_permission_baseline` و`parity` وغيرها)، واشتقاقها من السجل بند §7 في تقرير الدفعة 2 (جلسة مستقلة). وهي خارج مناطقك المسمّاة، فلم أحوّلها آلياً.
- **ما لا يُعدّ:** الملفات المولَّدة بترويسة `GENERATED CODE` (منها `permission_master_entries_mid.dart` وفيه حرفي واحد مولَّد لـ`approve_high_value_return`).

## 5. الحزمة: واجهة القراءة `Perm` وإعدادات الاعتماد
- **`Perm`:** `packages/picpos_permissions/lib/src/perm.dart`، **مولَّد** من السجل بالمولِّد نفسه (`tool/gen_permission_codes.dart` ملف ثالث؛ اسم العضو = `dartName` أو camelCase من الرمز، ويفشل التوليد عند تصادم الأسماء). 279 `static const String` بقيم الرموز القديمة. مُصدَّر من `picpos_permissions.dart`. `--check` أخضر.
- **pubspec (`path:`):** `server` و`mobile_pos` و`mobile_warehouse` و`mobile_admin` و`packages/picpos_api_client`. **لم أضفها إلى `mobile` (picpos_van):** صفر رمز فيه (§1-أ من الوثيقة) وإضافة تبعية بلا استيراد زيادة؛ يحرس ذلك بند في `perm_registry_independence_test`. الجذر يعتمدها منذ الدفعة 2 فأدوات `tool/` تستعملها بلا تغيير.
- **قفل الاعتماديات (متوقّع FAIL في `verify_delivery`):** `server/pubspec.lock` و`packages/picpos_api_client/pubspec.lock` و`mobile_admin/pubspec.lock` (+7 أسطر لكل منها: `picpos_permissions` فقط) و**`mobile_pos/pubspec.lock` و`mobile_warehouse/pubspec.lock` (+54 سطراً)**: القفلان كانا قديمين عن `pubspec.yaml` (غياب `integration_test` وتوابعه `flutter_driver`/`webdriver`/`file`/`process`/`sync_http`/`fuchsia_remote_debug_protocol`) فأضافها `flutter pub get --offline`. لا إصدارات تغيّرت لما كان موجوداً. `pubspec.lock` الجذر لم يتغير.
- **Docker (اكتشاف):** الخادم يُبنى بسياق مسمّى لكل تبعية path. حدّثتُ `server/Dockerfile` (`COPY --from=picpos_permissions ...`) و`docker/docker-compose.yml` (`additional_contexts`) و`server/README.md`. **لم أبنِ الصورة (لا Docker هنا): غير متحقَّق**؛ أمر البناء الجديد في README والـDockerfile. لو بُنيت الصورة بالأمر القديم فشلت.

## 6. ما اختُبر وما لم يُختبر (مشروع مشروع)
| المشروع | الأمر | النتيجة |
|---|---|---|
| الجذر `dart analyze lib` | `dart analyze lib` | 3 info (سابقة، كما في الدفعة 2) |
| بنيوي | `tool\qa\run_full_gate.ps1 -Target test/structural` (مرتين، أخيراً بعد `-Fix`) | **+1110 ~6 أخضر** (كان +1096 ~6؛ +14 من اختباراتي) |
| انحدار الجذر | 302 ملف اختبار (غير structural) تذكر الثوابت أو الملفات المعدَّلة، 6 دفعات بـ`with_sqlcipher` وPG QA 55432 | **+3051 ~40 كلها خضراء** (القائمة: `D:\qa\coord\scripts\permunif\b3_regress_files.txt`، السجلات `D:\qa\logs\b3_regress_*.log`) |
| `server` | `dart analyze` · `dart test test/domain_test.dart test/tls_config_test.dart` | 0 مشاكل · +9 |
| `server` (يحتاج PG، **لم تُشغَّل**) | `cd server; dart test -j 1 test/m1_admin_test.dart test/m3_admin_commands_test.dart test/m4_admin_signed_commands_test.dart test/m5_admin_device_keys_test.dart test/m6_admin_repair_test.dart test/m1_admin_rotate_test.dart` (مع PG السحابي الافتراضي لـ`harness.dart` على 55432) | تغطي `admin_service`/`admin_commands`؛ تُشغَّلها أنت |
| `picpos_api_client` | `dart analyze` · `dart test` على 24 ملفاً (بلا `e2e/`) | 0 مشاكل · **+265 ~1** |
| `mobile_admin`/`mobile_pos` | `dart analyze lib` · `flutter test` بلا `e2e/` (17/45 ملفاً) | 0 مشاكل · **+320 / +414 أخضر** |
| `mobile_warehouse` | `dart analyze lib` · `flutter test` بلا `e2e/` (29 ملفاً) | 0 مشاكل · **+397 -1**: الإخفاق الوحيد `domain_errors_test` (`cost_required`) **سابق ولا علاقة له** (الملف `wh_voucher_service.dart` لم يُمَس) → DEFECT-253 |
| `tool/phone_e2e/cloud_host.dart` | `dart compile kernel --packages=server/.dart_tool/package_config.json` | يُترجَم (تحليل الجذر يُخطئ `picpos_cloud` سابقاً) |
| `mobile` (van) | — | لم يُمَس ولم يُشغَّل |
| غير مشغَّل | `test/e2e` للمشاريع كلها، `integration_pg`/`pg_e2e` خارج الـ302، `serve_phone_test.dart` (يحتاج الشبكة/الجهاز)، بناء Docker، `phone_e2e` على الهاتف | لم يُتحقق |

**اختبارات عُدِّلت (بأضيق ما يكون):** `perm_registry_generated_in_sync_test` (ملف مولَّد ثالث + اختباران) و`perm_registry_independence_test` (بند «الخادم والهواتف لا تستورد» قُلب عمداً إلى «تعتمدها بمسار»، مع بند أن `mobile` لا يعتمدها) كما نصّت رسالة الدفعة 2، و`allowed_screens_can_render_test` (regex `ScreenId.x:` صار يقبل `PermissionCodes.` بعد `'`؛ كسرها تحويلُ `screenPermissionMap`، فعاد أخضر).

## 7. الحارس والـmutation
- `test/structural/permission_literal_guard_test.dart`: محلل Dart صغير (يتجاوز التعليقات والرمز داخل نص أطول)، يمسح `lib/` و`server/` و`mobile*/` و`packages/picpos_api_client/` و`tool/` (لا مجلدات اختبار المشاريع الفرعية)، قائمتان بسبب لكل ملف، سقف = مجموع المتجانسات، فشل عند مدخل قديم، واختبار أن السجل 279.
- **fail-first:** 1535 ثم أخضر (§1).
- **mutation:** أعدتُ حرفياً `'mobile_admin_access'` في `server/lib/src/service/admin_service.dart` فالحارس **فشل** («1 literal code(s), allowed 0»)، ثم `'inventory_view'` في `lib/services/api/m1_wh/wh_blind.dart` ففشل كذلك. استُعيد الملفان بالبايت وتطابق SHA-256 قبل/بعد: `16C089A1…C4E8E` و`D7D9A9C6…639A42E`.
- `file_size_baseline.txt` لم يُمَس؛ `file_size_ratchet` أخضر.

## 8. EOL وحالة الشجرة
`verify_delivery.ps1 -Fix` → **FAIL=5 كلها `pubspec.lock` المتوقعة** (`mobile_admin`، `mobile_pos`، `mobile_warehouse`، `packages/picpos_api_client`، `server`)، وحُوّلت 4 ملفات إلى LF (`permission_guard`، `e_invoice_service_wrapper`، `admin_service`، `allowed_screens_can_render_test`: كانت CRLF في الشجرة العاملة). الملفان الجديدان (`perm.dart`، الحارس) LF. لم يُمَس: Drift ولا `database.dart` ولا `*.g.dart` ولا `schemaVersion` ولا `build_runner` ولا `tool/pg/*` ولا 5432/5433. `docs/plans/scale_label_.../scale_label_preview.pdf` تعديل سابق ليس مني.

## 9. عيوب جديدة
- **DEFECT-253** (S4): `mobile_warehouse` `domain_errors_test` أحمر لـ`cost_required` (سابق).
- **DEFECT-254** (S4): `permission_enforcement_coverage_test` أعمى عن `Perm.x` ويحتسب `approve_high_value_return` منفَّذاً بحرفي المولَّد `permission_master_entries_mid.dart`.

## 10. توصية الدفعة 4 والنشر
1. **قبل الدفعة 4:** (أ) اشتقاق `role_grant_matrix`/`permission_categories`/البذرتين من السجل وإنهاء 770+469 حرفياً (أو تحويلها بعد رفع سقف حجم البذرتين بقرار)؛ (ب) إصلاح DEFECT-254 (التقاط `Perm`)؛ (ج) تحديث سكربتات مسار الحذف (regex `[a-z0-9_]+` يعمى عن `M09.01.03`).
2. **الحارس يصير قاعدة الدفعة 4:** كل قيمة تتغير بتعديل `legacyCode` في السجل وإعادة التوليد؛ المتجانسات (26) لا تتغير؛ الهجرات التاريخية (`epoch_3_*` و`role_grant_matrix_v201` وبذرة v77) تبقى بالقديم.
3. **ترتيب النشر:** (1) **السحابي أولاً** مع مطبِّع `legacyCodeAliases` عند `upsertUsers` (§3-د) وبناء الصورة بسياق `picpos_permissions` الجديد؛ (2) ثم المضيف (سطح المكتب والويب معاً)؛ (3) ثم الهواتف (المستودع، الكاشير، الإدارة) مع `phone_e2e`؛ `mobile` (van) بلا رموز فلا يتأثر. وتحديث تعبير `user_facing_error.dart:33` وقائمة الرموز في الكاشير.
4. الاختبارات الحرفية (1396 في `test/` و144 في المشاريع الفرعية): اختيارية تالية؛ الأفضل تحويلها آلياً من خريطة السجل قبل قلب القيم.

## 11. الملفات المعدَّلة والجديدة
- **جديد:** `packages/picpos_permissions/lib/src/perm.dart` (مولَّد)، `test/structural/permission_literal_guard_test.dart`، هذا التقرير.
- **أداة/حزمة:** `tool/gen_permission_codes.dart` (+`kPermPath` و`_perm()`)، `packages/picpos_permissions/lib/picpos_permissions.dart` (+export).
- **lib (16 ملفاً):** `permissions_dao`، `auth_providers`، `nav_inventory_items`، `pos_expense_dialog`، `pos_previous_expenses_dialog`، `reports_picpos_catalog_sales_inventory`، `picpos_close_variance_gate`، `permission_guard`، `m1_shift_variance_policy`، 5 ملفات `m1_wh/wh_*`، `e_invoice_service_wrapper`.
- **خادم:** `admin_service`، `admin_commands`، `pubspec.yaml`/`pubspec.lock`، `Dockerfile`، `README.md`، `docker/docker-compose.yml`.
- **هواتف وعميل:** `mobile_admin` (1)، `mobile_pos` (2)، `mobile_warehouse` (6)، `picpos_api_client` (2 + pubspec)، وكل pubspec/lock.
- **tool:** `phone_e2e/cloud_host.dart`، `phone_e2e/serve_phone_test.dart`.
- **اختبارات وثائق:** `perm_registry_generated_in_sync_test`، `perm_registry_independence_test`، `allowed_screens_can_render_test`، `docs/permissions/ADDING_A_PERMISSION.md`، `.agents/qa/defects_register.md` (253–254، CRLF).
