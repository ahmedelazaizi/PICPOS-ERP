# تقرير «ب0-أ: مخطط 203» (ومعه اختبارات «ب0-ب»)

- الشجرة: `D:\PICPOS-lanes\s203`، الفرع `lane/s203`، الأساس `2465dc975`. لا commit ولا push.
- المرجع: `D:\qa\schema203\design.md`.

## 1. الحالة

**الكود مكتوب، ولم يُولَّد `database.g.dart` ولم يُشغَّل أي تحليل أو اختبار.** انتظرتُ القفل المشترك من 14:50:55 إلى 15:36 (45 دقيقة) ولم يصل، فألغيتُ تشغيلي وحده. الشجرة **لا تُبنى** قبل التوليد: `schema_v203.dart` يستعمل جداول وفهارس لم تولَّد بعد.

الخطوة التالية للقائد، أمر واحد (يولّد، ثم يثبّت الملف إن صح، ثم يحلل ويختبر):

```
powershell -NoProfile -File D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -ExecutionPolicy Bypass -File D:\PICPOS-lanes\s203\build\gen203\gen.ps1
```

النتائج في `build\gen203\gen.log` و`build\v\summary.txt`، وسجل كل مرحلة في `build\v\<المرحلة>.log`. `verify.ps1` يتوقف بعد التحليل إن وُجد خطأ.

## 2. ما نُفّذ

- **الجداول الخمسة** في `lib/data/database/tables/schema_v203_tables.dart` (62 عموداً: 12، 13، 10، 8، 19).
- **الأعمدة الـ24** في أصناف الجداول التسعة، وقائمتها `kV203AddedColumns` في `lib/data/database/schema_v203.dart`. بلا `REFERENCES` وبلا CHECK وبلا ملء بيانات. `parties.email` و`parties.customer_kind` لم يكونا موجودين، فالعدد 24 كامل.
- **الأعمدة الخام الثلاثة** على `modifier_items` من `ensureModifierTables` (للمحركين) ومن خطوة 203، وسُجّلت في `raw_tables_registry.dart`.
- **SQLite:** خطوة `if (from < 203)` بثلاث `_safeMigrate`، و`ensureSchemaV203` في كل إقلاع. **PostgreSQL:** المطابقة القائمة تضيف الجداول والأعمدة والفهارس، ولم تُعدَّل.
- `schemaVersion` و`kMaxSupportedSchemaVersion` = 203، و`columnsAddedAt[203]`.
- تصنيف الجداول الخمسة «ممنوع» في `web_table_policy.dart`، و«غير مزامَن بعد (ب1)» في `sync_coverage_guard_test`.
- ق-م1..ق-م6: لا أثر لها في المخطط سوى ق-م3 (العمودان المحجوزان بصفر، بلا قارئ) وق-م5 (195).

## 3. قرارات تحتاج علم القائد

1. **القيود الفريدة فهارس لا `uniqueKeys`.** مطابقة PostgreSQL تبني الجدول الناقص بلا قيود UNIQUE (`database_pg_parity.dart`، `_buildPgCreateTableSql`) وتبني الفهارس. لو استُعمل `uniqueKeys` لبقيت قاعدة PG المرقّاة بلا منع تكرار.
2. **`columnsAddedAt[203]` = 27 لا 24:** معها أعمدة `modifier_items` الثلاثة. الجدول مسحوب بـ`SELECT *`، والقسم 2-هـ يطلب نزع أعمدة 203 من صفوف السحب.
3. **ثلاث خطوات ترحيل قديمة عُدّلت** (v156 وv157 على `table_orders`، وv158 على `table_order_payments`): `alterTable` تنسخ «أعمدة اليوم» من الجدول القديم، فبلا تصريح أعمدة 203 في `newColumns` ترمي `no such column` وتُبتلع الخطوة كلها. لا يمس هذا قاعدة عند 158 أو أحدث. يحرسه الاختبار الجديد.
4. **`_mapToOffer` نُقلت** من `supabase_database.dart` إلى `supabase_offer_mapper.dart`: الملف كان عند سقف حجمه، والأعمدة غير القابلة للفراغ تجعل `Offer` و`TableOrder` و`TableOrderItem` تطلب معاملاً جديداً. لا تغيير سلوك.

## 4. توليد `database.g.dart`

**لم يُولَّد بعد.** التوليد الكامل للمشروع سجّل 7,416 ثانية (201) و10,389 ثانية (202)، وهو أطول من مهلة هذه المهمة. لذلك أعددتُ في `build\gen203\gen.ps1` مساراً أقصر، وهو **انحراف عن الأمر الحرفي يحتاج علمك**:

- الأداة نفسها (`dart run build_runner build`) والإصدارات و`build.yaml` نفسها، على حزمة مصغّرة فيها أصناف الجداول و`@DriftDatabase` وحدها، بلا ملفات DAO.
- يولّد **خط الأساس أولاً** من جداول HEAD ويقارنه بايتاً ببايت بـ`database.g.dart` المودَع. إن اختلف لا يثبَّت شيء، ويُستعمل التوليد الكامل.
- إن تطابق، يولّد جداول 203 ويكتب `database.g.dart` في المشروع مرة واحدة.

جُرّب تجهيز الحزمتين جافاً دون `dart` ونجح؛ أما التوليد نفسه فلم يُجرَّب، ومدته غير مقيسة. البديل الحرفي:

```
powershell -NoProfile -File D:\qa\tools\flutter_serial.ps1 dart run build_runner build --delete-conflicting-outputs
powershell -NoProfile -File D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -ExecutionPolicy Bypass -File D:\PICPOS-lanes\s203\build\verify.ps1
```

المولَّد الوحيد المودَع في المستودع هو `database.g.dart`، فلا ملف مولَّد آخر يمكن أن يتغير.

## 5. الاختبارات

**لم يُشغَّل أي منها.** مراحل `build\verify.ps1` بالترتيب: `analyze` (`dart analyze lib test`)، `mine`، `schema` (كل `schema|migration|parity|baseline|upgrade`)، `structural` (المجلد كله)، `tables`، `pg` (قاعدة `picpos_qa_conam_s203`، `--run-skipped -j 1`). مرحلة بعينها: `-Stage pg`.

شُغّل فقط `verify_delivery.ps1` مع `-Fix`: حوّل نهايات الأسطر إلى LF، وبقيت 8 أسطر FAIL كلها مسارات المخطط المأذونة (القسم 8) وتحذير واحد عن عمليات flutter لمسارات أخرى. يُعاد بعد التوليد، وسيضيف `database.g.dart`.

الملفات الجديدة:
- `test/structural/schema_v203_columns_guard_test.dart`: 62 و24 و86 و185، والنوع والفراغ والافتراضي لكل عمود، والمفاتيح والفهارس، والأعمدة الخام، وحارس العميل القديم، وخطوات إعادة البناء.
- `test/integration/schema_v203_migration_test.dart`: 202 ← 203 على ملف؛ الشكل = تنصيبة جديدة؛ عدد صفوف كل جدول؛ الإعادة مرتين؛ انقطاع في المنتصف؛ قاعدة بلا جداول الإضافات؛ الشفاء في الإقلاع.
- «ب0-ب»: `test/integration/schema_v203_published_upgrade_test.dart` (من 202 ومن شكل 195) و`test/integration_pg/pg_schema_v203_upgrade_pg_test.dart` (من 202)، والسيناريو المشترك `test/integration_pg/_support/schema_v203_upgrade.dart`.

أرقام مثبتة حُدّثت: `pre_gen_schema_baseline_test`، `schema_v202_columns_guard_test`، `schema_v201_migration_test`، `schema_v202_migration_test`، `schema_v201_real_encrypted_test`، `client_schema_handshake_test`. ومعاملات البناء (`priority`، `quantityInBase`، `serviceRate`) في سبعة ملفات اختبار للعروض والطاولات.

## 6. ما لم يُثبت

- **شكل 195 مبنيٌّ بالكود** (`test/helpers/v202_shape_db.dart`) لا ملفٌّ من نسخة منشورة. شرط التصميم (ملف حقيقي، ق-م5) ما زال مفتوحاً على المالك.
- **الرجوع (2-ج):** لم يُجرَّب فتح ملف انقطعت ترقيته بالبرنامج السابق. يحتاج تشغيل نسخة 202 نفسها.
- على PG المرقّاة: الجداول الخمسة بلا مفاتيح أجنبية وبلا فريد على `global_id`، كحال جداول 202 (حد معروف في المطابقة).

## 7. ملاحظات لدفعة ب1 (قراءة كود، لم تُصلَح هنا)

1. **علامة السحب بعد ترقية العميل:** صفوف سُحبت والعميل على 202 وصلت بلا أعمدة 203، والعلامة تقدمت. بعد ترقيته لا تُسحب ثانية حتى تتغير. المنادي الوحيد لـ`resetWatermarks()` هو `sync_management_dialog.dart:646`.
2. **`postPriceListItem`** (`api_data_documents.dart:624`) يحذف كل بنود الصنف في القائمة دون نظر إلى `product_unit_id`، فتحرير بند واحد يمحو أسعار الوحدات. يلزم قبل ب3.
3. **`GET /api/offers`** يبني الصف بحقول صريحة، فـ`priority` لا يصل العميل (ولا يكسر عميل 202). البند 2 في جدول المخاطر محسوم: العمود الجديد لا يتسرب.

## 8. الملفات المأذونة التي سيعلّمها `verify_delivery`

`lib/data/database/database.dart`، `lib/data/database/database.g.dart`، `lib/data/database/tables/{commercial_finance,restaurant,sales_purchase,schema_v203}_tables.dart`، `lib/data/database/migrations/{epoch_3_v148_v156,epoch_3_v157_v166,epoch_3_v196_v205}.dart`.

## 9. «203-تقارير»: جداول مركز التقارير الأربعة (دخلت الدفعة نفسها قبل التوليد)

المرجع: `D:\qa\reports_20261227\plan.md` القسم 1. **الأرقام هنا تحل محل أرقام الأقسام 1 و2 و5.** لم يُولَّد `database.g.dart` ولم يُشغَّل `flutter test`.

- `report_views` (15)، `report_user_state` (11)، `report_schedules` (22)، `report_runs` (22): الأصناف منقولة حرفياً من الخطة إلى `schema_v203_tables.dart` (فُحص التطابق النصي)، وفهارسها الخمسة ومنها الفريدان.
- التسجيل: `@DriftDatabase`، `_v203NewTables`، `_v203NewIndexes`. خطوة 203 و`ensureSchemaV203` لم يتغير منطقهما؛ الإنشاء يمر من القائمتين، وPostgreSQL من المطابقة القائمة كالجداول الخمسة.
- المزامنة: لا تُسحب. `web_table_policy` = ممنوع، وسطرها في `sync_coverage_guard_test` تحت «غير مزامَن عمداً». `columnsAddedAt[203]` بقي 27 (تغير تعليقه فقط).
- أرقام الحراس: جداول 203 = 9 بـ132 عموداً، والمضافة 24، والمجموع 156، وأصناف Drift 189. حُدّثت `schema_v203_columns_guard_test` (ومعها الفهارس التسعة) و`pre_gen_schema_baseline_test` و`test/helpers/v202_shape_db.dart`.
- **`perm_behavior_snapshot.txt` لم يكن محدَّثاً للجداول الخمسة الأولى.** أُضيفت التسعة يدوياً (`forbiddenTables` 40 ← 49)، ولم يُثبت بتشغيل الاختبار.
- `build\gen203\gen.ps1`: القبول يشترط أيضاً `class $ReportRunsTable`. فُحصت صياغته فقط.
- `dart analyze` على تسعة ملفات غير مولَّدة: 21 خطأ، كلها رموز لم تُولَّد بعد (getters الجداول والفهارس و`ProductChannelsCompanion`). السجل `build\gen203\analyze_reports.log`.
- `verify_delivery` على أساس الفرع `2465dc975`: FAIL=8 وكلها مسارات المخطط المأذونة. على `de508e5c2`: FAIL=17، الثمانية نفسها و9 «EOL flip» في ملفات لم تُلمس هنا لأن `de508e5c2` متقدم على `HEAD`؛ لم يُشغَّل `-Fix`. لا ملف معدَّلاً هنا تغيّر أيضاً بين `HEAD` و`de508e5c2`.
- خارج المهمة ولم يُنفَّذ: إضافة كلمة مرور `report_smtp_*` إلى `kServerSecretSettingKeys` (الخطة، «ما لا يحتاج مخططاً»).

## 10. إغلاق 203: التشغيل والإصلاحات (يحل محل «لم يُولَّد / لم يُشغَّل» في الأقسام 1 و4 و5 و9)

التوليد والالتزام ودمج `lane/int45` تمت قبل هذه المهمة (`39b752551`). تشغيل القائد `build\verify.ps1`: `analyze` صفر أخطاء، `tables` خضراء (+216 ~52)، `mine` +55 -2، `schema` +732 ~9 -2، `structural` +1277 ~6 -1. مرحلة `pg` توقفت عند 03:54:47 بلا سطر ملخص، وسببه غير معروف لي.

الإصلاحات (أربعة ملفات، بلا commit):

- **`migration_numbering` (منتج):** وسما v203 «new tables» و«added columns» يطابقان وسمي v202. صار لكل منهما اسم يصف محتواه في `epoch_3_v196_v205.dart`. لا تغيير سلوك.
- **`permission_denied:pos_price_edit` (تجهيز اختبار لا انحدار):** `sellPicture` كان يبيع صنفاً سعره 100 بسعري 2.5 و7.61 بمستخدم بلا الصلاحية، ويفشل داخل `seedBusiness` قبل أي ترقية، و`sale_permission_gate.dart` لم يتغير عن الأساس. صار للبيع صنفان بسعريهما في البطاقة. الفحص لم يُضعف: الأرصدة وميزان المراجعة بالفلس و15.110 كما هي.
- **حذف المجلد المؤقت:** أثر تابع للإخفاق السابق (القاعدة بقيت مفتوحة). يُسجَّل الآن إغلاقها فور فتحها.
- **`pg_schema_v203_upgrade_pg_test`:** PG يعرض افتراضي الكسري `0.0` ونص `DDL` يقول `0`. يُوحَّد تمثيل العدد في الطرفين، وتبقى مقارنة النوع والفراغ والقيمة.

النتائج بعد الإصلاح:

- SQLite (`schema_v203_published_upgrade` و`schema_v203_migration` و`schema_v203_columns_guard` و`migration_numbering`): `+21 All tests passed` بمهلة `8x`. بمهلة `2x` المطلوبة تجاوزت ثلاثة اختبارات حد الدقيقة على الجهاز المحمّل (`build\v\fix1.log` أعيدت كتابته بتشغيل `8x`).
- PG ترقية 203: `+1 All tests passed` في 08:42 (`build\v\pg_v203.log`) بـ`--ignore-timeouts` على قاعدة مؤقتة `picpos_qa_conam_s203_b` أنشأتُها للتوازي ثم حذفتُها. بمهلة `8x` انتهى عند 12 دقيقة.
- بقية PG على `picpos_qa_conam_s203` (`build\v\pg_close.log`): انظر السطر الأخير من هذا القسم.
- `dart analyze lib test`: صفر أخطاء، 460 ملاحظة (العدد نفسه)، قبل تعديل ملف PG.
- `verify_delivery` على `2465dc975`: FAIL=191 = 9 مسارات مخطط مأذونة و182 «EOL flip». الملف المفحوص منها `i/lf w/crlf` مع `core.autocrlf=true`، أي أثر سحب بعد الدمج لا محتوى ملتزم؛ لم يُشغَّل `-Fix`. على `HEAD` (قبل تعديل ملف PG): FAIL=1 وهو `epoch_3_v196_v205.dart` المأذون.
- لم تُعد مجموعتا `schema` و`structural` كاملتين بعد الإصلاح؛ أُعيدت ملفاتهما الفاشلة وحدها.

**مفتوح:** `pg_schema_parity_integration_test` ‏`3e` فشل مرتين على سقف زمني 2000ms (‏3224 ثم 2341ms) مع `healed=0 drift=0`، وقيس في تمريرات أخرى بالجلسة نفسها 1193–1585ms. ظاهره ضغط الجهاز، ولم يُثبت بإعادة على جهاز هادئ. لم يُرفع السقف.

آخر `pg_close.log` (أوقفتُ مهمتي عند حد الوقت): `38:27 +10 -2`. الإخفاقان هما مهلة ترقية 203 (ثم مرّت منفردة) و`3e`. `pg_heal_not_null_column` و`je_dedup_baseline` بلا إخفاق. `pg_phase4_sync_columns` لم يكتمل و`pg_drift_indexes_present` لم يبدأ في هذه الإعادة. من تشغيل القائد الأول: اختبار الفهارس الأول في `pg_drift_indexes_present` مرّ، ومرّت `pg_schema_parity_bug_repro` و`raw_tables_parity` و`pg_modifier_groups_schema` بلا إخفاق.
