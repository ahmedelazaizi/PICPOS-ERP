# تقرير ج2-ج (م-ح-54 / 58 / 56 ب / 59 أ / 60 و) — فرع `lane/j2c` (قاعدة `aa435dd0`)

الحالة: **مكتمل ومُتحقَّق منه بالتشغيل** عدا ما يُذكر في «ما لم يتحقق». لا commit ولا دمج.
راجعتُ كل تعديل السابق بقراءة `git diff` والملفات الجديدة، وشغّلتُ كل شيء بنفسي.

## ما وجدتُه مخالفاً لتقرير السابق / عيوب أصلحتُها
1. **كل الملفات الـ18 المعدَّلة قُلبت من LF إلى CRLF** (`verify_delivery.ps1` فشل 18 مرة). حوّلتُها يدوياً إلى LF (بلا `-Fix`)؛ الفرق الحقيقي الآن 230+/91-.
2. **كسر `assistant_kb_anchors_test`**: بطاقة `concept.return_approval` تُرسي القيمة `return_approval_threshold` داخل `sales_returns_picpos_logic.dart`، والسابق نقل الحرف إلى ثابت. أعدتُ الحرف في سطر القراءة في شاشتَي المبيعات والمشتريات (لا تعديل لأي بطاقة ولا `signoffs.json`).
3. **كسر `file_size_ratchet_test`**: `accounting_reports_dao.dart` تجاوز سقفه (+773 بايت). نقلتُ getters تسوية الضريبة إلى امتداد في ملف جديد `lib/data/database/vat_reconciliation_difference.dart`؛ صار الملف +127 بايت فقط (تحت السقف). لم يُرفع أي سقف.
4. اختبار السابق الوحيد «لم يُشغَّل»: ظهر فيه خطآن في الاختبار نفسه (توقّع `'0.14'` والمخزَّن `'0.140'`؛ وحارس نصّي يمنع الكلمة `0.01` حتى في التعليقات) فأصلحتُهما، ولم يكن في الكود الإنتاجي عيب فيهما.
5. ادّعى التقرير السابق اختباراً لإقفال الخزنة والوردية، وكان الاختبار صورياً (`isBalanced: true` مكتوباً يدوياً) ولا شيء للوردية؛ كتبتُ اختبارين حقيقيين (انظر 1).

## 1) ج2-10 / م-ح-54 — «متطابق» بالوحدات الصغرى
- السلوك: `FinancialUtils.hasMinorUnitDifference(diff)` = `writerMinorUnits(diff).abs() > 0` (الدينار 3 خانات، الجنيه 2). فرق 5 فلوس/5 قروش ⇒ «يوجد فرق»؛ صفر وغبار الفاصلة العائمة (<نصف وحدة) ⇒ متطابق. طُبّق في: `ArReconciliation.isBalanced` و`PartyBalanceMismatch.isBalanced` (DAO وdomain)، عتبة SQL في `getPartyBalanceMismatches` (نصف وحدة صغرى افتراضياً، والمعامل الصريح `tolerance` باقٍ)، شرط إصلاح `recalculatePartyBalancesFromLedger`، ترحيل فرق الوردية (`treasury_shift_dao`)، `SafeClosingResult.isBalanced`، `validateTrialBalance` و`isBalanced` للميزانية، وgetters تسوية الضريبة (امتداد جديد).
- الصلاحيات والقيود: لا صلاحية. المطابق تماماً يبقى «متطابق».
- الحالات: JOD وEGP؛ فرق 5 وحدات؛ صفر؛ غبار عائم.
- الأثر: عملاء كانوا يرون «مُتسوٍّ» بفرق <0.01 قد يرون «يوجد فرق»؛ وفرق وردية ≥ وحدة صغرى صار يُرحَّل قيداً وحركة صندوق (كان يُهمل ما دون 0.01 أي حتى 10 فلوس بالدينار).
- **تُرك عمداً**: `reconciliation_service.dart` وبنك/فواتير/أصول (`> 0.01` تسامح مشروع `kSettlementEpsilon` أو خارج النطاق)، ومرشِّحات «رصيد غير تافه» في تقادم الذمم (`party_reconciliation_dao` السطور ~86/184/203؛ ليست مطابقة). **شاشة `lib/presentation/screens/reports/vat_reconciliation_screen.dart` (169/183/196) ما زالت تقارن بـ0.01 لأنها تحت `screens/**` المجمَّدة**؛ الجاهز لاستعماله لاحقاً: `d.outputHasDifference` / `inputHasDifference` / `hasDifference` من `vat_reconciliation_difference.dart`.

## 2) ج2-11 / م-ح-58 — ربط الحسابات بـ`accounting_manage`
- السلوك: `setAccountMapping` و`resetToDefaultMappings` والدالتان الجديدتان `deleteAccountMappingFor` / `deleteAccountMappingRow` (طبقة DAO) تمرّ بـ`gateAccountMappingEdit`: الفاعل = `actorUserId` الصريح (API يمرّر هوية الجلسة) وإلا `SyncInterceptor.currentUserId`؛ لا يُكتب شيء قبل فحص الصلاحية، وبدون `allowApproval`. المستودع وAPI يحذفان عبر الـDAO. سطر `activity_logs` (`account_mapping_change` / `_delete` / `_reset`) بالحساب القديم والجديد داخل معاملة التغيير؛ فشل السجل يلغي التغيير.
- الاستثناء المقصود: **لا فاعل = سياق نظام** (بذر/تهيئة أولى/استيراد، يكتب أصلاً بإدراج مباشر) ⇒ يمرّ ولا يُدقَّق، فلا تُرفض التهيئة.
- الصلاحيات: `accounting_manage` الموجود أصلاً (تحرسه مسارات API)؛ لا رمز جديد. أثر `permission_audit_invariants`: الرمز مُنفَّذ أصلاً ولا يوجد في `_uiOnlyBaseline` فلم يلزم تعديل الخط الأساسي ولا حرف جديد لرمز.
- الأثر: مستخدم بلا الصلاحية يُرفض الآن في الحفظ/الحذف/الإعادة من الشاشة المحلية أيضاً (كان الحارس في API فقط).
- لم يُنفَّذ: فحص الجاهزية قبل التشغيل (خارج المهمة).

## 3) ج2-12 / م-ح-56 (ب) — النسبة الافتراضية للضريبة
`SettingsRepositoryImpl.saveSetting` ← `setSettingWithTaxRateAudit`: داخل معاملة، يسجّل `settings_change` بالقيمتين لـ`pos_default_tax_rate` عند تغيّر فعلي فقط؛ أول كتابة (لا قيمة سابقة) أو لا مستخدم مسجَّل أو مفتاح آخر ⇒ لا سجل ولا رفض؛ فشل السجل يلغي الحفظ. مسار `POST /api/settings` كان يدقّقه أصلاً. لا فرض صلاحية جديد (قاعدة جديدة).

## 4) ج2-13 / م-ح-59 (أ) — حد الائتمان
`updateParty` (طبقة البيانات) يكتب `credit_limit_change` بالحد القديم والجديد والمستخدم داخل معاملة الحفظ؛ فشل السجل يوقف الحفظ (لا يُبتلع)؛ لا تغيير للحد ⇒ لا سجل. API يمرّر هوية الجلسة. حوار `add_party_dialog_picpos.dart` لم يُلمس (سجله العام best-effort باقٍ ولا يخصّ الحد). لم يُنفَّذ: فرض حد المورد عند تعديل الفاتورة.

## 5) ج2-15 / م-ح-60 (و) — حد قيمة المرتجع
`loadReturnApprovalThreshold` (`domain/models/return_approval_threshold.dart`): غياب الإعداد/الفراغ/الصفر = لا حد (كما قبل)؛ **فشل القراءة أو قيمة غير مقروءة (نص/سالب/NaN/لانهاية) ⇒ `ReturnThresholdUnavailableException`** فتعرض شاشتا مرتجع المبيعات والمشتريات (`*_picpos_logic.dart`) رسالة خطأ وتُرجعان `false` (لا ترحيل). النسخة المجمَّدة `screens/purchase_returns/return_logic.dart` لم تُلمس وفيها العيب نفسه.

## نتائج الاختبار الفعلية (كلها على SQLite في الذاكرة)
- `dart analyze lib`: 4 تنبيهات `info` قديمة (ليست من تعديلي: `assistant_shell_host`, `cwi_sync_orders`، وتنبيها `use_build_context_synchronously` عند سطر 48 / 84 غير المعدَّل)، لا أخطاء. `dart analyze test`: 0 أخطاء، ولا شيء في ملفاتي (الاختبار الجديد `No issues found`).
- `flutter test test/integration/j2c_precision_audit_test.dart`: **22 ناجحاً / 0 فاشل** (بدء: 16 ناجح/2 فاشل بسبب خطأي الاختبار نفسه).
- **طفرات (12 + إعادة 2، كلها قُتلت وتطابق SHA-256 بعد الاستعادة لكل ملف)**: إعادة 0.01 في `financial_utils` / `party_models` / `treasury_shift_dao` / `party_reconciliation_dao` / `close_safe_usecase`؛ حذف فحص الصلاحية (`account_mapping_change_guard`)؛ حذف سطر التدقيق في الحفظ وفي الحذف (طفرتان أُعيدتا بصيغة تُترجَم لأن `if (false)` لم يُترجم فلم تكن قتلاً حقيقياً)؛ حذف تدقيق النسبة؛ حذف تدقيق الحد؛ إعادة `catch (_) {}` الصامت حول سجل الحد؛ إعادة الابتلاع الصامت في محمِّل حد المرتجع.
- ذات الصلة (22 ملفاً: account_purpose / mismatch / reconciliation / shift variance / credit_limit / default_tax_rate / VAT recon / `test/security` / `permission_audit_invariants`…): 429 ناجحاً، فاشلان: (أ) `permission_audit_invariants`: سأفصّلها أدناه؛ (ب) `pos_device_pairing_test` فشل ضمن الدفعة (500 «Can't re-open a database after closing») **وينجح منفرداً 7/7** (تداخل تشغيل، ليس من تعديلي).
- `test/structural` + `test/accounting` كاملاً (مرة): فشلان من تعديل السابق (anchors وratchet) أصلحتُهما؛ بعد الإصلاح أعدتُ `test/structural` كاملاً: **1243 ناجحاً، 7 متخطّاة، 1 فاشل** = `permission_audit_invariants` (أدناه). `gen_assistant_kb.dart --check`: خروج 0 (لا تغيير، لم أُعِد التوليد لأن لا بطاقة ولا مدخل تغيّر).
- **الفشل المتبقي (سابق لعملي، لا من تعديلي)**: `permission_audit_invariants` — `_uiOnlyBaseline` فيه `tables_add_items` لكنه صار «مُنفَّذاً» لأن `lib/data/repositories/lite_waiter_hr_repository.dart` (غير معدَّل عندي، من القاعدة) يشير إلى الرمز داخل `lib/data/**`؛ والرئيس نقل الثابت إلى `lib/core/permissions/lite_waiter_permission.dart` فتختفي المشكلة بالدمج. لم أحذف الإدخال من الخط الأساسي لأنه تعارض مع نسخة الرئيس. لا علاقة لـ`accounting_manage` به.
- `verify_delivery.ps1` (بلا `-Fix`): `FAIL=0 WARN=1` (التحذير: عملية dart قيد التشغيل لغيري)؛ لا ملف مجمَّد مُسّ؛ لا رمز صلاحية جديد؛ لا Drift/مخطط/`database.dart`/`*.g.dart`/pubspec/`packages`/`server`/`mobile`.

## ما لم يتحقق
- شاشتا المرتجع مُغطّاتان باختبار منطق المحمِّل + حارس نصّي على الشاشتين فقط؛ لا اختبار ويدجت يُمرِّر ترحيلاً كاملاً بقراءة فاشلة.
- مسار API للحفظ/الحذف بهوية جلسة حقيقية لم يُختبر عبر HTTP (اختُبر `actorUserId` مباشرة على الـDAO).
- لم أشغّل `test/` كله (دفعة موجَّهة + structural + accounting فقط)؛ لم أتحقق من تغيّر ما في `assets/assistant/kb.json` لأن `--check` نظيف.
