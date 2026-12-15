# FYA-D: الدفعة د7 من رمز تفعيل السنة المالية («بانتظار التفعيل» + مهلة)

المنفِّذ: Avalon. الشجرة `D:\PICPOS-lanes\fya-d`، الفرع `lane/fya-d` من `8a057fca`. لا commit ولا push.

**الخلاصة:** منفَّذة ومختبَرة على SQLite وعلى PostgreSQL مؤقت، والطفرات الأربع كلها مقتولة بتطابق SHA-256. لا Drift ولا مخطط ولا `database.dart` ولا `*.g.dart` ولا `pubspec` ولا `packages/**` ولا `server/**` ولا `mobile*/**` ولا `lib/presentation/screens/**` (لم أمسّ `fiscal_year_screen.dart`). لا رموز صلاحية جديدة. `verify_delivery.ps1` بلا `-Fix`: **FAIL=0 WARN=1** (تحذير: عملية dart تعمل على الجهاز ليست لي ولم أُنهها).

## 1) السلوك بعد التغيير (ما يراه المستخدم)

- **يوم الإنشاء:** السنة التي ينشئها البرنامج تلقائياً (إقلاع جديد لا تغطي فيه سنةٌ تاريخَ اليوم، أو السنة التي يفتحها إقفالُ سنة) تُنشأ كما كانت، بلا رمز وبلا أي منع، ويُكتب `fy_activation.pending.<globalId>` = لحظة الإنشاء (UTC، ISO-8601) ويُسجَّل `fiscal_year_auto_created_pending` في `activity_logs` (المستخدم SYSTEM، والقيمة الجديدة فيها `createdUtc` و`graceDays`). سنة التثبيت الأولى لا تُعلَّم.
- **قبل المهلة (30 يوماً):** يظهر عند الإقلاع حوار تنبيه «سنة مالية بانتظار التفعيل» (في `FiscalYearGateDialog.check` عندما لا تكون هناك مشكلة سنة): «السنة المالية «…» أُنشئت تلقائياً وتنتظر رمز تفعيل من Avalon. متبقٍ N يوماً قبل أن تُمنع القيود اليدوية وإقفال الفترات (البيع والشراء والسندات والمرتجعات لا تتأثر).» وفيه «لاحقاً» وزر «تفعيل السنة المعلَّقة». لا منع إطلاقاً.
- **بعد المهلة:** نفس التنبيه بنص المنع. يُرفض (في طبقة البيانات) القيد اليدوي البحت، ومسودة قيد يدوي، واعتماد مسودة يدوية، وإقفال فترة محاسبية، على تلك السنة وحدها، بالرسالة: «سنة مالية أُنشئت تلقائياً وتنتظر رمز تفعيل من Avalon. فعّلها لمتابعة القيود اليدوية وإقفال الفترات.» (ثابت `kFyPendingBlockedMessage`). رفض إقفال الفترة يُسجَّل كالمعتاد `period_close_blocked`.
- **بعد التفعيل:** زر «تفعيل السنة المعلَّقة» يفتح حوار الرمز بوضع `activateExisting`؛ يتحقق الرمز بالمتحقق نفسه مع فحص `fyStart == startDate` للسنة المعلَّقة (غير ذلك: `wrongYear`، ولا سنة معلَّقة بذلك التاريخ: سبب جديد `noPendingYear` بالرسالة «لا توجد سنة مالية معلَّقة بانتظار التفعيل تبدأ في …»). عند النجاح تُحذف العلامة فتعود القيود اليدوية وإقفال الفترات فوراً.

الثابت الوحيد للمهلة: `kFyPendingGraceDays = 30` في `lib/core/fiscal_activation/fy_pending.dart`. نهاية المهلة نفسها (اليوم الثلاثون بالثانية) ما زالت ضمنها؛ الثانية التالية خارجها.

## 2) الصلاحيات والقيود (ما يُمنع بالضبط وما لا يُمنع)

**يُمنع (بعد المهلة، على السنة المعلَّقة وحدها):**
- `createJournalEntry` حين `isManualTrialJournal(isAutoPosted, referenceType)`: غير مرحَّل آلياً ونوع مرجعه فارغ أو `daily`/`adjustment`/`salary` (القاعدة نفسها التي يستعملها حدّ التجربة، فلا تعريف ثانٍ). ويشمل هذا واجهة API (`api_data_accounting` تمرّ بـ`db.createJournalEntry`) والمسودات.
- `approveJournalEntry` لمسودة يدوية في تلك السنة.
- `closeAccountingPeriod` لفترة في تلك السنة (الحارس داخل `periodChangeBlockReason` الذي تعتمد عليه `assertPeriodChangeAllowed`، فيُسجَّل الرفض).

**لا يُمنع:** البيع والشراء والسندات (قبض/صرف) والمرتجعات وكل ترحيل آلي، أي كل قيد له `isAutoPosted` أو نوع مرجع غير يدوي (`sale` `purchase` `sales_return` `purchase_return` `receipt_voucher` `payment_voucher` `return_cancel` `fiscal_close`…). كذلك أي سنة غير معلَّقة أو مفعَّلة، وسنة التثبيت الأولى. الأذونات لم تتغير (الفحص الأذوني القائم يسبق حارسي).

الحماية الأمنية: المفاتيح `fy_activation.pending.*` مغطاة ببادئة `fy_activation.` القائمة في `isHostOwnedSettingKey` (ثُبّت باختبار)، فلا تُكتب عبر `POST /api/settings` ولا بمزامنة واردة. وجهاز العميل لا يكتب العلامة أبداً (`SyncInterceptor.isClientMode`).

## 3) الحالات الطبيعية والاستثنائية

- **الساعة:** القرار يستعمل `max(ساعة الجهاز، fy_activation.trusted_floor)`. فإرجاع الساعة بعد أن رُفعت الأرضية بتفعيل لاحق لا يمنح أياماً (مختبَر). **حدّ معروف:** من أرجع ساعته قبل لحظة الإنشاء ولم يُقبل عنده أي رمز بعدها تبقى أيامه محسوبة من ساعته؛ لا مصدر وقت خارجي بلا اتصال. لم أضف مفتاح «أعلى ساعة شوهدت» خشية إيجابيات كاذبة تمنع محاسباً ظلماً.
- **«لايت»:** لا علامة (`EffectiveEdition.isLite`) ولا منع حتى لو وُجدت علامة قديمة؛ مسار `_ensureLiteFiscalYear` لم يُعدَّل (والإقلاع على لايت يمرّ بالغلاف نفسه فلا يعلِّم). **ملاحظة مهمة:** بناء PicPos افتراضياً «لايت»، فالعلامة تنشأ على الإصدار الكامل فقط (الاختبارات تفرضه بـ`debugOverride`).
- **الهجرة (قرار 4):** قواعد قائمة فيها سنة تلقائية سابقة **لا تُعلَّم بأثر رجعي**: لا هجرة ولا مسح عند الإقلاع؛ العلامة لا تُكتب إلا لسنة يُنشئها الإقلاع أو إقفالُ سنة بعد هذه الدفعة. أي سنة سبقت نشرها تبقى كما هي بلا مهلة ولا منع.
- **العميل:** لا يكتب علامة ولا يعرض تنبيهاً (المفتاح ملك المضيف ولا يهبط). والقيد اليدوي من عميل يصل المضيف عبر API فيُرفض هناك. تفعيل السنة المعلَّقة من عميل/ويب/PG احتياطي مرفوض بأسباب `clientDevice`/`webDevice`/`pgOffline` القائمة.
- **سنة التثبيت الأولى** لا تُعلَّم؛ و«سنة أولى» تعني عدم وجود أي سنة أخرى غير محذوفة. إعادة استدعاء الإنشاء لا تكرر العلامة ولا التدقيق (idempotent).
- **تفعيل**: داخل معاملة واحدة: قراءة `used` ← فحص وجود سنة معلَّقة بذلك اليوم ← إدراج `used` (لا استبدال) ← حذف `pending` ← تدقيق `fiscal_year_activated` (`existingYear: true`) ← رفع الأرضية. أي فشل يتراجع كله (مختبَر: العلامة باقية والرمز غير محروق). بعد المعاملة: نسخة التخزين الآمن والتدقيق الحرج كما في د4.
- **إقفال سنة معلَّقة:** لا حارس مباشر عليه؛ لكنه يستلزم أن تكون كل فتراتها مقفلة، وإقفال الفترات هو الممنوع بعد المهلة، فهو ممنوع عملياً.

## 4) نتائج الاختبار الفعلية (كلها عبر `D:\qa\tools\flutter_serial.ps1`)

| الأمر | النتيجة |
|---|---|
| `flutter test test/unit/fiscal_activation/fiscal_year_pending_test.dart test/unit/fiscal_activation/fy_pending_rules_test.dart` (SQLite) | **+26 All tests passed** (21 حالة مشتركة+SQLite، 5 قواعد صرفة) |
| `flutter test test/integration_pg/fiscal_year_pending_pg_test.dart --tags pg --run-skipped` (PG مؤقت) | **+13 All tests passed** (الحالات المشتركة) |
| widget (إشعار البوابة + حوار التفعيل + البوابة + الشاشة) + `fiscal_year_create_single_path_test` + `host_owned_setting_keys_test` + `test/unit/fiscal_activation` | **+207 All tests passed** |
| 25 ملفاً قائماً للسنة المالية/الفترات/الإقفال خارج structural/widget/pg (القائمة في `build/fyd_related.txt`) | **+158 ~7 All tests passed** |
| `flutter test test/structural` (التشغيل الأخير بعد كل التعديلات) | **+1243 ~7 All tests passed** (التشغيل الأول أخفق في `i18n_coverage_test` لمفاتيح `tr` الجديدة، فأضفتُ 5 مفاتيح إلى `assets/i18n/en.json`) |
| `flutter test test/accounting` | +22 All tests passed |
| `flutter test test/unit/permission_audit_invariants_test.dart` | +6 All tests passed |
| `dart analyze lib` | 4 info قائمة في ملفات ليست لي، 0 أخطاء |
| `dart analyze test` | 352 info/warning، **0 أخطاء** (أصلحتُ تحذير import غير مستعمل في ملفي) |
| `dart run tool/gen_assistant_kb.dart --check` | exit 0 (لم أمسّ `signoffs.json` ولا بطاقة) |
| `verify_delivery.ps1` بلا `-Fix` | FAIL=0 WARN=1؛ `git diff --ignore-cr-at-eol --numstat`: 13 ملفاً معدَّلاً 366+/31− |

**PG:** حاوية `picpos-cloud-test-postgres-1` على `127.0.0.1:55432`، قاعدة `picpos_qa_fyd_<طابع>` أُنشئت وحُذفت بعد كل تشغيل (`DROP DATABASE … WITH (FORCE)`)؛ كلمة المرور قُرئت داخل العملية من compose إلى متغير بيئة مؤقت ولم تُطبع ولم تُكتب. لم ألمس 5432 ولا 5433 ولا 55433 ولا `picpos_cloud`.

**الحالات المختبَرة:** سنة ثانية تلقائية ⇒ `pending` + تدقيق؛ السنة التي يفتحها الإقفال ⇒ `pending` (والمقفلة لا)؛ سنة التثبيت الأولى بعد مسح السنوات ⇒ لا علامة (SQLite فقط لأن PG المشتركة لا تُمسح)؛ قبل المهلة لا منع (قيد، فترة)؛ بعد المهلة: يدوي + `daily` + `adjustment` + مسودة + اعتماد مسودة + إقفال فترة ممنوعة؛ عشرة أنواع قيود (بيع/شراء/مرتجعات/سندات/إقفال…) تمرّ على السنة المعلَّقة نفسها؛ سنة عادية لا تتأثر؛ لايت؛ عميل؛ حدّ المهلة بالثانية؛ الأرضية؛ التفعيل (الإزالة، التدقيق، الأرضية، `alreadyUsed`، `noPendingYear`، التراجع)؛ الخدمة (`preflight(activateExisting)`، `activatePendingYear`، `wrongCompany`، `expired`، بلا تصريح)؛ بنيوي: الإقلاع يستعمل `ensureAutoFiscalYear`، و`markAutoFiscalYearPending` في الإقفال، ولايت ومعالج الإعداد وبذر PG لا يعلِّمون، و`activatePendingFiscalYearWithCode` تستدعيه الخدمة وحدها.

**الطفرات (تعديل نصي، تشغيل `fiscal_year_pending_test.dart`، إرجاع، مقارنة SHA-256 قبل/بعد: الأصل مطابق في الأربع):**

| الطفرة | التغيير | النتيجة | أول فاشل |
|---|---|---|---|
| ط21 | اعتبار سنة التثبيت الأولى معلَّقة (حذف شرط `others.isEmpty`) | KILLED exit 1 | «the installation first year is not marked» |
| ط22 | عدم إزالة العلامة بعد التفعيل (حذف `removeFiscalYearPending`) | KILLED exit 1 | «activating a pending year removes the mark…» |
| ط23 | إلغاء المنع بعد المهلة (`return null`) | KILLED exit 1 | «after the grace period a pure manual entry is refused…» |
| ط24 | توسيع المنع إلى كل القيود (حذف شرط اليدوي البحت) | KILLED exit 1 | «selling, buying, vouchers, returns and every automatic posting keep working…» |

SHA-256 للأصل المُرجَع: `fiscal_year_pending.dart` = `9A78268234D6A18B031C9E65772FA0D9E9D3E52804ED0245C749E7DF83162F0C`، `fiscal_activation_store.dart` = `1966544416AB8DBB0405E3EB8A5D5F99F2AF8921ED864B60DBE367BEA78CBF42` (القيمتان قبلاً وبعداً متطابقتان).

## 5) الأثر على بقية النظام، وما لم يتحقق

**الملفات:**
- جديدة: `lib/core/fiscal_activation/fy_pending.dart` (ثوابت وقواعد صرفة)، `lib/data/database/fiscal_year_pending.dart` (امتداد `AppDatabase`)، واختبارات: `test/unit/fiscal_activation/{fy_pending_cases,fiscal_year_pending_test,fy_pending_rules_test}.dart`، `test/integration_pg/fiscal_year_pending_pg_test.dart`، `test/widget/fiscal_year_pending_notice_test.dart`.
- معدَّلة: `database_startup.dart` (سطر واحد: `ensureAutoFiscalYear`)، `accounting_fiscal_dao.dart` (+3: حارس الفترة + استدعاء العلامة بعد إنشاء سنة الإقفال)، `accounting_dao_writes.dart` (+5: حارسا الإنشاء والاعتماد)، `fiscal_year_overlap.dart` (+2: إعادة تصدير تجعل الامتداد مرئياً لملفات `part` دون المساس بـ`database.dart`، بالحيلة نفسها المستعملة في `sale_cost_resolver.dart`)، `fiscal_activation_store.dart` (فرع «تفعيل دون إنشاء»، واستخراج إدراج علامة «مستعمَل» إلى دالة مشتركة بلا تغيير سلوك)، `fiscal_year_activation_service.dart` (`preflight(activateExisting)` و`activatePendingYear`)، `fy_activation_errors.dart` (سبب `noPendingYear`)، `fiscal_year_activation_dialog.dart` (وضع `activateExisting`)، `fiscal_year_gate_dialog.dart` (التنبيه)، `assets/i18n/en.json` (5 مفاتيح)، واختبارات قائمة (جدول الأسباب في اختبار الحوار، `FakeActivationService`، قائمة المسارات الآلية في الاختبار البنيوي).
- **سقف الحجم:** `accounting_fiscal_dao.dart` = 30551 بايت (دون 30720)، `database_startup.dart` = 90119 (دون السقف 90430). لم أرفع سقفاً.
- الملفات المعدَّلة كانت CRLF في الشجرة وقاعدتها LF؛ حوَّلتُ الـ13 ملفاً التي عدّلتها إلى LF (ما كان `-Fix` سيفعله) ليمرّ التحقق.

**ما لم يتحقق / حدود:**
- لم أضع علامة/شارة في **الصفحة الرئيسية**: التنبيه يظهر في حوار البوابة عند الإقلاع فقط (مرة لكل تشغيل، يُغلق بـ«لاحقاً»). مكان دائم يحتاج ملفاً تحت `lib/presentation/screens/**` المجمَّد (مثل `fiscal_year_screen.dart` أو الشاشة الرئيسية) ولم أنفّذه؛ يلزم إذن مالكي لو أراد شارة دائمة.
- بيع/شراء/سند/مرتجع **حقيقية** لم أشغّلها عبر مساراتها الكاملة؛ اختبرتُ عدم تأثرها بإنشاء قيودها بأنواع المراجع نفسها عبر `createJournalEntry` (الحارس الوحيد الجديد فيه يقرأ `isAutoPosted` و`referenceType` فقط). الاختبارات القائمة للسنة المالية والمحاسبة والبنيوية كلها نجحت.
- تدفق الإقلاع الكامل (`DatabaseStartup`) لم أشغّله على قاعدة بسنة سابقة؛ اختبرتُ الغلاف `ensureAutoFiscalYear` الذي يستدعيه، وبنيوياً أن الإقلاع يستعمله.
- لم أشغّل تجربة يدوية للتطبيق ولا نشراً على بيئة حقيقية. لم أتحقق من عرض الحوار الجديد بصرياً (اختبارات widget فقط).
- لم أتحقق من أن عميلاً قديماً يدفع قيوداً يدوية من صف خارجي (outbox) يُرفض فعلاً على المضيف بنص الرسالة؛ المنطق في `createJournalEntry` الذي يمرّ به API، ومسار `journal_sync_strategy` (سحب من المضيف) لا يمرّ به ولم أمسّه.
- الملاحظة السابقة من FYA-C (اختبار بنيوي في بطاقة المساعد) لم تظهر الآن: `test/structural` كاملاً أخضر.
