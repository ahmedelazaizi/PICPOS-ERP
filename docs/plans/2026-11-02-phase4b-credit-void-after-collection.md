# تقرير Phase 4B — إلغاء الفاتورة الآجلة بعد التحصيل

## (أ) قائمة التحقق

- ✔ قراءة المسارات والقرار المحاسبي — AUD-SP-04، إلغاء الواجهة/المستودع والخادم، قيد البيع والتحصيل، رصيد الطرف/الأستاذ، والمصالحة. القرار خيار (ب): يظل التحصيل بعد البيع رصيداً دائناً للعميل، ولا تنشأ حركة خزنة جديدة. بيانات `parties.balance` تستخدم إشارة دفتر الأستاذ للعميل `debit − credit`، وإعادة الاحتساب `recalculatePartyBalancesFromLedger` تدعم الرصيد السالب؛ لم أجد قيداً يمنعه.
- ✔ TDD واختبارات التغطية — الاختبار الموجود VOID-02 فشل قبل الإصلاح: `Expected: a numeric value within <0.005> of <-50.0>` / `Actual: <0.0>`. أُضيفت اختبارات SQLite للمبلغ الكامل، والدفعتين الجزئيتين، وإعادة الإلغاء مع مقارنة الأرصدة والقيود والحركات، وعدم التحصيل، والحارس بعد المرتجع، وسلوك النقدي؛ نجحت جميع الاختبارات الستة. قبل تصحيح المصدر الجذري، كشفت اختبارات السيناريو فشلاً في حالة إلغاء مرتجع نقدي ملغى، وعولج السبب مع المحافظة على سلوك الرفض الحالي لإعادة الإلغاء.
- ✔ الإصلاح — صار عكس بطاقة الطرف مستنداً إلى رجل الطرف الفعلية في قيد البيع الأصلي، لا إلى `total - paid` المتغير بعد التحصيل؛ يحقق تطابق GL/party في الآجل، ويعكس صفراً لبيع نقدي لا يحمل ذمة.
- ✔ تكافؤ PG — سيناريو آجل 200 + قبض 50 + إلغاء نجح على PostgreSQL 18 داخل حاوية خاصة بمنفذ 57950، ثم أزيلت الحاوية.
- ✔ الحزم النهائية — اختبارات السيناريو، مصالحة الطرف، حزم `void`، ملف التدقيق بـ`-RunSkipped`، phase1، structural، و`flutter analyze` أُجريت. استثناء واحد: اختبار fleet التدقيقي الموقوف افتراضياً فشل عند تفعيله بسبب تجهيز اتصال الخادم/العميل، موثق أدناه؛ اختبارات void الأساسية نجحت. ملفات phase1 التي شُغلت كانت نسخ SQLite المطلوبة، ولم أشغّل نسخ PG المنفصلة لهذه الحزم.

## (ب) الأوامر وخرجها الحرفي

كل أمر PowerShell استعمل الأدوات بعد `. D:\qa\luna_tools.ps1`، واختبارات Flutter شُغلت عبر `Invoke-FlutterTest` ملفاً ملفاً.

- قبل الإصلاح: `. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/audit_repro/sales_purchases/c_returns_void_edit_audit_test.dart -RunSkipped` — فشل VOID-02 حرفياً: `Expected: a numeric value within <0.005> of <-50.0>`، `Actual: <0.0>`.
- بعد الإصلاح: `. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/audit_repro/sales_purchases/c_returns_void_edit_audit_test.dart -RunSkipped` — `00:58 +24: All tests passed!` (ومنها VOID-01/02/03، مع NOINV أيضاً في هذه الإعادة).
- `. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/phase4/credit_void/credit_void_after_receipt_test.dart` — `00:15 +6: All tests passed!`. السيناريوهات: قبض كامل 200، قبض 50+30، الإلغاء المتكرر يرفض كما كان دون أي تغير مرصود، عدم القبض، مرتجع يمنع الإلغاء، وفاتورة نقدية.
- `. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/scenarios/sc_c_sales_return_void_test.dart` — `00:37 +16: All tests passed!` (ثم إعادة بعد تثبيت المعالجة: `00:27 +16: All tests passed!`). غطى ذلك إلغاء مرتجع نقدي ملغى دون خلق رصيد عميل سالب.
- PG: `docker run -d --name phase4b-creditvoid-pg -e POSTGRES_PASSWORD=phase4btest -p 127.0.0.1:57950:5432 postgres:18-alpine` أعاد معرّف الحاوية `bcc0ea38f792e836769a9f3a5902aeb7258fe4acbdd6dc3a953431d6a62b1010`; ثم `. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/phase4/credit_void/credit_void_after_receipt_pg_test.dart -PgDsn postgres://postgres:phase4btest@127.0.0.1:57950/postgres` — `00:46 +1: All tests passed!`; أزيلت بـ`. D:\qa\luna_tools.ps1; docker rm -f phase4b-creditvoid-pg` — `phase4b-creditvoid-pg`.
- السيناريوهات، كل ملف منفرداً: `sc_a_cash_sale_cycle_test.dart` (`+3 All tests passed`)، `sc_b_credit_sale_receipts_test.dart` (`+2 All tests passed`)، `sc_c_sales_return_void_test.dart` (`+16 All tests passed`)، `sc_c2_cancel_sales_return_test.dart` (`+1 All tests passed`)، `sc_c3_return_link_by_gid_test.dart` (`+1 All tests passed`)، `sc_c4_voided_after_return_report_test.dart` (`+1 All tests passed`).
- `. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/integration/party_balance_reconciliation_test.dart` — `00:11 +6: All tests passed!`.
- اختبارات void/cancel ذات الصلة، ملفاً ملفاً: `spec_151_sales_void_gate_test.dart` (`+12 All tests passed`)، `pir_void_invoice_test.dart` (`+4 All tests passed` بعد إعادة التشغيل)، `sales_returns_void_predicate_parity_test.dart` (`+1`)، `sales_void_blocked_by_return_api_test.dart` (`+9`)، `sales_void_client_mode_guard_test.dart` (`+2`)، `void_deferred_sale_reversal_test.dart` (`+5`)، `go_blockers_void_bom_test.dart` (`+2` بعد إعادة التشغيل)، `void_sales_invoice_atomicity_test.dart` (`+2`)، و`purchase_void_reversal_gid_test.dart` (`+3`) — انتهت جميعها بـ`All tests passed!`.
- phase1، ملفاً ملفاً: `cumulative_returns_cap_test.dart` (`+10`)، `edit_guard_live_path_test.dart` (`+4`)، `quick_return_and_edit_reversal_test.dart` (`+6`)، `edit_reversal_live_path_test.dart` (`+6`)؛ جميعها `All tests passed!`.
- structural، ملفاً ملفاً: `file_size_ratchet_test.dart` (`+1`)، `dark_mode_guard_test.dart` (`+3`)، `i18n_coverage_test.dart` (`+1`)، `i18n_runtime_safety_test.dart` (`+1`)؛ جميعها `All tests passed!`.
- `. D:\qa\luna_tools.ps1; flutter analyze lib/data/database/daos/sales_actions_dao.dart test/phase4/credit_void/credit_void_after_receipt_test.dart test/phase4/credit_void/credit_void_after_receipt_pg_test.dart` — `No issues found! (ran in 61.8s)`.
- ملف fleet التدقيقي الموقوف: `. D:\qa\luna_tools.ps1; Invoke-FlutterTest test/audit_repro/server_client/fleet_sales_return_void_sync_test.dart -RunSkipped` — فشل عند السطر 97: `Expected: true Actual: <false>`؛ التشغيل الأول أظهر `Connection closed while receiving data` على المنفذ 59795 ثم أخطاء `Can't re-open a database after closing it`. بعد فحص المنفذ أُعيد الأمر؛ فشل كذلك عند السطر 97 بـ`Expected: true Actual: <false>` و`Connection closed while receiving data` من `http://127.0.0.1:58874/api/sync/pull?...` ثم أخطاء قاعدة مغلقة. لم أعدّل مساراً خارج نطاق العيب لإصلاح تجهيز الاختبار.
- ظهرت أثناء عدة تشغيلات أخطاء تحميل SQLite العارضة: `Couldn't resolve native function 'sqlite3_initialize' ... Failed to load dynamic library ... sqlite3.dll`؛ فُحص الملف والعمليات ثم أعيد التشغيل وفق helper؛ نجحت المحاولات التالية، ولم تُقتل أي عملية.

## (ج) الملفات المعدّلة وفروق أسطري

- `lib/data/database/daos/sales_actions_dao.dart`: قبل التعديل، كان `remaining = inv.total - inv.paid - inv.roundingAdjustment` يُعكس من بطاقة الطرف؛ مع تحديث `paid` عند القبض الجزئي لم يزل سوى المتبقي، بينما عكس قيد البيع الأصلي الذمم كاملة. بعده، يُقرأ صافي رجل الطرف من قيد الفاتورة الأصلي (`sale`/`sales_invoice`/`deferred_sale`) لحساب الطرف المرتبط، وتُعكس هذه الرجل فقط. السبب: مطابقة حركة الطرف مع القيد الأصلي، وتجنب خصم فاتورة نقدية لا تحمل رجل ذمم. إيصالات القبض لا تزال محفوظة. كذلك أبقيت حارس الإلغاء المكرر كما هو: يرمي `الفاتورة ملغية بالفعل` قبل أي كتابة؛ المقصود idempotency في الآثار، لا تغيير عقد الرفض القائم.
- `test/phase4/credit_void/credit_void_after_receipt_test.dart`: ستة اختبارات سلوكية حقيقية بـ`ScenarioWorld`/DAO. أخذ backup قبل الإنشاء؛ لم تُعدّل fixtures أخرى.
- `test/phase4/credit_void/credit_void_after_receipt_pg_test.dart`: سيناريو PG مبني على fixture الحقيقي ويثبت التحصيل والإلغاء والمصالحة والمخزون وتوازن القيد. أخذ backup قبل الإنشاء.
- `docs/plans/2026-11-02-phase4b-credit-void-after-collection.md`: هذا التقرير؛ أُخذ backup قبل الإنشاء الأول.

## (د) المسارات والحدود

- إلغاء الواجهة يمر عبر `SalesRepositoryImpl.cancelInvoice` → `voidInvoice` → `db.voidSalesInvoice`. في standalone/server تنفذ `voidSalesInvoice` عكس المخزون/الخزنة/القيد والطرف ضمن المعاملة. في client/mirror، `voidInvoice` يرسل `submitVoidSalesInvoice` للسيرفر ويكتب علامة محلية خفيفة فقط.
- DELETE API يستدعي `ApiSalesHandler.deleteSalesInvoice` → `db.deleteSalesInvoice` → `voidSalesInvoice`. مسار POST الخادمي `ApiSalesHandler.postVoidSale` يحل الفاتورة ثم يستدعي `db.voidSalesInvoice` أيضاً. لذلك كلا مساري الإلغاء الخادميين يستخدمان DAO نفسه؛ رفض الفاتورة ذات المرتجع ما زال `SalesVoidBlockedException`/409 في API.
- `addSalesPayment` يحدّث `sales_invoices.paid/status` ثم يستعمل `createReceiptVoucher`: حركة خزنة وقيد قبض يخصم ذمم الطرف، وتحديث بطاقة الطرف. التحصيلات اللاحقة محفوظة عند إلغاء الفاتورة؛ لا تُنشأ حركة خزنة أخرى.
- فشل fleet المذكور أعلاه فقط لم يُحسم، ونسخ PG لاختبارات phase1 لم تُشغّل. تحذيرات Binding/DiagnosticLogger ظهرت في stdout ولا منعت اختبارات النجاح.

## (هـ) المخاطر وكيفية التراجع

الأثر المقصود: بيع آجل 200 ثم قبض 50 ثم إلغاء ينتج `parties.balance = -50`، وحساب العميل في الأستاذ `-50`، والخزنة `+50`؛ كامل الإيراد/COGS المرتبطين بالبيع يُعكسان والمخزون يعود. قبض 200 ينتج رصيداً دائناً 200، و50+30 ينتج 80. التراجع — بموافقة المالك فقط — يكون بعكس استعلام رجل الطرف والتعديل الموضعي له، لا باستعادة الملف كاملاً. لا حذف لمنطق، لا ضغط لتعليقات أعمال، ولا رفع لسقف الحجم. لم أغيّر حارس المرتجع أو عقد رفض الإلغاء المتكرر.

- [2026-11-02] نقطة تفتيش: فشل VOID-02 سُجل قبل الإصلاح؛ اختبار السيناريو كشف أيضاً خطأ تغطية إلغاء النقدي بعد تراجع المرتجع فصار العكس من رجل القيد الأصلية؛ نجحت SQLite وPG والحزم المطلوبة؛ بقي إخفاق fleet التجريبي بسبب `Connection closed` و`Can't re-open a database after closing it`.

- [2026-11-02 02:26] اكتملت اختبارات الحالات الست، تكافؤ PG على 57950 وإزالة الحاوية، سيناريوهات sc_a..sc_c4، reconciliation، اختبارات void/cancel، phase1، structural وanalyze؛ fleet audit المفعّل أخفق بسبب Connection closed/DB closed موثق في التقرير.