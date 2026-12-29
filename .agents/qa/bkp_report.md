# BKP: حاجزا النشر خ-1 وخ-2

الشجرة `D:\PICPOS-lanes\bkp`، الفرع `lane/bkp`، الأساس `c39325f07`. لا commit ولا push. لا تغيير في المخطط ولا في `pubspec`.

## خ-2: نسخ PostgreSQL من البرنامج

- الزر يأخذ نسخة `pg_dump` مفحوصة (`lib/data/database/pg_backup.dart`)، ونسخة تلقائية كل يوم عند الإقلاع والبرنامج مفتوح.
- التدوير سياسة SQLite نفسها: 7 أيام، و3 من كل نوع محمي. لا يلمس نسخ السكربت المجدول ولا نسخ قاعدة أخرى. الوجهة الثانية تعمل على PostgreSQL أيضاً.
- قبل ترقية المخطط: نسخة إلزامية أول `runBeforeOpen`. فشلها يوقف الترقية قبل أي تغيير ولا يُختم الإصدار، وتظهر شاشة بالسبب.
- الاستعادة من خارج البرنامج: `docs/دليل_استعادة_PostgreSQL.md`. زر الاستعادة على PostgreSQL كان يجدولها فوق ملف SQLite غير مستعمل ويقول «تمت»؛ صار يرفض ويشرح.

## خ-1: هوية بيانات الرئيسي

- مفتاح إعداد `host_data_epoch_v1`. على PostgreSQL معه بصمة المكان (رقم الخادم والقاعدة والجدول)، و`pg_restore` يعطي الجدول رقماً جديداً فتتبدل الهوية حتى لو جرت الاستعادة من خارج البرنامج. على SQLite يترك `PendingRestore` علامة بجانب الملف.
- الجهاز يرسل الهوية التي يعرفها مع كل طلب. عند الاختلاف يرد الرئيسي 425 ولا ينفذ شيئاً. الجهاز يوقف الإرسال والسحب، ويعرض شريطاً، والبيع يستمر في الصادر.
- البيع المرسل مباشرة لم يكن يترك أي صف في الصادر، فلا شيء يُعاد منه. صار يُحفظ بحالة `synced` لمدة 90 يوماً وبسقف 5000 صف (`sent_ledger.dart`).
- بعد كل استعادة تتخطى أرقام الصفوف مليوناً، فلا يأخذ مستند جديد رقم مستند ضائع.

**القرار: إيقاف، ثم إعادة إرسال بموافقة من يملك `settings_backup`.** الجهاز يسأل الرئيسي عن كل حركة أولاً، ولا يعيد إلا الغائب مما يفحص الرئيسي `global_id` له. ما لا يستطيع الرئيسي منع تكراره (تعديل فاتورة، حالة شيك، إقفال خزنة) يذهب إلى المراجعة. الإعادة الصامتة قد ترسل بيانات إلى رئيسي آخر، والمراجعة وحدها تترك كل بيع للإدخال اليدوي.

## الجولة الثالثة: بنود المراجعة النهائية

كل بند باختبار فشل أولاً للسبب المقصود، ثم نجح.

| البند | الإصلاح | الاختبار |
|---|---|---|
| **م1** | المشغّلات تُعرف بأسمائها جدولاً جدولاً، وتُركَّب ثانية بعد مطابقة المخطط، وتُختم الصفوف التي كُتبت بلا ختم. والمثل على SQLite. ويشمل جداول 201: كانت بلا مشغّلات بعد أول إقلاع أيضاً | `pg_schema_v203_from_published_build_pg_test`، `sync_triggers_by_name_test` |
| **م5** | `sales_loader` يطبّق `payment_method` كما يعرضها عمود الطريقة: الدفع المتعدد تحت «متعدد»، وتوزيعه على طرقه في «المبيعات حسب الدفع» وحده | `reporting_sales_filters_test`: كل فلتر في كل تقرير مبيعات. كشف 10 تقارير تُهمل الفلتر |
| **ر1** | فاتورة مستودعها بلا فرع لا تُكتب عند الإقلاع. وعلامة السحب عند السقف صارت `وقت:معرّف` (`delta_pull_mark.dart`) | اختبار م1 نفسه، `delta_pull_page_cap_test` |
| **ز1** | 426 المتأخر ينتظر في الصادر. وما أماته إصدار سابق بـ426 يعود إلى الانتظار عند الإقلاع وقبل كل تصريف | `outbox_drain_attempts_test` |
| **ز2** | محاولة واحدة للصف في كل تصريف، و5xx لا تُحسب. وتسجيل الفشل لم يعد يطلق تصريفاً جديداً، فيُعاد مع نبضة الـ30 ثانية | `outbox_drain_attempts_test` |

اختبار م1 يبدأ من قاعدة 3.9.1 المنشورة (195)، وفيها فعلاً 5 مشغّلات لجداول متقاعدة، لا من قاعدة 200. ثم يصنع حالة 144 مشغّلاً الموصوفة في المراجعة ويثبت أن الوجبة الجديدة تصل الجهاز.

أثر ز2: صف يرد عليه الرئيسي بـ500 دائماً يبقى معلقاً بسببه ولا ينتقل إلى المرفوضات.

### عيب من عملي في خ-1، كشفه `f03`

F3.2 لم يكن سباقاً: الأساس نجح 4/4 وشجرتي فشلت في F3.2 وF3.4 في كل مرة. الرئيسي كان يرد 425 على كل طلب بهوية قديمة، ومنه قراءة المستخدمين وفروعهم عند الدخول. فبعد استعادة نسخة لا يدخل مستخدم جديد على جهاز فرعي، وجهاز يُربط من جديد يحمل هوية رئيسيه السابق. صار الإيقاف للكتابة وسحب الدلتا فقط، والهوية لا تُرسل قبل اكتمال الربط (`host_epoch_guard_test`).

### ما شُغّل في هذه الجولة

| الفحص | النتيجة |
|---|---|
| الاختبارات الجديدة أعلاه مع `sent_ledger_test` و`sqlite_sync_stamp_triggers_test` | 36/36 |
| م1 ور1 على PostgreSQL | نجح |
| `f03` مع `host_epoch_guard_test` | 6/6 |
| `f04` إلى `f11` | بلا فشل |
| `f12` | بدأ ولم يكتمل |
| التكامل المتأثر | بلا فشل: `cash2`، `perm1`، `dec1`، `qs_customer_payment`، `websocket_outbox_drain`، `sell1`، `reporting_engine_sales`، والوحدة والواجهة المتأثرة |
| `server_rejection_queue` و`pos_customer_receipt_client` | فشلت فيهما حالات تشترط صادراً فارغاً، أو تفتح القاعدة داخل المهلة. عُدّل الاختباران ونجحا |
| `test/structural` | **لم يكتمل**: ظهر 55 ملفاً من 190 بلا فشل |
| `verify_delivery.ps1` | `FAIL=0 WARN=1` |

### لم يثبت في هذه الجولة

- `blk1_outbox_refusal` (3 حالات) و`lan3_client_money` (حالتان) فشلت، وعُدّلت ولم تُعد. الأول كان يعدّ صف فتح وردية `synced`. والثاني كان يُميت البيع بأخطاء 500، وهو ما ألغاه ز2، فصار الرفض 422. وعُدّل `lan1_client_device` للسبب نفسه ولم يُشغَّل.
- **`schema_v203_sync_test` «حقول سطر البيع» يفشل بـ422 `combo_mismatch`.** الرد من كود الكومبو الذي لم يُمس هنا، لكنه لم يُقارن بالأساس.
- لم تُشغَّل: `f13` و`f14`، وإعادة `host_restore_fleet_test` وS01 بعد تعديل 425، و`wh_*`، و`tables_*`، و`je_dedup_baseline`، واختبارا `audit_repro`، وبقية `test/structural`.

```powershell
powershell -NoProfile -File D:\PICPOS-lanes\bkp\tool\qa\with_sqlcipher.ps1 flutter test --no-pub -j 2 --timeout=8x test/structural test/integration/blk1_outbox_refusal_test.dart test/integration/lan3_client_money_test.dart test/integration/lan1_client_device_test.dart test/integration/schema_v203_sync_test.dart test/e2e_fleet/host_restore_fleet_test.dart test/e2e_fleet/f12_server_rejection_test.dart test/e2e_fleet/f13_first_sync_tier_order_test.dart test/e2e_fleet/f14_fiscal_year_gid_sync_test.dart test/e2e_fleet/wh_po_host_authority_test.dart test/e2e_fleet/wh_desk_receipts_client_test.dart test/audit_repro/server_client/f12_mirror_close_fleet_test.dart test/audit_repro/server_client/fleet_sales_return_void_sync_test.dart test/integration/tables_fleet_outage_test.dart test/integration/tables_branch_device_test.dart test/integration/tables_branch_screens_test.dart test/integration/je_dedup_baseline_test.dart
```

نسخة الأساس للمقارنة في `build\base` (متجاهلة من git، ويمكن حذفها).
## الجولة الثانية: ما أُصلح

- **عيب إنتاج كشفه S01:** أرقام الصفوف كانت تُتخطى عند أول طلب من جهاز، فبيع من الرئيسي نفسه قبل ذلك أخذ رقم فاتورة ضائعة (رقم 4 لفاتورتين). صار التخطي عند إقلاع الرئيسي، قبل الخادم والواجهة (`HostDataEpoch.resolveAtStart` من `autoStartNetworkServer`).
- **سندا البيع السريع** (قبض العميل والصرف له) يُرسلان من مسار خاص، فلم يكونا يُحفظان ولا يُعادان. صارا في السجل ويُعادان إلى المسار نفسه. وأثناء الإيقاف يُقال السبب بدل «لا يُعرف هل قُيّد».
- **التقليم** كان مرة عند أول قراءة للحالة، فجهاز لا يُغلق لا يقلّم. صار مرة في اليوم أول السحب أو التصريف، ويتوقف أثناء انتظار المراجعة.
- تجهيز الاختبار: `PgFleet.startWorker` كان بلا علاج السباق الموجود في `fleet_harness.dart`، فيُركن الصادر «عالقاً» لأن وضع العملية لحظتها `server`. نُقل العلاج نفسه.

## صف `synced` في `sync_outbox`

| السؤال | الجواب | الدليل |
|---|---|---|
| يُعاد إرساله؟ | لا. الإرسال وإعادة المحاولة وفرز العالق لا تختار إلا `pending` أو `failed` أو `dead_letter`. يعود إلى `pending` بموافقة المدير بعد استعادة فقط | `sent_ledger_test` |
| يظهر معلقاً؟ | لا: عدّاد المعلق وعدّاد المرفوض وقائمة شاشة المزامنة كلها 0 | `sent_ledger_test` |
| يمنع التقليم؟ | لا. يُحذف بوقت إرساله، وما لم يُرسل لا يُمس | `sent_ledger_test` |
| ينمو بلا حد؟ | لا: 90 يوماً أو 5000 صف، أيهما أقل. العدّ فوق 5001 صف أخذ 6 مللي ثانية | `sent_ledger_test` |

السحب كان يقرأ كل صفوف الجدول ثم يتخطى `synced`؛ صار يستبعدها في الاستعلام. ومن يتجاوز 5000 حركة بعد نقطة النسخة لا يُعاد له ما فوقها تلقائياً: الفواتير تُسجَّل للمراجعة، وغيرها لا.

## ما شُغّل حتى الجولة الثانية

| الفحص | النتيجة |
|---|---|
| خ-1 على الكود قبل التعديل | فشل كما يجب: `host={before} outbox=[] notice=null` |
| **S01 على PostgreSQL** `j25_host_restore_http_test` | نجح. 3 فواتير، نسخة بالبرنامج، 3 × 5.800 و2 × 11.600 من جهازين، `pg_restore`، بيع من الرئيسي، ثم الموافقة: لا فاتورة ضاعت ولا تكررت، ولا رقم صف لفاتورتين، والقيود متوازنة |
| `pg_schema_v203_upgrade_pg_test` و`pg_schema_v203_from_published_build_pg_test` | نجحا |
| `host_restore_fleet_test` (رئيسي SQLite بملف) | 5/5، ومنها سند قبض البيع السريع |
| `sent_ledger_test` | 5/5 |
| `f01` و`f02` | نجحا |
| `f03` | F3.1 نجح، **F3.2 فشل**، والملف لم يكتمل |
| `pg_backup_from_program_pg_test` (اختباران) و`sync_coverage_guard_test` | 5/5 في الجولة الأولى |
| `pg_backup_test` و`postgres_dump_test` و`pending_restore_test` و`blk1_running_backup_test` | 34/34 في الجولة الأولى |
| `test/structural` مع 81 ملفاً | الجولة الأولى، لم يكتمل: 1347 نجاحاً وفشل واحد أُصلح |
| `verify_delivery.ps1` | `FAIL=0 WARN=1` (عمليات dart عاملة على الجهاز) |

## لم يثبت حتى الجولة الثانية

- (حُسم في الجولة الثالثة) **F3.2.** سقط بـ«ليس لديك صلاحية الدخول لهذا الفرع» عند دخول `branchadmin` داخل `warmUp()`، وهي نفسها نجحت في F3.1 قبله مباشرة. لم تُمس ملفات الدخول هنا، والأرجح سباق تحت الحمل، لكن لم يُعَد تشغيله ولم يُقارن بالأساس.
- **لم تُشغَّل:** بقية `f03`، و`f04` إلى `f14`، و`test/integration` المتأثرة. أوقفها حدّ الـ75 دقيقة. قائمتها جاهزة في أمر التشغيل أدناه.
- الاختبارات المعدّلة أدناه لتستثني صف `synced` لم يُشغَّل منها شيء بعد التعديل.
- S01 بثلاث فواتير قبل النسخة لا عشرين: كل بيع على هذا الجهاز أخذ نحو دقيقة تحت الحمل.
- `test/structural` لم يُعد بعد تعديلات هذه الجولة. قيس سقف الأحجام وحده على الملفات المعدّلة.
- رفض زر الاستعادة على PostgreSQL في `settings_controller.dart`: لم يُشغَّل له اختبار.
- خطوات الدليل لم ينفذها شخص على حاسوب آخر (ب-13).

```powershell
powershell -NoProfile -File D:\PICPOS-lanes\bkp\tool\qa\with_sqlcipher.ps1 flutter test --no-pub -j 2 --timeout=8x test/e2e_fleet test/audit_repro/server_client/f12_mirror_close_fleet_test.dart test/audit_repro/server_client/fleet_sales_return_void_sync_test.dart test/integration/blk1_outbox_refusal_test.dart test/integration/cash2_client_sale_void_waits_test.dart test/integration/perm1_client_void_waits_test.dart test/integration/dec1_customer_refund_approval_test.dart test/integration/qs_customer_payment_test.dart test/integration/pos_customer_receipt_client_test.dart test/integration/lan3_client_money_test.dart test/integration/websocket_outbox_drain_test.dart test/integration/sell1_sales_employee_test.dart test/integration/tables_fleet_outage_test.dart test/integration/tables_branch_device_test.dart test/unit/server_rejection_queue_test.dart test/unit/expense_delete_reason_chain_test.dart test/unit/price_lists_repository_test.dart test/unit/product_extras_client_mode_test.dart test/unit/cheque_receipt_atomic_test.dart test/widget/host_restored_notice_test.dart
```
## حدود معروفة

- ما سُجل على الرئيسي نفسه أو من هاتف بعد النسخة يُدخل يدوياً.
- الاستعادة والبرنامج مفتوح لا تُكتشف حتى إعادة تشغيله. واستبدال ملف SQLite باليد لا يُكتشف.
- أجهزة الإصدارات السابقة لا ترسل الهوية فلا تتوقف.
- نسخ PostgreSQL غير مشفرة.
- أرقام الفواتير المطبوعة لا تُحجز: الرئيسي قد يعيد استعمال رقم فاتورة ضائعة قبل عودة جهازها، ويعطي المعادة رقماً آخر.
- إذن التسليم المُصدر من جهاز لا يدخل السجل: يُراجع يدوياً بعد الاستعادة.
- لا خطوة في المثبِّت ولا تنبيه «مضى يوم بلا نسخة» مستقل (إ-5): فشل النسخة وحده يُنبَّه إليه.

## اختبارات قائمة عُدّلت

`pg_schema_v203_upgrade_pg_test` و`pg_schema_v203_from_published_build_pg_test`: يضبطان `preMigrationBackupOverride`، لأن الترقية صارت تلزمها نسخة.

ستة اختبارات (`f12_mirror_close_fleet`، `fleet_sales_return_void_sync`، `f06_mirror`، `wh_po_host_authority`، `dec1_customer_refund_approval`، `qs_customer_payment`) كانت تشترط أن الصادر فارغ بعد إرسال متصل؛ صارت تشترط ألا يبقى فيه ما لم يُرسل (`test/support/unsent_outbox.dart`). ومثلها `cash2_client_sale_void_waits` و`perm1_client_void_waits` و`TableFleet.branchTableRows`.

## الجولة الرابعة: إخفاق `po1_client_po_test` (لم يُصلح، ينتظر قراراً)

**السبب في عدّة الاختبار لا في الإنتاج.** لم يتغير كود ولا اختبار في هذه الجولة.

- الرئيسي والجهاز في عملية واحدة. `hostIsolation()` في `test/helpers/fleet_harness.dart` يجعل `SyncInterceptor.currentUserId` فارغاً للعملية كلها ما دام الرئيسي يجيب طلباً.
- إنشاء الأمر يطلق `pullAll` في الخلفية، والاختبار يبدأ `fleet.deltaPull` فوراً، فيعمل السحبان معاً.
- قيس: دخل طلب `accounts` من سحب الخلفية، وبعد 4 مللي ثانية قرر سحب الاختبار في `purchase_orders`، فرأى المستخدم `null` والوضع `server`، وتخطى الجدول: `skipped — no session token`. لم يُرسل طلب للجدول، ولم تتحرك علامته. فلا دور لمؤشر «وقت+معرّف».
- في الإنتاج الرئيسي عملية أخرى، فلا يُفرغ هوية الجهاز.

| التجربة (مؤقتة، أُزيلت) على كود الفرع نفسه | النتيجة |
|---|---|
| بلا تغيير في السلوك، مع سطور قياس | فشلت الحالة |
| السحبان متزامنان، و`hostIsolation` لا يُفرغ `currentUserId` | نجحت الحالة 1/1 |
| `Fleet.deltaPull` ينتظر `settle()` قبل السحب | نجح الملف 4/4 |

نجاحه على `int45` توقيت: سجله يظهر سحب `purchase_orders` بعد `products` بلا تخطٍّ. الأرجح أن الفرع غيّر التوقيت (حفظ المُرسل قبل السحب، وفحص الهوية قبل كل جدول). لم يُقس أيهما.

**لم أضع تعديلاً في الإنتاج:** لا عيب فيه يصلحه، وأي تعديل كان سيغيّر التوقيت فقط ويخفي السباق. ولهذا لا اختبار جديد «يفشل أولاً». المهمة منعت الإصلاح في الاختبار، فتركته. الإصلاح المقترح سطر واحد في `Fleet.deltaPull`، وهو ما تفعله `quiesce()` في `pg_fleet.dart`:

```dart
    await use(d);
    await settle(); // the background pull of the last write (hostIsolation)
    DeltaPullService.instance.initialize(d.db);
```

جُرّب على `po1` وحده، لا على بقية من ينادي `deltaPull`.

| ما شُغّل على الكود دون تعديل | النتيجة |
|---|---|
| `po1_client_po_test` | 3 نجحت و**1 فشلت** (الحالة أعلاه) |
| بقية تشغيل SQLite: `blk1_outbox_refusal` و`host_restore_fleet` وملفات `delta_pull` و`sync_pull` و`watermark` | بلا فشل (التشغيل كله 93 نجاحاً وفشل واحد، ومنه `po1`) |
| إعادة منفردة: `host_restored_notice` و`c04_delta_pull_policy_gate` و`delta_only_watermark_guard` و`delta_pull_failure_tracker` و`master_watermark_guard` | 25/25 |
| PostgreSQL، `--run-skipped -j 1`: `j25_host_restore_http` (S01) و`j11_delta_pull_http` و`sync_delta_watermark_pg` و`sync_pull_master_scope_pg` | 31/31 |

`dart analyze` لم يُشغَّل: لا ملف Dart معدّل.
