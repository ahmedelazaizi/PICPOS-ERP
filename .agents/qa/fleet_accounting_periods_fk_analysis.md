# تحليل إخفاق `accounting_periods` FK في `test/e2e_fleet` (البوابة الكاملة 2026-11-21 01:41)

> تحليل قراءة فقط. لم يُعدَّل كود، ولم يُشغَّل flutter ولا PG ولا الهاتف.
> **[قرأتُ]** = مأخوذ مباشرةً من ملف أو سجل. **[استنتجتُ]** = استدلال من المقروء لم أتحقق منه بتشغيل.

## الخلاصة

**السبب الجذري سباق حقيقي في المنتج، لا تلوّث في الاختبارات.** المزامنة الأولى للعميل تحذف أولاً سنته المالية المحلية وفتراتها. بعدها تجلب `fiscalYears` و`accounting_periods` **بالتوازي داخل الطبقة نفسها (Tier 0)** عبر `Future.wait`. فإن بدأ إدراج الفترات قبل أن تكتب استراتيجية السنوات صفَّ السنة، فشل قيد `accounting_periods.fiscal_year_id → fiscal_years.id` بالخطأ 787. يتغيّر ترتيب وصول الردّين ومعالجتهما بحسب حمل المعالج، فيظهر الإخفاق تحت حمل البوابة الكاملة ويختفي غالباً في التشغيل المنفرد.

- لا يستعمل الـfleet قاعدة PG إطلاقاً، فالخادم والعملاء كلهم SQLite في الذاكرة داخل عملية الاختبار نفسها. هذا يستبعد فرضية `picpos_qa_s5`.
- **العطب قديم وليس من تغييرات اليوم.** الخطأ نفسه حرفياً موجود في سجلات سابقة (جدول §5). لا تلمس الشجرة غير الملتزمة السنوات ولا الفترات ولا ترتيب المزامنة.
- **قد يصيب مستخدماً حقيقياً.** عميل جديد يقترن ويرى «⚠️ فشلت المزامنة… أعد المحاولة». الاحتمال منخفض، والإعادة اليدوية تنجح غالباً، ولا يتلف أي بيانات.

---

## 1) كيف تُزامَن `fiscal_years` و`accounting_periods`؟

### 1.1 المحذوف قبل المزامنة [قرأتُ]
- `performFirstSync` تستدعي `db.wipeSeededMasterDataForClient()` ثم `syncService.fullSync()` ([client_first_sync_service.dart:100](<lib/services/sync/client_first_sync_service.dart#L100>)، [:138](<lib/services/sync/client_first_sync_service.dart#L138>)). إن فشلت المزامنة ترمي `FirstSyncException` ([:141-145](<lib/services/sync/client_first_sync_service.dart#L141-L145>))، وهو السطر 142 في أثر المكدس عند السطر 36413 من السجل.
- المسح يحذف فترات السنوات المسماة `'السنة المالية %'` ثم السنوات نفسها ([database_seeder.dart:382-396](<lib/data/database/database_seeder.dart#L382-L396>)). هذه بالضبط السنة التي ينشئها إقلاع العميل: `name: 'السنة المالية ${today.year}'` مع 12 فترة ([database_startup.dart:973-999](<lib/data/database/database_startup.dart#L973-L999>)).
- في السجل لا يظهر أي `[NONFATAL] client seed fiscalYears` ولا `client seed accounting_periods`. الدالة `runNonFatal` لا تطبع إلا عند الفشل ([non_fatal_transaction.dart:17](<lib/data/database/non_fatal_transaction.dart#L17>))، إذن **نجح الحذفان**. ما فشل هو حذف warehouses وbranches وaccounts، وهذا يحدث في كل تثبيت ناجح أيضاً (السطور 35827 و36168…)، فهو ضجيج غير مؤثر.
- **النتيجة:** عند بدء `fullSync` لا يملك العميل أي صف في `fiscal_years`.

### 1.2 ترتيب المراحل [قرأتُ]
- [sync_service.dart:156-170](<lib/services/sync_service.dart#L156-L170>) تضع `FiscalYearSyncStrategy` و`AccountingPeriodSyncStrategy // → FiscalYears` **كلتيهما في Tier 0**. التعليق نفسه يعترف بالاعتماد، ومع ذلك وضعهما في طبقة واحدة. والتعليق عند [:153-155](<lib/services/sync_service.dart#L153-L155>) يقول «runnable in parallel within the tier».
- [sync_service.dart:257-261](<lib/services/sync_service.dart#L257-L261>) و[:278](<lib/services/sync_service.dart#L278>) تنفّذ استراتيجيات الطبقة كلها بـ`Future.wait`. كل استراتيجية تجلب ردّها ثم تكتبه مستقلةً ([:293-298](<lib/services/sync_service.dart#L293-L298>)). أي خطأ يُحسب `null`، فيصير `totalFailed++` ([:318-325](<lib/services/sync_service.dart#L318-L325>))، فتعيد الدالة `success:false` مع «فشلت مزامنة 1 جدولاً» ([:363-368](<lib/services/sync_service.dart#L363-L368>)).
- السجل يؤكد التوازي: تظهر `Syncing table: fiscalYears` ثم `documentSequences` ثم `accounting_periods` متتابعة بلا أي إشعار اكتمال بينها، ثم يأتي `Error syncing table accounting_periods` (السطور 36204-36209).

### 1.3 كتابة الاستراتيجيتين [قرأتُ]
- `AccountingPeriodSyncStrategy` تدرج `fiscalYearId` **الخام القادم من الخادم** عبر `insertOnConflictUpdate`، بلا أي تحويل ولا انتظار ([accounting_period_sync_strategy.dart:21-24](<lib/services/sync/strategies/accounting_period_sync_strategy.dart#L21-L24>)).
- `FiscalYearSyncStrategy` تنفّذ حتى ثلاثة استعلامات SELECT للمطابقة (globalId، ثم name+dates، ثم id) قبل الإدراج ([fiscal_year_sync_strategy.dart:61-83](<lib/services/sync/strategies/fiscal_year_sync_strategy.dart#L61-L83>))، ثم `insertOnConflictUpdate` ([:110](<lib/services/sync/strategies/fiscal_year_sync_strategy.dart#L110>)). وهي تعيد استعمال المعرّف المحلي عند وجود تطابق (`useId = existing?.id ?? serverId`، [:97](<lib/services/sync/strategies/fiscal_year_sync_strategy.dart#L97>)).
- القيد الوحيد في الجدول هو `fiscalYearId => integer().references(FiscalYears, #id)` ([accounting_tables.dart:164](<lib/data/database/tables/accounting_tables.dart#L164>)). العمود `reopened_by REFERENCES users` المضاف في [database_startup.dart:222](<lib/data/database/database_startup.dart#L222>) غير موجود في جملة INSERT، فلا يُفحص.
- ردّ `/api/accounting-periods` يرشّح الفترات على السنوات الظاهرة ([api_get_system.dart:262-271](<lib/services/api/routes/api_get_system.dart#L262-L271>))، فلا تصل من الخادم فترات لسنة محذوفة.

### 1.4 السؤال: هل يمكن أن تصل فترات لسنة لم تُزامَن بعد؟
- **نعم** [استنتجتُ من 1.1 و1.2 و1.3]. الطلبان يُرسَلان معاً. استراتيجية الفترات تبدأ الكتابة فور وصول ردّها، أما السنوات فتحتاج 3 استعلامات قبل الإدراج. فإن وصل ردّ الفترات قبل ردّ السنوات أو قريباً منه، يقع الإدراج الأول للفترات والجدول `fiscal_years` فارغ، فيظهر الخطأ 787.
- أما السنة المحذوفة: لا يرسل الخادم فترات سنة محذوفة. لكن العميل نفسه حذف سنته قبل لحظات، فيقع القيد على جدول فارغ.
- **سبب نجاحه في الغالب** [استنتجتُ]: طلب السنوات يُرسَل قبل طلب الفترات، ومعالجه على الخادم استعلام واحد مقابل استعلامين للفترات. لذلك يصل ردّ السنوات أولاً عادةً، ويكسب السباق بفارق بضع مللي ثوانٍ. الخادم والعميل والاختبارات الأخرى تتقاسم المعالج نفسه، والبوابة تشغّل عدة ملفات بالتوازي، فتنقلب الأسبقية أحياناً.
- **ثغرة كامنة ثانية** [استنتجتُ، لم أتحقق بالتشغيل]: إن بقيت سنة محلية بعد المسح (اسمها لا يطابق `'السنة المالية %'`، أو حماها مستند)، تطابقها استراتيجية السنوات بـ`useId = existing.id`. لكن استراتيجية الفترات تبقى تكتب `fiscalYearId` الخادم. والخادم لا يرسل `globalId` للسنة أصلاً ([api_get_system.dart:241-248](<lib/services/api/routes/api_get_system.dart#L241-L248>))، فلا طريقة لترجمة المعرّف. والنتيجة FK ثابت، أو ربط الفترة بسنة خاطئة إن صادف أن المعرّف موجود محلياً.

---

## 2) كيف يبني `Fleet.build` الخادم والعملاء؟

### 2.1 لا PG [قرأتُ]
- `Fleet.startMain` يبدأ `LanHost.start` ([fleet_harness.dart:305-317](<test/helpers/fleet_harness.dart#L305-L317>))، و`LanHost` يستعمل `AppDatabase.forTesting()` ([lan_host_harness.dart:75](<test/helpers/lan_host_harness.dart#L75>)). كل جهاز يملك `AppDatabase.forTesting()` خاصاً به ([fleet_harness.dart:149](<test/helpers/fleet_harness.dart#L149>)).
- `forTesting` معناه `_isPostgres = false` و`openTestConnection()`، أي SQLite في الذاكرة ([database.dart:609](<lib/data/database/database.dart#L609>) و[test_connection_marker.dart](<lib/data/database/test_connection_marker.dart>)).
- لا يقرأ أي ملف في `test/e2e_fleet` ولا [lan_host_harness.dart](<test/helpers/lan_host_harness.dart>) شيئاً من `TEST_DB_*` (بحث grep بلا نتائج). البوابة تضبط `TEST_DB_NAME='picpos_qa_s5'` ([run_full_gate.ps1:31](<tool/qa/run_full_gate.ps1#L31>))، لكن ذلك يخص اختبارات PG وحدها.
- **الخلاصة:** لا يتقاسم الـfleet قاعدة مع أي ملف آخر. كل ملف اختبار يعمل في عمليته المستقلة، وفيها خادمه وعملاؤه في الذاكرة. التوازي بين الملفات يؤثر هنا **بالحمل على المعالج فقط**.

### 2.2 من ينشئ السنة والفترات على الخادم؟ [قرأتُ]
- عند فتح قاعدة الخادم، الخطوة 5 في `_ensureSeedData` تنشئ «السنة المالية YYYY» و12 فترة ([database_startup.dart:973-999](<lib/data/database/database_startup.dart#L973-L999>)). هذه المرحلة **حاجبة**: تنتهي قبل أي استعلام، داخل `runBeforeOpen` في [:98-99](<lib/data/database/database_startup.dart#L98-L99>).
- بعدها `ServerSetupWriter._fiscalYear` يستدعي `ensureFiscalYear`، فيجد السنة المتداخلة ويعيد id=1، ثم `generatePeriodsForYear` بـ`DoNothing` ([server_setup_writer.dart:420-427](<lib/services/setup/server_setup_writer.dart#L420-L427>)، [accounting_fiscal_dao.dart:60-62](<lib/data/database/daos/accounting_fiscal_dao.dart#L60-L62>)، [:444-461](<lib/data/database/daos/accounting_fiscal_dao.dart#L444-L461>)).
- كل هذا يحدث **قبل** `serve()` ([fleet_harness.dart:395](<test/helpers/fleet_harness.dart#L395>))، أي قبل أي اقتران.
- المرحلة المؤجلة 6 ([database_startup.dart:1759-1782](<lib/data/database/database_startup.dart#L1759-L1782>)) لا تلمس السنوات ولا الفترات. فيها فحوص سلامة مالية، و`retryResPartiesBackfill`، و`retryFailedAutoposts` (للخادم فقط)، ونسخ احتياطي يفشل في الاختبار عند `path_provider`.
- **لا توجد مهمة مؤجلة تنشئ الفترات بعد الإقلاع.** فرضية سباق إقلاع الخادم مستبعدة في الـfleet.

### 2.3 DEFECT-136 / Spec 136 [قرأتُ]
- الحارس في [fiscal_year_sync_strategy.dart:40-54](<lib/services/sync/strategies/fiscal_year_sync_strategy.dart#L40-L54>) يشتق `globalId` حتمياً إذا كان gid الخادم فارغاً. والخادم لا يرسل gid أصلاً ([api_get_system.dart:241-248](<lib/services/api/routes/api_get_system.dart#L241-L248>))، فالاشتقاق يحدث دائماً.
- الحارس يؤثر في **مطابقة** السنة فقط، لا في معرّفها ولا في توقيت إدراجها. **ليس سبباً** للخطأ.
- هل يمكن أن يرى العميل فترة والسنة «بلا global_id»؟ على الخادم لا، فالسنة تُدرج بـgid مشتق ([accounting_fiscal_dao.dart:91-99](<lib/data/database/daos/accounting_fiscal_dao.dart#L91-L99>)). والمشكلة ليست في الـgid أصلاً، بل في **ترتيب** الإدراج على العميل (§1.4).

---

## 3) الشجرة غير الملتزمة اليوم

### 3.1 ما قرأتُه
- `git diff` (44 ملفاً) والملفات غير المتتبعة تحت `lib` و`test`: بحثتُ عن `fiscal|accounting_period|FiscalYear|sync_service|_tieredStrategies|wipeSeeded` فلم أجد **أي تطابق**.
- `database_seeder.dart` معدَّل، لكن التعديل هو السطر `zero_cost_policy` من `'warn'` إلى `'block'` فقط.
- صلاحيات `system_sidebar_*` و`settings_zero_cost_policy_edit` ([database_seeder_permissions.dart](<lib/data/database/database_seeder_permissions.dart>)) تمس جدولي permissions وroles.
- `ZeroCostPolicyDefaultMigrationTask` تُستدعى من [role_grant_preflight_service.dart:188](<lib/services/role_grant_preflight_service.dart#L188>) وتكتب settings. و`picpos_bookings_retirement_task` يخص الحجوزات. أما `api_data_system.dart` فحارس صلاحية لمفتاح `zero_cost_policy` في POST settings.
- `test/integration_pg/fixes_2026_10_30_pg_test.dart` و`test/http_e2e/pg_fleet.dart` و`j23` تعمل على PG أو عبر HTTP، ولا علاقة لها بقواعد الـfleet في الذاكرة.

### 3.2 تاريخ الكود [قرأتُ]
- وضعُ الفترات مع السنوات في Tier 0 موجود منذ `79a1ceaf` (Initial commit، 2026-07-13)، بحسب `git log -L`.
- حذفُ السنة والفترات في المسح موجود منذ الالتزام الأول أيضاً. الالتزام `64bcdcf9` (2026-11-18) استبدل `try/catch` بـ`runNonFatal` (savepoints) دون أن يغيّر الأثر: الحذف كان ينجح قبله أيضاً.

### 3.3 الدليل التاريخي [قرأتُ: عدّ `Error syncing table accounting_periods` في `D:\qa\logs`]

| السجل | نجاح «AccountingPeriods: N synced» | إخفاق FK |
|---|---|---|
| batch4.log (2026-11-13) | 127 | 1 |
| rej_full.log (2026-11-14) | 130 | 1 |
| rej_t5.log (2026-11-14) | 87 | 2 |
| full_suite_20261118d.log | 149 | 1 |
| full_suite_20261119a.log | 148 | 2 |
| **full_gate_picpos_20261121_014133.log** | **141** | **5** |
| fleet_alone.log (منفرد، 2026-11-21 03:22) | 133 | 0 |

الرسالة نفسها حرفياً (`SqliteException(787) … FOREIGN KEY constraint failed`) تظهر قبل تغييرات اليوم بأسبوع. الإخفاقات الخمسة اليوم (من 146 محاولة، أي نحو 3.4%) هي السطور 36209 (f03) و41977 (f07) و44943 و45094 (f04 وf05) و117716 (wh_desk_receipts_client). [استنتجتُ] ارتفاع العدد اليوم سببه على الأرجح زيادة الحمل في البوابة (ملفات اختبار جديدة) أو تقلّب عادي، لا عطب جديد.

---

## 4) الفرضيات مرتّبة بالاحتمال

1. **(مرجّحة جداً، مدعومة بالكود والسجل)** سباق Tier 0 بين `FiscalYearSyncStrategy` و`AccountingPeriodSyncStrategy` على عميل حُذفت سنته قبيل المزامنة. الأدلة في §1.1 و§1.2 و§1.3 و§3.3.
2. **(ضعيفة)** الحمل وحده يبطئ ردّ `/api/fiscal-years`. هذا ليس سبباً مستقلاً، بل هو ما يكشف السباق في (1).
3. **(مستبعدة)** تلوّث PG مشترك (§2.1)، أو مهمة إقلاع مؤجلة على الخادم (§2.2)، أو تغييرات اليوم (§3.1)، أو حارس Spec 136 (§2.3).

---

## 5) خطة إعادة إنتاج حتمية واختبار يفشل أولاً

### 5.1 اختبار حتمي مقترح (لم يُكتب ولم يُشغَّل)
اختبار fleet يؤخّر ردّ `/api/fiscal-years` على الخادم عبر middleware. `LanHost.start` يقبل `innerShim` و`outerShim` ([lan_host_harness.dart:63-104](<test/helpers/lan_host_harness.dart#L63-L104>)).

```dart
// test/e2e_fleet/f00_first_sync_tier_order_test.dart  (مقترح)
shelf.Middleware delayFiscalYears(Duration d) => (inner) => (req) async {
  if (req.url.path == 'api/fiscal-years') await Future<void>.delayed(d);
  return inner(req);
};
// startMain(...) بـ innerShim: (h) => isolate(delayFiscalYears(Duration(milliseconds: 300))(h))
// ثم installClient(cashier, ...) → expect(report.ok, isTrue)
```
- **قبل الإصلاح:** يفشل في كل مرة. يصل ردّ الفترات أولاً إلى جدول `fiscal_years` فارغ بعد المسح، فيظهر الخطأ 787 ثم `FirstSyncException`.
- **بعد الإصلاح:** ينجح.
- يحتاج `Fleet.startMain` معاملاً اختيارياً لتمرير shim إضافي، أو يُبنى الاختبار على `LanHost` مباشرةً.

بديل أصغر على مستوى الوحدة: قاعدة عميل `forTesting`، ثم `wipeSeededMasterDataForClient()`، ثم `AccountingPeriodSyncStrategy.syncFromJson({...fiscalYearId:1})` **قبل** `FiscalYearSyncStrategy.syncFromJson`. النتيجة المتوقعة 787. هذا يثبت التبعية، لكنه لا يختبر ترتيب الطبقات نفسه.

### 5.2 إعادة إنتاج احتمالية (بلا تعديل)
- `flutter test test/e2e_fleet -j 16` مكرراً 5 إلى 10 مرات، أو `flutter test test/e2e_fleet test/e2e -j <عدد الأنوية>`، أو مع حمل معالج خارجي.
- المتوقع: نحو 1 إلى 4% من التثبيتات تخفق بالرسالة نفسها.
- `-j 1` يخفض الاحتمال كثيراً لكنه لا يلغيه. هذا يفسّر لماذا ينجح `fleet_alone`.

---

## 6) توصية الإصلاح (في المنتج)

1. **الحد الأدنى والكافي للعَرَض:** انقل `AccountingPeriodSyncStrategy` من Tier 0 إلى Tier 1 في [sync_service.dart:169](<lib/services/sync_service.dart#L169>)، فتنتظر طبقةُ الفترات اكتمالَ السنوات.
   - الأثر: زمن إضافي يُذكر بالكاد.
   - يجب تحديث `_tier3TableNames` أو أي قائمة موازية إن كانت تعتمد رقم الطبقة. القائمة الظاهرة عند [:381](<lib/services/sync_service.dart#L381>) تخص Tier 3 فقط.
2. **إصلاح الثغرة الكامنة (§1.4):**
   - يرسل الخادم `globalId` في `/api/fiscal-years`، و`fiscalYearGlobalId` في `/api/accounting-periods`.
   - تترجم استراتيجية الفترات `fiscalYearId` إلى المعرّف المحلي عبر gid، أو عبر name+dates احتياطياً.
   - تتخطى الفترة مع تحذير `SYNC-WARN` إذا لم تجد السنة، بدل رمي خطأ يُسقط المزامنة الأولى كلها.
   - يُستحسن upsert الفترة على `globalId` أو `{month, year}` بدل `id`.
3. **تدقيق مماثل للطبقات (لم أتحقق منه) [استنتجتُ]:** Tier 1 يضم `Warehouse → Branches` و`Safe → Branches` مع `BranchSyncStrategy`. وTier 2 يضم `ProductBarcode/ProductUnit/Offers → Products` مع `ProductSyncStrategy`. التعليق عند [sync_service.dart:257-258](<lib/services/sync_service.dart#L257-L258>) يدّعي «no cross-FK» داخل الطبقة، وهذا غير صحيح لهذه الأزواج. يُستحسن فحص كل زوج: هل يحل الاعتماد بالـgid أو يتخطى المفقود؟ وإلا يُنقل إلى طبقة لاحقة.
4. **لا حاجة لتغيير عزل الاختبارات**، فلا تلوّث مشترك. إعادة المحاولة في الـharness لا تُنصح، لأنها تخفي عطباً منتجياً.

## 7) هل يصيب مستخدماً حقيقياً؟
**نعم، باحتمال منخفض** [استنتجتُ]. المسار في الـfleet هو نفسه مسار الإنتاج: `ClientLinkService.connectAndSync` يستدعي `performFirstSync` ([client_link_service.dart:212-234](<lib/services/setup/client_link_service.dart#L212-L234>)).

- يحدث لأي عميل جديد يقترن، بشرط أن يُعالَج ردّ الفترات قبل ردّ السنوات. يزيد الاحتمال حين يكون الخادم مثقلاً (إقلاع، مرحلة مؤجلة، نسخ احتياطي، قاعدة PG بطيئة) أو حين تكون الشبكة متذبذبة.
- لا علاقة له بإقلاع الخادم تحديداً: بيانات الخادم جاهزة قبل `serve()`، وإنما الحمل يغيّر ترتيب الردود.
- **ما يراه المستخدم:** «⚠️ فشلت المزامنة: fullSync failed: فشلت مزامنة 1 جدولاً — أعد المحاولة» ([client_link_service.dart:229-233](<lib/services/setup/client_link_service.dart#L229-L233>)). لا توجد إعادة تلقائية.
- **الإعادة اليدوية** تمسح من جديد (تحذف السنة المسحوبة لأن اسمها `'السنة المالية %'`، ومعها فتراتها)، ثم تعيد السباق نفسه. تنجح غالباً.
- **لا تلف بيانات:** الفشل يقع عند أول إدراج للفترات، والمزامنة الأولى لا تُعلَّم مكتملة. لكنها تجربة تثبيت أولى سيئة.

## حدود هذا التحليل
- لم أشغّل أي اختبار. الفرضية (1) مدعومة بالكود وبتكرار الخطأ تاريخياً، لكنها **لم تُثبت بالاختبار الحتمي في §5.1**، وهو الخطوة التالية الأصغر.
- لا يطبع السجل سطراً عند اكتمال `fiscalYears`، فليس عندي دليل زمني مباشر على أسبقية الفترات في الحالات الفاشلة. الاستدلال قائم على غياب أي صف سنة بعد المسح وعلى التوازي المقروء في الكود.


---

## 8) نتيجة التنفيذ والتدقيق (DEFECT-100)

**إثبات:** الاختبار الحتمي [f13](<../../test/e2e_fleet/f13_first_sync_tier_order_test.dart>) (تأخير `/api/fiscal-years` 300ms عبر `Fleet.startMain(extraShim:)`) فشل على الكود القديم بـ`accounting_periods` 787 ونجح بعد الإصلاح.

**جدول الأزواج (أب ← ابن في الطبقة القديمة نفسها، FK مفروض على العميل):**

| الابن | الأب | الطبقة القديمة | النتيجة |
|---|---|---|---|
| accounting_periods | fiscal_years | T0 | خطر مثبت (787) — أُصلح |
| warehouses | branches | T1 | خطر مثبت (تأخير `/api/branches`) — أُصلح |
| safes | branches | T1 | خطر مثبت — أُصلح |
| product_barcodes | products | T2 | خطر مثبت — أُصلح |
| product_units | products | T2 | خطر مثبت — أُصلح |
| pos_terminals | branches | T1 | FK غير نافذ في اختبار (لم يُبذر)، نُقل بالتصميم مع أبيه |
| product_batches | products، warehouses | T2 | لم يُختبر؛ نُقل (T4) بعد الأبوين |
| offers | products | T2 | لا FK مباشر (تُحوَّل بـ`resolveItemFk`)؛ نُقل بلا أثر |
| user_warehouse_access | warehouses | T2 | لم يُختبر؛ نُقل (T3) |
| products | warehouses (`warehouse_id` nullable FK) | T2 | اكتُشف أثناء التدقيق: لذا Product في T3 بعد المستودعات (لا في T1) |

**الطبقة الجديدة:** T0 بلا اعتماد؛ T1 branches, accounting_periods, role_permissions, users, account_mappings, parties؛ T2 warehouses, safes, pos_terminals, user_branch_access, user_region_access؛ T3 products, user_warehouse_access؛ T4 barcodes, units, batches, offers؛ T5 المعاملات.

**لم يثبت / غير مُعالَج:**
- أزواج الطبقة المعاملاتية نفسها (payment_allocations←payments، sales_held_order_items←sales_held_orders، sale_bom_consumptions←sales_invoices): لم تُختبر؛ تُتخطى افتراضياً على العميل المقترن (`client_pulls_transactional_enabled=false`)، وبعض الاستراتيجيات تتخطى اليتيم (`if (invoice == null) continue`). مسجَّلة كمخاطرة كامنة.
- ثغرة §1.4 الثانية (سنة محلية باقية بمعرّف مختلف عن الخادم): لم تُعالَج؛ الفترة الآن تُتخطى بتحذير بدل إسقاط المزامنة، لكن ربطها بسنة خاطئة إن صادف تطابق المعرّف ما زال ممكناً نظرياً (الخادم لا يرسل gid السنة).
- الاختبار ضد الشبكة الفعلية تحت `-j` مرتفع مراراً لم يُجرَ (البوابة تأخذ القفل العام)؛ الاعتماد على الاختبار الحتمي.

---

## 9) إغلاق ثغرة §1.4 (DEFECT-102)

- **إصلاح:** الخادم يرسل `globalId` للسنة و`fiscalYearGlobalId` للفترة (`api_get_system.dart`)؛ استراتيجية الفترات تترجمه إلى معرّف السنة المحلي، وتتخطى الفترة التي لا سنة لها بـ`SYNC-WARN`، وتعيد استعمال صف الفترة المحلي (gid ثم month+year الفريد)؛ استراتيجية السنوات لا تطابق بالمعرّف الخام إن أرسل الخادم gid. خادم قديم بلا الحقل ⇒ السلوك السابق.
- **اختبار:** `test/e2e_fleet/f14_fiscal_year_gid_sync_test.dart` (F14.1 دمج سنة محلية مختلفة المعرّف، F14.2 خادم قديم، F14.3 gid مجهول). أخفق قبل الإصلاح وأخضر بعده.
- **الخادم السحابي:** `server/` لا معالج فيه للسنوات/الفترات.
- **باقٍ:** تصادم معرّف فترة خادم مع فترة محلية غير مطابقة (month+year مختلف) ما زال يكتب فوقها (سلوك قديم لم يُلمس).