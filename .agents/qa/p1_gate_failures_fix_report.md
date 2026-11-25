# تقرير إصلاح إخفاقات بوابة P1 (48 حالة في 20 ملفاً)

التاريخ: 2026-11-25. لا commit ولا push ولا build_runner ولا لمس لـ`*.g.dart` ولا لأي كلاس جدول/عمود، ولا فتح لقاعدة المالك، ولا إنهاء لأي عملية dart.

## 1) ما فُعل في كل ملف من العشرين

| # | الملف | الإجراء | السبب |
|---|---|---|---|
| 1 | `test/core/permissions/web_table_policy_test.dart` | إصلاح عبر `lib/core/permissions/web_table_policy.dart` (القسم 3) | جداول P1 غير مصنّفة، وتصنيفات الحجوزات المتقاعدة باقية |
| 2 | `test/integration/audit_b_data002_backfill_country_test.dart` | **حذف** | يختبر `backfillReservationParties` الذي حذفته الوثيقة §7-أ |
| 3 | `test/integration/inventory_locations_v200_test.dart` | إصلاح | المقارنة بـ`db.schemaVersion` بدل 200 الحرفية (اختباران) |
| 4 | `test/integration/spec_136_iss13_branch_sale_cash_account_test.dart` | إصلاح بذرة | `111-00003` → `111-00099` (غير محجوز) |
| 5 | `test/integration/spec_136_party_fk_remap_test.dart` | حذف 3 اختبارات D-2 فقط + حذف import المساعد غير المستعمل | يختبران إعادة ربط `party_id` لـ`table_reservations`/`bookings` المتقاعدين |
| 6 | `test/static/bookings_permission_registration_test.dart` | **حذف** | يشترط أكواد `bookings_*` التي حذفتها الوثيقة §8 |
| 7 | `test/tool/bookings_inventory_test.dart` | إعادة توجيه | بناء الجداول الخمسة خاماً بالمساعد الجديد قبل الجرد |
| 8 | `test/tool/owner_db_tools_test.dart` | إصلاح | `user_version == db.schemaVersion`؛ حذف `bookings` من قائمة الجداول الحاضرة، وإضافة تأكيد أنه `absent` على قاعدة 201 الجديدة |
| 9 | `test/unit/audit_b_migration_safety_test.dart` | إصلاح | عبر المساعد (`DROP TABLE IF EXISTS`)؛ تأكيد `once[2]==2` صار `0` (لا ملء في 201) وبقي جوهر MIG-002 (تساوي اللقطتين) |
| 10 | `test/unit/cheque_books_dao_test.dart` | إصلاح بذرة | المساعد `account()` يبدأ الرمز بـ`T` |
| 11 | `test/unit/delta_pull_unknown_columns_test.dart` | إعادة توجيه | بناء `table_reservations` خاماً بالمساعد الجديد (يبقى اختبار مصفّي الأعمدة المجهولة العام) |
| 12 | `test/unit/journal_entry_sequence_test.dart` | إصلاح بذرة | `1111/2111` → `9901/9902` |
| 13 | `test/unit/paper_status_counter_account_test.dart` | إصلاح بذرة | `1115` → `9115` و`1112` → `9112` (ظهر الثاني بعد حجب الأول) |
| 14 | `test/unit/spec_150_cost_center_test.dart` | إصلاح بذرة | `1136` و`4317` مبذوران: يُستعملان من الدليل عبر `getAccountByCode` (الاستثناء الإنتاجي مبني على 4317 تحديداً، فرمز بديل أفشل الاختبار) |
| 15 | `test/unit/voucher_books_and_coa_vouchers_phase_e_test.dart` | إصلاح بذرة | `1219` → `9219` |
| 16 | `test/unit/permission_audit_invariants_test.dart` | إصلاح الأداة + حالة جديدة | انظر القسم 4 |
| 17 | `test/unit/permission_nontoggleable_registry_test.dart` | تحديث | `knownUnenforced` = `tables_discount` + 16 كوداً حرفياً (delivery_notes_view/issue/confirm/cancel، sales_orders_create/edit/delete/convert/cancel/edit_approved/attach، quotes_manage، quotes_edit_prices، sales_invoice_correct_payment، customer_refund، user_permissions_manage) |
| 18 | `test/unit/permissions/default_screen_dropdown_test.dart` | تحديث | `tables_reserve` → `tables_merge` |
| 19 | `test/unit/permissions/screen_access_resolver_test.dart` | تحديث | `tables_reserve` → `tables_merge` (حالتان)، وحالة الأمان صارت بـ`tables_discount` (في مجموعة الشاشة ولا يطلبه أي `TableAction`) |
| 20 | `test/unit/warehouse_role_grants_test.dart` | تحديث | أضيفت أكواد التسليم الثلاثة لمشرف المخزن؛ تحققت من §8 (`:457-459`): view/issue/confirm لمشرف المخزن، وcancel لمدير النظام وحده |

### ملفات أخرى
- جديد: `test/helpers/reservation_tables_fixture.dart` — `createRetiredReservationTables(db)` يبني الجداول الخمسة خاماً بصيغة 200 (من `git show b835db4a`)، بلا فهارس `@TableIndex`.
- `test/helpers/v195_reservations_db.dart:14` → `DROP TABLE IF EXISTS`.
- `tool/permission_audit.dart:115`: regex يقبل `\s*=\s*` (يشمل سطراً جديداً). لم يُعدَّل `permission_codes.dart`.

## 2) قائمة الحذف بالأدلة
1. ملف `audit_b_data002_backfill_country_test.dart` (4 حالات): الوثيقة §7-أ:403 حذفت الملء، وحُذف `reservation_parties_backfill.dart` (`epoch_3_v196_v205.dart:9-13`).
2. ملف `bookings_permission_registration_test.dart` (حالة): الأكواد الأحد عشر حذفها §8؛ والغرض العام يغطيه `permission_audit_invariants_test`.
3. ثلاثة اختبارات D-2 في `spec_136_party_fk_remap_test.dart`: `table_reservations.party_id` (مرتان) و`bookings.party_id`؛ الجدولان متقاعدان (§7). بقيت الاختبارات الستة الأخرى.
4. لم يُحذف أي اختبار آخر. (حذف P1 السابق لـ19 ملفاً مشابهاً قائم من العامل ولم ألمسه.)

## 3) `web_table_policy.dart` (يخالف تملّك P2 في §12، بقرار القائد، بالقدر الأدنى)
- حذف قاعدة `_bookings`، وتصنيفات `table_reservations` و`booking_resources/services/bookings/booking_reminders`.
- إضافة `_deliveryNotes = anyOf({'delivery_notes_view'})` (الكود في §2 و§8 من الوثيقة، ومعرَّف في `permission_codes.dart:955`) لـ`delivery_notes` و`delivery_note_items`.
- `'user_branch_permissions': _users` (كـ`user_branch_access` بقرار القائد؛ الوثيقة §3 تذكر `user_permissions_manage` — اختلاف ينبغي أن يحسمه P2).

## 4) أداة التدقيق
regex التعريفات: `static const (?:String )?(\w+)\s*=\s*'…';`. الحالة الجديدة في `permission_audit_invariants_test.dart` تتحقق أن `sales_invoice_correct_payment` (المعرَّف على سطرين) يظهر في `r.codes` باسم الثابت `salesInvoiceCorrectPayment`.

## 5) نتائج التشغيل (البوابة الرسمية `run_full_gate.ps1`، sqlite3.dll محذوف قبل كل تشغيل، كل ملف على حدة)
- الملفات الثمانية عشر الباقية (القسم 1) تحت `picpos`: كلها خضراء. وتحت `default`: كلها خضراء. (`owner_db_tools_test`: +1 ~1 — المتخطّى هو حالة الـfixture الاختيارية بمتغير `OWNER_DB_FIXTURE_OUT`، سابقة.) أخفق `paper_status_counter` و`spec_150` في أول تشغيل لـpicpos بتكرار مخفي آخر (`1112`، `4317`) فأُصلحا وأُعيدا أخضر.
- `test/structural` كاملاً: picpos `+948` أخضر، default `+948` أخضر.
- 23 ملفاً (schema_v201_migration، schema_v201_real_encrypted، migration_*، accounting_*، synthetic_db_test، وبعضها structural) تحت العلامتين: كلها exit=0. أمثلة: schema_v201_migration +10، real_encrypted +1، synthetic_db_test +4، migration_v173_regulatory +33.
- `tool/pg/run_http_e2e.ps1` كاملاً: `+64: All tests passed!` (EXIT=0، 1044 ثانية؛ سجل `D:\qa\logs\http_e2e_20261125_052556.log`).
- **J11.2 منفرداً** (`-Only j11_delta_pull_http_test.dart`، 3 مرات): +4 -1، +4 -1، ثم +5 كلها خضراء. الإخفاق في J11.2 برسالة «الصنف "صنف أ" غير متوفر في أي مستودع» (بذرة مخزون)، لا صلة ظاهرة بالمخطط 201 ولا بالحسابات/الصلاحيات؛ **متذبذب سابق، لا أعدّه فشل P1**، لكني لم أثبت سببه الجذري.
- `flutter analyze lib`: لا أخطاء ولا تحذيرات (2 info في ملفين لم ألمسهما). `dart analyze test`: 288 info، **0 error و0 warning**؛ لا info جديد من تعديلي (المذكوران في ملفين معدَّلين في أسطر لم ألمسها).

## 6) ما لم يتحقق
- لم أشغّل الجولة الكاملة `test/` (بطلب القائد).
- سبب تذبذب J11.2 غير مثبت.
- `inventory_locations_v200_test` يعتمد الآن على `schemaVersion` الحالي؛ لم أراجع بقية ملفات الإصدار المشابهة خارج الأربعة المسمّاة (لم يظهر غيرها في الـ48).
- لم أتحقق من ملفات الاختبار الأخرى التي قد تُدرج رموز حسابات مبذورة ولم تكن في الـ48 (يعتمد على الجولة الكاملة).

## 7) استثناءات مؤقتة
لا استثناء حارس مؤقتاً أضفته. المعلَّق للـP2: تنظيف `kRetiredSyncTables` من السحب (العيب 5-ب(1) في التحليل)، وفرع `accounts` في الربط الطبيعي (5-ب(2))، وتوحيد قاعدة `user_branch_permissions` (`_users` الحالية مقابل `user_permissions_manage`).
