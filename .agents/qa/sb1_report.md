# تقرير «ب1: المزامنة والتوافق لمخطط 203»

- الشجرة `D:\PICPOS-lanes\sb1`، الفرع `lane/sb1`، الأساس `58a006a5a`. بلا commit ولا push. لا تغيير مخطط ولا `pubspec`.
- المرجع: `D:\qa\schema203\design.md` (ب1، §2-هـ، §3) و`s203_report.md` §12.

## 1. ما نُفّذ

**السحب (رئيسي ← فرعي)**
- الجداول الخمسة `combo_groups` و`combo_items` و`product_channels` و`product_stations` و`table_bookings` في كل قوائم المزامنة. أسماؤها وحدّ الرئيسي (203) في `lib/services/sync/schema_v203_sync_tables.dart`. جداول التقارير الأربعة تبقى على الرئيسي.
- `table_bookings` محمية: لا تُسلَّم بلا جلسة (اسم الضيف وهاتفه)، وتُبثّ مع جداول الطاولات (`kTableNetTables`).
- صنف أو طرف أنشأه الجهاز يحتفظ برقمه المحلي: أرقام الآباء في صفوف 203 تُترجم إليه، ومنها `price_list_items.product_id` الذي كان صفه يسقط بالمفتاح الأجنبي.
- صف إتاحة أو محطة أُعيد إنشاؤه على الرئيسي بهوية جديدة يحل محل توأمه بالمفتاح الطبيعي بدل أن يرفضه الفهرس الفريد.
- `offers.priority` و`parties.email` و`parties.customer_kind` أُضيفت إلى الرد الكامل واستراتيجيته. عميل 202 يتجاهلها؛ ورئيسي 202 لا يرسلها فيبقى المحلي.

**الدفع (فرعي ← رئيسي)**
- سطر `POST /api/sales` يحمل اختيارياً `priceListId` و`offerId` و`config` و`parentLineGlobalId` و`originalLineGlobalId`، وتُحفظ. `offerId` يرسله الكاشير اليوم؛ البقية بلا مُرسِل حتى ب5–ب7.
- هوية السطر `<معرّف الفاتورة>:<رقم السطر>` يشتقها الطرفان، فلا يحتاج السلك إلى `lineGlobalId`.
- أب خارج الفاتورة، أو تكوين ليس JSON أو أكبر من 8 كيلوبايت: 422 ولا يُحفظ شيء.
- زر «دفع المبيعات للسيرفر» يحمل الحقول نفسها.

**التوافق**
- **426 `client_upgrade_required`**: البيع والمرتجع والاستبدال والتعليق وأوامر الطاولات من جهاز أقدم من 203، بعد التفعيل وحده. التفعيل يُقرأ من البيانات (قائمة لها قناة، أو كومبو، أو إضافة مرتبطة بصنف) لا من علم محفوظ، فحذف آخرها يعيد الجهاز القديم للعمل. الهاتف والمتصفح لا يشملهما. القراءة والسحب لا يُمنعان.
- عميل 203 لا يطلب الجداول الخمسة من رئيسي 202 أو مجهول. `HostSchemaFeatureGuard` صار له حد ورسالة لكل ميزة.
- **بعد ترقية الجهاز** تُفتح مرة واحدة علامات الجداول التي زادت أعمدتها منذ مخططه السابق (بلا قيمة محفوظة = 195). يشمل أعمدة 201 و202 أيضاً.
- بيع مؤجل رُفض بـ426 ينتظر في الصندوق الصادر حتى الترقية، ولا يصير dead-letter. هذا في كود 203 فقط؛ برنامج 202 نفسه ينقله إلى dead-letter ظاهر، فإفراغ الصناديق قبل التفعيل يبقى إلزامياً.

**خللان قديمان أُصلحا لأنهما يفقدان صفوفاً هنا**
- جدول يتجاوز سقف السحب (100 ألف صف) كان يعيد الصفحات نفسها كل دورة ولا يكتمل. صار يستأنف من آخر صف.
- `SalesSyncStrategy` كانت تكتب السطر الثاني للصنف نفسه فوق الأول. صار لكل سطر صفه.

**التكلفة:** لا عمود تكلفة في إضافات 203، فلم تتغير `confidential_read_policy.dart`. الاختبار يثبت أن المرآة تستلم `config_json` دون `cost_price`، وأن العميل المكتبي يستلم الاثنين.

## 2. الاختبارات

الحالات العشر في `test/integration_pg/_support/schema_v203_sync_cases.dart`، بأسطول رئيسي/فرعي على HTTP حقيقي.

| الفحص | النتيجة |
|---|---|
| الحالات العشر على كود الأساس، SQLite | `+1 -9` |
| الحالات العشر على كود الأساس، PostgreSQL | `+1 -9` |
| الحالات العشر بعد التنفيذ، SQLite | `+10` |
| الحالات العشر بعد التنفيذ، PostgreSQL | `+10` |
| `product_deletion_pg_test` و`maintenance_tool_pg_test` | `+26` |
| `test/structural` كاملة | `+1288 ~6` |
| ملفات المخطط والهجرة على SQLite (52 ملفاً) | **لم تكتمل**: `+183` بلا إخفاق، بدأ منها 22 ملفاً حين أُوقفت عند حد الوقت |
| ملفات المزامنة والطاولات المتأثرة (77 ملفاً) | **لم تكتمل**: `+61 ~2` بلا إخفاق، بدأ منها 10 ملفات |
| `dart analyze` على الملفات المعدَّلة والجديدة و`lib/data/database` | 0 أخطاء. **لم يُشغَّل `dart analyze lib test` كاملاً** (أخذ 966 ث في 203) |
| `verify_delivery` على `58a006a5a` | `FAIL=0` |

الحالة الناجحة على الأساس هي نزع أعمدة 203 من صفوف عميل 202، وكانت تعمل قبل هذه الدفعة.

بعد تشغيل الحالات العشر على المحركين نُقلت دالة هوية السطر إلى `uuid_v7.dart` كي لا يُمس `database.dart` الممنوع، وحُوّلت النهايات إلى LF. أُعيدت الحالات بعدها على SQLite (`+10`)، ولم تُعد على PostgreSQL.

### لم يُشغَّل، والأولى أولاً

1. **ملفات الطاولات المتأثرة مباشرة** بإضافة `table_bookings` إلى `kTableNetTables`: `test/support/table_net_assumptions_test.dart` (عدّلته ولم أشغّله)، و`tables_net_routes_test` و`tables_net_m1_routes_test` و`tables_branch_device_test` و`table_command_service_test` و`table_kitchen_commands_test` و`table_payment_commands_test`.
2. `dart analyze lib test`.
3. `host_schema_feature_guard_test` (عدّلته ولم أشغّله)، و`client_schema_handshake_test` و`older_client_200_compat_test` و`sec3_confidential_read_test` و`client_issue_m4_outbox_conflict_test`.
4. بقية `build\sb1\rel2.txt`، وبقية المخطط: `go_blockers_pg_schema_entity_coverage`، `host_schema_feature_guard`، `migration_add_unique_column`، `mirror_cache_integrity_upgrade`، `p1_8b_transactional_set_parity`، `sqlite_table_parity_heal`، `table_service_schema`، `template_bindings_schema`، `wh_mobile_docs_schema`، `zero_cost_policy_default_migration`، `e_pg_parity_audit`، `financial_analytics_parity`، `cost_t0_baseline`، `rounding_writer_baseline`، `sales_returns_void_predicate_parity`، `spec_136_sales_analytics_filter_parity`، `phase6_statements_pg_parity`، `activity_log_tables_category_parity`، `invoice_form_scope_parity`، `sales_summary_twins_parity`، `account_balance_parity_property`، `account_balance_parity_stress`، `offline_upgrade_bootstrap`، `db_key_migration`، `internal_identifier_migration`، `screen_visibility_parity`، `phase1_template_seed_upgrade`، `sales_returns_history_parity`، `setup_finish_runner_parity`، `sheet_preview_line_parity`. وآخر ملفين بدآ قد لا يكونان اكتملا (`seeder_migration_v148` و`spec_151_return_key_migration`).
5. من ملفات PostgreSQL للمخطط لم أُعد إلا `3e`؛ البقية نتائجها في `s203_report.md`.

الأمر: `powershell -NoProfile -File D:\PICPOS-lanes\sb1\build\sb1\sq.ps1 -Log <سجل> -FileList D:\PICPOS-lanes\sb1\build\sb1\rel2.txt`.

## 3. حالة `3e`: البطء ليس من 203

الحالة وحدها، بالتناوب على الجهاز نفسه وقاعدة جديدة كل مرة:

| الترتيب | الكود | الزمن | حمل المعالج عند البدء |
|---|---|---|---|
| 1 | 203 | 4534ms | 96% |
| 2 | 202 | **3230ms** | 76% |
| 3 | 203 | **2938ms** | 40% |
| 4 | 202 | **3038ms** | 46% |

- كود 202 يفشل على السقف نفسه، والزمنان متقاربان عند حمل متقارب.
- استعلامات PostgreSQL التي تعتمد عليها التمريرة تأخذ نحو 115–145ms مجتمعة، مقيسة مباشرة. الباقي في عملية الاختبار على الجهاز المحمّل، ولم أحدد جزأه.
- جداول 203 تسعة بـ132 عموداً من 3499 (3.8%).
- **السقف لم يُرفع، والحالة تبقى حمراء** على هذا الجهاز بالكودين. لم أقسها على جهاز هادئ.

## 4. قرار ق-م4: بيع غير متصل بسعر تغيّر قبل الرفع

من قراءة `server_price_discount_guard.dart`، بلا اختبار، لمستخدم بلا `pos_price_edit`:
- **خُفّض السعر على الرئيسي:** البيع يُقبل بسعره.
- **رُفع السعر:** سعر البيع صار أدنى من الكتالوج، فيُرفض بـ403 (`priceBelowCatalog`) ويصير dead-letter على الجهاز. **هذا يخالف التوصية** (يُقبل ويُعلَّم للمراجعة).

لم أغيّره: الملف من نصيب ب2 المتوازية، والقبول بمجرد ادعاء «غير متصل» يفتح باب بيع بأي سعر. على ب2 القبول فقط إن ثبت أن السعر كان سعر الصنف وقت البيع، مع قيد مراجعة.

## 5. مفتوح ولم يُنفّذ

- **تحذير المدير بقائمة الأجهزة الأقدم قبل أول تفعيل** (§2-هـ): لا شاشة تفعّل الميزات بعد. يلزم في ب3 وب4 وب6.
- **`tables_host_v2`**: لا تُعلن قبل وجود أوامرها (ب8، ب9).
- دفع `parties.email` و`customer_kind` من الفرع: لا شاشة تكتبهما، ومسار حفظ الطرف لا يحملهما. على الدفعة التي تضيف الحقلين.
- تعديل فاتورة يعيد إنشاء سطورها بلا حقول 203. على ب5.
- الرئيسي يحفظ `priceListId` و`offerId` كما أُرسلا، ولا يتحقق منهما قبل ب2.
- تحويل طلب إلى فاتورة (`/api/sales-orders/<id>/convert`) لا يمر ببوابة 426.
- `product_modifier_groups.product_id` لا يُترجم لصنف أنشأه الجهاز، فيسقط صفه. قديم وليس من 203.
- أول إقلاع بعد الترقية يعيد سحب جداول كبيرة كاملة مرة واحدة. لم أقس مدته على بيانات كبيرة.
- على PostgreSQL المرقّاة تبقى الجداول الخمسة بلا فريد على `global_id` (حد معروف في 203).

## 6. ملاحظات للدمج

- ملفات عند سقف الحجم: `delta_pull_service.dart` بقي له 9 بايت، و`api_sales_handler.dart` بقي له 64.
- `test/support/table_net_assumptions_test.dart` يستثني `table_bookings`: لا كاتب لها بعد. يُزال الاستثناء في ب9.
- السجلات في `build\sb1\`، ومعها نسخة الأساس `build\sb1\base` (يمكن حذفها).
