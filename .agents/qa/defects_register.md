# سجل العيوب — PicPos ERP

> المرجع: `qa_master_plan.md` §6. يُقرأ آلياً بواسطة `tool/qa_report.dart` (صفوف الجدول الأول `| DEFECT-NNN | … |`).
> الترقيم هنا `DEFECT-NNN` (يقابل `DEF-XXXX` في الخطة)؛ كل عيب مفتوح له اختبار `skip: 'DEFECT-NNN: …'` في `test/qa_e2e/` يحمل **التأكيد الصحيح غير المخفَّف** — يُفعَّل (يُزال `skip`) عند الإصلاح ويصبح اختبار الانحدار.
> **التحقق من الفشل:** كل حالة skip شُغّلت بـlutter test test/qa_e2e/mst_retail_chain_test.dart --run-skipped وفشلت بالرسالة المذكورة (001 · 002 · 003 · 004 · 005 · 006 · 007). لا تستعمل --plain-name مع حالات السلسلة (تعتمد على خطواتها السابقة)؛ 001/002/006/007 مستقلة (عالم جديد لكل حالة) فيصح تشغيلها منفردة.
> وجده: «آلي — QA harness» عند `HEAD 1178a476` (فرع `feat/invoice-designer-phase1-20261108`)، وضع S (standalone)، قاعدة في الذاكرة بالخدمات الحقيقية.

## الملخص (يقرؤه السكربت)

| ID | القسم | الخطورة | الحالة | العنوان | الاختبار |
|---|---|---|---|---|---|
| DEFECT-001 | SAL-014 | S2 | مُصلَح — بانتظار إعادة اختبار | خصم كاشير بلا `pos_discount` لا يُرفض في طبقة البيع | test/qa_e2e/mst_retail_chain_test.dart — `[DEFECT-001]` |
| DEFECT-002 | SAL-014 | S2 | مُصلَح — بانتظار إعادة اختبار | تعديل سعر بلا `pos_price_edit` لا يُرفض في طبقة البيع | test/qa_e2e/mst_retail_chain_test.dart — `[DEFECT-002]` |
| DEFECT-003 | RPT-001 | S2 | مُصلَح — بانتظار إعادة اختبار | تقرير المبيعات يستبعد الفاتورة المرتجعة كلياً بينما تقرير المرتجعات يحتسب مرتجعها ⇒ طرحٌ مزدوج | test/qa_e2e/mst_retail_chain_test.dart — `[DEFECT-003]` |
| DEFECT-004 | RPT-001 | S3 | مُصلَح — بانتظار إعادة اختبار | ربح/تكلفة تقرير المبيعات لا يطرحان المرتجعات (الجزئية والمعيبة) فيخالفان ربح الأستاذ | test/qa_e2e/mst_retail_chain_test.dart — `[DEFECT-004]` |
| DEFECT-005 | SHF-001 | S3 | مُصلَح — بانتظار إعادة اختبار | فتح الوردية لا يُسجَّل في سجل النشاط إطلاقاً، وإغلاقها يُسجَّل من الواجهة فقط | test/qa_e2e/mst_retail_chain_test.dart — `[DEFECT-005]` |
| DEFECT-006 | SAL-014 / RET | S2 | مُصلَح — بانتظار إعادة اختبار | مرتجع بعد سحب `pos_return` ينفَّذ في طبقة الخدمة | test/qa_e2e/mst_retail_chain_test.dart — `[DEFECT-006]` |
| DEFECT-007 | SAL-014 / RET | S2 | مُصلَح — بانتظار إعادة اختبار | استبدال بعد سحب `pos_exchange` ينفَّذ في طبقة الخدمة | test/qa_e2e/mst_retail_chain_test.dart — `[DEFECT-007]` |
| DEFECT-008 | PRN-LBL | S3 | مُصلَح — بانتظار إعادة اختبار | معاينة ملصق الباركود تعرض السعر/الإجمالي بخانتين (12.50) بينما الورقة المطبوعة بدقّة العملة (JOD: 12.500) — `label_item_sample.dart` كان يترك `decimals=2` | test/unit/label_template_page_and_preview_test.dart |
| DEFECT-009 | UX-A11Y | S4 | مُصلَح — بانتظار إعادة اختبار | زر «العرض» في شاشة POS بتباين 4.49:1 (< AA 4.5) في الوضع الفاتح — `picpos_display_settings.dart:53` | test/widget/screens_contrast_audit_test.dart — إعدادات العرض (حوار) |
| DEFECT-010 | SAL-004 | S2 | مُصلَح — بانتظار إعادة اختبار | فاتورة بيع بلا عميل بدفع ناقص (مختلط) أو آجلة تُحفظ وتُنشئ مديونية `1121` بلا طرف (لا ذمة في كشف أي عميل) | test/qa_e2e/p0b_money_stock_test.dart:76,87 — `[DEFECT-010]` |
| DEFECT-011 | QUO-001 | S3 | مُصلَح — بانتظار إعادة اختبار | ترقيم عرض السعر `count+1` يكرّر رقماً قائماً بعد حذف عرض قديم (لا فهرس فريد) | test/qa_e2e/p0b_flows_test.dart:76 — `[DEFECT-011]` |
| DEFECT-012 | TRS-008 / RET-011 | S2 | مُصلَح — بانتظار إعادة اختبار | مرتجع فاتورة بطاقة/مختلطة يُقيَّد الجزء البنكي على الحساب المعيَّن `1113` لا على حساب خزنة البنك المرتبطة ⇒ رصيد خزنة البنك ≠ حسابها في الأستاذ | test/qa_e2e/p0b_flows_test.dart:220 · test/qa_e2e/p0b_hunt_test.dart:104 — `[DEFECT-012]` |
| DEFECT-013 | PUR-005 | S3 | 013a مُصلَح — بانتظار إعادة اختبار؛ 013b (تكلفة صفر) مغلق بقرار المحاسب: مسموح، يخفض المتوسط المرجح | شراء بكمية صفر (فاتورة فارغة) أو بتكلفة وحدة صفر (يخفض WAC 60→49.83) يُقبل في طبقة المستودع؛ الرفض 422 على API فقط | test/qa_e2e/p0b_flows_test.dart:278,291 — `[DEFECT-013]` |
| DEFECT-014 | POST-R1 | S1 | مُصلَح — بانتظار إعادة اختبار | بيع وجبة بمعادلة (نقدي/آجل/استبدال) على مسار الخادم يُقيَّد بلا تكلفة خاماتها (COGS ناقص، مخزون الأستاذ أعلى من الفعلي)؛ والآجل لا يقرأ `sale_bom_consumptions` أصلاً | test/qa_e2e/posting_patch_regression_test.dart — `R1: server path books recipe materials COGS once` |
| DEFECT-015 | POST-R2 | S1 | مُصلَح — بانتظار إعادة اختبار | صنف معادلة بتعقّب مخزون يُخصم هو **ومكوّناته** معاً (خصم مزدوج)، والمرتجع يعيد الاثنين | test/qa_e2e/posting_patch_regression_test.dart — `R2: a recipe item deducts only its components` |
| DEFECT-016 | POST-N1 | S1 | مُصلَح — بانتظار إعادة اختبار | مرتجع مختلط (صنف عادي + وجبة) يستبدل عكس تكلفة السطور العادية بتكلفة الخامات بدلاً من جمعهما | test/qa_e2e/posting_patch_regression_test.dart — `N1: mixed return = ordinary lines + materials` |
| DEFECT-017 | POST-N3 | S2 | مُصلَح — بانتظار إعادة اختبار | `deferAutoPost: true` يتخطى طلب الاعتماد (Phase 8.5) فتضيع موافقة فواتير البيع | test/qa_e2e/posting_patch_regression_test.dart — `N3: deferred posting still requests approval` |
| DEFECT-019 | POST-R5 | S1 | مُصلَح — بانتظار إعادة اختبار | فشل قيد البيع/المرتجع/إقفال الوردية يُبتلع ⇒ مستند بلا قيد | test/qa_e2e/accounting_atomicity_test.dart |
| DEFECT-020 | POST-WP8 | S2 | مُصلَح — بانتظار إعادة اختبار | معرّفات قيود المرتجعات من `String.hashCode` | test/unit/journal_entry_gid_stable_test.dart |
| DEFECT-021 | POST-N2 | S3 | مُصلَح — بانتظار إعادة اختبار | ثلاث قواعد لاختيار نقدي/آجل للفاتورة نفسها | test/unit/sale_settlement_kind_test.dart |
| DEFECT-018 | POST-R4 | S2 | مُصلَح — بانتظار إعادة اختبار (WP3b؛ المتبقي جانب المبيعات WP4/5) | نموذج أغراض الحسابات غير متّسق: أغراض مكرّرة على حساب واحد (4 أزواج)، سقوط صامت للرمز الافتراضي، إعادة توجيه صامتة من حساب تجميعي، تناقض نوع 4211/4212 | test/unit/account_purpose_audit_test.dart |
| DEFECT-026 | SEC-004 | S2 | مُصلَح — بانتظار إعادة اختبار | الأكواد المالية «واجهة فقط» (pos_payment_credit/card/multiple، modify_closed_period…) لا تُفرض على الخادم/الخدمة: POST /api/sales يقبل آجل/بطاقة/مختلط من مستخدم بلا الكود (200)، وeopenAccountingPeriodWithAudit تعيد فتح فترة مقفلة بلا فحص | test/qa_e2e/p0c_p0_gaps_test.dart:326-360 — [DEFECT-026] (4 حالات) |
| DEFECT-027 | SHF-002 | S3 | مُصلَح — بانتظار إعادة اختبار | حوار إغلاق الوردية يعرض «المتوقع» بنطاق المستخدم (includeAllUsers=false) بينما التسوية تخزّنه بنطاق الدرج كله: إن صرف/قبض مستخدم آخر من الدرج نفسه ظهر للكاشير فرق وهمي (المعروض 200 مقابل المخزَّن 100) | test/qa_e2e/consistency_invariants_test.dart:739 — [DEFECT-027] |
| DEFECT-028 | INV-009 | S3 | مفتوح | سند الإخراج يقيّم الوحدة بـinventory_balances.average_cost للمستودع بينما البيع/المتوسط العام بـproducts.cost_price؛ بعد تحويل بين مستودعات ثم شراء يتباعد الاثنان (61.2069 مقابل 61.2434) فتُقيَّد الوحدة نفسها بتكلفتين مختلفتين | test/qa_e2e/consistency_invariants_test.dart:762 — [DEFECT-028] |
| DEFECT-029 | PUR-006 | S3 | مُصلَح — بانتظار إعادة اختبار | تجاوز حد ائتمان المورد بـoverride_credit_limit لا يعمل في فاتورة الشراء (المسار المحلي): PurchasesRepositoryImpl.createInvoice لا يمرّر userId إلى createPurchaseInvoice فيرى الحارس `null` ويرفض حامل الصلاحية ولا يُسجَّل التجاوز | test/qa_e2e/p0c_p1_test.dart — [DEFECT-029] |
| DEFECT-030 | SYNC-REJ | S2 | مُصلَح — بانتظار إعادة اختبار | وضع العميل: `tryOrQueue` يعامل أي استثناء من الخادم «خادم غير متاح» ويصفّ الكتابة في صندوق الصادر حتى لو كان **رفضاً نهائياً** (403 permission_denied، 422 محاسبي/تحقق، 409، 400) ⇒ لا يُخبَر الكاشير، والبيع/السند يبقى محلياً كأنه مقبول، والصندوق يعيد المحاولة 10 مرات ثم dead-letter | test/unit/server_rejection_queue_test.dart · test/e2e_fleet/f12_server_rejection_test.dart — `[DEFECT-030]` |
| DEFECT-031 | SYNC-PAY | S2 | مُصلَح — بانتظار إعادة اختبار | `POST /api/sales/payment`: إعادة إرسال تحصيل **طُبِّق فعلاً** (ضاع الجواب أو أعاده الصندوق) تُرفض 422 `PAYMENT_EXCEEDS_REMAINING` لأن فحص المتبقي يسبق فحص التكرار بـ`globalId` (الفاتورة صارت مسدَّدة) — كان الخطأ مخفياً لأن `tryOrQueue` يصفّ الرفض؛ وبعد إصلاح DEFECT-030 ظهر في F2.1 | test/e2e_fleet/f02_data_flow_test.dart — F2.1 (التحصيل المكرر) |
| DEFECT-022 | POST-L1 | S1 | مُصلَح — بانتظار إعادة اختبار | قيد مرتجع الوجبة على مسار الخادم (`POST /api/sales/return` وشق المردود في الاستبدال) يُبنى بتكلفة السطر لا بصفوف الاستهلاك، ويُعيد وحدة الوجبة الجاهزة للرف | test/qa_e2e/recipe_return_leftovers_test.dart |
| DEFECT-023 | POST-L2 | S2 | مُصلَح — بانتظار إعادة اختبار | مرتجع تالف لوجبة يُعيد الخامات ولا يسجّل خسارة | test/qa_e2e/recipe_return_leftovers_test.dart |
| DEFECT-024 | POST-L3 | S1 | مُصلَح — بانتظار إعادة اختبار | تحويل أمر البيع إلى فاتورة لا يستهلك مكوّنات الوصفة (يخصم الوجبة الجاهزة بدلها) | test/qa_e2e/recipe_return_leftovers_test.dart |
| DEFECT-025 | POST-L4 | S2 | مُصلَح — بانتظار إعادة اختبار (جزئي — انظر المتبقي) | وضع العميل: فاتورة غير-POS تخصم الوجبة الجاهزة محلياً بينما الخادم يستهلك مكوّناتها | test/qa_e2e/recipe_return_leftovers_test.dart |
| DEFECT-068 | SERVER-TRUST-PURCHASE-RETURN | S1 | مُصلَح — بانتظار إعادة اختبار | مرتجع المشتريات يثق بتكلفة الوحدة وإجمالي الرد المالي من العميل | test/qa_e2e/server_trust_test.dart |
| DEFECT-069 | SERVER-TRUST-PARTY-BALANCE | S1 | مُصلَح — بانتظار إعادة اختبار | إنشاء/تعديل الطرف يكتب `parties.balance` من الطلب بلا قيد محاسبي | test/qa_e2e/server_trust_test.dart |
| DEFECT-070 | SERVER-TRUST-WH-TAX | S2 | مُصلَح — بانتظار إعادة اختبار | ضريبة فاتورة شراء هاتف المستودع تتجاهل إعفاء الصنف وتُحسب قبل الخصم | test/qa_e2e/server_trust_test.dart |
| DEFECT-072 | TRIAL-NOT-ENFORCED | S1 | مُصلَح — بانتظار إعادة اختبار | نسخ التسليم لم تكن «تجريبية» فعلاً: الحدود خلف `AppConfig.isDemo` (IS_DEMO لا يمرّره أي سكربت)، وحدّ الفواتير 200 ولا حدّ للقيود ولا فرض في البيع/الشراء/القيد/API | test/unit/trial_limits_test.dart |
| DEFECT-073 | RETURN-GRANT-BASIC-CASHIER | S3 | مُصلَح — بانتظار إعادة اختبار | `sales_return_create` كان منحة افتراضية للكاشير الأساسي (قرار المالك: يطلب موافقة مدير) | test/unit/role_grant_matrix_test.dart, test/unit/api_sales_handler_perm_gates_test.dart |
| DEFECT-061 | PHONE-PAYMENT-CAPABILITY | S2 | مُصلَح — تأكّد على الهاتف | وسائل الدفع الست وموافقة المدير في هاتف الكاشير | test/http_e2e/j13_phone_payments_http_test.dart |
| DEFECT-062 | PHONE-RETURN-CAPABILITY | S2 | مُصلَح — تأكّد على الهاتف | البحث عن فاتورة واختيار كميات وسبب ورد نقدي/ذمة وموافقة المدير | mobile_pos/test/returns_page_test.dart |
| DEFECT-064 | PHONE-NUM-FORMAT | S3 | مُصلَح — تأكّد على الهاتف | رقم الفرع والطرفية والعداد الدائم بدلاً من LOCAL | mobile_pos/test/device_invoice_number_test.dart |
| DEFECT-074 | SALE-RECEIVING-SAFE-ACCOUNT | S1 | مُصلَح — بانتظار إعادة اختبار | قيد Click في خزنة بنك كان يُدين حساب Click الافتراضي لا حساب الخزنة | test/qa_e2e/sale_receiving_safe_account_test.dart |
| DEFECT-075 | PHONE-WH-ARABIC-CATALOG | S2 | مُصلَح — بانتظار إعادة اختبار | بحث المستودع العربي عن أصناف غير محملة لا يطبّع النص ولا يحمل كتالوجاً كاملاً | test/qa_e2e/warehouse_item_catalog_test.dart, mobile_warehouse/test/wh_item_catalog_test.dart |
| DEFECT-076 | PHONE-QTY-PRICE-GUARD | S2 | مُصلَح — تأكّد على الهاتف | الهاتف يرسل كمية السطر مكان معامل الوحدة فيرفض سعر الكتالوج ويضاعف خصم المخزون | test/qa_e2e/phone_sale_quantity_test.dart, test/http_e2e/j15_phone_quantity_http_test.dart, mobile_pos/test/phone_round3_regression_test.dart |
| DEFECT-077 | PHONE-SALE-FONT-OVERFLOW | S3 | مُصلَح — بانتظار إعادة اختبار | رسالة رفض طويلة ولوحة المفاتيح تتجاوزان تخطيط بيع الهاتف | mobile_pos/test/phone_round3_regression_test.dart, mobile_pos/test/phone_payment_return_keyboard_test.dart, mobile/test/phone_keyboard_layout_test.dart, mobile_warehouse/test/phone_keyboard_forms_test.dart |
| DEFECT-078 | PHONE-SALE-SEARCH-IME | S2 | قيد التحقق — الكاشير والماسح متحققان؛ المندوب على الهاتف معلّق | حقل بحث شاشة البيع (كاشير والمندوب) وحقل الباركود اليدوي لا يقبلان الإدخال بلوحة المفاتيح الفعلية؛ التطبيق يخفي IME بعد ~320ms | mobile_pos/lib/screens/sale_phone_layout.dart:19, mobile/lib/screens/phone_sale_workspace.dart:11 |
| DEFECT-080 | TRIAL-PLACEHOLDER-PRODUCT | S1 | مُصلَح — بانتظار إعادة اختبار | الصنف البديل التلقائي في API يتجاوز حصة 50 صنفاً بإدراج خام | [trial_gaps_test.dart](<test/qa_e2e/trial_gaps_test.dart>) |
| DEFECT-081 | TRIAL-JOURNAL-SOURCE-TRUST | S1 | تصحيح بعد رفض المراجعة — بانتظار القائد | تزوير علم القيد الآلي أو مصدره يتجاوز حصة القيود عبر API وإعادة طابور الأوفلاين | [trial_gaps_test.dart](<test/qa_e2e/trial_gaps_test.dart>) |
| DEFECT-082 | TRIAL-WAREHOUSE-REJECTION | S2 | تصحيح بعد رفض المراجعة — بانتظار القائد | رفض حصة الفواتير في مسارات المستودع يتحول من 402 نهائي إلى 500 قابل لإعادة المحاولة | [trial_gaps_test.dart](<test/qa_e2e/trial_gaps_test.dart>) |
| DEFECT-083 | TRIAL-DESKTOP-MANUAL-SOURCES | S1 | تصحيح بعد رفض المراجعة — بانتظار القائد | أنواع سند القيد اليدوي في المكتب daily/adjustment/salary لا تُعدّ ولا يحرسها حد 50 | [trial_gaps_test.dart](<test/qa_e2e/trial_gaps_test.dart>) |
| DEFECT-084 | TRIAL-TRANSFER-VOUCHERS | S2 | مُصلَح — بانتظار إعادة اختبار | سند التحويل المحاسبي يتجاوز حصة 50 قيداً يدوياً عبر DAO وAPI وإعادة صندوق الصادر | [trial_transfer_vouchers_test.dart](<test/qa_e2e/trial_transfer_vouchers_test.dart>) |
| DEFECT-085 | PHONE-SALE-STALE-SHIFT | S3 | مُصلَح — تأكّد على الهاتف | العودة من تبويب الوردية إلى البيع لا تحدث حالة الوردية فيبقى تنبيه checkout قديماً | [sale_shift_visibility_test.dart](<mobile_pos/test/sale_shift_visibility_test.dart>) |
| DEFECT-086 | PHONE-REPAIR-SHIFT-RECOVERY | S2 | مُصلَح آلياً — بانتظار إعادة اختبار الهاتف | تعافٍ بإغلاق مدير الفرع من سطح المكتب بصلاحية وعدّ نقدي وسبب؛ لا استعادة أو تبنٍّ ذاتي | [PG: إقران/عجز/زيادة/صلاحية/تنظيف وفتح لاحق](<test/http_e2e/j22_repaired_shift_recovery_http_test.dart>)؛ [الهاتف البرمجي](<mobile_pos/test/shift_flow_test.dart>)؛ لا هاتف فعلي. مراجعة/تحقق (D:\qa\logs\086_*): الاختبارات المتأثرة ملفاً ملفاً 17/17 خضراء، structural 927، analyze lib ملاحظتان معروفتان فقط، mobile_pos 409 + analyze نظيف، HTTP/PG 61 ناجحاً وفشل واحد غير مرتبط (J11.2 «صنف أ غير متوفر في أي مستودع»؛ نجح 5/5 عند إعادته منفرداً — تذبذب) ؛ اختبار j22 بما فيه إعادة /api/shifts/close المكرر أخضر. انحدار أُصلح لاحقاً (المجموعة الكاملة 20261119a): إغلاق المدير العام (hasSystemAdminBypass) وردية كاشير من سطح المكتب عبر posClosingControllerProvider توقف (resolvedShiftId=null → test/integration/shift_close_variance_never_blocked_test.dart 4 حالات) لأن استبدال شرط isOriginallyAdmin بفحص pos_shift_force_close وحده أسقط bypass المدير العام، ولأن recoverableShiftsProvider (autoDispose) كان يُتلَف أثناء الانتظار حين يُقرأ بلا مستمع؛ أُصلح بـcanSelectOthersShiftProvider (bypass أو الصلاحية) وkeepAlive أثناء الحساب، وبقي الإغلاق الاعتيادي ممنوعاً للوردية المقترنة بـM1 ولوردية غير مملوكة لمن لا يملك الصلاحية؛ اختبار جديد test/integration/shift_close_ownership_test.dart |
| DEFECT-087 | PHONE-QUICK-SALE-CHECKOUT-LABEL | S3 | مفتوح — مثبت على vivo | عند خط1.3 يُقص السطر الثاني من زر «معاينة السعر» مع اللوحة وبدونها | [دليل الجولة11](<D:/qa/phone_round11/manual/001_pos_gboard_settled.png>)؛ لا إصلاح |
| DEFECT-093 | PHONE-LINE-DISCOUNT | S3 | مُصلَح آلياً — لا اختبار هاتف؛ قيود البوابة أدناه | خصم السطر يُحتسب مرتين في _m1PosSale ← 422 totals_mismatch | [عقد M1](<test/integration_devices/m1_pos_line_discount_contract_test.dart>)؛ [HTTP/PG j16](<test/http_e2e/j16_phone_line_price_discount_http_test.dart>) |

## ملاحظات ليست عيوباً (انحراف كتالوج / قرار مالك)

| المرجع | ما وُجد | الحكم |
|---|---|---|
| MST-010 | الكتالوج: «`pos_exchange` غير ممنوحة للكاشير فيُطلب اعتماد مدير». الفعلي: البذر يمنحها للكاشير الأساسي (`database_seeder_permissions.dart:801`، قرار 2026-08-19، رغم غيابها من `RoleGrantMatrix['كاشير']`) | الكتالوج متقادم — حدِّث الكتالوج؛ الاختبار يثبّت السلوك الفعلي. (تباين بين البذر والمصفوفة: يُنصح بتوحيدهما) |
| MST-003 | الكتالوج: «مقابل 4,500 دائن `313`». الفعلي: سند الافتتاحي يُدائن حساب `capital` (`inventory_service.dart:32`) | مقصود (كُتب بقرار حقوق ملكية) — حدِّث الكتالوج |
| MST-014 | الكتالوج: «إجمالي مبيعات 760». كان الفعلي 560 (الفاتورة المرتجعة كلياً مستبعدة) | أُصلح (DEFECT-003): تقرير المبيعات الآن 760/3 فواتير، مرتجعات 380، صافٍ 380 = الأستاذ؛ ربح التقرير 100 = ربح الأستاذ (DEFECT-004) |
| MST-012 | الملخص مطابق للكتالوج (مبيعات نقدية 560، مرتجعات نقدية 180، آجل 200، مرتجع آجل 200، متوقع 880) | مطابق ✔ |

---

## تفاصيل العيوب

### DEFECT-001 — خصم بلا `pos_discount` (S2 · SAL-014 · P0)
- **الوضع/البيئة:** S · `QaWorld` على `AppDatabase.forTesting` · HEAD `1178a476`. أثرُه على H+C: `api_sales_handler.dart:53` يفحص `sales_create` فقط (لا `pos_discount`) — **لم يُختبر عبر HTTP هنا**.
- **الخطوات:** 1) مستخدم بدور «كاشير» (لا يملك `pos_discount` — مؤكَّد في `[MST-004]`). 2) فتح وردية. 3) `SalesTransactionOrchestrator.completeSalesTransaction(SaleRequest(items:[A×1 @100, discountPercent: 50], userId: cashier))`.
- **المتوقع:** رفض (`SaleResult.failure` أو استثناء صلاحية) بلا أي أثر على المخزون/القيود/الخزنة.
- **الفعلي:** تُقبل الفاتورة بخصم 50% (لا فحص). الحارس موجود في الواجهة فقط (`lib/presentation/pos/widgets/cart_view.dart:449`، `picpos_cart_permissions.dart`).
- **الدليل:** `test/qa_e2e/mst_retail_chain_test.dart` — الحالة `[DEFECT-001]` داخل المجموعة `[MST-011]` (skip).
- **السبب الجذري (فرضية):** `lib/data/repositories/sales_transaction_orchestrator.dart:627` (`completeSalesTransaction`) لا تستعمل `permissionEnforcer`/`userHasPermission` أبداً؛ المسار نفسه تستدعيه الواجهة والـAPI والهاتف، فأي عميل بلا الواجهة يتجاوز الحارس.
- **مسارات مرتبطة للتدقيق (S2):** POS سطح المكتب، فاتورة A4، `api_sales_handler.dart` (H+C/الهاتف)، كاشير الهاتف، طلب البيع، الطاولات.

### DEFECT-002 — تعديل السعر بلا `pos_price_edit` (S2 · SAL-014 · P0)
- نفس المسار والسبب الجذري. الخطوات: سطر بـ`customPrice: 10` لصنف سعره 100 من كاشير بلا `pos_price_edit`. المتوقع رفض؛ الفعلي مقبول (فُحصت الواجهة فقط: `cart_item_tile.dart:453`، `picpos_cart_permissions.dart:46`).
- **الدليل:** الحالة `[DEFECT-002]` في `[MST-011]` (skip). **سبب جذري (فرضية):** `sales_transaction_orchestrator.dart:669-677` تقرأ `customPrice` دون فحص صلاحية.

### DEFECT-003 — تقرير المبيعات يطرح الفاتورة المرتجعة كلياً مرتين (S2 · RPT-001 · P0)
- **الخطوات (سلسلة MST):** بيع نقدي 460 (جزئي الإرجاع 100)، بيع آجل 200 ثم مرتجع كامل له، استبدال (بيع 100 + مرتجع 80).
- **المتوقع:** مبيعات − مرتجعات = صافي الإيراد في الأستاذ (380): إمّا (760 − 380) أو صافٍ متسق.
- **الفعلي:** `getSalesAnalytics.totalSales = 560` (الفاتورة 200 المرتجعة كلياً مستبعدة) و`getSalesReturnsAnalytics.total = 380` (تشمل مرتجعها 200) ⇒ 560 − 380 = 180 ≠ 380 في الأستاذ. الفاتورة الجزئية 460 تُحتسب كاملة ثم يُطرح المرتجع (سليم)، أما الكلية فمستبعدة ثم تُطرح مرة ثانية.
- **الدليل:** `[DEFECT-003]` في `mst_retail_chain_test.dart` (skip) + سطر الطباعة `[MST-014] sales=560.0/2 … returns=380.0/2 … netRev=380.0` في `[MST-014]` (يُظهر الأرقام الفعلية).
- **السبب الجذري (فرضية):** `lib/data/database/daos/sales_analytics_dao.dart:119-122` (`_voidedOrFullyReturnedExclusion` تستبعد `status='returned'`) مع `:1039-1105` (`getSalesReturnsAnalytics` من `safe_transactions` تعدّ مرتجع تلك الفاتورة). التعليق في `:114-115` يبرّر عدم استبعاد `partial_return` لكنه لا يعالج أن المرتجع الكلي يبقى في تقرير المرتجعات.
- **مسارات مرتبطة:** لوحة المبيعات/KPI، تقرير المبيعات اليومي (`getDailySalesForRange`)، تقرير المبيعات بالتصنيف (`getSalesBySaleType`).

### DEFECT-004 — ربح تقرير المبيعات لا يطرح المرتجعات (S3 · RPT-001 · P0)
- **الفعلي (السلسلة):** `totalCOGS = 340`، `totalGrossProfit = 220` بينما ربح الأستاذ (قائمة الدخل) = 100 (إيراد صافٍ 380 − تكلفة صافية 230 − تالف 50). المرتجعات الجزئية ومرتجع الاستبدال المعيب لا تدخل تكلفة/ربح تقرير المبيعات.
- **الدليل:** `[DEFECT-004]` (skip) + سطر `[MST-014] … cogs=340.0 gp=220.0 … netProfit=100.0`.
- **السبب الجذري (فرضية):** `sales_analytics_dao.dart:866-1025` (`getSalesAnalytics`) يجمّع من `sales_invoices`/`sales_invoice_items` للفواتير غير المستبعدة ولا يعكس المرتجعات.

### DEFECT-005 — لا سجل نشاط لفتح الوردية (S3 · SHF-001 · P0)
- **المتوقع (MST-005/016):** سجل نشاط لفتح وإغلاق الوردية باسم الكاشير. **الفعلي:** بعد `openShift` ثم `closeShiftWithAudit` لا توجد أي سطور `shift_open`/`shift_close` في `activity_logs`؛ ولا يوجد في الكود إجراء `shift_open` أصلاً (فقط `shift_open_override` عند فتح بإذن مدير: `picpos_pos_checkout_support.dart:185`). تسجيل الإغلاق في الواجهة وحدها (`pos_closing_controller.dart:758` → `log_sales.dart:53`)، فإغلاق عبر الخادم/الهاتف (`api_data_m1_pos_shifts.dart`) قد لا يُسجَّل — **لم يُتحقق منه**.
- **الدليل:** `[DEFECT-005]` (skip). **السبب الجذري (فرضية):** `treasury_shift_dao.dart:40` و`:134` لا يستدعيان `logActivity`.

### DEFECT-006 — المرتجع بلا فحص `pos_return` في الخدمة (S2 · SAL-014/RET · P0)
- **الخطوات:** كاشير باع 2A ثم سُحبت `pos_return` من دوره (تسري فوراً — مؤكَّد في الاختبار) ثم `processSalesReturn` لـ1A.
- **المتوقع:** رفض بلا أثر. **الفعلي:** `true` (مرتجع نُفِّذ). **الدليل:** `[DEFECT-006]` (skip) — تم التحقق بـ`--run-skipped`: يفشل بـ«مرتجع بلا pos_return نفّذ: true».
- **السبب الجذري (فرضية):** `lib/data/repositories/returns_repository_impl.dart:138` بلا `userHasPermission`؛ الـAPI يفحص `sales_return_create` (`api_sales_handler.dart:485`) لا `pos_return`.

### DEFECT-007 — الاستبدال بلا فحص `pos_exchange` في الخدمة (S2 · SAL-014/RET · P0)
- نفس المنهج مع `processExchange`. **الدليل:** `[DEFECT-007]` (skip) — تم التحقق بـ`--run-skipped`: يفشل بـ«استبدال بلا pos_exchange نفّذ: Instance of 'ExchangeResult'».. **السبب الجذري (فرضية):** `lib/data/repositories/exchange_repository_impl.dart:192` بلا فحص صلاحية (يستدعي `processSalesReturn` و`completeSalesTransaction` وكلاهما بلا فحص).

### DEFECT-010 — بيع بلا عميل بدفع ناقص/آجل يُنشئ مديونية بلا طرف (S2 · SAL-004 · P0)
- **الخطوات:** كاشير بوردية مفتوحة، `SalesTransactionOrchestrator.completeSalesTransaction` بلا `customerId`: (أ) `paymentMethod: mixed`، إجمالي 200، `cash:100 bank:50 paid:150`؛ (ب) `paymentMethod: credit`، `paid:0`.
- **المتوقع:** رفض بلا أثر (لا ذمة بلا طرف؛ «آجل» يستلزم عميلاً). **الفعلي:** تُقبل الفاتورة (`status=pending`, `paid=150`)، والقيد يُدين `1121` بالمتبقي (50 / 100) بلا `party`؛ `getPartyBalanceMismatches()` فارغ لأن لا طرف، فيصير `1121` في الأستاذ > مجموع أرصدة العملاء ولا كشف يظهر فيه المبلغ (ذمة لا يمكن تحصيلها من أي عميل).
- **الدليل:** `test/qa_e2e/p0b_money_stock_test.dart:76` و`:87` (skip، فُحص بـ`--run-skipped` فيفشل بـ«Expected: true Actual: false»).
- **السبب الجذري (فرضية):** `lib/data/repositories/sales_transaction_orchestrator.dart:778` فحص الحد الائتماني يقتصر على `customerId != null`، ولا فحص يشترط عميلاً عند `paidAmount < total`/`credit` (الواجهة وحدها تمنع؛ API الخادم/الهاتف يصلان لنفس الخدمة).

### DEFECT-011 — أرقام عروض الأسعار تتكرر بعد حذف عرض (S3 · QUO-001 · P0)
- **الخطوات:** حفظ 3 عروض (`Q-<date>-1..3`)، حذف الأول (`deleteQuotationAndItems`)، حفظ عرض رابع.
- **المتوقع:** رقم فريد (`Q-<date>-4`). **الفعلي:** `Q-<date>-3` مكرر (الأرقام: `[…-2, …-3, …-3]`) — رقمان متطابقان في القائمة/الرسالة/الطباعة (مصدر شكوى «الرقمان المختلفان» T02 وعكسها: الرقم الواحد لمستندين).
- **الدليل:** `test/qa_e2e/p0b_flows_test.dart:76` (skip، فُحص بـ`--run-skipped`).
- **السبب الجذري (فرضية):** `lib/data/repositories/drift_quotations_repository.dart:58-63` يولّد الرقم من `count(*)+1` (التعليق في الكود نفسه: «better to use a sequence»)، و`lib/data/database/tables/quotation_tables.dart:8` بلا `unique()` على `quotation_number` فلا يفشل الإدخال المكرر.

### DEFECT-012 — مرتجع بطاقة/مختلط يخالف خزنة البنك الأستاذ (S2 · TRS-008 / RET-011 · P0)
- **الخطوات:** بيع 2A مختلط (نقد 120 + بنك 80) ثم `processSalesReturn` لـ1A (100)؛ أو بيع بطاقة 300 ثم مرتجع 1A (100).
- **المتوقع:** الاسترداد يخرج من خزنة البنك **ويُقيَّد على حساب تلك الخزنة** (`111-0000N`) فيتطابق رصيدها مع حسابها. **الفعلي:** رصيد خزنة البنك ينقص (80→40) لكن القيد يُدائن `1113` (الحساب المعيَّن «bank») فتبقى حركة حساب الخزنة في الأستاذ 80 (والبطاقة: خزنة −100 مقابل أستاذ 0) — فرق دائم بين الخزنة والأستاذ وفي مراجعة الأرصدة TRS-008؛ والبيع نفسه يُقيَّد على حساب الخزنة فالمعاملة غير متناظرة.
- **الدليل:** `test/qa_e2e/p0b_flows_test.dart:220` و`test/qa_e2e/p0b_hunt_test.dart:104` (skip، فُحصا بـ`--run-skipped`: «differs by 40 / 100»). أسطر قيد المرتجع المشاهدة: `4211 مدين 100 · 111-00001 دائن 60 · 1113 دائن 40`.
- **السبب الجذري (فرضية):** `lib/data/database/daos/accounting_autopost_sales_return_dao.dart:199-204` يحلّ `bankAccount` من الربط العام `bank` (`1113`) بينما النقد يمرّ عبر `_resolveReturnCashSafeAccount` (:188-198) الذي يحلّ حساب الخزنة الفعلية؛ لا نظير له للبنك.

### DEFECT-013 — شراء بكمية صفر أو بتكلفة صفر يُقبل في الخدمة (S3 · PUR-005 · P0)
- **الخطوات:** محاسب (بمنح `purchases_cost_edit`) `PurchasesRepository.createInvoice` بصنف كمية 0 / أو كمية 10 بتكلفة 0 (صنف رصيده 50 بتكلفة 60).
- **المتوقع:** رفض بلا أثر (كما يفعل API: 422). **الفعلي:** (أ) كمية 0 ⇒ فاتورة فارغة تُنشأ (`id=1`)؛ (ب) تكلفة 0 ⇒ تُقبل وتهبط التكلفة المتوسطة من 60 إلى 49.83 (المتوسط المرجّح على 60 وحدة). الكمية السالبة تُرفض عرَضاً برسالة «الخصم أكبر من إجمالي الفاتورة».
- **الدليل:** `test/qa_e2e/p0b_flows_test.dart:278` و`:291` (skip، فُحصا بـ`--run-skipped`). **ملاحظة:** البضاعة المجانية قد تكون حالة عمل مشروعة — قرار المالك؛ الكتالوج PUR-005 يقول «رفض 422».
- **السبب الجذري (فرضية):** `lib/data/repositories/purchases_repository_impl.dart:41` (`createInvoice`) بلا تحقق `quantity > 0`/`unitCost > 0` الموجود في معالج API (`api_purchase_handler`).

---

## الإصلاح (2026-11-13) — بانتظار إعادة اختبار المختبِر

الاختبارات: كل حالات `skip` السبع أُزيل عنها `skip` في `test/qa_e2e/mst_retail_chain_test.dart` وصارت اختبارات انحدار (40 حالة خضراء)، + `test/qa_e2e/service_permission_enforcement_test.dart` (12 حالة: مرفوض/مسموح/بموافقة مسؤول/مدير النظام/خصم عرض تلقائي).

### DEFECT-001 / 002 — إنفاذ `pos_discount` / `pos_price_edit` في الخدمة
- **الجذر:** الحارس في الواجهة وحدها؛ `completeSalesTransaction` (القمع الواحد) بلا فحص.
- **الإصلاح:** `lib/data/repositories/sale_permission_gate.dart` (`SalePermissionGate`) تُنادى أول `completeSalesTransaction`: خصم سطر/نسبة فاتورة/مبلغ فاتورة ⇒ `pos_discount`؛ سعر خارج الكتالوج (أي مستوى سعر أو سعر وحدة للصنف، مرجعه قاعدة البيانات لا الطلب) ⇒ `pos_price_edit`؛ مرتجع سريع بلا فاتورة ⇒ `pos_return` أو `pos_exchange`. الرفض = `SaleResult.failure('permission_denied:<code> — …')` بلا أثر. مدير النظام يتجاوز عبر `userHasPermission`.
- **موافقة المسؤول:** `SaleRequest.approverUserId` (يُتحقق أنه غير الطالب ويملك الكود) أو `ManagerApprovalLedger` (`lib/services/manager_approval_ledger.dart`) الذي يملؤه `ManagerApprovalDialog` عند نجاح الموافقة (مربوط بالطالب، 30 دقيقة، يُمسح عند الخروج). `SaleRequest.permissionsPreVerified` لمستندات المندوب من السحابة (`cloud_document_poster`).
- **غير مُحجوب:** سطر عرض تلقائي (ملاحظة «عرض:»)، سعر العرض المجاني، إضافات المعدِّلات، أسعار عرض السعر المحوَّل وخصوماته ما لم تتجاوزه.
- **مسار API/الهاتف:** `server_price_discount_guard.dart`: أي خصم بلا `pos_discount` ⇒ 403 (`discountNotPermitted`)، وسعر أقل من كل مستويات الكتالوج بلا `pos_price_edit` ⇒ 403 (`priceBelowCatalog`) إلا سطر عرض تلقائي؛ ويُمرَّر `X-Approval-Proof` كما كان.
- **الواجهة:** نموذج فاتورة A4 (PicPos) يعرض حوار موافقة المسؤول ثم يعيد الطلب (`sale_approval_retry.dart`).

### DEFECT-006 / 007 — `pos_return` / `pos_exchange` في الخدمة
- `ReturnsRepositoryImpl.processSalesReturn` يرمي `PermissionDeniedException('pos_return')` (شقّ مردود الاستبدال يقبل `pos_exchange`)؛ `ExchangeRepositoryImpl.processExchange` يرمي `PermissionDeniedException('pos_exchange')` قبل أي قراءة/كتابة. `approverUserId` / الدفتر كما أعلاه؛ مساراتا السحابة وأوامر الإدارة تمرّران `permissionsPreVerified`. الافتراضات في البذر لم تتغير.

### DEFECT-003 — قاعدة موحّدة للمبيعات/المرتجعات
- **القاعدة:** المبيعات (GROSS) = كل الفواتير غير الملغاة/المعدومة **بما فيها المرتجعة كلياً**؛ المرتجعات = مرتجعات الفترة بتاريخ المرتجع؛ الصافي = المبيعات − المرتجعات = صافي إيراد الأستاذ؛ الملغى خارج الطرفين.
- **الإصلاح:** `sales_analytics_dao.dart` الدالة `_voidedExclusion` (كانت `_voidedOrFullyReturnedExclusion`) لا تستبعد `returned` — تشمل كل تقارير المبيعات (التحليلات، اليومي، حسب النوع، KPI، الورديات…)؛ و`sales_dao.getSalesByDateRange(revenueOnly)` يضم المرتجعة كلياً فيبقى طرح المردود لكل فاتورة معروضة (`clampedReturnedTotal`) مرة واحدة.
### DEFECT-004 — ربح/تكلفة التقرير صافيان من المرتجعات
- `getSalesAnalytics(profitNetOfReturns: true)` يطرح مرتجعات الفترة من الإيراد ومن التكلفة بقيمتها المجمّدة من قيود `sales_return`، ويضيف عجز المرتجع التالف (`sales_return_damaged`) إلى التكلفة (`getReturnsLedgerForPeriod` في `sales_returns_ledger_dao.dart`). شاشة تقرير المبيعات التفصيلي تمرّر `false` لأنها تحسم لكل فاتورة معروضة.
### DEFECT-005 — سجل نشاط الوردية من الخدمة
- `treasury_shift_dao.dart`: `openShift` يكتب `shift_open`، و`closeShiftWithAudit` يكتب `shift_close` (مستخدم، رقم الوردية، فرع، رصيد افتتاحي / متوقَّع / فعلي / فرق) مرة واحدة؛ وأُزيل تسجيل الواجهة المكرر (`pos_closing_controller.dart`). كل مداخل الخادم/API/الهاتف تمرّ بهذه الدوال.

### إصلاحات الدفعة 2 (بانتظار إعادة اختبار)
- **DEFECT-010:** حارس واحد `lib/data/repositories/sale_credit_party_guard.dart` يُنادى من `SalesTransactionOrchestrator.completeSalesTransaction` (POS، A4، المندوب، الطاولات، شق البيع في الاستبدال، تحويل العرض) ومن `POST /api/sales` و`_applyExchangeSale` (وكاشير الهاتف عبره) ومن `convertSOToInvoice`: أي باقٍ غير مسدَّد > 0 بلا عميل حقيقي (أو العميل النقدي) ⇒ رفض `customer_required_for_credit` بلا أثر (422 على API).
- **DEFECT-011:** ترقيم بأكبر لاحقة رقمية + 1 (`lib/core/utils/document_number_utils.dart`) داخل معاملة المستودع مع إعادة ترقيم عند التصادم، ويُفرض في معالج الخادم؛ ويشمل أوامر البيع/الشراء. بلا فهرس فريد (لا تغيير مخطّط). متبقٍّ بنمط count+1: MFG (manufacturing_dao:317) وBUT (manufacturing_v180_dao:224) وأوامر المطبخ (kitchen_dao:70) وكود المنتج (product_crud_dao:311).
- **DEFECT-012:** الجزء البنكي من مرتجع المبيعات يُقيَّد على حساب خزنة البنك الفعلية (`accounting_autopost_sales_return_dao.dart`)؛ وبالتدقيق: استرداد مرتجع المشتريات (نقدي/بنكي) صار على حساب الخزنة المستلِمة (`accounting_autopost_purchase_return_dao.dart`).
- **DEFECT-013a:** رفض كمية ≤ 0 في `PurchasesRepositoryImpl.createInvoice`. **013b (تكلفة صفر): مغلق بقرار المحاسب: مسموح، يخفض المتوسط المرجح** (2026-11-14، قرار 22) — انظر القسم «قرارا المحاسب 22 و27» أدناه؛ أُعيدت كتابة الاختبار `p0b_flows_test.dart` [PUR-005] وأُزيل `skip`.

---

## ترقيع الترحيل (WP2 / WP2b) — بانتظار إعادة اختبار المختبِر

التصميم: `.agents/qa/posting_engine_design.md` (A.1، A.2). الاختبارات: `test/qa_e2e/posting_patch_regression_test.dart` (فشل 8 منها على الكود القديم، ونجحت كلها بعد الإصلاح؛ والذهبيات للصنف العادي تمرّ قبل الإصلاح وبعده عمداً).

### DEFECT-014 — قيد بيع الوجبة على مسار الخادم بلا تكلفة الخامات (S1 · R1)
- **الخطوات:** `POST /api/sales` (أو شق البيع في `POST /api/sales/exchange`) لـ12 وجبة بمعادلة `always_auto_deplete` بسعر 50 (تكلفة دفترية للوجبة 20، خامتها 11.02)، نقداً ثم آجلاً.
- **المتوقع:** قيد واحد: مدين التكلفة = دائن المخزون = Σ تكلفة الخامات المجمّدة (132.24)، والمدين = الدائن.
- **الفعلي:** القيد يُكتب داخل `createSalesInvoice` (Phase 8) قبل صرف الخامات فيخرج بلا تكلفة الخامات (أو بتكلفة التام 240)، ثم يتخطى `autoPostCashSale` اللاحق بحارس الازدواج. والآجل لا يقرأ الاستهلاك أبداً.
- **الجذر:** `lib/services/api/api_sales_handler.dart:276` (postSale) و`:1131` (شق البيع في الاستبدال) بلا `deferAutoPost`؛ `lib/data/database/daos/accounting_autopost_documents_dao.dart:218-226` (الآجل يحسب من سطور الفاتورة وحدها).
- **الإصلاح:** `deferAutoPost: true` في الموضعين + `_postSaleJournalAfterConsumption` (`api_sales_post_support.dart`) تنادي `dispatchSaleAutoPost` (في `lib/data/database/daos/accounting_autopost_cash_sale_dao.dart` آخر الملف، نفس منطق Phase 8: آجل حين لا مدفوع وإلا نقدي) بعد الاستهلاك؛ و`autoPostCreditSale` يستعمل `saleCogsAmounts` (سطور عادية بلا المغطّاة + الخامات). مركز التكلفة يُمرَّر الآن للقيد (كان يُسقَط على هذا المسار).
- **الاختبار:** `posting_patch_regression_test.dart` — R1 (نقدي، آجل، إعادة المحاولة بنفس `globalId`، الاستبدال).

### DEFECT-015 — خصم مزدوج لصنف المعادلة (S1 · R2)
- **الخطوات:** بيع وجبة `trackInventory=true` بسياسة `always_auto_deplete`.
- **المتوقع:** تُخصم مكوّناتها فقط؛ رصيد الوجبة لا يتغير؛ تقييم المخزون = الأستاذ.
- **الفعلي:** تُخصم الوجبة نفسها (بلا دائن لقيمتها) وتُخصم مكوّناتها أيضاً؛ والمرتجع يعيد الاثنين.
- **الجذر:** `lib/data/database/daos/sales_mutations_dao.dart:409-441` (`adjustStock` للتام) + `manufacturing_dao.dart:1210-1211` (استهلاك المكوّنات كاملاً).
- **الإصلاح (بلا مخطط):** معامل جديد `recipeComponentsOnly` في `createSalesInvoice` (يمرّره المنسّق المستقل، و`postSale`، وشق البيع في الاستبدال حيث سيجري الاستهلاك) يتخطى خصم التام لصنف له BOM فعّال `autoDepleteOnSale` وسياسة `always_auto_deplete` (`isRecipeComponentsOnly`). المرتجع (`returns_repository_impl.dart`) لا يعيد التام ولا يُتلف منه لسطر له صفوف استهلاك بتلك السياسة، وشق المردود في الاستبدال عبر `returnSkipStockProductIds`. سياسة `prefer_finished_stock` لم تتغير.
- **الاختبار:** `posting_patch_regression_test.dart` — R2.

### DEFECT-016 — مرتجع مختلط يُسقط عكس تكلفة السطور العادية (S1 · N1)
- **الخطوات:** فاتورة (صنف عادي ×2 بتكلفة 10 + وجبة ×3) ثم مرتجع جزئي (1 + 1) ثم الباقي.
- **المتوقع:** مدين المخزون = 10 + 11.02 للمرتجع الأول، والمجموع يعادل دائن البيع (53.06).
- **الفعلي:** 11.02 فقط (الصنف العادي عاد إلى الرف بلا قيد).
- **الجذر:** `lib/data/database/daos/accounting_autopost_sales_return_dao.dart:328-330` (استبدال لا جمع).
- **الإصلاح:** `effectiveCogs = cogsAmount + Σ reversalCogs`؛ و`returns_repository_impl.dart` يحسب `totalCogsReturn` (والتالف) لسطور بلا صفوف استهلاك فقط.
- **الاختبار:** `posting_patch_regression_test.dart` — N1.

### DEFECT-017 — `deferAutoPost` يتخطى طلب الاعتماد (S2 · N3)
- **الخطوات:** سير عمل اعتماد فعّال لـ`sales_invoice`، ثم بيع عبر المنسّق المستقل (يمرّر `deferAutoPost`) أو عبر `postSale` بعد الإصلاح.
- **المتوقع:** طلب اعتماد واحد للفاتورة.
- **الفعلي:** `createSalesInvoice` يعود عند `deferAutoPost` قبل Phase 8.5 فلا طلب (يظهر اليوم على المنسّق المستقل؛ وكان سيظهر على `postSale` بعد تمرير العلامة).
- **الجذر:** `lib/data/database/daos/sales_mutations_dao.dart:583-588`.
- **الإصلاح:** فرع التأجيل ينادي `requestSaleApprovalNonFatal` (استُخرجت من Phase 8.5 ويستعملها الاثنان). أثر جانبي مقصود: المنسّق المستقل يسترجع طلب الاعتماد الذي فقده.
- **الاختبار:** `posting_patch_regression_test.dart` — N3.

### DEFECT-018 — نموذج أغراض الحسابات غير متّسق (S2 · R4)
- **الحالة:** مُصلَح — بانتظار إعادة اختبار (WP3b). **المتبقي:** جانب المبيعات (COGS/مرتجع المبيعات/الاستهلاك عند البيع) ما زال يستعمل الغرض inventory/1136 لكل الأنواع (WP4/5)؛ مرتجع الشراء وتكاليف الاستيراد (landed cost) ما زالا على inventory بمبلغ إجمالي؛ الوضع الصارم ccount_config_strict مطفأ افتراضياً ولا يمنع العمليات بعد (WP4).
- **ما نُفّذ (WP3b):**
  - حُذفت الأغراض المكرّرة purchases وdiscount_received (← purchase_discount) وop_expenses (← misc_expense)؛ opening_equity حساب مستقل 318؛ 4211/4212 contra_revenue (بذرة + إصلاح)؛ أُنشئت 1139 (نصف مصنّع) و318 و2136 (التزام الولاء — غير مستعمل في أي ترحيل)؛ x_gain_loss غرض يقرؤه x_revaluation_dao بدل 6313 الثابت. ربط packaging/inished_goods/semi_finished.
  - إصلاح إقلاع idempotent ensureAccountPurposeConfiguration (بعد ensureStagedTransferAccounts كي يبقى 1138 للعابر): لا يحذف حساباً، ولا يعيد توجيه ربط على حساب عليه قيود (يتركه ويحذّر التدقيق)، ينقل تخصيص op_expenses اليدوي إلى misc_expense، ويحذف صفوف الأغراض المحذوفة.
  - المحلّل الوحيد inventoryPurposeKeyForProductType (+inventoryPurposeForPosting، InventoryAccountResolver): الشراء وإعادة ترحيله (utoPostPurchase)، صرف/عكس/إتمام التصنيع، سندات المخزون (إدخال/إخراج/افتتاحي ← 318)، تسوية المخزون والافتتاحي والجرد والجرد الدوري، التحويل المباشر والمرحلي (wh_transfer_service).
  - الوضع الصارم: ccount_config_strict (افتراضي مطفأ)؛ getAccountByPurpose يحذّر مرة لكل غرض عند السقوط الصامت ويرمي AccountPurposeNotMappedException فقط في الوضع الصارم؛ الإقلاع يسجّل ERROR ويضبط AccountConfigGate.commercialOperationBlocked.
  - نتيجة التدقيق على قاعدة جديدة: 55 غرضاً، 14 إلزامياً، errors=0 warnings=0 (كان 58/14/errors=4 warnings=6).
- **الاختبار:** `test/unit/wp3b_account_purposes_test.dart وccount_purpose_audit_test.dart (الأرقام المثبّتة تغيّرت عمداً).
- **الخطوات:** قاعدة جديدة ← إقلاع ← `[ACCOUNT-AUDIT]` في السجلّ، أو `AccountPurposeAudit.run(db)`.
- **المتوقع:** غرض واحد ↔ حساب واحد، لا سقوط صامت، ولا ربط بحساب تجميعي.
- **الفعلي (قاعدة جديدة، 58 غرضاً في السجلّ، 14 إلزامياً):** `errors=4 warnings=6`.
  - **أغراض مشتركة على حساب واحد (4 أزواج):** `opening_equity`+`retained_earnings`=313؛ `cogs`+`purchases`=5211؛ `purchase_discount`+`discount_received`=4316؛ `op_expenses`+`misc_expense`=6214.
  - **تناقض النوع:** `sales_return` (4211) و`sales_discount` (4212) نوعهما `revenue` في البذرة والمتوقع `contra_revenue` (`syncDefaultAccounts` يعدّهما contra لكن لا يغيّر صفاً قائماً).
  - **سقوط صامت:** `getAccountByPurpose` يسقط إلى `accountPurposes[purpose]` إن غاب الربط (`accounting_dao_reads.dart:1004-1008`)، ثم `getMappedAccountCode` إلى الرمز نفسه؛ الفاحص يعلّم `unmapped` (لا حالات على قاعدة جديدة).
  - **إعادة توجيه صامتة:** `getLeafAccountByPurpose` يحوّل ربطاً بحساب `view` إلى أول ورقة بسطر سجلّ فقط (`:1076-1093`)؛ الفاحص يعلّم `summaryAccount` مع وجهة التحويل.
  - **أغراض ناقصة:** `packaging`(1132) و`finished_goods`(1134) مزروعان بلا غرض مربوط؛ `semi_finished` و`loyalty_liability` بلا حساب؛ `fx_gain_loss` مكتوب ثابتاً 6313 في `fx_revaluation_dao.dart:33`.
- **التوصية (WP3b، موثّقة في `recommendedCode`/`mergeInto` بالسجلّ):** حساب `opening_equity` منفصل (318)؛ حذف الأغراض المكرّرة `purchases`→`cogs`، `discount_received`→`purchase_discount`، `op_expenses`→`misc_expense`؛ توحيد 4211/4212 على `contra_revenue` في البذرة؛ إنشاء 1139 نصف مصنّع و2136 التزام الولاء؛ ربط غرض فروق العملة؛ ثم تفعيل المنع عند الإقلاع (`isConfigurationValid`).
- **الاختبار:** `test/unit/account_purpose_audit_test.dart` (يثبّت القائمة أعلاه؛ تغييرها في WP3b مقصود).

### DEFECT-019 — ابتلاع فشل قيد البيع/المرتجع/إقفال الوردية ⇒ مستند بلا قيد (S1 · R5)
- **الخطوات:** فشل كتابة القيد (حساب مربوط صار `view`، فترة مقفلة…) أثناء `createSalesInvoice(deferAutoPost:false)`، أو مرتجع، أو إقفال وردية بفرق.
- **المتوقع:** المستند وقيده وحدة واحدة: يفشل الكل بخطأ واضح `accounting_post_failed` بلا أي أثر (فاتورة/مخزون/خزنة/حركات/قيد).
- **الفعلي:** Phase 8 كان يلتقط ويبتلع ⇒ فاتورة بلا قيد + صف `failed_autoposts`؛ وإعادة المحاولة `unawaited(Future.delayed(150ms))` تعمل بعد إغلاق المعاملة فتفشل صامتة (مقيس: `tx_semantics_test` c6/c7 القديمان). وإقفال الوردية: خمس معاملات منفصلة، فشل حركة الفرق في الدرج يُبتلع، وفشل لاحق يُعالَج بإعادة فتح الوردية.
- **الجذر:** `sales_mutations_dao.dart:611-738` (قبل الإصلاح)؛ `treasury_shift_dao.dart:201-331` (قبل الإصلاح)؛ ومبرّر «التداخل = deadlock/517» غير صحيح (SAVEPOINT على الاتصال نفسه).
- **الإصلاح:** القيد داخل معاملة الفاتورة بلا ابتلاع ويتصاعد `AccountingPostFailedException` (`lib/core/utils/accounting_post_failure.dart`)؛ حُذفت إعادة المحاولة الخلفية؛ المنسّق وواجهة `postSale` والاستبدال ترجع فشلاً واضحاً (`accounting_post_failed`)؛ إقفال الوردية معاملة واحدة (التسوية + حركة الفرق + القيد + إقفال الخزائن + الحالة) ودفع القيد للخادم بعد COMMIT (`PostCommitQueue`).
- **الحالة:** مُصلَح — بانتظار إعادة اختبار.
- **الاختبار:** `test/qa_e2e/accounting_atomicity_test.dart`، `tx_semantics_test.dart` (c6/c7/c8 بالسلوك الجديد).

### DEFECT-020 — معرّفات المستندات من `String.hashCode` (S2 · WP8)
- **الجذر:** `accounting_autopost_sales_return_dao.dart:157` و`accounting_autopost_purchase_return_dao.dart:190`: `'${id}_$event'.hashCode.abs()` — ليست عقداً ثابتاً بين المنصّات/الإصدارات، تصطدم أسهل، و`abs()` يدمج إشارتين.
- **الإصلاح:** `JournalEntryGid.stableKey(documentType, documentGlobalId, role)` = أول 16 hex من SHA-256 (حقول مسبوقة بالطول)، المسار نفسه للجهاز والخادم. ملاحظة: مرتجعات رُحّلت قبل الإصلاح تحمل معرّفاً قديماً؛ حارس (referenceType, referenceId) يمنع تكرار ترحيلها.
- **الحالة:** مُصلَح — بانتظار إعادة اختبار.
- **الاختبار:** `test/unit/journal_entry_gid_stable_test.dart` (متجه ثابت، عبر isolates، 10 آلاف عينة بلا تصادم).

### DEFECT-021 — ثلاث قواعد مختلفة لاختيار نقدي/آجل (S3 · N2)
- **الجذر:** الإنشاء (`dispatchSaleAutoPost`: لا مدفوع أو `credit`)، الإصلاح (`autopost_repair_dao`: أي باقٍ ⇒ آجل)، والتعديل (`sales_repository_impl`: `paymentMethod=='cash'`؛ `sales_invoice_edit_dao`/`updateSalesInvoicePayment`: `=='credit'`). بيعة 100 مدفوع 40 كانت تُعاد بمُرحِّل مختلف فتقع الـ40 على حساب مختلف.
- **الإصلاح:** دالة واحدة `classifySettlement` (`lib/core/utils/sale_settlement_kind.dart`) يستعملها الأربعة.
- **الحالة:** مُصلَح — بانتظار إعادة اختبار.
- **الاختبار:** `test/unit/sale_settlement_kind_test.dart`؛ `accounting_atomicity_test.dart` `[ATOM-N2]`.

### DEFECT-022 — مرتجع الوجبة على مسار الخادم يُقيَّد بتكلفة السطر (S1 · L1)
- **الخطوات:** بيع 3 وجبات (معادلة `always_auto_deplete`، تكلفة دفترية 20، خامة 11.02) عبر `POST /api/sales` ثم `POST /api/sales/return` لوجبة، أو شق مردود في `POST /api/sales/exchange`.
- **المتوقع:** مدين المخزون = دائن التكلفة = 11.02 (تكلفة الخامات المجمّدة)، رصيد الوجبة الجاهزة لا يتغير، الخامة تعود 1.
- **الفعلي:** القيد 20 (تكلفة السطر) ورصيد الوجبة +1 (وحدة لم تغادر قط).
- **الجذر:** `createSalesInvoice` (Phase 8) يرحّل قيد المرتجع قبل `reverseSaleConsumption`؛ و`postSalesReturn` لم يمرّر `returnSkipStockProductIds` (`lib/services/api/api_sales_handler.dart`، استدعاءا `createSalesInvoice` لمرتجع الـAPI وشق مردود الاستبدال).
- **الإصلاح:** الشقان يمرّران `deferAutoPost: true` ثم `db.reverseAndPostReturnLeg` (ملف جديد `lib/data/database/daos/sales_return_leg_posting.dart`): يعكس صفوف الاستهلاك ثم يرحّل القيد الواحد (سطور مغطّاة بالصفوف = تكلفة الخامات؛ السطور العادية = تكلفة سطرها المجمّدة؛ تُجمع ولا يُستبدل أحدها بالآخر — N1). `postSalesReturn` صار ذرياً (إنشاء + عكس + قيد في معاملة واحدة)، وعكس الاستهلاك فيه لم يعد «غير قاتل» (كان يُبتلع) — مثل الاستبدال. الربط بالمنتج يستعمل منتجات فاتورة المرتجع المحفوظة لا معرّف العميل الخام.
- **لم يتغيّر:** المرتجع السريع بلا فاتورة أصلية (لا صفوف استهلاك له) ومسار `processSalesReturn` (يعكس قبل الترحيل أصلاً).
- **الاختبار:** `recipe_return_leftovers_test.dart` — DEFECT-022 (مرتجع وجبة، مردود الاستبدال، سطر عادي).

### DEFECT-023 — مرتجع تالف لوجبة (S2 · L2)
- **القاعدة المعتمدة (معايير المحاسبة):** وجبة محضّرة تالفة لا تُعاد خاماتها للمخزون؛ تكلفة الخامات المجمّدة تُحمَّل خسارة على حساب `inventory_shrinkage` نفسه المستعمل لتلف الأصناف العادية (لا حساب جديد).
- **الفعلي سابقاً:** `reverseSaleConsumption` يُعيد الخامات دائماً ولا قيد هالك.
- **الإصلاح:** عند `isDamaged` يستدعي `processSalesReturn` (`returns_repository_impl.dart`) الدالة الجديدة `writeOffSaleConsumption` بدل العكس: لا حركة مخزون، تُغلق صفوف الاستهلاك عند الإرجاع الكامل (فلا يستعيدها إلغاء/مرتجع لاحق)، وتكلفتها المجمّدة تدخل `reversalCogs` (قيد المرتجع يعكس ما رحّله البيع) و`totalDamagedCogs` (قيد `sales_return_damaged`: مدين الهالك / دائن المخزون). النتيجة: المخزون في الأستاذ = الرف، والتكلفة تنتقل من COGS إلى الهالك.
- **غير التالف:** السلوك الحالي محفوظ (الخامات تعود بالتكلفة المجمّدة) — **قرار مواصفة الوصفات §12 معلّق** ولم يُغيَّر؛ والاختبار يثبّته.
- **الاختبار:** `recipe_return_leftovers_test.dart` — DEFECT-023 (كامل، جزئي ثم عادي، سطر عادي تالف، غير تالف).

### DEFECT-024 — تحويل أمر البيع إلى فاتورة لا يستهلك المكوّنات (S1 · L3)
- **الجذر:** `lib/data/database/daos/sales_orders_dao.dart` `convertSOToInvoice` يستدعي `createSalesInvoice` العادي: يخصم الوجبة الجاهزة (48 بدل 50 في الاختبار) ولا يستهلك الخامات ولا يكتب صفوف استهلاك.
- **الإصلاح:** `deferAutoPost: true` + `recipeComponentsOnly: true` ثم `consumeRecipeAndPostSale` (في نفس الملف): `applyAutoDepleteForSale` ثم `dispatchSaleAutoPost` (قيد واحد بعد الاستهلاك، سياسة النقص كمسار الخادم). الصنف العادي يبقى كما كان.
- **الاختبار:** `recipe_return_leftovers_test.dart` — DEFECT-024 (أمر فيه وجبة وصنف عادي؛ تكرار التحويل لا يستهلك ثانية).

### DEFECT-025 — وضع العميل: خصم محلي مزدوج لوجبة (S2 · L4)
- **التدقيق:** مسار POS في وضع العميل (`completeSalesTransaction`) يرسل للخادم ثم يكتب `insertSalesInvoiceWithoutStock` — لا خصم محلياً، فلا ازدواج. المسار غير-POS (`SalesTransactionOrchestrator.createSalesInvoice`، يُنادى من `SalesRepositoryImpl`) كان يستدعي `createSalesInvoice` المحلي بخصم مخزون كامل (`recipeComponentsOnly: … && !isClientMode`) ثم يدفع الفاتورة للخادم الذي يستهلك المكوّنات ولا يخصم الوجبة ⇒ وجبة مخصومة محلياً لا يخصمها الخادم، وقيد محلي بتكلفة السطر بنفس `globalId` قيد الخادم.
- **الإصلاح:** في وضع العميل وبوجود سطر وصفة (`anyRecipeComponentsOnly`) يمرّر المنسّق `recipeComponentsOnly` و`deferAutoPost` فلا خصم محلي للوجبة ولا قيد محلي (الخادم يقيّد القيد الوحيد وتصل أرصدة الخامات بالسحب). الصنف العادي: لا تغيير.
- **المتبقي/غير محقَّق:** (أ) السطور العادية في هذا المسار ما زالت تُخصم محلياً ثم على الخادم — لم يُتحقق هل مزامنة المخزون لقطة (فتُصحَّح بالسحب) أم تراكمية؛ مخطط اختبار: فاتورة غير-POS لصنف عادي في وضع العميل ثم سحب دلتا، ومقارنة `current_stock` المحلي بالخادم. (ب) علم `isDamaged` لا يُرسل من وضع العميل ولا يعالجه `postSalesReturn`/شق مردود `postSalesExchange` على الخادم ⇒ تلف وجبة (أو صنف) في وضع العميل يُعامَل كمرتجع عادي؛ مخطط: إضافة `isDamaged` للحمولة واستدعاء `writeOffSaleConsumption` + `postSalesReturnDamagedJournal` من `reverseAndPostReturnLeg`. (ج) لم يُجرَّب مع خادم وعميل حقيقيين عبر الشبكة.
- **الاختبار:** `recipe_return_leftovers_test.dart` — DEFECT-025 (وجبة؛ صنف عادي دون تغيير).


### DEFECT-026 — الأكواد المالية «واجهة فقط» لا تُفرض خارج الواجهة (S2 · SEC-004 · P0)
- **الخطوات:** كاشير مسحوب منه pos_payment_credit (أو pos_payment_card/pos_payment_multiple) بصلاحية sales_create فقط ← POST /api/sales (ApiSalesHandler.postSale) ببيع آجل/بطاقة/مختلط. وفي الخدمة: مستخدم بلا modify_closed_period ينادي eopenAccountingPeriodWithAudit على فترة مقفلة.
- **المتوقع:** 403 (والفترة تبقى مقفلة) — القرار 7 (decisions_memo.md): فئة «أ» تُفرض على الخادم والخدمة.
- **الفعلي:** 200 وفاتورة مرحّلة؛ والفترة تُعاد فتحها. الأكواد مفحوصة في `lib/presentation/**` فقط (payment_sheet.dart:239-249، iscal_year_screen.dart:26).
- **الدليل:** test/qa_e2e/p0c_p0_gaps_test.dart — حالات [SEC-004] [DEFECT-026] الأربع (skip). حالة الضبط «الأكواد المحروسة فعلاً» (sales_create) تمرّ.
- **السبب الجذري (فرضية):** lib/services/api/api_sales_handler.dart:53-58 تفحص sales_create فقط، وenforceSalePriceDiscountPolicy (server_price_discount_guard.dart:285) تغطي الخصم/السعر فقط؛ وlib/data/database/daos/accounting_dao_reads.dart:1113 بلا فحص صلاحية. باقي أكواد الفئة «أ» (21 كوداً) لم تُختبر بعد — يُوسَّع الجدول مع إنفاذها.
- **الإصلاح (2026-11-14):** بوابة خدمة موحَّدة `PermissionEnforcer.requireCode/requireAmbient` (تقبل موافقة المدير عبر `ManagerApprovalLedger`، ولا تقبلها لـmodify_closed_period) تُرجع `permission_denied:<code>` قبل أي كتابة. POST /api/sales وشقّ بيع الاستبدال: `server_payment_permission_guard.dart` (نفس أكواد الواجهة + المتبقي غير المسدَّد يُعدّ آجلاً). إعادة فتح الفترة: `reopenAccountingPeriod` و`reopenAccountingPeriodWithAudit`. أُنفذ 22 كوداً من الفئة أ (بقي settings_pos_edit: كتلة إعدادات عامة بلا نقطة خنق لكل مفتاح). اختبارات: test/qa_e2e/defect_026_service_enforcement_test.dart + الحالات الأربع المفعَّلة في p0c_p0_gaps_test.dart.

### DEFECT-027 — «المتوقع» في إغلاق الوردية بنطاقين مختلفين (S3 · SHF-002)
- **الخطوات:** كاشير يبيع نقداً 200 ← محاسب يدفع 100 نقداً لمورد من الدرج نفسه ← الكاشير يفتح حوار الإغلاق.
- **المتوقع:** المتوقع المعروض = المتوقع المخزَّن في الوردية (محتوى الدرج الفعلي = 100).
- **الفعلي:** المعروض 200 (getShiftClosingAggregates(includeAllUsers:false) يفلتر بـuser_id) والمخزَّن 100 (_settleShift يحسب drawerTxs بلا فلتر مستخدم). الكاشير الذي يعدّ الدرج (100) يرى عجزاً وهمياً 100 في الحوار بينما المسجَّل فرق صفر.
- **الدليل:** test/qa_e2e/consistency_invariants_test.dart — [SHF-002] [DEFECT-027] (skip). **السبب:** pos_closing_controller.dart:259 (includeAllUsers = false ثابتة) مقابل treasury_shift_settlement_dao.dart:69-79.
- **الإصلاح (2026-11-14):** دالة واحدة `computeShiftDrawerScope` (treasury_shift_settlement_dao.dart) يستعملها التخزين (`_settleShift`) وحوار الإغلاق (`getShiftClosingAggregates(shiftId:)` ⇒ `systemCash` = متوقع الدرج، مع `userScopeSystemCash`/`otherUsersCashNet` للمعلومة) وإغلاق الهاتف (`_m1ShiftExpectedCash`).

### DEFECT-028 — سند الإخراج بتكلفة مستودع لا بتكلفة الصنف (S3 · INV-009)
- **الخطوات:** A: 50@60 ← شراء 10@70 ← تحويل 5 إلى مستودع 2 ← شراء 4@55 في المستودع 1 ← سند إخراج 1 من المستودع 1.
- **المتوقع:** تكلفة وحدة الإخراج = products.cost_price (61.2500، المستعمل في البيع).
- **الفعلي:** 61.2147 (verage_cost للمستودع) ⇒ تُقيَّد الوحدة نفسها بتكلفة مختلفة حسب المسار؛ ظهر كانحراف في مجموعة الاتساق (بذور 23/37/59) ويُحتسب فيها ضمن صيغة الانحراف المعروفة.
- **الدليل:** consistency_invariants_test.dart — [INV-009] [DEFECT-028] (skip). **السبب:** lib/services/inventory_service.dart:345-347.

### DEFECT-029 — تجاوز حد المورد لا يعمل في فاتورة الشراء (S3 · PUR-006)
- **الخطوات:** مورد حدّه 500 ← محاسب يملك override_credit_limit ← فاتورة شراء آجلة 600.
- **المتوقع:** تمرّ ويُسجَّل credit_limit_override (كما في البيع).  **الفعلي:** CreditLimitExceededException — حامل الصلاحية يُرفض.
- **الدليل:** test/qa_e2e/p0c_p1_test.dart — [PUR-006] [DEFECT-029] (skip). **السبب:** lib/data/repositories/purchases_repository_impl.dart:192-231 لا يمرّر userId: params.userId إلى _db.createPurchaseInvoice (الذي يمرّره للحارس في purchase_dao.dart:226)؛ مسار التعديل يمرّره (السطر 299).
- **الإصلاح (2026-11-14):** `PurchasesRepositoryImpl.createInvoice` و`ApiPurchaseHandler.postPurchase` يمرّران الفاعل إلى `createPurchaseInvoice` فيعمل التجاوز ويُسجَّل `credit_limit_override`. (تحويل أمر الشراء `convertPOToInvoice` ما زال بلا فاعل ⇒ يرفض فوق الحد دائماً.)
### DEFECT-030 — رفض الخادم النهائي يُعامَل كانقطاع ويُصَفّ (S2 · SYNC-REJ)
- **الخطوات:** كاشير (وضع عميل) بلا `pos_payment_credit` يبيع آجلاً/بدفع جزئي ← الخادم يردّ 403 `permission_denied:pos_payment_credit` (وكذا 422 `totals_mismatch`/`customer_required_for_credit` أو 409/400).
- **المتوقع:** يُرفض البيع ويُرى السبب (وإمكان موافقة مدير ثم إعادة المحاولة)، ولا شيء محلياً ولا في الصندوق.
- **الفعلي:** `tryOrQueue` يلتقط كل استثناء، يطبع «Server unreachable»، ويكتب الحمولة في `sync_outbox`؛ البيع يُحفظ محلياً (`completeSalesTransaction` يكتب بعد `dispatchWrite` الذي يبتلع الخطأ)؛ الصندوق يعيد الإرسال حتى dead-letter.
- **السبب الجذري:** lib/services/interceptor/cwi_core_support.dart `tryOrQueue` (catch ~L256) و`tryOrQueueVoid` (~L348): لا تمييز بين فشل الشبكة والرفض؛ و`ServerProxy` يرمي `Exception('Server error (4xx)…')` نصاً بلا نوع؛ و`dispatchWrite` في وضع العميل إطلاق ونسيان (cwi_core_support.dart ~L310).
- **الإصلاح (2026-11-14):** `lib/services/server_rejected_exception.dart` — `ServerRejectedException(statusCode, code, message, permission)` + `isDefinitiveRejectionStatus` (4xx عدا 401/408/425/429) + `serverRejectionOf` (نوعي أو نصي قديم). `ServerProxy` يرمي النوع الجديد (نصه القديم محفوظ). `tryOrQueue/tryOrQueueVoid`: الرفض يُرمى ولا يُصَفّ؛ الشبكة/المهلة/5xx/408/429/401 تُصَفّ كما كان. `dispatchWrite(surfaceRejection: true)` ينتظر حكم الخادم نافذةَ 3 ثوانٍ فيُجهض المستدعي قبل كتابته المحلية (وإلا يكمل في الخلفية — offline-first)؛ يُفعَّل في: بيع POS وغير-POS، مرتجع/دفعة/إلغاء مبيعات، شراء/دفعة/إلغاء/مرتجع مشتريات. المنسق يحوّل الرفض إلى `SaleResult.failure(message)` برسالة `permission_denied:<code> — …` فيعمل مسار موافقة المدير. `OfflineSyncWorker.drainOutbox`: أي 4xx نهائي (عدا 404/409) ⇒ dead-letter فوراً بسبب الخادم بدل 10 محاولات.
- **المتبقي:** الاستبدال (`exchange_*`) يكتب محلياً قبل الإرسال فالرفض لا يُصَفّ لكن الصف المحلي يبقى (يُسجَّل `SYNC-REJECT`)؛ فاتورة غير-POS (`createSalesInvoice`) محلية أولاً: يُرمى الرفض لكن الصف المحلي يبقى؛ رفض يصل بعد نافذة الـ3 ثوانٍ يُسجَّل فقط؛ مستدعو `dispatchWrite` الآخرون (مرفقات، مخطط قاعة، حجز طاولة، فتح وردية، أمر شراء) لم يُفعَّل لهم.

### DEFECT-031 — إعادة تحصيل مطبَّق تُرفض «يتجاوز المتبقي» (S2 · SYNC-PAY)
- **الخطوات:** تحصيل 30 على فاتورة متبقيها 30 (ينجح) ← إعادة إرسال التحصيل نفسه بالـ`globalId` نفسه (ضاع الجواب/أعاده الصندوق).
- **المتوقع:** نجاح idempotent (لا تغيير). **الفعلي:** 422 `PAYMENT_EXCEEDS_REMAINING` ⇒ تحصيلٌ سجّله الخادم يُرمى/يُدفن dead-letter عند الصندوق.
- **السبب:** lib/services/api/api_sales_handler.dart `postSalesPayment` (~L1500) يفحص `amount > total - paid` قبل أن تصل `addSalesPayment` إلى فحص التكرار.
- **الإصلاح:** الفحص يُتخطّى إذا كان للتحصيل `safe_transactions.global_id` مطبَّق (نفس معيار DAO). **الاختبار:** F2.1 (التحصيل الثاني المكرر).

### ما بقي (خارج هذه الحزمة)
- قرار مواصفة الوصفات §12 (هل تعود خامات وجبة غير تالفة بمرتجع؟) **معلّق**: السلوك الحالي محفوظ (تعود بالتكلفة المجمّدة).
- التلف في وضع العميل/على الخادم (علم `isDamaged` غير مُمرَّر؛ انظر DEFECT-025).
- ازدواج الخصم المحلي/الخادم للسطور العادية في فاتورة العميل غير-POS (غير محقَّق؛ انظر DEFECT-025).
- قرار المالك: لا يتغير متوسط تكلفة أي صنف بمرتجع أو إلغاء مبيعات؛ فالوحدات المرتجعة لا تُدمج في المتوسط (القيد بالتكلفة المجمّدة)، وقد يختلف qty×المتوسط عن رصيد الأستاذ بفارق المتوسط عن المجمّد.

---

## قرارا المحاسب 22 و27 (2026-11-14)

**DEFECT-013b — مغلق بقرار المحاسب: مسموح، يخفض المتوسط المرجح.** سطر شراء بتكلفة وحدة 0 (بونص/بضاعة مجانية) يُقبل: الوحدات تدخل المخزون والمتوسط = Σقيمة ÷ Σكمية (100@10 + 15@0 ⇒ 8.6957، قيمة المخزون 1000). الكمية ≤ 0 (013a) والتكلفة السالبة تبقيان مرفوضتين.
- **الإعداد:** purchase_allow_zero_cost_lines (الافتراضي مسموح؛ alse ⇒ رفض برسالة عربية، وAPI يرد 422 purchase_zero_cost_not_allowed). لا واجهة له بعد (لا بطاقة مشتريات مناسبة) — يُضبط في جدول settings. الكود: lib/data/services/purchase_zero_cost_policy.dart ويُنفَّذ من PurchaseCostPolicy.enforce (إنشاء/تعديل، مستودع وAPI).
- **فاتورة كلها صفر («بونص عيني لاحق — إشعار»):** تُقبل بلا قيد يومية (حارس journalLines.isNotEmpty في purchase_dao.dart)؛ رقمها يُستهلك وتظهر في القوائم؛ شارة «بونص عيني — بلا قيمة» في تفاصيل فاتورة PicPos (القائمة purchases_invoices_table.dart عند سقف الحجم — بلا شارة).
- **الاختبارات:** 	est/qa_e2e/pur_bonus_deposit_test.dart (PUR-BON-001..005).
- **سلوك موثَّق:** مرتجع سطر البونص يستردّ 0 وينقص المخزون **ويعكس** أثره على المتوسط (everseProductWAC)، فيعود المتوسط 10 — لا «لا يمس المتوسط».
- **خصم فاتورة الشراء (تدقيق، بلا تغيير):** يُوزَّع على كلفة الأسطر (IAS 2.11) بلا ساق 4316 (purchase_dao.dart ح-1).

**قرار 27 (العربون):** سند قبض على حساب عميل بلا فاتورة يعمل (PTY-DEP-001): الرصيد دائن، الخزنة ↑، قيد متوازن، يظهر بكشف الحساب، لا أثر على المشتريات/المبيعات/المخزون، وفاتورة آجلة لاحقة تُقاصّ تلقائياً من الرصيد (لا تخصيص سند↔فاتورة؛ حالة الفاتورة تبقى «غير مسددة» والمقاصة على مستوى رصيد العميل). السند النقدي يتطلب وردية مفتوحة. لا عيب جديد (أعلى رقم قائم DEFECT-031).

---

## الترقيم التسلسلي — قرار المحاسب 28 (2026-11-14) — انظر numbering_audit.md

**أُصلحت بلا تغيير مخطط** (اختبارات `[NUM-001..013,020,030]` في test/qa_e2e/numbering_serial_test.dart): قيود اليومية (قفل PG + بذرة رقمية)، أوامر البيع/الشراء/التصنيع، عروض الأسعار، التحويلات `TRF-`، سندات الإدخال/الإخراج على الخادم، طلبات التوريد، تذاكر المطبخ، وختم رقم بيع العميل (المطبوع = المخزَّن).

### DEFECT-032 — فاتورة الشراء بلا رقم تسلسلي داخلي عند إدخال رقم المورد (S2 · NUM-PUR)
- **الخطوات:** إنشاء فاتورة شراء بـ`supplierInvoiceNumber = 'A-1'` ← رقم المورد كان يُحفظ في `invoice_number`.
- **المتوقع (قرار 28):** رقم تسلسلي داخلي لكل فاتورة شراء ورقم المورد في `supplier_invoice_number`.
- **الحالة:** مُصلَح — بانتظار إعادة اختبار. الإنشاء يولّد `PINV-n` دائماً؛ رقم المورد مخزَّن منفصلاً. مرجع المورد المكرر مسموح بتحذير API.

### DEFECT-033 — رقم الجهاز ≠ رقم الخادم عند تصادم أجهزة الفرع الواحد، وفي سندات الخزينة (S2 · NUM-R6)
- **الخطوات:** جهازان عميلان غير متصلين لفرعٍ واحد يصدر كلٌّ منهما رقماً محلياً أولياً متشابهاً.
- **السبب:** لا يميّز الرقم الأصلي بين المحطتين؛ والخادم يعيد ترقيم التصادم، بينما سندات الخزينة لا ترسل رقم الجهاز.
- **الإصلاح:** كل عميل مسجّل يختم رقمه بـ`<BRANCH>-T<terminalId>-<PREFIX>-<n>` (مثال `CAI-T7-POS-1`) ويحتفظ بعدّاده المحلي؛ عميل غير مسجّل يبقي سقوط `CLT<ip>-`، والخادم/الجهاز المستقل يحتفظان بصيغتهما القديمة. ترسل سندات الخزينة رقمها ويحتفظ به الخادم ما لم يكن محجوزاً؛ وتتبنّى المزامنة أي رقم أعيد تخصيصه حتى تكون إعادة الطباعة مطابقة للمخزّن.
- **الحالة:** مُصلَح — بانتظار إعادة اختبار. اجتاز HTTP E2E على PostgreSQL (40 اختباراً، ومنها J10.3 بجهازين منطقيين وتطابق المطبوع/المخزَّن)؛ الاختبار الواقعي على هاتفين غير متصلين لم يُنفّذ.

### DEFECT-034 — `payment_allocations.payment_number` طابع زمني (S3 · NUM-PAY)
- **الحالة:** مُصلَح — بانتظار إعادة اختبار (Sol، 2026-11-18). كان `PAY<millis>` غير تسلسلي في شاشة الصرف والحوارين؛ لا تغيير لرقم سند الخزينة `PMT-n` ولا للأرقام التاريخية.
- **الإصلاح:** [payment_numbering.dart](<../../lib/data/repositories/payment_numbering.dart>) يستعمل مُخصِّص الوثائق القائم و`document_sequences` لكل بادئة فرع/محطة (`PAY-n` أو `<BRANCH>-T<terminalId>-PAY-n`). بذرة أكبر لاحقة تسلسلية مع تجاهل الطوابع الزمنية القديمة، وحارس تصادم. تخصيص رقم التوزيع وإدراجه في معاملة واحدة في الشاشة؛ الحواران يحجزان رقم العرض/الطباعة من المصدر نفسه.
- **التحقق:** [payment_numbering_regression_test.dart](<../../test/qa_e2e/payment_numbering_regression_test.dart>) فشل أولاً مرتين على صيغة الطابع، ثم نجح الاختباران مع حارس الحجم (3/3)؛ [سجل النجاح](<D:/qa/logs/sol_payment_green2.log>). لا تغيير مخطط ولا رفع لسقف الحجم.
### DEFECT-035 — نقاط الولاء بلا قيد محاسبي ولا استبدال؛ المرتجع بعد الصرف لا يعيد النقاط (S2 · LOY-REDEEM)
- **الفعلي:** النقاط تُكسب بلا أيّ قيد (الحساب 2136 مُنشأ وغير مستعمل)، ولا استبدال في POS، وقيد المرتجع/الإلغاء لا يعرف خصم النقاط فيبقى التزام الولاء وإيراد المبيعات غير متطابقين.
- **الإصلاح (قرار المحاسب: خصم قبل الضريبة):** الاستبدال خصم فاتورة قبل الضريبة ذرّي مع الفاتورة (pplyLoyaltyRedeem)، مدينه 2136 بدل 4212 في المحرّكين؛ الكسب مدين 4213 (جديد، إيراد مؤجل) / دائن 2136؛ المرتجع يردّ المال بقدر المدفوع مالاً ويعيد حصة النقاط (everse_redeem) مع دائن 2136 ومردودات أكبر بالقيمة نفسها؛ الإلغاء يعيد كل النقاط. اختبارات: test/qa_e2e/loyalty_redeem_test.dart.
- **الحالة:** مُصلَح — بانتظار إعادة اختبار. **متبقٍّ (خارج النطاق):** انتهاء 12 شهراً FIFO، تعليق نقاط الآجل حتى السداد، تقارير الولاء، خصم الناقص من مبلغ الرد (1-و)، أساس الكسب (1-أ).

### DEFECT-036 — خصم قيمة عجز النقاط من الرد لا يصل مسارَي المرتجع السريع وAPI (S3 · LOY-RET-SHORT)
- **الفعلي:** `processSalesReturn` (standalone/الخادم) يخصم قيمة عجز النقاط من الرد ويقيّدها دائنةً على 4213 (المذكّرة 1-و). أمّا مرتجع العميل المُرسَل عبر `/api/sales/return` (يمرّ بـ`createSalesInvoice` بنوع `return`) والمرتجع السريع، فما زال العكسُ فيهما يُقصّ ويُسجَّل العجز في الملاحظة فقط (بلا خصم من الرد)؛ ولذلك عُطّلت المعاينة في وضع العميل عمداً حتى لا تَعِد بغير ما يُنفَّذ.
- **المقترح:** يحسب الخادم `loyaltyShortfallValue` من دفتره داخل معاملة المرتجع (لا من حمولة العميل)، ويخصمه في فرع `return` من `createSalesInvoice` (النقد ← البنك ← الذمّة) مع سطر 4213 في `autoPostSalesReturn`.
- **الحالة — استكمال Sol، 2026-11-18:** مُصلَح — بانتظار إعادة اختبار حيّ. رُفع حظر قاعدة البيانات لهذه المهمة. [created_return_loyalty.dart](<../../lib/data/database/created_return_loyalty.dart>) يحسب العجز من دفتر الخادم قبل حركة الخزنة/الذمّة داخل معاملة الإنشاء (نقد ← بنك ← ذمّة)، ويعيد النقاط المستخدمة ويعكس المكتسبة. يقرأ القيد المؤجل للـAPI العجز وقيمة النقاط المعادة من الحدث المحفوظ؛ لا يقبل عجزاً من العميل ولا يعيد حسابه بعد العكس. لا تغيير للتكلفة أو المخطط.
- **التحقق:** [return_api_loyalty_regression_test.dart](<../../test/qa_e2e/return_api_loyalty_regression_test.dart>) فشل أولاً بأربعة ردود `100` بدل `20/0`، ثم اجتازت الحسابات والمسار المباشر `/api/sales/return` مع إعادة النقاط المستخدمة ومنع تكرار الصرف. تفاصيل النقاط والإيصال فشلت أولاً أيضاً، ثم نجحت مع انحدار 037 وحارس الحجم (`11/11`، [السجل](<D:/qa/logs/sol_loyalty_receipt_green1.log>)). نتائج الفحوص الأوسع وHTTP وحدودها في [تقرير Sol](<sol_payment_loyalty_report.md>).
- **التحقق النهائي (2026-11-18، استكمال):** `tool/pg/run_http_e2e.ps1` على `127.0.0.1:55432` اجتاز كامل مجموعة `test/http_e2e/` (`+60: All tests passed`، EXIT=0، [السجل](<D:/qa/logs/http_e2e_20261118_140612.log>))، بما فيها J8.5 (ردّ 181 مطابق للإيصال بربط حدث المرتجع بالـGID لا بمعرّف الفاتورة المحلي). J11 أُعيد منفرداً عبر `run_http_file.ps1 -Name j11_delta_pull_http_test.dart`: `+5: All tests passed`، EXIT=0 ([السجل](<D:/qa/logs/http_j11_delta_pull_http_test.dart.log>)). المتأثرة + `test/structural` + حارسا الصلاحيات + `printing_characterization`: `+1035 All tests passed` ([السجل](<D:/qa/logs/cont_affected.log>)). `flutter analyze lib`: ملاحظتا `use_build_context_synchronously` المعروفتان فقط ([السجل](<D:/qa/logs/cont_analyze.log>)). لم يُجرَّب هاتف ولا طابعة فعلية.
### DEFECT-037 — إيصال المرتجع المطبوع لا يعكس خصم نقاط الولاء (S4 · LOY-RET-SHORT)
- **الحالة:** مُصلَح — بانتظار إعادة اختبار (Sol، 2026-11-18). كان `getSalesReturnPrintData` يعيد تقسيم الرد قبل خصم العجز.
- **الإصلاح:** [return_receipt_loyalty.dart](<../../lib/data/repositories/return_receipt_loyalty.dart>) يقرأ الوسم `|sf=نقاط:قيمة|` من حركة `reverse` المحفوظة لحدث المرتجع (`loy-rev-ret-<SRET>`) ويطبق `withLoyaltyShortfall` نفسها، دون إعادة حساب من الرصيد الحالي. يستخرج رقم SRET من حركة الولاء أيضاً حين يُخصم الرد كله فلا توجد حركة خزنة. استعلامات الطباعة الاختيارية محمية بـSAVEPOINT عبر `runNonFatal`.
- **التحقق:** [return_receipt_loyalty_regression_test.dart](<../../test/qa_e2e/return_receipt_loyalty_regression_test.dart>) فشل أولاً في رصيدَي 200 و0 (طبع 100 بدلاً من 20 و0) ونجحت حالة الرصيد الكافي؛ ثم نجحت الحالات الثلاث مع اختبارات الولاء والمرتجعات المتأثرة (64/64)، [السجل](<D:/qa/logs/sol_receipt_green.log>). كانت هذه نتيجة الجولة الأولى لتصحيح مبلغ الإيصال فقط. في الاستكمال أُصلح DEFECT-036 أيضاً؛ يقرأ الإيصال مبالغ مستند API المحفوظ، ويعرض نقاط الأصل المكتسبة/المستخدمة، والمعكوسة/المعادة، وقيمها وعجزها عبر ملاحظات القالب والمولّد الاحتياطي. ينتظر العميل سحب صفوف الخادم قبل الطباعة بدلاً من الاعتماد على معاينته المحلية.

## التحقق على PostgreSQL 18.4 — 2026-11-14

### DEFECT-038 — ابتلاع خطأ lookup في الولاء يسمّم معاملة PG الخارجية (S2 · PG-TX-LOYALTY · مُصلَح — بانتظار إعادة اختبار)
- **البيئة:** `AppDatabase` الحقيقي عبر `drift_postgres 1.3.1` و`postgres 3.5.9` على `PostgreSQL 18.4`, `127.0.0.1:55432`، قاعدة اختبار جديدة فقط. أعلى رقم قبل الإلحاق كان `DEFECT-037`؛ لم يُعدّل `lib/`.
- **الخطوات:** بذر الحسابات وصنف وعميل وبرنامج ولاء نشط، وحفظ بيعة حقيقية. فتح `db.transaction`، ثم حقن فشل SQL عند lookup بإعادة تسمية `loyalty_transactions` داخل المعاملة نفسها، واستدعاء `awardLoyaltyForSale`، ثم محاولة كتابة إعداد آخر. إعادة التسمية حقن اختبار داخل قاعدة مؤقتة وتُرجَع مع المعاملة، وليست ادعاءً بأن جدولاً مفقوداً يوجد في كل تنصيب سليم.
- **المتوقع:** إما حصر SQL الاختياري داخل SAVEPOINT وإكمال المعاملة الخارجية، أو تمرير الخطأ الأصلي بوضوح وإرجاع العملية؛ لا إرجاع نجاح من الدالة مع اتصال مسموم. الاختبار يثبت عقد الاستمرار الذي يفترضه الـ`catch` الحالي.
- **الفعلي:** الدالة تسجل `[LOYALTY] award failed ... 42P01: relation "loyalty_transactions" does not exist` وتعود بلا رمي، ثم تفشل الكتابة التالية بـ`25P02: current transaction is aborted, commands ignored until end of transaction block`. أثره: عملية مالية PG محيطة بكتابة الولاء قد تفشل لاحقاً بخطأ ثانوي لا بالسبب الأصلي.
- **الدليل:** [numbering_tx_pg_test.dart:306–338](<../../test/pg_e2e/numbering_tx_pg_test.dart#L306-L338>)، الاختبار `[DEFECT-038] loyalty optional lookup SQL failure must not poison enclosing application transaction`؛ [سجل الجولة الأولى:8413–8469](<D:/qa/logs/pg_needs_postgres_20261114_211538_469_readable.log#L8413-L8469>) و[إعادة التحقق النهائية:8463–8465](<D:/qa/logs/pg_needs_postgres_20261114_214248_498_readable.log#L8463-L8465>)؛ كانت نتيجة ملف المعاملات النهائي `12 passed / 1 failed`، والإخفاق هذا العيب وحده. لم يُخفّف التأكيد ولم يُضف `skip`؛ يمكن تشغيل الاختبار وإبقاء إخفاقه مرئياً.
- **السبب الجذري المرجّح:** [loyalty_flow_dao.dart:205–223](<../../lib/data/database/daos/loyalty_flow_dao.dart#L205-L223>) يجري `isCashCustomer`, `activeLoyaltyProgramOrdered`, `_loyaltyGidExists` قبل `transaction()` الداخلي؛ [السطران 248–249](<../../lib/data/database/daos/loyalty_flow_dao.dart#L248-L249>) يبتلعان كل الأخطاء. lookup الفاشل في [السطر 132–136](<../../lib/data/database/daos/loyalty_flow_dao.dart#L132-L136>) ليس محمياً بنقطة حفظ.
- **الإصلاح المقترح للمنتج خارج نطاق جلسة الرصد الأصلية:** ضم كامل مسار SQL القابل للفشل إلى SAVEPOINT، أو إعادة رمي الاستثناء الأصلي؛ إعادة اختبار المسارين: استمرار الاختياري أو فشل واضح بلا أي أثر جزئي.
- **تنفيذ الإصلاح — 2026-11-14:** كامل الكسب، بما فيه lookup، داخل [runNonFatal](<../../lib/data/database/non_fatal_transaction.dart>)؛ الالتقاط بعد الرجوع إلى SAVEPOINT. الفشل يُسجَّل بتحذير و[ملاحظة مراجعة يدوية](<../../lib/data/database/loyalty_award_repair.dart>) في `failed_autoposts` بمرجع `loyalty_earn`. الاستبدال وعكس المرتجع/الإلغاء عمليات التزام وردّ مالي، ففشلها ينتشر ويُرجع المستند؛ ونُقل خطاف الولاء إلى معاملة إنشاء الفاتورة نفسها لحماية الاستدعاء المباشر بلا معاملة من المستدعي؛ تحرير المعلّق وكتابة كل دفعة انتهاء كانا محميَّين أصلاً بمعاملة متداخلة. أُحيط مدخل الانتهاء الآمن أيضاً بمعاملة لحماية القراءات السابقة للدفعات. الاختبار الأصلي لم يُخفَّف؛ التغطية المضافة في [اختبارات PG](<../../test/pg_e2e/non_fatal_steps_pg_test.dart>) و[اختبار SQLite](<../../test/qa_e2e/non_fatal_transaction_test.dart>). النتائج وحدود التدقيق في [تقرير الإصلاح](<defect038_fix_report.md>).

### DEFECT-039 — رسالة `totals_mismatch` في API مشوّهة الترميز (S4 · API-I18N · مُصلَح — بانتظار إعادة اختبار، غير خاص بـPG)
- **الخطوات:** على `AppDatabase` PG الحقيقي، إرسال `POST /api/sales` بمصفوفة `items: []` وإجمالي موجب (`100`) إلى `ApiSalesHandler`؛ قراءة جسم الرد `422`.
- **المتوقع:** رفض `totals_mismatch` برسالة عربية مقروءة تشرح إعادة معاينة السلة. **الفعلي:** الكود والحالة صحيحان، لكن `message` يبدأ بـ`ØªØºÙŠØ±Øª Ø£Ø³Ø¹Ø§Ø±` بدلاً من العربية؛ هذا عيب نص API عام ظهر أثناء PG، لا خللاً في لهجة SQL أو في صحة رفض البيع.
- **الدليل:** [server_numbering_pg_test.dart:69–76](<../../test/pg_e2e/server_numbering_pg_test.dart#L69-L76>) يطبع الجسم الفعلي ويتحقق من كود الرفض؛ [الرد المسجل:24412](<D:/qa/logs/pg_needs_postgres_20261114_211538_469_readable.log#L24412>). ليس سبب إخفاق الترقيم في الجولة الأولى؛ ذلك الإخفاق كان تجهيز فرع/مستودع وقد صُحّح. لم يُضف `skip` أو يُعدّل `lib/`.
- **السبب الجذري المثبت:** النص الحرفي نفسه مشوّه في [api_sales_post_support.dart:203](<../../lib/services/api/api_sales_post_support.dart#L203>)، وليس charset قاعدة البيانات. صُحح المصدر العربي فقط، وأُضيف تأكيد الرسالة العربية الكاملة إلى [اختبار API القائم](<../../test/pg_e2e/server_numbering_pg_test.dart>). `json.encode` و`application/json` لم يتغيرا، والتأكيد المالي على `422 totals_mismatch` باقٍ.

## تدقيق SAVEPOINT — 2026-11-14

أعلى رقم قبل الإلحاق `DEFECT-039`. مواضع كل حالة، المخاطر والحدود في [جدول التدقيق](<defect038_fix_report.md>)؛ النسخ السابقة للتعديل تحت `D:\qa\backup-defect038`.

### DEFECT-040 — lookup الإيصال وطلب الاعتماد الاختياري قد يسمّمان معاملة المستند (S2 · PG-TX-DOCUMENT · مُصلَح — بانتظار إعادة اختبار)
- **المواضع:** [lookup إيصال المرتجع](<../../lib/data/repositories/returns_repository_impl.dart>)، [طلب الاعتماد](<../../lib/data/database/daos/accounting_autopost_cash_sale_dao.dart>)، وlookup فرع البيع في [DAO](<../../lib/data/database/daos/sales_mutations_dao.dart>) و[orchestrator](<../../lib/data/repositories/sales_transaction_orchestrator.dart>).
- **الإصلاح:** SAVEPOINT قبل SQL الاختياري والتقاط خارجه. اختبار المرتجع الجديد يخفي جدول حركة الخزينة وقت lookup الإيصال الاختياري ويؤكد استمرار الرد والمخزون والمعاملة. تدقيق hash الفواتير يستخدم `changedBy: 0` الذي يتخطى الكتابة في `logFieldChange`؛ لذلك لم تُبقَ أغلفة افتراضية لا حاجة لها حوله.

### DEFECT-041 — ابتلاع فشل قفل المستند أو تحرير حجز المخزون يتيح نجاحاً غير متكامل (S2 · DOC-STOCK-INTEGRITY · مُصلَح — بانتظار إعادة اختبار)
- **المواضع:** قفل البيع النقدي في [cash autopost](<../../lib/data/database/daos/accounting_autopost_cash_sale_dao.dart>)، قفل البيع الآجل والشراء في [document autopost](<../../lib/data/database/daos/accounting_autopost_documents_dao.dart>)، تحرير حجز أمر البيع عند الإلغاء والتحويل في [sales_orders_dao.dart](<../../lib/data/database/daos/sales_orders_dao.dart>)، وقيد السند المخزني في [API](<../../lib/services/api/data/api_data_inventory.dart>).
- **الإصلاح:** أخطاء النزاهة تنتشر لتُرجع المعاملة؛ لا SAVEPOINT اختياري يسمح ببقاء حركة ناقصة.

### DEFECT-042 — كتابة نشاط الوردية أو sync الخزينة الاختياري داخل معاملة مالية بلا SAVEPOINT (S2 · PG-TX-TREASURY · مُصلَح — بانتظار إعادة اختبار)
- **المواضع:** [نشاط الوردية والتحقق من حسابات الفتح](<../../lib/data/database/daos/treasury_shift_dao.dart>)، [sync تصفير الخزنة](<../../lib/data/database/daos/treasury_shift_close_safes_dao.dart>)، [sync سند القبض/الصرف](<../../lib/data/database/daos/treasury_voucher_dao.dart>)، وتعافي فتح الوردية في [M1 API](<../../lib/services/api/data/api_data_m1_pos_shifts.dart>).
- **الإصلاح:** نشاط/sync اختياري مع SAVEPOINT؛ فحص الحسابات الإلزامية ينتشر؛ محاولة فتح M1 داخل معاملة متداخلة قبل كتابة نتيجة الفشل. اختبار PG الجديد يحقن SQL في `activity_logs` داخل معاملة الإقفال الخارجية ويؤكد إتمامها.

### DEFECT-043 — حلقة sync/import تبتلع SQL وتستمر داخل معاملة PG مسمومة (S2 · PG-TX-SYNC · مُصلَح — بانتظار إعادة اختبار)
- **المواضع:** [offline fallback](<../../lib/services/offline_fallback_sync_service.dart>)، [delta pull](<../../lib/services/delta_pull_service.dart>)، [role-permission sync](<../../lib/services/sync/strategies/role_permission_sync_strategy.dart>)، [purchase sync](<../../lib/services/sync/strategies/purchase_sync_strategy.dart>)، و[استيراد الحسابات](<../../lib/services/coa_management_service.dart>).
- **الإصلاح:** SAVEPOINT لكل صف قابل للتجاوز. في purchase sync يُعاد رمي الخطأ داخل معاملته حتى لا يثبت نصف مستند.

### DEFECT-044 — الإصلاحات الاختيارية وتهيئة التصنيع قد تترك المعاملة الأم مسمومة (S2 · PG-TX-REPAIR · مُصلَح — بانتظار إعادة اختبار)
- **المواضع:** [opening stock posting](<../../lib/data/database/daos/inventory_dao.dart>)، [إنشاء/إعادة ضبط mapping الحسابات](<../../lib/data/database/daos/accounting_dao_writes.dart>)، [party COA repair](<../../lib/data/database/daos/party_coa_repair_dao.dart>)، [party COA الاختياري](<../../lib/data/database/daos/parties_dao_ext.dart>)، [FK mapping](<../../lib/data/database/daos/fk_resolver_dao.dart>)، [فحص FTS](<../../lib/data/database/daos/product_crud_dao.dart>)، [DDL التصنيع](<../../lib/data/database/daos/manufacturing_v180_dao.dart>)، و[فحص أمان remap بضاعة بالطريق](<../../lib/data/database/database_startup_data_repairs.dart>).
- **الإصلاح:** SAVEPOINT عند التجاوز؛ فحص FTS يعيد `false` مباشرةً على PG بدل استعلام `sqlite_master`. لم تتغير تعريفات الجداول أو عبارات DDL نفسها.

### DEFECT-045 — lookup فرع الشراء يبتلع SQL داخل معاملة الفاتورة (S2 · PG-TX-PURCHASE · مُصلَح — بانتظار إعادة اختبار)
- **الموضع:** [purchase_dao.dart:251–257](<../../lib/data/database/daos/purchase_dao.dart#L251-L257>)، `createPurchaseInvoice`.
- **إصلاح Sol — 2026-11-18:** الكتلة ملتزمة ونظيفة عند بدء الاستكمال؛ حُصر lookup الاختياري في `runNonFatal` (SAVEPOINT والتقاط خارجه)، مع بقاء الفرع `null` عند فشله، ودون تغيير أي عمل شراء إلزامي أو منطق المتوسط المرجّح.
- **التحقق:** [sol_purchase_seed_pg_test.dart](<../../test/pg_e2e/sol_purchase_seed_pg_test.dart>) يحقن SQL حقيقياً يفشل فقط عند lookup، لا Dart exception ولا بديل وهمي لقاعدة البيانات. أحمر بـ`25P02` ثم أخضر مع تأكيد الفاتورة والمخزون ومتوسط التكلفة ورصيد المورد واتزان القيود واستمرار كتابة المعاملة الأم؛ [الأحمر](<D:/qa/logs/sol_purchase_seed_red3.log>) و[الأخضر](<D:/qa/logs/sol_purchase_seed_green2.log>).

### DEFECT-046 — تنظيف بذور client يبتلع 11 فشلاً داخل معاملة واحدة (S3 · PG-TX-CLIENT-SEED · مُصلَح — بانتظار إعادة اختبار)
- **المواضع:** [database_seeder.dart](<../../lib/data/database/database_seeder.dart>)، من [first-sync العميل](<../../lib/services/sync/client_first_sync_service.dart#L100>).
- **إصلاح Sol — 2026-11-18:** حُفظ العقد القائم المتسامح مع تبعيات FK: كل خطوة من الإحدى عشرة داخل SAVEPOINT مستقل، والناجح منها داخل المعاملة الأم نفسها. لا ادعاء تنظيف كامل عند وجود بذور محمية؛ صُححت الوثيقة ورسالة الإتمام المتناقضتان. لم تتغير شروط الحذف أو ترتيب الخطوات أو علم اكتمال المزامنة.
- **التحقق:** [sol_purchase_seed_pg_test.dart](<../../test/pg_e2e/sol_purchase_seed_pg_test.dart>) يفشل أولاً بـ`25P02` بعد حقن `23503` في حذف مبكر، ثم ينجح ببقاء الصف المحمي وحذف الفئة والإعدادات المستقلة واستمرار كتابة المعاملة الأم، مع تبعيات FK حقيقية على المخزن والفرع؛ [الأحمر](<D:/qa/logs/sol_purchase_seed_red3.log>) و[الأخضر](<D:/qa/logs/sol_purchase_seed_green2.log>). أُضيف أيضاً اختبار رجوع التنظيف الناجح عند فشل المعاملة المحيطة؛ نتيجته النهائية في [التقرير](<sol_payment_loyalty_report.md>).

### DEFECT-047 — بطاقات تحميل المنتجات تُنتج RenderFlex overflow بمقدار 3px يميناً (S4 · UI-OVERFLOW · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** السبب: `Row` بعرضَي 50+30 ثابتَين داخل بطاقة أضيق. الإصلاح: `Flexible` نسبي في `product_card_shimmer.dart`. الاختبار: `test/widget/pos_picpos/picpos_pos_real_font_layout_test.dart` (عروض 88–190 × RTL/LTR × فاتح/داكن بخط Cairo الحقيقي).
- **الموضع:** [product_card_shimmer.dart:47](<../../lib/presentation/pos/widgets/product_card_shimmer.dart#L47>) (`Row`).
- **الدليل:** يظهر في كل رحلة تفتح شاشة البيع السريع (J1–J10، ‏18–36 تقريراً لكل تشغيل عند 1600×900 و1366×768). لقطات: `D:\qa\visual\final1\J1\`. يُفشل J1 وفق شرط «أي overflow = فشل».
- **الخطر:** أشرطة تحذير في debug، وقص بصري في release لحظة التحميل.

### DEFECT-048 — صف الأزرار المصغّرة في لوحة الدفع (`_MiniAction`) يتجاوز بـ1px للأسفل (S4 · UI-OVERFLOW · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** السبب: عمود أيقونة+تسمية بارتفاع ثابت أقصر من محتوى Cairo بـ1px. الإصلاح: `FittedBox(scaleDown)` في `_MiniAction` و`_Action` (يعالج أيضاً «…استب» المقطوعة). الاختبار: نفس ملف 047 (لوحة الدفع 456/662).
- **الموضع:** [picpos_payment_panel_buttons.dart:34](<../../lib/presentation/pos_picpos/widgets/picpos_payment_panel_buttons.dart#L34>) (`Column` أيقونة فوق تسمية).
- **الدليل:** 5–10 تقارير في كل رحلة بيع عند 1600×900 و1366×768 (صف «مصاريف/الدرج/معلقة/تعليق/فواتير»).

### DEFECT-049 — نموذج فاتورة المشتريات: ست خانات رأس + حقل المورد + لوحة السداد تتجاوز (2px و7px و8px) (S3 · UI-OVERFLOW · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** السبب: خلايا ترويسة النموذج بارتفاع 64 ثابت أقصر من محتوى Cairo (حقل 2px، المورد 7px). الإصلاح: 72 في `picpos_invoice_form.dart`. الاختبار: `test/widget/picpos_invoice_form_real_font_overflow_test.dart` (مبيعات/مشتريات × 3 مقاسات × اتجاه × ثيم؛ يفشل بـ64 ويمرّ بـ72). لم يُعاد إنتاج فيض لوحة السداد 8px في الاختبار — يُراجع بالرحلة المرئية.
- **المواضع:** [picpos_invoice_form.dart:1132](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L1132>) (×6 · 2px أسفل)، [picpos_invoice_form.dart:1015](<../../lib/presentation/invoice_form_picpos/picpos_invoice_form.dart#L1015>) (7px)، [picpos_invoice_money.dart:245](<../../lib/presentation/invoice_form_picpos/picpos_invoice_money.dart#L245>) (8px).
- **الدليل:** لقطة `D:\qa\visual\probe7\J6\09_bonus_line_zero_cost.png` (أشرطة تجاوز صفراء/سوداء على خانات «الفرع/المخزن/مركز التكلفة/حساب المشتريات/التاريخ/رقم الفاتورة/المورد» وعلى أسفل لوحة السداد) عند 1600×900.

### DEFECT-050 — واجهة PicPos بالإنجليزية (LTR) عند 1366×768: تجاوز 22px وترتيب أعمدة معكوس وتسميات مقطوعة ونص غير مترجم (S3 · I18N-LAYOUT · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** السبب الجذري: `Directionality(textDirection: TextDirection.rtl)` ثابتة في شاشة البيع السريع ولوحة الدفع وحواراتها (16 موضعاً في `pos_picpos`) فتبقى الأعمدة RTL والحذف في بداية النص. الإصلاح: الاتجاه المحيط `Directionality.of(context)`؛ تسمية الترويسة مرنة؛ ترويسات الجدول `FittedBox` بسطر واحد. الاختبار: مجموعة DEFECT-050 في `picpos_pos_real_font_layout_test.dart` (ترتيب الأعمدة، «Warehouse»، لا كسر منتصف الكلمة). «المستودع»: المفتاح موجود في en.json والعرض العربي كان بسبب RTL/اللقطة — يُتحقق بالرحلة المرئية.
- **الأدلة (لقطات):** `D:\qa\visual\probe7\J10\04_en_ltr_1366x768.png` و`06_en_ltr_1920x1080.png`.
  1. زر «Bookings» في الشريط العلوي: overflow بمقدار 22px يميناً — [picpos_invoice_header.dart:112](<../../lib/presentation/pos_picpos/widgets/picpos_invoice_header.dart#L112>).
  2. جدول السلة يبقى بترتيب RTL داخل واجهة LTR (Total · Discount · Price · Quantity · Material · M من اليسار)، وترويسات تنكسر وسط الكلمة («Discou/nt»، «Quantit/y»).
  3. أزرار «Exchange / Quick Return / Previous Invoice / Save F2» مقطوعة بعلامة «…» في بدايتها.
  4. تلميحات حقول البحث والباركود تظهر بنقاط الحذف في أولها («…Search for a product») وتقطع «Enter».
  5. تسمية «المستودع» في ترويسة الفاتورة تبقى عربية داخل واجهة إنجليزية.
- **وفي العربية عند 1366×768:** أزرار «استبدال/مرتجع/الفاتورة السابقة/حفظ» مقطوعة («استب…»)، وقيمة المستودع «المخزن الرئي…» — `03_ar_rtl_1366x768.png`.

### DEFECT-051 — بطاقات مؤشرات مركز التقارير تُقرّب مبالغ الدينار الأردني إلى عدد صحيح (S3 · REPORT-NUMBER-FORMAT · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** السبب: `_money` يدوّر لعدد صحيح. الإصلاح: `NumberFormat` بعدد خانات العملة (3 للدينار) في `reports_picpos_cards.dart`. الاختبار: `reports_picpos_kpi_currency_test.dart` (1,200.000).
- **الموضع:** [reports_picpos_cards.dart:347](<../../lib/presentation/reports_picpos/screens/reports_picpos_cards.dart#L347>) — `_money` = `NumberFormat('#,##0').format(v.roundToDouble())`.
- **الدليل:** بعد بيعة نقدية واحدة 3.500 د.أ تعرض البطاقة «صافي مبيعات اليوم JOD 4» والربح 1.500 يظهر «2» (لقطة `D:\qa\visual\probe9\J8\06_reports_hub_after_sale.png`). بينما كل الشاشات الأخرى تعرض ثلاث منازل (3.500). اختبار J8 يحمل هذا التأكيد ويفشل به.
- **الخطر:** فرق ظاهر بين مركز التقارير والإقفال/الفواتير لعملة بثلاث منازل (الفلس) — قد يُقرأ خطأً محاسبياً.

### DEFECT-052 — حوار إغلاق الوردية: العنوان غير مرئي والحوار أبيض داخل واجهة داكنة (S4 · UI-CONTRAST · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** السبب: `backgroundColor: AppColors.card` (أبيض ثابت) وعنوان بلا لون فيصير أبيض على أبيض في الداكن. الإصلاح: `context.picposCard`/`picposText` والاتجاه المحيط. الاختبار: `test/widget/pos_picpos/picpos_ui_fix_dialogs_format_test.dart` (تباين العنوان > 4.5 وسطح داكن × RTL/LTR).
- **الموضع:** [picpos_cashier_closing_dialog.dart](<../../lib/presentation/shift_close_picpos/widgets/picpos_cashier_closing_dialog.dart>) (الرأس عند السطر ~185).
- **الدليل:** `D:\qa\visual\probe10\J7\08_after_close.png` و`05_closing_dialog.png` — الرأس يظهر فيه التاريخ والأيقونة فقط بلا نص «إغلاق الوردية»، والحوار بخلفية بيضاء بينما بقية الواجهة داكنة، وفي لقطة 05 شريط التمرير/الأزرار متداخلان مع حدود الحوار.

### DEFECT-053 — اتساق عرض العملة والأرقام (S4 · FORMAT · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** الإصلاح: حوارات الدفع/التقبيض/الإغلاق تستعمل `AppConstants.currencySymbol` (يتبع لغة الواجهة كالسلة)؛ سعر الوحدة في جدول السلة بخانات العملة؛ كمية معاينة الإيصال `plainQuantity` (1 لا 1.0)؛ معاينة إعدادات البيع السريع بأرقام لاتينية. الاختبارات: نفس ملف 052 + `picpos_pos_real_font_layout_test.dart`. مُحدَّث: `quick_sale_policy_screen_test.dart` (500 بدل ٥٠٠).
- «JOD 4.000» في حوارَي الدفع/المقبوض مقابل «د.أ» في السلة وإيصال المعاينة (`D:\qa\visual\probe3\J2\06_cash_tendering.png` و`09_receipt_preview.png`)؛ كمية «1.0» في سطر معاينة الإيصال بدل «1»؛ أرقام هندية «٣١٥٫٠٠» في المعاينة الحية لإعدادات البيع السريع بينما بقية الشاشة لاتينية (`D:\qa\visual\probe10\J9\07_quick_sale_policy_expanded.png`).
### DEFECT-054 — أول مزامنة كاملة لجهاز مُقترَن حديثاً تفشل بـFOREIGN KEY في `user_branch_access` (S2 · HTTP-FIRST-SYNC · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** مصدر الفشل: `UserBranchAccessSyncStrategy.syncFromJson` يُدرج صفوفاً لمستخدم/فرع غير موجودَين محلياً بعد. الإصلاح: تخطّي الصفوف المعلّقة مع تحذير في السجل (يُعاد سحبها بعد الدخول عبر `_defaultFetchUserBranchAccess`). الاختبار: `test/services/sync/user_branch_access_sync_strategy_test.dart` (DEFECT-054) + `j00_first_sync_http_test.dart` (بلا shim).
- **الخطوات:** سيرفر حقيقي (PG) + `ClientLinkService.pairDevice` ثم `connectAndSync` بلا حيلة الاختبار `fleetDefectShim` (`test/http_e2e/j00_first_sync_http_test.dart`).
- **المتوقع:** المزامنة الأولى تنجح (`ClientLinkOutcome.synced`).
- **الفعلي:** `syncFailed: fullSync failed: فشلت مزامنة 1 جدولاً`؛ السطر `[Sync] Error syncing table user_branch_access: SqliteException(787): FOREIGN KEY constraint failed` — الصفوف تصل لمستخدمين لم يصلوا الجهاز بعد (المستخدمون يُسحبون بعد التحقق بالرمز فقط).
- **الدليل:** `D:\qa\logs\http_j00_first_sync_http_test.dart.log`.
- **السبب الجذري (فرضية):** `lib/services/api/routes/api_get_catalog.dart:202-209` يقيّد بالفرع فقط لا بمستخدمي الجهاز، و`user_branch_access_sync_strategy.dart` يُدرج بلا تخطٍّ عند غياب المستخدم (بخلاف `product_batches` المتخطّاة «no session token»). ملاحظة: F11.3 في الأسطول SQLite يختبر ما بعد الدخول فقط.

### DEFECT-055 — دور «مدير فرع» الافتراضي لا يملك `sales_return_create` فيُرفض مرتجعه بـ403 من الخادم (S2 · HTTP-RET-PERM · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** الإصلاح: منح `sales_return_create` لـ«كاشير متقدم» و«مدير فرع» في `role_grant_matrix.dart` و`database_seeder_permissions.dart` و`database_seeder_postgres.dart` (الترقية عبر بصمة المصفوفة `grantMissingDefaultsOnce`)؛ الكاشير الأساسي يبقى بموافقة مسؤول (X-Approval-Proof). الاختبار: `test/unit/role_grant_matrix_test.dart` + `j06_returns_http_test.dart` J6.0.
- **الخطوات:** مدير فرع (دور افتراضي، يملك `pos_return`/`pos_exchange`) يبيع ثم `processSalesReturn` من جهازه.
- **المتوقع:** يُنفَّذ المرتجع بلا منحة إضافية.
- **الفعلي:** `ServerRejectedException 403 {"error":"User #3 lacks permission: sales_return_create"}` — لا دور افتراضي يملك `sales_return_create` (grep في `lib/` لا يجد منحة بذرية).
- **الدليل:** `test/http_e2e/j06_returns_http_test.dart` J6.0، السجل `D:\qa\logs\http_j06_returns_http_test.dart.log`. مرتبط بـDEFECT-006 (الفحص المحلي `pos_return` مقابل `sales_return_create` في `api_sales_handler.dart:485`).
- **السبب الجذري (فرضية):** غياب `sales_return_create` من `role_grant_matrix.dart`/`database_seeder_permissions.dart` للأدوار التي تحمل `pos_return`.

### DEFECT-056 — بيع بخصم استبدال نقاط ولاء أثناء انقطاع الخادم يُقبل ويُحفظ محلياً فقط: لا طابور ولا خادم (S2 · HTTP-LOY-OFFLINE · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** الإصلاح: `submitSaleAwaitingVerdict(onlineOnly: true)` ينتظر الحكم دون نافذة الثواني الثلاث لبيع استبدال النقاط (`sale_server_verdict.dart`, `sales_transaction_orchestrator.dart`). الاختبار: `test/unit/sale_online_only_verdict_test.dart` + `j08_loyalty_http_test.dart` J8.3.
- **الخطوات:** الخادم متوقف، مدير يبيع مع `loyaltyRedeemValue=10` لعميل.
- **المتوقع:** رفض فوري `loyalty_requires_online` (لا حفظ ولا طابور).
- **الفعلي:** `SaleSuccess`، الطابور 0، فاتورة محلية جديدة، لا شيء على الخادم → فاتورة وهمية لا تصل أبداً.
- **الدليل:** `test/http_e2e/j08_loyalty_http_test.dart` J8.3، السجل `D:\qa\logs\http_j08_loyalty_http_test.dart.log`.
- **السبب الجذري (فرضية):** `lib/services/interceptor/cwi_core_support.dart:334-376` — نافذة الحكم 3 ثوانٍ؛ إعادة محاولات `ServerProxy` تتجاوزها فيمضي البيع محلياً، ثم يُبتلع استثناء `cwi_trading_sales.dart:87` (503 `loyalty_requires_online`) في `pending.catchError`.

### DEFECT-057 — نسخة الجهاز من فاتورة بيع مقبولة تحوي بنودها مضاعفة بعد delta pull، ومرتجعها يُردّ بنصف القيمة (S2 · HTTP-DUP-ITEMS · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** السبب: بند الخادم يصل بـglobal_id مختلف عن البند المحلي فيُضاف نسخة ثانية. الإصلاح: `DeltaPullReconcile.localSaleItemTwinId` + ذراع «natural-key» في `delta_pull_service._upsertRow` يتبنّى هوية الخادم على التوأم المحلي. الاختبار: `test/unit/delta_pull_reconcile_test.dart` (DEFECT-057) + J2b/J6.1.
- **الخطوات:** كاشير يبيع 2×A أونلاين ثم `deltaPull(['sales_invoices'])`.
- **المتوقع:** البنود المحلية = بنود الخادم (1).
- **الفعلي:** صفان محليان (`id=2` من الخادم + `id=1000000002` محلي) بنفس الكمية. وفي J6.1 مرتجع وحدة سعرها 100 يُخرج 50 فقط من الدرج (`safe_transactions` payment 50، قيد المرتجع 4211 مدين 50) بينما المخزون والتكلفة صحيحان.
- **الدليل:** J2b في `j01_04_sales_http_test.dart` وJ6.1 في `j06_returns_http_test.dart` (رسالة الفشل تطبع `localItems`/`serverItems`/`safe_tx`).
- **السبب الجذري (فرضية):** `lib/services/delta_pull_reconcile.dart:19-47` يعيد ربط الأب فقط (`remapParents`) ولا يدمج بند الخادم مع البند المحلي بـ`global_id` فيُضاف نسخة ثانية؛ والمرتجع يحسب على بنود مضاعفة (`returns_repository_impl.dart:175-228`).

### DEFECT-058 — بعد delta pull يبقى `getProductById` يُرجع المنتج القديم (كاش `_productByIdCache` لا يُبطَل) (S3 · HTTP-PRODUCT-CACHE · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** delta_pull_service._upsertRow يستدعي invalidateProductCache بعد تطبيق صف products (المسارَين: UPDATE في المكان وUPSERT). الاختبار: J11.3 أخضر في http_e2e.
- **الخطوات:** جهاز عدّل المنتج ب محلياً، الخادم عدّله لاحقاً، `deltaPull(['products'])`.
- **المتوقع:** `getProductById` يُرجع قيمة الخادم.
- **الفعلي:** صف SQLite الخام = «من الخادم» (نجح) لكن `getProductById` يُرجع القيمة القديمة المخبّأة.
- **الدليل:** J11.3 في `j11_delta_pull_http_test.dart` (التأكيدان منفصلان).
- **السبب الجذري (فرضية):** `product_crud_dao.dart:12,258` كاش على مستوى العملية، و`delta_pull_service.dart:1189` لا يستدعي `invalidateProductCache`. تحفظ: الكاش مشترك بين قواعد الخادم والعميل داخل عملية الاختبار الواحدة، فقد يضخّم الأثر.
### DEFECT-059 — نصوص مرئية بعلامات تنسيق خام أو اتجاه bidi خاطئ: «**مطفأ**» و«* *العميل» و«SINV-1# فاتورة» (S4 · UI-TEXT · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح (بانتظار إعادة اختبار):** الإصلاح: `boldMarkupSpans` يحوّل `**` إلى خط عريض؛ `SearchableDropdown` لا يضيف علامة إلزام ثانية وتسمية «العميل» بلا نجمة؛ `invoiceRefLtr` (يستعمل `ltrIsolate` الموجود) يعزل «#SINV-1» كوحدة LTR في معاينة الفاتورة السابقة ومحدّد/محرر المرتجع السريع. مفتاح en.json جديد: «أصنافُ الإرجاع — فاتورة {p0}». الاختبار: نفس ملف 052 + تحديث `quick_return_*_flow_test.dart`.
- **الدليل (لقطات):** (1) إعدادات البيع السريع ← الطباعة: نص تنبيه «الافتراضُ هنا **مطفأٌ**…» يظهر بنجمتين حرفيتين (D:\qa\visual\full1\J9\09_drawer_setting_off.png، مصدره حقل caveat في [quick_sale_policy.dart](<../../lib/domain/models/quick_sale_policy.dart>)). (2) حوار الدفع الآجل: تسمية «العميل» بعلامة الإلزام تظهر «* *العميل» بالنجمتين معكوستين قبل الكلمة (D:\qa\visual\full1\J4\06_credit_customer_picker.png). (3) عنوان معاينة الإيصال وحوار المرتجع: «فاتورة #SINV-1» تُعرض «SINV-1# فاتورة» لأن # في سياق RTL يلتصق بالرقم اللاتيني (D:\qa\visual\full1\J2\09_receipt_preview.png وJ5\05_return_lines_editor.png).
- **الخطر:** مظهر غير احترافي على إيصال المعاينة وشاشات الإعدادات؛ لا أثر على البيانات. يُعالَج بإزالة/تحويل علامات ** عند العرض ولف الأرقام اللاتينية بـ LRM/FSI.

### DEFECT-060 — الاستبدال على جهاز عميل يُرفض دائماً «بديل غير متوفّر» لأن الجهاز لا يعكس inventory_balances (S2 · EXCH-CLIENT-STOCK · مُصلَح — بانتظار إعادة اختبار)
- **الفعلي:** ExchangeRepositoryImpl._rejectIfReplacementUnavailable يقرأ inventory_balances المحلي؛ وضع client-isolated يتخطّى مزامنته (sync_service.dart:458) فغياب الصف = «صفر متاح» ويُرفض كل استبدال لصنف متتبَّع (وجده J6.2).
- **الإصلاح:** تخطّي الفحص المحلي في وضع العميل (الخادم مرجع المخزون) — exchange_repository_impl.dart. J6.2 أخضر؛ أُزيل شرط الاختبار المسبق الخاطئ (الجهاز يحوي inventory_balances).
- **ملاحظة:** 429 على /api/sync/pull في سجل J6.2 = حدّ 600 طلب/دقيقة لعنوان 127.0.0.1 الواحد المشترك بين كل أجهزة الحزام — أثر بيئة اختبار لا عيب منتج.
- **غير محقَّق:** أن الخادم يرفض البديل النافد في postSalesExchange.

### DEFECT-061 — تطبيق الكاشير لا يتيح البطاقة أو الآجل: مسار الدفع نقدي ثابت (S2 · PHONE-PAYMENT-CAPABILITY · مُصلَح — تأكّد على الهاتف)
- **تأكّد على الهاتف، ROUND 3 (2026-11-16، HEAD `cb34d952`):** الوسائل الست نُفّذت فعلياً؛ الكاشير الأساسي طلب اعتماد `pos_payment_credit` بالعربية ولم تُحفظ فاتورة الرفض، والمدير باع آجلاً ثم رُفض تجاوز الحد 25. Click بلا مرجع رُفض. [الإيصال](<D:/qa/phone3b/shots/click-receipt.png>)، [الرفض/الموافقة](<D:/qa/phone3b/shots/credit-basic-denied.png>)، [logcat](<D:/qa/phone3b/shots/credit-basic-denied-logcat.txt>)، [SQL النهائي](<D:/qa/phone3b/assert-sales-returns-final.txt>). قيود التغطية: الطباعة المادية واعتماد الآجل فعلياً لحساب الكاشير لم يُختبرا؛ موافقة مرتجع الكاشير نُفّذت بنجاح.
- **البيئة:** هاتف HONOR DNP-NX9، Android SDK 37، تطبيق `com.picpos.pos` debug `0.1.0+1` بُني من HEAD `fc0d059dd6ab27c1181102488604e07978ea2ca5`؛ خادم PG اختبار `127.0.0.1:55432/picpos_qa_phone`.
- **الخطوات:** إقران الكاشير والدخول بحساب `cashier`؛ فتح وردية؛ إضافة `Phone QA Milk`؛ «معاينة السعر» ثم «الدفع»؛ البحث عن اختيار بطاقة/آجل.
- **المتوقع وفق رحلة P2 المطلوبة:** اختيار وسيلة الدفع؛ الآجل للكاشير يُرفض بوضوح بـ`403 permission_denied:pos_payment_credit`، ويُتاح للمخول. **الفعلي:** «الدفع» يُكمل النقد مباشرة؛ لا اختيار للبطاقة أو العميل/الآجل؛ لم يُرسَل طلب آجل لذلك لم تُختبَر صلاحياته عبر الهاتف.
- **الدليل:** [السلة قبل الدفع](<D:/qa/phone/20261115_0947/P2-pos-cash-price-preview.png>) و[الإيصال النقدي](<D:/qa/phone/20261115_0947/P2-pos-payment-dialog.png>) و[SQL](<D:/qa/phone/20261115_0947/P3-after-drain-assertions.txt>) (`payment_method=cash`). [logcat:341](<D:/qa/phone/20261115_0947/P2-capability-logcat.txt#L341>) يثبت تشغيل `com.picpos.pos/.MainActivity`؛ لا سطر استثناء للميزة الغائبة، وليس هذا ادعاء انهيار.
- **فرضية السبب:** [sale_page.dart:982–1002](<mobile_pos/lib/screens/sale_page.dart#L982-L1002>) يبني `paid=total` و`paymentMethod='cash'` و`cashAmount=total` بلا محدد وسيلة دفع.

- **تنفيذ RC1 (2026-11-16):** [محدد الدفع](<mobile_pos/lib/screens/pos_payment_dialog.dart>) و[الحمولة](<mobile_pos/lib/sales/pos_payment.dart>) و[اعتماد المدير](<mobile_pos/lib/screens/pos_manager_approval.dart>) تدعم نقد/بطاقة/Click/تحويل/مختلط/آجل؛ غير النقدي يحتاج الخادم، والآجل عميلاً وحدّ ائتمان وموافقة عند غياب المنحة. الأجزاء البنكية تختار خزنة `bank` أو `click`. **إعادة الهاتف إلزامية:** الوسائل الست، إثبات الموافقة، المراجع، الشبكة، الإيصال وإقفال الوردية؛ لا هاتف موصول في هذه الجولة. الأدلة والحدود في [تقرير التنفيذ](<.agents/qa/phone_rc1_implementation_report.md>).

### DEFECT-062 — تبويب المرتجعات في تطبيق الكاشير واجهة معاينة فقط (S2 · PHONE-RETURN-CAPABILITY · مُصلَح — تأكّد على الهاتف)
- **تأكّد على الهاتف، ROUND 3:** الكاشير الأساسي رُفض ثم اعتمد المدير مرتجعَي 0.5 نقداً على `B1-T1-POS-1`، ورُفض التكرار بعد استنفاد الكمية؛ المدير نفّذ مرتجعاً كاملاً إلى الذمة على `B1-T1-POS-8`. ثلاث فواتير `SRET-1/2/3` فقط، تكلفة كل بند 6، وقيد عكس المخزون/COGS متوازن. [الموافقة](<D:/qa/phone3b/shots/return-basic-approval.png>)، [التكرار المرفوض](<D:/qa/phone3b/shots/return-repeated-result.png>)، [logcat](<D:/qa/phone3b/shots/return-repeated-result-logcat.txt>)، [SQL](<D:/qa/phone3b/assert-sales-returns-final.txt>). لم تُغيَّر تكلفة المنتج بين البيع والمرتجع؛ ثباتها بعد تغيّر المتوسط لم يُختبر.
- **البيئة:** نفس بناء الهاتف وPG في DEFECT-061.
- **الخطوات:** إتمام بيع نقدي حقيقي `POS-1`؛ فتح تبويب «المرتجعات» لمحاولة إرجاع البيع. **المتوقع وفق P2:** نموذج مرتجع ينفّذ الطلب للمستخدم المخول ويعكس المخزون والقيد؛ أو رفض صلاحية حقيقي لغير المخول.
- **الفعلي:** «قيد الإنشاء» و«هذه معاينة فقط؛ المرتجعات غير متاحة.»؛ لا نموذج ولا طلب مرتجع، وتغيير الدور لا يعالج شاشة placeholder ثابتة. لم يُدَّعَ اختبار مرتجع مدير على الهاتف.
- **الدليل:** [شاشة المرتجعات](<D:/qa/phone/20261115_0947/P2-pos-returns.png>)؛ [logcat:341](<D:/qa/phone/20261115_0947/P2-capability-logcat.txt#L341>) سطر تشغيل التطبيق، لا استثناء Flutter مرتبط لأن المسار غير منفذ أصلاً.
- **فرضية السبب:** [pos_shell.dart:72–79](<mobile_pos/lib/shell/pos_shell.dart#L72-L79>) يربط تبويب المرتجعات بـ`PlaceholderPage` بدلاً من مسار المرتجع الفعلي.

- **تنفيذ RC1 (2026-11-16):** [واجهة المرتجع](<mobile_pos/lib/screens/returns_page.dart>) و[مسار M1](<lib/services/api/routes/api_routes_m1_pos_returns.dart>) ينفذان البحث/الكميات/السبب والرد نقداً أو تخفيض الذمة، والخادم يحمي التكلفة والكمية. الكاشير الأساسي يحتاج موافقة مدير وفق DEFECT-073. لا رد بنكي في هذه الشاشة. **إعادة الهاتف إلزامية:** جزئي/كامل/متكرر، رفض غير المخوّل ثم الموافقة، التكلفة المجمدة والقيد والمخزون في SQL؛ لا تُعد اختبارات HTTP شهادة اختبار هاتف.

### DEFECT-063 — مبيعات هاتف الكاشير تُخزَّن بتكلفة صفر وتُرحَّل بلا COGS رغم تكلفة المخزن الموجبة (S1 · PHONE-SALE-COGS · مُصلَح — تأكّد على الهاتف)
- **البيئة:** `com.picpos.pos` debug `0.1.0+1` على HONOR SDK 37؛ APK من `fc0d059dd6ab27c1181102488604e07978ea2ca5`؛ خادم LAN الإنتاجي فوق `127.0.0.1:55432/picpos_qa_phone` داخل الحاضنة، بلا shim بيع. توجد تعديلات متزامنة من جلسات أخرى في كود الخادم، فلا يُدَّعى snapshot موحد ثابت.
- **الخطوات:** بذر `Phone QA Milk` متتبع مخزون، `products.cost_price=6`، رصيد افتتاحي 100 بتكلفة 6 عبر الخدمة؛ إقران الهاتف، دخول cashier، فتح وردية 100؛ بيع وحدة نقداً بقيمة 10 من الواجهة (`POS-1`). تكرر الأثر على `POS-2` online و`POS-3` offline ثم replay.
- **المتوقع:** تكلفة بند الفاتورة 6؛ قيد نقد/مبيعات 10، ومدين COGS 6/دائن مخزون 6 لكل بيع؛ الرصيد الكمي 97 بعد المبيعات الثلاث.
- **الفعلي:** الكمية نُقصت فعلاً إلى 97 ومتوسط تكلفة المخزن بقي 6، لكن `sales_invoice_items.cost_price=0` في الفواتير الثلاث، وكل قيد sale يحوي نقد 10/مبيعات 10 فقط. غياب COGS مقداره 18 إجمالاً يرفع الربح والمخزون الدفتري عن الصحيح. **توازن القيود نجح لكنه لا يثبت اكتمالها.**
- **الدليل:** [الإيصال](<D:/qa/phone/20261115_0947/P2-pos-payment-dialog.png>)؛ [استعلام التكلفة والقيود:1–25](<D:/qa/phone/20261115_0947/P2-cogs-investigation.txt#L1-L25>) يثبت تكلفة المنتج/المخزن 6، تكلفة البنود صفر، وعدم وجود سطور COGS/مخزون. [logcat:4](<D:/qa/phone/20261115_0947/P2-capability-logcat.txt#L4>) يثبت عملية `com.picpos.pos`؛ لا استثناء Flutter للخطأ المحاسبي الصامت.
- **فرضية السبب:** [api_sales_post_support.dart:182–195](<lib/services/api/api_sales_post_support.dart#L182-L195>) يعيّن `costPrice` من بيانات العميل أو صفر، لا من تكلفة الخادم؛ [api_routes_m1_pos.dart:287–304](<lib/services/api/routes/api_routes_m1_pos.dart#L287-L304>) يمرر `costPrice` فقط إن أرسله العميل. يلزم حل تكلفة موثوق بالخادم؛ لم يُعدل المنتج هنا.
- **الإصلاح (مُصلَح — بانتظار إعادة اختبار الهاتف):** السبب الجذري أن الخادم كان يأخذ تكلفة البند من جسم الطلب (افتراضي 0) فيعدّ `SalesMutationsDao` الصفر «تكلفة موجودة». الآن الخادم سلطة التكلفة: [server_sale_cost.dart](<lib/services/api/server_sale_cost.dart>) `serverSaleCostItems` يضبط تكلفة كل بند من بيانات الخادم (`products.cost_price` كما يفعل جانب البيع؛ 0 للخدمات/غير المتتبَّع؛ للمرتجع المرتبط بفاتورة: تكلفة البند الأصلي المجمَّدة بمتوسط مرجّح لتكرار الصنف، وإلا تكلفة المنتج) ويتجاهل `costPrice` من العميل (0/سالب/غير رقمي/فرق جوهري) مع سجل `API-SALE-COST client_cost_overridden`. مواضع الاستدعاء قبل `createSalesInvoice` مباشرة في [api_sales_handler.dart:319](<lib/services/api/api_sales_handler.dart#L319>) (POST /api/sales)، [:693](<lib/services/api/api_sales_handler.dart#L693>) (`/api/sales/return`)، [:1038](<lib/services/api/api_sales_handler.dart#L1038>) (ساق مرتجع الاستبدال)، [:1110](<lib/services/api/api_sales_handler.dart#L1110>) (ساق بيع الاستبدال)، و[api_sales_post_support.dart:189](<lib/services/api/api_sales_post_support.dart#L189>) يمرّر التكلفة المتعامَل معها لا بيانات العميل؛ والمسارات `/api/m1/pos/sales` تمرّ عبر `postSale` نفسه. [sales_mutations_dao.dart:403](<lib/data/database/daos/sales_mutations_dao.dart#L403>): المرتجع ذو اللقطة الصريحة (حتى 0) يبقى مجمَّداً ولا يُستبدل بمتوسط المنتج. اختبارات: `test/qa_e2e/server_sale_cost_test.dart` (15) وثابت COGS/المخزون `J12.6` في `test/http_e2e/j12_invariants_http_test.dart`. لم يُوحَّد التقييم (DEFECT-028 خارج النطاق).
- **تأكّد على الهاتف (الجولة 2، 2026-11-15 14:0x–14:55، HONOR، APK من HEAD `d36ce4d0`):** بيع نقدي متصل `POS-1` وبيعان offline→replay (`POS-3`، `POS-5`) وبيع متصل `POS-4`: كل `sales_invoice_items.cost_price=6`، وكل قيد sale يحوي مدين 5211 = 6 ودائن 1136 = 6 إضافة إلى نقد/مبيعات 10، ولا قيد غير متوازن، والمخزون يطابق حركات `stock_movements`. أيضاً بيعتا جهاز الحاضنة الثاني (أرسلتا `costPrice=0`) خُزّنتا بتكلفة 6. التأكيد: [assert_round2_cogs.sql](<tool/phone_e2e/assert_round2_cogs.sql>) `EXIT=0` ([الناتج](<D:/qa/phone2/assert_cogs_r2_final.txt>)). المرتجع المرتبط لم يُختبر على الهاتف (DEFECT-062).



### DEFECT-064 — مبيعات هاتف الكاشير تأخذ رقم `POS-n` من تسلسل الخادم لا `<BRANCH>-T<terminalId>-POS-n` (S3 · PHONE-NUM-FORMAT · مُصلَح — تأكّد على الهاتف)
- **تأكّد على الهاتف، ROUND 3، جهاز واحد:** الإيصالات المتصلة `B1-T1-POS-1..5`، والأوفلاين `B1-T1-POS-6` قبل الشبكة وبعد قتل التطبيق ثم التصريف، والمدير `B1-T1-POS-8` تطابق المخزن. لا `LOCAL-<hex>` ولا تكرار لفاتورة الأوفلاين؛ الرقم 7 خُصص لمحاولة الآجل المرفوضة. [إيصال الأوفلاين](<D:/qa/phone3b/shots/offline-receipt.png>)، [بعد القتل](<D:/qa/phone3b/shots/offline-after-kill.png>)، [logcat](<D:/qa/phone3b/shots/offline-after-kill-logcat.txt>)، [SQL](<D:/qa/phone3b/assert-sales-returns-final.txt>). المقارنة لشاشة الإيصال لا ورقة طابعة؛ جهازان/تصادم فعلي غير مختبرين في هذه الجولة.
- **البيئة:** `com.picpos.pos` debug من HEAD `d36ce4d0` على HONOR SDK 37؛ خادم LAN فوق `127.0.0.1:55432/picpos_qa_phone`؛ جهاز ثانٍ عبر `PgLanHost` على القاعدة نفسها.
- **الخطوات:** دخول cashier على الهاتف المقترن (branch `B1`)، فتح وردية، بيع نقدي متصل، ثم بيعان offline→replay؛ وبالتوازي جهاز الحاضنة المسجّل كطرفية (`terminalId=1`) يرسل بيعين بالرقم `B1-T1-POS-n` عبر `/api/sales`.
- **المتوقع (وفق تعليمات الجولة/NUM-R6):** رقم الفاتورة المطبوع على الهاتف = المخزَّن، بصيغة `B1-T<terminalId>-POS-n`.
- **الفعلي:** الإيصال المتصل طبع `POS-4` وPG خزّن `POS-4` (متطابقان لكن بلا رمز الفرع/الطرفية)؛ بيعا offline طبعا `LOCAL-<8 hex>` وخُزّنا بعد الـreplay `POS-3` و`POS-5` (الإيصال المحلي المؤقت ≠ المخزَّن، بالتصميم «بانتظار الإرسال»). جهاز الحاضنة خزّن `B1-T1-POS-1/2`. لا تصادم رقمي لأن السلسلتين مختلفتا البادئة، لكن الفرع الواحد فيه سلسلتان بصيغتين.
- **الدليل:** [إيصال POS-4](<D:/qa/phone2/shots/r2-n-online-sale2.png>)؛ [logcat](<D:/qa/phone2/shots/r2-n-online-sale2-logcat.txt>)؛ [إيصال LOCAL](<D:/qa/phone2/shots/r2-n-offline-final.png>)؛ استعلام `sales_invoices` في [phone_e2e_report.md](<.agents/qa/phone_e2e_report.md>) (جولة 2).
- **فرضية السبب:** [api_routes_m1_pos.dart:480](<lib/services/api/routes/api_routes_m1_pos.dart#L480>) يمرّر الجسم إلى `postSale` بلا `invoiceNumber/terminalId/clientIpSuffix` فيُعدّ البيع غير عميل في [api_sales_post_support.dart:56–61](<lib/services/api/api_sales_post_support.dart#L56-L61>) ويُولَّد الرقم الافتراضي `POS-n` من الخادم بدل `stampClientInvoiceNumber`. قرار تصميم مطلوب: هل تُرقَّم طرفيات M1 بصيغة الطرفية؟


- **تنفيذ RC1 (2026-11-16):** [عداد الهاتف](<mobile_pos/lib/store/pos_holds_store.dart>) يخصص ويحفظ `<BRANCH>-T<terminalId>-POS-n` قبل الإرسال والطباعة؛ [ترقيم العميل المشترك](<packages/picpos_api_client/lib/src/client_invoice_number.dart>) و[تهيئة M1](<lib/services/api/routes/api_routes_m1_pos.dart>) يربطان الطرفية بالجهاز. **إعادة الهاتف إلزامية:** بيع متصل ونقد أوفلاين، قتل التطبيق وإعادة تشغيله، تصريف الطلب مرة واحدة، مطابقة المطبوع بالمخزن، وجهازان. تصادم رقم قائم ما زال يخضع لإعادة ترقيم الخادم القائمة؛ لا ادعاء ضمان التطابق عند تصادم فعلي أو استعادة نسخة قديمة لعداد الجهاز.

### DEFECT-071 — فاتورة المشتريات تثق بضريبة وإجماليات السطر من العميل (S2 · SERVER-TRUST-PURCHASE · مُصلَح — بانتظار إعادة اختبار)
- **الفعلي:** `POST/PUT /api/purchases` كان يقرأ `taxRate/taxAmount/total` للسطر من الطلب فيُخزَّن ما يرسله عميل/هاتف معدَّل.
- **الإصلاح:** الخادم يشتق النسبة (`effectiveItemTaxRate`) والضريبة والإجمالي والمجاميع ويرفض المخالف بـ422 `totals_mismatch`؛ الحقول الغائبة تُحسب. بونص صفري وفواتير الصفر وخدمة وآجل وتعديل مغطّاة. [server_purchase_totals.dart](<lib/services/api/server_purchase_totals.dart>)، [api_purchase_handler.dart:189](<lib/services/api/api_purchase_handler.dart#L189>)، [:1377](<lib/services/api/api_purchase_handler.dart#L1377>). اختبار: `test/qa_e2e/server_trust_test.dart` وJ7.4/J7.5. التفاصيل: [server_trust_audit.md](<.agents/qa/server_trust_audit.md>).

### DEFECT-065 — عروض الأسعار وأوامر الشراء/البيع تثق بالضريبة والإجماليات من العميل (S2 · SERVER-TRUST-DOCS · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح:** [server_document_totals.dart](<lib/services/api/server_document_totals.dart>) يشتق ضريبة/إجمالي البند والترويسة (حساب المبيعات نفسه للعروض عبر [server_invoice_math.dart](<lib/services/api/server_invoice_math.dart>)) ويرفض المخالف 422؛ مواضع الاستدعاء في [api_data_documents.dart](<lib/services/api/data/api_data_documents.dart>).

### DEFECT-066 — توزيع التكاليف المحمّلة يُؤخذ من العميل (S1 · SERVER-TRUST-LANDED · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح:** الخادم يعيد حساب التوزيع بـ`calculateAllocations` نفسها؛ توزيع العميل المخالف → 422 ولا تبقى ورقة. [server_landed_cost_guard.dart](<lib/services/api/server_landed_cost_guard.dart>)، [api_data_operations.dart:129](<lib/services/api/data/api_data_operations.dart#L129>).

### DEFECT-067 — سند الإدخال المخزني: قيمة/تكلفة غير مفحوصة (S3 · SERVER-TRUST-BOND · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح:** تكلفة الإدخال منتهية وغير سالبة، و`totalValue` المرسَلة = Σ qty×cost أو 422؛ سند الإخراج يتجاهل تكلفة العميل أصلاً (اختبار يثبته). [server_inventory_bond_guard.dart](<lib/services/api/server_inventory_bond_guard.dart>).

### DEFECT-068 — مرتجع المشتريات يثق بتكلفة العميل (S1 · SERVER-TRUST-PURCHASE-RETURN)
- **الجذر:** المساران `/api/purchases/return` و`/return/edit` كانا يستخدمان `unitCost` و`totalReturn` من جسم العميل في عكس WAC/المخزون/التسوية.
- **الإصلاح:** تُثبت تكلفة الوحدة من سطر فاتورة الشراء (وعند تكرار الصنف تُطابق الأسطر بترتيبها)، ويُحسب أساس الرد Σ(الكمية×التكلفة)؛ القيم المرسلة المخالفة → 422 `totals_mismatch` قبل أي كتابة. تُولّد مذكرة edit معرّفاً فريداً جديداً لتجنّب تصادم قيد `global_id`. تبقى ضريبة المرتجع من ضريبة الفاتورة الأصلية بنسبة الكمية، وأسطر البونص ذات التكلفة صفر قابلة للرد.
- **الاختبار:** `test/qa_e2e/server_trust_test.dart` يغطي رفض التكلفة/الإجمالي دون كتابة، قبول المبالغ الصحيحة والحقول الغائبة، وبونص التكلفة الصفرية. شُغّل الملف سابقاً ومرّت 26 حالة قبل إضافة حالات هذه الجولة؛ يلزم إعادة التشغيل النهائي. لم يُشغّل HTTP E2E بعد.

### DEFECT-069 — رصيد الطرف قابل للكتابة من API (S1 · SERVER-TRUST-PARTY-BALANCE)
- **الجذر:** `postParty` و`putParty` كانا يكتبان `balance` الخام بلا قيد.
- **الإصلاح:** إنشاء طرف برصيد غير صفري يرفض 422 `party_balance_not_writable` برسالة عربية تطلب سند الرصيد الافتتاحي (لا يوجد مسار API حالي لذلك السند)؛ التعديل يحتفظ بالرصيد الحالي ويسجل الرصيد غير الصفري المرسل. واجهة سطح المكتب و`party_sync_strategy.dart` وExcel `excel_service.dart` تبقى تدفقات محلية خارج API.
- **الاختبار:** `test/qa_e2e/server_trust_test.dart` (أثبت رفض إنشاء غير صفري وبقاء الرصيد بعد التعديل مع سجل؛ 26 اختباراً مرّ في تشغيل هذا الملف). لم يُختبر مسار فتح رصيد محاسبي لأنه غير موجود في API.

### DEFECT-070 — ضريبة شراء هاتف المستودع تختلف عن المكتب (S2 · SERVER-TRUST-WH-TAX)
- **الجذر:** الحساب كان يستخدم `p.taxRate` على إجمالي السطر قبل خصمه، بلا إعفاء الصنف أو الافتراضي.
- **الإصلاح:** يستدعي المسار `deriveServerPurchaseTotals` نفسه المستخدم لـ`POST/PUT /api/purchases`؛ لا تغيير في المخطط.
- **الاختبار:** `test/integration/wh_purchase_invoice_test.dart` يثبت ضريبة خصم السطر وإعفاء الصنف عبر HTTP harness؛ التشغيل معلّق.

### DEFECT-072 — نسخ التسليم ليست تجريبية فعلاً، وحدود التجربة غير مفروضة (S1 · TRIAL-NOT-ENFORCED · مُصلَح — بانتظار إعادة اختبار)
- **الجذر (file:line قبل الإصلاح):** [product_crud_dao.dart:491](<lib/data/database/daos/product_crud_dao.dart#L491>) و[party_dao.dart:188](<lib/data/database/daos/party_dao.dart#L188>) كانا يفرضان الحدّ داخل `if (AppConfig.isDemo)`؛ و`AppConfig.isDemo` = `bool.fromEnvironment('IS_DEMO', defaultValue:false)` ([app_config.dart:30](<lib/core/config/app_config.dart#L30>)) ولا `build_picpos.bat` ولا `build_release.bat` ولا CI يمرّر `IS_DEMO` ⇒ الحدود **ميتة** في كل بناء. وتحديث التفعيل عند الإقلاع كان بنفس الشرط ([app_main_screen_lifecycle.dart:28](<lib/app_main_screen_lifecycle.dart#L28>)). وحدّ الفواتير (200) لم يُفرض في أي مسار بيع/شراء، ولا حدّ للقيود. وصف `trial_policy` كان يُقرأ من صف إعدادات قابل للتعديل ([license_service.dart:229](<lib/services/license_service.dart#L229>)) فيجمّد القيمة القديمة أو يرفعها.
- **ما لم يكن السبب:** `isActivatedCached = true` تُضبط فقط بعد التحقق بتوقيع Ed25519 ومعرّف الجهاز ([license_service.dart:155,198,205,310](<lib/services/license_service.dart#L155>)) — لا مفتاح تطوير ولا بذرة تضبطها. الخادم/وضع الخادم يستعمل نفس العملية وبقي بلا فرض لنفس السبب.
- **الإصلاح:** التجريبي هو الافتراضي؛ الخروج منه ببناء `FULL_BUILD=true` صريح (`PICPOS_FULL_BUILD=1` في سكربتات .bat) ([trial_limits.dart](<lib/core/trial/trial_limits.dart>)، [trial_bootstrap.dart](<lib/services/trial_bootstrap.dart>) يسجّل `[TRIAL] mode=trial limits=50/50/50`). الحدود 50/50/50 تُفرض بفحص واحد `enforceTrialLimit` داخل معاملة الكتابة في: `createSalesInvoice` (يغطي سطح المكتب وAPI والهاتف) و`createPurchaseInvoice` و`createJournalEntry` (اليدوي فقط) و`insertProduct` (واستيراد Excel/CSV يمرّ على المسار الفردي في التجربة)، والعدّادات من الجداول لا الذاكرة ([trial_usage_dao.dart](<lib/data/database/daos/trial_usage_dao.dart>)). API يردّ 402 `trial_limit_reached` برسالة عربية والمتبقي ([api_errors.dart](<lib/services/api/api_errors.dart>)). شريط «نسخة تجريبية — المتبقي…» وحوار الحدّ في الواجهة ([trial_usage_banner.dart](<lib/presentation/widgets/trial_usage_banner.dart>)).
- **قرارات معلنة (للمالك):** الفواتير = بيع + شراء معاً (50)، المرتجعات لا تُحتسب ولا تُحجب، والمحذوف/الملغى يبقى محسوباً؛ القيود = اليدوية فقط (`is_auto_posted=0` وبلا `reference_type`).
- **الاختبار:** `test/unit/trial_limits_test.dart`، `test/widget/trial_usage_ui_test.dart`.

### DEFECT-073 — مرتجع المبيعات منحة افتراضية للكاشير الأساسي (S3 · RETURN-GRANT-BASIC-CASHIER · مُصلَح — بانتظار إعادة اختبار)
- **الإصلاح:** حُذف `sales_return_create` من دور «كاشير» في [role_grant_matrix.dart](<lib/core/permissions/role_grant_matrix.dart>) و[database_seeder_permissions.dart](<lib/data/database/database_seeder_permissions.dart>) و[database_seeder_postgres.dart](<lib/data/database/database_seeder_postgres.dart>)؛ يبقى للكاشير المتقدم ومدير الفرع. هذه **منحة افتراضية فقط** ولا يُسحب شيء من قواعد قائمة (لا عملاء قائمون؛ منحة أدمن لا تُمسّ). الكاشير الأساسي يطلب موافقة مدير وAPI يقبل `X-Approval-Proof` (اختبار).
- **الاختبار:** `test/unit/role_grant_matrix_test.dart`، `test/unit/api_sales_handler_perm_gates_test.dart`، `test/qa_e2e/phone_default_grants_test.dart`.

### DEFECT-074 — قيد البيع لا يتبع حساب الخزنة المستقبلة (S1 · SALE-RECEIVING-SAFE-ACCOUNT · مُصلَح — بانتظار إعادة اختبار)
- **الجذر:** تصنيف قناة الدفع لا يساوي نوع الخزنة. كان مسار DAO يبحث عن خزنة `click` لساق Click فيسقط إلى حساب Click الافتراضي عندما يستلم بنك المال؛ كما كان الآجل الجزئي يُدين النقد دائماً.
- **الإصلاح:** [المحلل المشترك](<lib/services/sale_receiving_safe_accounts.dart>) يقرأ كل سند قبض فعلي ومبلغه وحساب خزنته المرتبط، بلا تجميع حسب القناة/نوع الخزنة. يستخدمه [DAO النقدي](<lib/data/database/daos/accounting_autopost_cash_sale_dao.dart>) و[DAO الآجل](<lib/data/database/daos/accounting_autopost_documents_dao.dart>) و[مستودع الخزينة](<lib/data/repositories/treasury_repository_impl.dart>) و[مصنع القيد](<lib/services/journal_entry_factory.dart>). يبقى الرجوع التاريخي للأغراض عند غياب سندات القبض؛ الرابط المكسور لا يتحول إلى نجاح صامت.
- **الدليل النهائي:** 27 سيناريو محاسبي ناجح ضمن QA المتسلسل (490 ناجحاً، 1 متجاوز)، و13 حالة [j13](<test/http_e2e/j13_phone_payments_http_test.dart>) ناجحة ضمن HTTP الكامل (56/56)، ومنها Click=100 ومختلط=70 على حساب خزنة البنك. شمل الإصلاح أيضاً القنوات المدفوعة في [إيراد التوصيل المؤجل](<lib/data/database/daos/accounting_autopost_delivery_repair_dao.dart>). البوابات الصريحة 103/103؛ التفاصيل والسجلات في [تقرير التنفيذ](<.agents/qa/phone_rc1_implementation_report.md>).
- **إعادة الهاتف إلزامية:** Click/تحويل/بطاقة إلى خزنة بنك ثم خزنة Click، مختلط بخزنتين، ونقد وآجل؛ SQL يثبت حساب الساق ومبلغ الخزنة وتساوي المدين والدائن، وليس التوازن وحده.

### DEFECT-075 — البحث العربي للمستودع لا يشمل الكتالوج غير المحمل (S2 · PHONE-WH-ARABIC-CATALOG · مُصلَح — بانتظار إعادة اختبار)
- **الجذر:** بحث SQL بـ`LIKE` خام وحد 20 بلا صفحات؛ التطبيع المحلي كان يشمل الأجوبة السابقة فقط.
- **الإصلاح:** [صفحات الهوية والبحث المطبع](<lib/services/api/m1_wh/wh_item_catalog.dart>) و[عميل الصفحات](<packages/picpos_api_client/lib/src/wh_item_catalog.dart>) و[كتالوج الهاتف](<mobile_warehouse/lib/store/wh_item_catalog.dart>) تحفظ هوية الأصناف في المخزن المشفر الموجود، بلا كميات أو تكلفة. بحث المشتريات يسترجع بيانات الضريبة/الصلاحية/التكلفة المسموح بها قبل إضافة نتيجة محلية؛ بحث المورد مطبع كذلك. لا تغييرات Drift أو مخطط محلي جديد.
- **الاختبار النهائي:** [صفحات وصلاحيات الخادم](<test/qa_e2e/warehouse_item_catalog_test.dart>) ضمن QA الناجح 490، و[الاستعادة والبحث والأوفلاين](<mobile_warehouse/test/wh_item_catalog_test.dart>) و[اختيار صنف بلا باركود في الجرد والاستلام](<mobile_warehouse/test/barcode_free_document_search_test.dart>) ضمن حزمة المستودع الناجحة 209 (1 متجاوز). النتائج المخبأة تبقى موسومة بعد الاختيار وتخفي الكميات القديمة؛ رفض الصلاحية ليس نجاحاً مخبأً. نتائج الحزم الخمس والتحليل في [تقرير التنفيذ](<.agents/qa/phone_rc1_implementation_report.md>).
- **إعادة الهاتف إلزامية:** اسم عربي لم يسبق البحث عنه، التشكيل/الهمزات/الأرقام، جزء كود وباركود، تحميل أكثر من 200 صنف ثم إعادة التشغيل دون شبكة، عدم عرض كمية مخبأة كأنها حية، الشراء والتحويل والسند والجرد، وحذف الكتالوج عند إلغاء الاقتران.
- **ROUND 3 — تحقق جزئي، لا إغلاق:** بحث متصل `ارز` و`معكرونة` و`قهوه` و`حلوي` و`123` وجد الصيغ العربية المزروعة، و`259` وجد الصنف 260. [الصفحة المتأخرة](<D:/qa/phone3b/shots/warehouse-page260-search-live.png>)، [التشكيل](<D:/qa/phone3b/shots/warehouse-diacritics.png>)، [logcat](<D:/qa/phone3b/shots/warehouse-diacritics-logcat.txt>). اختبار الاستعادة دون شبكة لم يكتمل بعد القفل المحلي؛ الشراء/التحويل/الجرد غير مختبرة.

### DEFECT-076 — كمية وحدتين بسعر الكتالوج تُرفض كبيع تحت التكلفة (S2 · PHONE-QTY-PRICE-GUARD · مُصلَح — تأكّد على الهاتف)
- **البيئة والخطوات:** ROUND 3، HONOR `A3SQUT5530001476`، APK HEAD `cb34d952`، قاعدة `127.0.0.1:55432/picpos_qa_phone4`. دخول `manager` بدور «مدير فرع» الافتراضي؛ وردية مفتوحة؛ إضافة `Phone QA Milk` مرتين (quantity=2، unitPrice=10، costPrice=6)، ثم «معاينة السعر».
- **المتوقع:** إجمالي 20، تكلفة 12، لا حاجة إلى `pos_price_edit` للبيع بسعر الكتالوج. **الفعلي:** رفض «سعر السطر أقل من التكلفة ويحتاج صلاحية pos_price_edit» قبل اختيار وسيلة الدفع. بيع وحدة واحدة من الصنف نفسه نجح؛ بعد تخفيض الكمية إلى 1 وإضافة صنف ثانٍ صار الإجمالي 20 واجتازت المعاينة ووصلت لفحص الائتمان. لم تُضف منح لتجاوز الرفض.
- **الدليل:** [الرفض](<D:/qa/phone3b/shots/credit-limit-current.png>)، [السلة بكمية 2](<D:/qa/phone3b/shots/manager-cart-expanded.png>)، [logcat](<D:/qa/phone3b/shots/credit-limit-current-logcat.txt>)، [SQL سعر/تكلفة الصنف](<D:/qa/phone3b/manager-credit-sql.txt#L19-L22>)، [سجل المضيف](<D:/qa/logs/phone3b_host.utf8.log>). logcat الملتقط لا يحوي استثناء Flutter مفسِّراً؛ الرفض ظاهر على الشاشة والخادم لا يحفظ الفاتورة.
- **الجذر المؤكد:** منتج الهاتف كان يزيد `quantityInBase` عند المسح، ويعيد ضربه في الكمية عند التعديل؛ بينما [الحارس:184–196](<lib/services/api/server_price_discount_guard.dart#L184-L196>) يعتبره معامل الوحدة، و[DAO:421–428](<lib/data/database/daos/sales_mutations_dao.dart#L421-L428>) يضربه في الكمية لخصم المخزون. لذلك quantity=2/factor=2 يجعل تكلفة وحدة البيع 12 بدلاً من 6.
- **الإصلاح:** [تعديل الكمية:1520–1531](<mobile_pos/lib/screens/sale_page.dart#L1520-L1531>) و[المسح:1570–1583](<mobile_pos/lib/screens/sale_page.dart#L1570-L1583>) يتركان المعامل ثابتاً؛ [ترحيل المسودات](<mobile_pos/lib/store/sale_draft_units.dart>) يحوّل v1 إلى معامل للوحدة دون تغيير المبيعات الموقعة/المصفوفة. [محلل الخادم](<lib/services/api/server_sale_unit_factor.dart>) يأخذ معامل `unitName` المعروف من جدول وحدات الصنف، وبلا اسم وحدة مطابق لا يقبل قيمة العميل إلا إن كانت 1 أو معاملاً موجوداً فعلاً في وحدات الصنف؛ الشكل القديم factor=quantity لصنف له وحدة أساسية يصير 1، وأي معامل مجهول يصير 1 (لا يُنقص التكلفة ولا يُثق بالعميل). يستعمله [مسار البيع](<lib/services/api/api_sales_handler.dart#L179-L189>) و[معاينة M1](<lib/services/api/routes/api_routes_m1_pos.dart#L269-L281>)؛ [إعادة بناء السطور](<lib/services/api/api_sales_post_support.dart#L153-L164>) تحتفظ بالمعامل المصحح، ولا تعيده من الطلب الخام. مسار المستند المرتجع يحتفظ بتحويله التاريخي.
- **إعادة الهاتف إلزامية:** على APK جديد وبالدور نفسه بلا منح إضافية: مسح وتعديل كمية 1 ثم 2 ثم 5، المعاينة والدفع، إعادة فتح مسودة قديمة، carton=12 ثم piece=1؛ إثبات المخزون وCOGS ورفض سعر حقيقي دون التكلفة. الهاتف غير متاح أثناء هذا الإصلاح، فلا يُعد هذا إغلاقاً على الجهاز.

- **تأكيد الهاتف (الجولة 4، 2026-11-16 ~16:28-16:31، APK شجرة العمل):** بيع نقدي لنفس الصنف بسعر الكتالوج 10 بالكمية 1 ثم 2 ثم 5 (معاينة ودفع) قُبِل: `B1-T1-POS-1/2/3`؛ المخزون 100→92 = مجموع الحركات؛ `cost_price=6` لكل سطر؛ COGS 5211/1136 = 6×الكمية؛ القيود متوازنة (`tool/phone_e2e/assert_round4.sql` EXIT=0، [النتيجة](<D:/qa/phone5/assert_s125.txt>)). وبيع 3 قطع من صنف له جدول وحدات (piece=1/carton=12) قُبِل `POS-4` والمخزون 100→97 ([النتيجة](<D:/qa/phone5/assert_s4.txt>))؛ [إيصال 2](<D:/qa/phone5/shots/r4-s2-receipt.png>). **خارج ما أثبته الهاتف:** رفض بيع تحت التكلفة وبيع بالكرتون: واجهة الكاشير بلا تعديل سعر ولا اختيار وحدة (لا `pos_price_edit` ولا وحدات في `mobile_pos/lib`)، فبقيا على اختبارات HTTP/widget فقط.

### DEFECT-077 — شاشة بيع الهاتف تتجاوز عمودياً عند رسالة رفض طويلة/فتح لوحة المفاتيح (S3 · PHONE-SALE-FONT-OVERFLOW · مُصلَح — بانتظار إعادة اختبار)
- **الخطوات:** نفس البيئة؛ سلة موسعة بسطرين، رفض آجل بحد 25 ورصيد 10 ومبلغ جديد 20؛ تغيير `font_scale` إلى 1.3. كذلك فتح حقل البحث ولوحة المفاتيح عند 0.85 مع السلة الموسعة.
- **المتوقع:** إمكانية تمرير المحتوى دون overflow أو تغطية حقل البحث. **الفعلي:** شريط `BOTTOM OVERFLOWED BY 88 PIXELS` عند 1.3، و`77 PIXELS` مع لوحة المفاتيح عند 0.85. أُعيد `font_scale=0.85`.
- **الدليل:** [تكبير 1.3](<D:/qa/phone3b/shots/font130-payment.png>)، [لوحة المفاتيح](<D:/qa/phone3b/shots/search-keyboard.png>)، [logcat التكبير](<D:/qa/phone3b/shots/font130-payment-logcat.txt>)، [logcat كامل](<D:/qa/phone3b/round3-full-logcat.txt>). شريط Flutter المرئي هو دليل overflow؛ السجل الملتقط لا يحوي رسالة RenderFlex، فلا يُدّعى وجودها فيه. اسم لقطة `font130-payment` لا يعني فتح حوار الدفع؛ هي شاشة البيع بعد الرفض.
- **الجذر المؤكد:** عمود البيع السابق كان يجمع ملخص السلة والسلة وfooter برسالة خطأ غير محدودة؛ النص الكبير/لوحة المفاتيح يستهلكان حصة الكتالوج. [رسالة مقيدة بتمرير وتخطيط ارتفاع مضغوط](<mobile_pos/lib/screens/sale_phone_layout.dart#L16-L49>) مربوطان في [footer:1734](<mobile_pos/lib/screens/sale_page.dart#L1734>) و[التخطيط:1970](<mobile_pos/lib/screens/sale_page.dart#L1970>). ثبت أيضاً overflow في بيع المندوب 2px عند 1.0 و30px عند 1.3 مع viewInsets=260، بالعربية والإنجليزية؛ [التخطيط المستقل](<mobile/lib/screens/phone_sale_workspace.dart>) يتيح تمرير كامل مساحة البيع عند ضيق الارتفاع.
- **إعادة الهاتف إلزامية:** 0.85/1.0/1.3، RTL/LTR، سلة موسعة طويلة ورسالة رفض ائتماني طويلة، فتح/إخفاء لوحة المفاتيح، الوصول لآخر سطر وزر الدفع، حوار الدفع المختلط والمرتجع ونماذج المستودع وبيع المندوب. اختبارات widget ليست بديلاً عن IME الحقيقي؛ لا هاتف/adb متاح في هذه الجولة.

### DEFECT-078 — حقل بحث شاشة البيع لا يقبل الإدخال بلوحة المفاتيح الفعلية بعد إصلاح 077 (S2 · PHONE-SALE-SEARCH-IME · قيد التحقق)
- **الخطوات (هاتف HONOR DNP-NX9، Android 17، SwiftKey، font 0.85، APK من شجرة العمل فوق cb34d952):** كاشير: تبويب البيع ← لمس حقل «امسح الباركود أو ابحث عن صنف» ثم `adb shell input text Carton` (أو لمس الحقل بيد فقط). كذلك حقل «اكتب الباركود يدوياً» في شاشة الماسح فوق البيع. المندوب: فاتورة بيع ← لمس حقل البحث. للمقارنة: حقل البحث في تبويب المرتجعات ونماذج المستودع ونافذة موافقة المدير تفتح اللوحة وتقبل النص في الجلسة نفسها.
- **المتوقع:** تظهر لوحة المفاتيح ويظهر النص ويُرشَّح الكتالوج (كما في الجولة 3 على APK الأقدم). **الفعلي:** الحقل يأخذ التركيز (إطار أزرق) لكن لا تظهر لوحة مفاتيح ولا يُدخَل أي نص؛ `dumpsys input_method` يعطي `mInputShown=false`. logcat: `onRequestShow ... SHOW_SOFT_INPUT` من التطبيق ثم بعد ~320ms `onRequestHide at ORIGIN_CLIENT reason HIDE_SOFT_INPUT`. تكرر بعد force-stop للتطبيق وإعادة تشغيل SwiftKey. بحث الأصناف النصي (عربي/لاتيني) في الكاشير والمندوب غير قابل للاستعمال على الهاتف، فلم يُختبر بحث الهمزات/التشكيل في المندوب.
- **الأدلة:** [الكاشير بعد لمس الحقل](<D:/qa/phone5/shots/r4-c-search-kb.png>)، [نفس الحقل مرة ثانية](<D:/qa/phone5/shots/r4-kbtest5.png>)، [الماسح اليدوي](<D:/qa/phone5/shots/r4-c-barcode.png>)، [المندوب 1.3](<D:/qa/phone5/shots/r4-van-f13-kb.png>) و[قبله](<D:/qa/phone5/shots/r4-van-sale.png>)؛ للمقارنة لوحة المفاتيح تعمل في [المرتجعات](<D:/qa/phone5/shots/r4-ret1.png>) و[حوار الموافقة 1.3](<D:/qa/phone5/shots/r4-f13-approval-kb.png>). logcat: مقتطف `adb logcat -d` بعد لمس الحقل (`D:/qa/phone5` لا يحوي ملفاً منفصلاً له؛ الأسطر منقولة أعلاه).
- **فرضية الجذر (غير مثبتة بكسر الكود):** إصلاح 077 أضاف فرعين غير مفتاحيين للشجرة يتبدّلان عند ضيق الارتفاع: [sale_phone_layout.dart:19](<mobile_pos/lib/screens/sale_phone_layout.dart#L19>) (`box.maxHeight < 360` ← `SingleChildScrollView` بدل `Column` مع `catalog` كأول ابن) و[phone_sale_workspace.dart:11](<mobile/lib/screens/phone_sale_workspace.dart#L11>) (`maxHeight >= 600` وإلا `SingleChildScrollView`). عند ظهور IME ينكمش الارتفاع فيتبدّل الفرع وتُعاد إنشاء عناصر `TextField` (حقل البحث هو أول ابن) فتُغلق وصلة الإدخال ويُرسَل HIDE. حقل الماسح اليدوي يتأثر لأن صفحة البيع تحته تعيد البناء وتستعيد تركيزها. الإصلاح المقترح: `GlobalKey`/`KeyedSubtree` للـcatalog أو تخطيط واحد بلا تبديل فروع (`CustomScrollView` slivers)، واختبار widget بكتابة فعلية بعد رفع `viewInsets` لا مجرد عدم overflow.
- **الخطورة:** S2 — لا يمكن البحث بالاسم في شاشة البيع بالهاتف عند فتح اللوحة (يبقى الباركود/القائمة)؛ ليس فقدان بيانات.
- **إعادة اختبار الهاتف (HONOR DNP-NX9، 16/11/2026) — جزئي:** على الكاشير عند `font_scale=0.85` و`1.3` ظهرت SwiftKey وبقيت `mInputShown=true` أثناء إدخال النص؛ البحث `PHONE-000` رشّح `Phone QA Milk`. سجّل logcat `SHOW_SOFT_INPUT`/`onShown` بلا `HIDE_SOFT_INPUT` من التطبيق في [سجل الحقل](<D:/qa/phone/20261116_s078_round5/pos-search-ime-logcat.txt>) و[سجل 1.3](<D:/qa/phone/20261116_s078_round5/pos-scale13-ime-logcat.txt>). في الماسح اليدوي أُدخل `6221234567890` مع بقاء اللوحة، وبلا `HIDE_SOFT_INPUT` في [السجل](<D:/qa/phone/20261116_s078_round5/pos-scanner-ime-logcat.txt>). لقطة 1.3 بلا overflow: [النتيجة مع اللوحة](<D:/qa/phone/20261116_s078_round5/pos-scale13-filtered-ime.png>)؛ الإجمالي وأزرار المعاينة/التعليق ظاهرة بعد إخفاء اللوحة في [اللقطة](<D:/qa/phone/20261116_s078_round5/pos-scale13-pay-reachable.png>). لم يُثبت بحث الأسماء العربية/الهمزات: تطبيق الكاشير بقي offline إلى الاقتران القديم، واستعلام `أرز` لم يُظهر نتائج من الكتالوج المحلي؛ لا يُعامل ذلك كخلل بحث مثبت.
- **غير مكتمل:** لم أصل إلى حقل فاتورة المندوب على الهاتف. كان التطبيق مقترناً بمضيف سابق؛ لم ألغِ الاقتران أو أمسح البيانات لأن للكاشير سلة قائمة، ولم يوجد إذن لمسحها. أُوقف مضيفا LAN/cloud بعد فحص الإقلاع، واستُعيد `font_scale=0.85` وأزيلت قواعد `adb reverse`. لا يُغلق العيب قبل اختبار حقل بحث المندوب وبحث العربية على مضيف متصل.
- **مراجعة الاختبارات:** اختبارات البيع تثبت بقاء `EditableText`/التركيز/اتصال الإدخال عبر تغيّر `viewInsets` وتستمر في الإدخال، واختبار الماسح يستخدم `FakeScanFeed`؛ لذلك لا يغني عن إثبات الجهاز، خصوصاً لمسار الكاميرا الحقيقي.

### DEFECT-079 — رسالة «تم رفض إذن الكاميرا» تبقى بعد منح الإذن والعودة إلى التطبيق (S2 · PHONE-CAMERA-PERMISSION-RESUME · مُصلَح — تأكّد على الهاتف)
- **المصدر:** بلاغ المالك على الهاتف الحقيقي (16/11/2026): منح الإذن من داخل التطبيق ثم العودة، فبقيت الرسالة نفسها ولم تعمل الكاميرا.
- **تحقق مني (dumpsys):** ndroid.permission.CAMERA: granted=true لـcom.picpos.pos (والمستودع/المندوب/الإدارة granted=false لأنها لم تُطلب بعد). أي أن الإذن ممنوح فعلاً والتطبيق لا يعيد التحقق.
- **السبب من الكود (فرضية قوية):** لا يوجد استماع لـAppLifecycleState.resumed ولا إعادة تشغيل للماسح بعد تغيّر الإذن: mobile_pos/lib/scan/product_scan_feed.dart (~L42-61: MobileScannerController يُنشأ مرة واحدة و_problem يُضبط على permissionDenied ولا يُمسح)، وmobile_pos/lib/scan/product_scanner_page.dart (~L171-200: غطاء scan.problem وزر الإعدادات فقط)، وmobile_pos/lib/scan/camera_scan_view.dart (الخطأ يُرسم عبر errorBuilder ولا يُعاد start())؛ وبالنمط نفسه: mobile_warehouse/lib/scan/camera_scan_view.dart، mobile_admin/lib/scan/camera_scan_view.dart، mobile/lib/screens/barcode_scanner.dart، mobile/lib/screens/pairing_scan_view.dart.
- **المطلوب:** عند esumed بعد خطأ إذن/كاميرا يُعاد controller.start() تلقائياً مع زر «إعادة المحاولة»، وإذا مُنح الإذن من نافذة النظام تبدأ الكاميرا دون إعادة تشغيل التطبيق؛ اختبارات widget بوحدة تحكم وهمية؛ ثم إعادة اختبار على الهاتف للتطبيقات الأربعة.

- **الإصلاح (16/11/2026):** `scanner_resume_retry.dart` جديد في mobile_pos/mobile_warehouse/mobile_admin/mobile: يراقب `AppLifecycleState.resumed` ويستدعي `controller.start()` فقط عند وجود خطأ (حارس ضد التكرار) + زر «إعادة المحاولة» (`scan.retry`) في كل حالة خطأ؛ مشغّل المنتجات في الكاشير عبر `RetryableScanFeed`. السبب: `mobile_scanner` يتجاهل resumed حين `hasCameraPermission` false (mobile_scanner.dart:didChangeAppLifecycleState). اختبارات widget في الحزم الأربع (scanner_resume_test.dart) ناجحة؛ الهاتف الحقيقي (كاشير، الربط→مسح QR): منح الإذن + HOME + إعادة الفتح بنفس PID فبدأت الكاميرا، وزر الإعادة بعد المنح بدأها أيضاً. لم يُجرَّب على الهاتف: مشغّل المنتجات (يحتاج ربطاً)، والمستودع/الإدارة/المندوب.

### DEFECT-080 — إدراج الصنف البديل يتجاوز حصة التجربة (S1 · TRIAL-PLACEHOLDER-PRODUCT · مُصلَح — بانتظار إعادة اختبار)
- **البيئة:** شجرة العمل فوق `689993b1`، قاعدة SQLite حقيقية في الذاكرة، تفعيل حصة التجربة 50/50/50. النسخ الأصلية تحت `D:\qa\backup-trialgaps\`.
- **الجذر:** `resolveProductId` في [api_handler_base.dart:619](<lib/services/api/api_handler_base.dart#L619>) كان يستعمل إدراجاً خاماً في `products`، وهي كلها أصناف محسوبة. الدالة موجودة تحت `lib/services/api` لا `lib/data`.
- **الفشل قبل الإصلاح:** بعد 49 صنفاً، إنشاء البديل رقم 50 ثم بديل آخر لا يرمي `TrialLimitException`. وعند 50 صنفاً، مسار البيع يُدرج البديل ثم يفشل لاحقاً بالمخزون (422 بدلاً من 402)، فيترك صنفاً فوق الحصة. [سجل الفشل](<D:/qa/logs/trialgaps-red.utf8.log>).
- **الإصلاح:** استعمال `insertProduct` نفسه؛ فحص العدد والإدراج داخل معاملته القائمة، بلا تعديل baseline ولا مخطط. حلّ هوية صنف موجود عند الحصة لا ينشئ صفاً ولا يُحجب.
- **التحقق:** [trial_gaps_test.dart](<test/qa_e2e/trial_gaps_test.dart>)؛ 19 حالة نجحت بعد الإصلاح في [السجل](<D:/qa/logs/trialgaps-green1.utf8.log>)، ومنها رفض البديل 51 على DAO/API بلا فاتورة أو صنف إضافي.

- **نتيجة مراجعة 17/11/2026:** عُدّ هذا الإصلاح سليماً في [المراجعة المستقلة](<.agents/qa/review_trial_gaps.md#L93-L96>)؛ رفض الحزمة كان بسبب F1/F2/F3/F5، لا إدراج البديل. أُبقي تعديل `insertProduct` دون توسيع. أعيد فحص البديل 50/51 ضمن [QA الكامل](<D:/qa/logs/trialgaps2_qa_e2e_complete.log#L76539>) الناجح 602 مع skip موروث واحد؛ النسخ الاحتياطية لجولة التصحيح تحت `D:\qa\backup-trialgaps2\`.

### DEFECT-081 — العميل يختار إعفاء قيده من العدّ، بما فيه إعادة الطابور (S1 · TRIAL-JOURNAL-SOURCE-TRUST · مُصلَح — بانتظار إعادة اختبار)
- **الجذر:** [معالج القيود](<lib/services/api/data/api_data_accounting.dart>) مرّر علم العميل ومصدره مباشرة إلى DAO؛ الحارس لا يعدّ إلا `!isAutoPosted && referenceType == null`. يكفي `true` أو أي مصدر غير null. ملاحظة تدقيق: كتابة `?? true` القديمة كانت ميتة لأن `parseBool` يعيد bool؛ غياب العلم وحده بلا مصدر رُفض فعلاً في اختبار الضبط، بخلاف الوصف السابق للثغرة.
- **الفشل قبل الإصلاح:** 200 بدلاً من 402 عند تزوير العلم/المصدر؛ القيد المحفوظ لا يزيد العداد. وإعادة طابور مؤهّلة بالدخول الحقيقي سجّلت قيدين كـ`synced` فوق الحصة ([إعادة إنتاج الطابور](<D:/qa/logs/trialgaps-replay-red.utf8.log>)). المحاولة الأولى للطابور اصطدمت بفقد جلسة دخول في fixture، فصُحّح ترتيب الدخول وأعيد التشغيل؛ ليست دليلاً على عيب التجربة.
- **مراجعة مستقلة — رُفض الإصلاح الأول:** [review_trial_gaps.md](<.agents/qa/review_trial_gaps.md>)، F1/F2/F3: محا تصنيف القيود حتى على التثبيت المفعّل، وعطّل إزالة التكرار بالمرجع وإعفاء الفترة، وأقرّ مصادر بمعرّفات محلية ومساواة كسور تامة. نجاح اختبارات الجولة الأولى لم يكن دليلاً على صحة هذا السلوك.
- **التصحيح:** [مسار القيود](<lib/services/api/data/api_data_accounting.dart#L247-L263>) يعيد تمرير `referenceType/referenceId/isAutoPosted` إلى DAO كما كانت. [createClientJournal](<lib/services/api/server_journal_source.dart#L19-L35>) يرجع مباشرة لمسار DAO القديم عندما تكون الحدود غير فعالة؛ أثناء التجربة يفحص الحصة داخل المعاملة ويكتب وسم الخادم `trial:api_journals` في `idempotency_key`، مستقلاً عن التصنيف. يحسبه [العداد](<lib/data/database/daos/trial_usage_dao.dart#L10-L22>) مرة واحدة حتى لو ادّعى العميل مصدراً آلياً.
- **هوية الإقرار المصححة:** `globalId` للقيد فقط، بما فيها قيود السندات المخزّنة `is_auto_posted=0`. أُزيلت مطابقة المصدر/السطور تماماً؛ فلا تخمين لمعرف مستند/حساب ولا مساواة كسور. تصادم مرجع محلي سيُبتلع بحارس DAO يُرفض صراحةً بـ409 `journal_source_identity_required` في التجربة، لا يُقرّ كمستند آخر. بقيت إزالة التكرار القديمة بالمرجع وأسمائه البديلة على التثبيت المفعّل، وإعفاءات الافتتاح/الإقفال في الحالتين. فحص نهائي كشف catch عميل يبتلع 409 الجديد؛ [red مستقل](<D:/qa/logs/trialgaps2_red_identity_push.log>) أثبته في الإنشاء والمهمة المؤجلة. [trial_journal_sync.dart:10–30](<lib/data/database/trial_journal_sync.dart#L10-L30>) يسجل الرفض في التعارضات غير المحلولة ثم يعاد رميه في الإنشاء والاعتماد؛ المهمة المؤجلة لا تفقد أثره. نجحت التصحيحات النهائية 49/49 في [السجل](<D:/qa/logs/trialgaps2_focused_complete.log#L3813>)، بما فيها صفر أثر جديد على 402/409 في التفعيل.
- **رفض الدفع:** [trial_journal_sync.dart](<lib/data/database/trial_journal_sync.dart>) يبلّغ خطاف واجهة التجربة ثم يعيد الرمي في الإنشاء/اعتماد المسودة؛ حتى المهمة المؤجلة تُبلغ الواجهة. **لا rollback موزّع:** القيد المحلي الملتزم يبقى ويحتاج تسوية عند الرفض؛ لم يُدّعَ إصلاح التطابق المحلي/الخادم آلياً.
- **تحقق التصحيح:** [سجل red](<D:/qa/logs/trialgaps2_red.log>) أعاد محو التصنيف والتكرار على نسخة مفعّلة؛ [red الرفض/الترقية](<D:/qa/logs/trialgaps2_red_upgrade_sync.log>) أثبت ابتلاع الرفض قبل تصحيحه. [الانحدار المصحح](<D:/qa/logs/trialgaps2_green2.log>) نجح 41/41. مجلد QA الكامل نجح 602 مع skip موروث واحد DEFECT-028 في [السجل](<D:/qa/logs/trialgaps2_qa_e2e_complete.log#L76539>). بانتظار مراجعة القائد.
- **المزامنة الواردة ليست ثغرة إنشاء:** أثبت الاختبار أن Delta pull يُدخل صفوفاً سبق قبولها حتى عند الامتلاء وتصبح الأعداد 51 صنفاً و51 قيداً و52 فاتورة بيع/شراء. لا حجب للسحب. على الدفع: العامل الحقيقي عبر HTTP أعاد 402 ونقل البيع والشراء والأصناف واسمَي طابور القيود إلى `dead_letter`، صفر `synced` وبقي الخادم 50/50/50.

### DEFECT-082 — رفض حصة التجربة يتحول إلى 500 في المستودع (S2 · TRIAL-WAREHOUSE-REJECTION · مُصلَح — بانتظار إعادة اختبار)
- **الاكتشاف أثناء فحص جميع مسارات إنشاء الخادم:** مسارا شراء هاتف المستودع والاستلام يستعملان `createPurchaseInvoice` المحروس؛ لكن [wh_error_classifier.dart](<lib/services/api/m1_wh/wh_error_classifier.dart>) حوّل `TrialLimitException` إلى `500 internal`، فيتعامل العميل معه كعطل عابر بدلاً من رفض نهائي.
- **الفشل قبل الإصلاح:** 500 بدلاً من 402 عند إنشاء الفاتورة 51 عبر غلافي `WhHttp.run` و`runDesk` مع DAO الحقيقي؛ عدد الفواتير لم يتغير. [السجل](<D:/qa/logs/trialgaps-red.utf8.log>).
- **مراجعة F5 وتصحيحها:** الإرجاع 402 كان صحيحاً، لكن `error` كان يُستبدل بالنص العربي عند دمج التفاصيل، فيقرأ الهاتف رسالةً كأنها رمز. [trial_limits.dart](<lib/core/trial/trial_limits.dart#L79-L95>) يعيد الآن `error: 'trial_limit_reached'` والنص العربي في `message`، فيبقى الدمج في غلاف المستودع آمناً. اختبارات DAO/API وغلافَي الهاتف/المكتب تفحص الحقلين وتستعمل محلّل [حزمة العميل](<packages/picpos_api_client/lib/src/api_error.dart>) الفعلي لتثبت `retryable=false`. فُحص [قرار صندوق المستودع](<mobile_warehouse/lib/sync/wh_outbox.dart#L170-L192>) قراءةً: الرفض غير القابل للإعادة نهائي؛ لم يُعدَّل كود الهاتف. أُصلحت تأكيدات العقد القديم في [trial_limits_test.dart](<test/unit/trial_limits_test.dart#L270-L278>) ثم [J14 HTTP:86–91](<test/http_e2e/j14_trial_limits_http_test.dart#L86-L91>) بدلاً من الإبقاء على نص الرسالة في حقل الرمز. أخفق HTTP الأول في تأكيد J14 القديم وحده؛ بعد تصحيحه نجح J14 والتفعيل، وبقي فشل J11.2 المتذبذب في الجولة الكاملة الثانية ثم نجح ملفه منفرداً 5/5 كما طُلب، دون تعديل الاختبار؛ كلا الخرجين محفوظان في [تقرير التصحيح](<.agents/qa/trial_gaps_correction_report.md>).
- **تحقق الجولة الأولى (قبل المراجعة؛ ليس قبولاً للتصحيح):** حالتا الهاتف والمكتب في [trial_gaps_test.dart](<test/qa_e2e/trial_gaps_test.dart>) ضمن 19/19 ناجحة؛ انتهى التحقق السابق: 23/23 في ملف الانحدار؛ الملفات القديمة الـ34 أعطت 208 ناجحة / 34 متجاوزة سابقاً؛ اختبار هاتف PostgreSQL فُعّل صراحةً بـ`--run-skipped` ونجح ([السجل](<D:/qa/logs/trialgaps-j14-postgres-final.log#L1924>))؛ [ratchet ناجح](<D:/qa/logs/trialgaps-ratchet-final.log#L3>) دون رفع baseline. التحليل النهائي أظهر فقط معلومتي `use_build_context_synchronously` المعروفتين، exit 1 لا نجاحاً نظيفاً ([السجل](<D:/qa/logs/trialgaps-analyze-final.log#L3-L6>)).

- **تحقق التصحيح:** [red](<D:/qa/logs/trialgaps2_red.log>) كشف حقل `error` الخاطئ، ثم نجح ملفا التصحيح 41/41 في [green](<D:/qa/logs/trialgaps2_green2.log>)؛ نجح مجلد QA الكامل 602/skip واحد موروث. أول إعادة للملفات القديمة الـ34 أعطت 207 ناجحة/34 متجاوزة/فشل واحد لتأكيد عقد `error` القديم؛ صُحّح التأكيد إلى الرمز و`message`، ونجحت إعادة الملفات الـ34: 208 ناجحة/34 متجاوزة، exit 0، في [السجل](<D:/qa/logs/trialgaps2_existing34_complete.log#L24315>). نجح structural النهائي 924 واختبارات الأذونات النهائية 714/skip اثنتين، إضافة إلى 6 اختبارات PostgreSQL لتفعيل الملفين المتجاوزين و72 اختبار gate إضافياً؛ التحليل النهائي عاد exit 1 بالمعلومتين المعروفتين فقط. التفاصيل والأوامر ونتيجة HTTP في [تقرير التصحيح](<.agents/qa/trial_gaps_correction_report.md>). لا تُعدّ نتائج الجولة الأولى إعادة تحقق لهذه الجولة.

### DEFECT-083 — أنواع سندات المكتب اليدوية لا تُحتسب (S1 · TRIAL-DESKTOP-MANUAL-SOURCES · مُصلَح — بانتظار إعادة اختبار)
- **الجذر المؤكد أثناء مراجعة الإصلاح:** [شاشة سند القيد:103–107](<lib/presentation/accounting_picpos/journal_voucher_picpos_screen.dart#L103-L107>) تعرض `daily/adjustment/salary` وتكتبها في `referenceType` مع `isAutoPosted:false` عند [الحفظ:578–595](<lib/presentation/accounting_picpos/journal_voucher_picpos_screen.dart#L578-L595>). لكن شرط DAO والعدّاد كان يشترط NULL حصراً، فيرى القيد اليدوي كأنه نظامي.
- **الفشل قبل الإصلاح:** اختبارات مستقلة للأنواع الثلاثة حفظت قيداً فعلياً ثم توقعت العدد 1، فوجدته 0؛ 0 ناجح / 3 فاشلة في [السجل](<D:/qa/logs/trialgaps-desktop-red.log>). ليست فرضية من اسم النوع.
- **التصحيح بعد F4/F8:** مفردات [manual_journal_source.dart](<lib/core/trial/manual_journal_source.dart>) مشتركة بين حارس [accounting_dao_writes.dart](<lib/data/database/daos/accounting_dao_writes.dart>) و[العداد](<lib/data/database/daos/trial_usage_dao.dart>). يثبت [اختبار المفردات](<test/structural/manual_journal_sources_test.dart>) اتفاق قوائم الواجهات الثلاث دون إعادة بناء واجهات خارج النطاق. أُزيل ضجيج التنسيق دون رفع baseline.
- **قرار الترقية المنفّذ — أقرّه المالك 17/11/2026:** تُعفى تسميات المكتب التاريخية عند أول قراءة عدّ مفروضة بحد هوية ثابت محفوظ في `trial_manual_journal_grandfather_id`؛ تُعدّ التسميات الجديدة فقط بعده، ويبقى NULL القديم ووسم API محسوبين. [trial_journal_upgrade.dart](<lib/data/database/trial_journal_upgrade.dart>) يحفظ العلامة مرة واحدة، وتمنع [حماية إعدادات المضيف](<lib/services/sync/host_owned_setting_keys.dart>) كتابتها عبر API/المزامنة. لا إعادة تصنيف أو مسح للقيود.
- **نتيجة المراجعة وإعادة الاختبار:** كان عدّ أكثر من 50 صفاً تاريخياً مفاجئاً جزءاً مرفوضاً من الجولة الأولى. [red الترقية](<D:/qa/logs/trialgaps2_red_upgrade_sync.log>) أعطى 51 بدلاً من 0 للصفوف المعفاة. بعد التصحيح، اختبارات الأنواع وال51 والتثبيت المفعّل والهوية نجحت ضمن 49/49 النهائية، واختبار [البقاء بعد إعادة الفتح](<test/qa_e2e/trial_journal_counter_persistence_test.dart>) نجح ضمن QA الكامل 602/skip موروث واحد. يبقى F6 توثيقاً فقط؛ حُسم F7 لاحقاً بقرار المالك 17/11/2026، انظر DEFECT-084 و[trial_limits.md](<.agents/qa/trial_limits.md>).
- **اختبارات الجولة الأولى (قبل المراجعة):** [trial_gaps_test.dart](<test/qa_e2e/trial_gaps_test.dart>) تحقق من العدّ، حفظ تسمية النوع، ورفض القيد اليدوي 51 لكل نوع. نجحت الحالات الثلاث وكل ملف الانحدار آنذاك: 23/23، exit 0، في [السجل النهائي](<D:/qa/logs/trialgaps-green-final.log#L2130>). ونجح التكرار النهائي للملفات القديمة الـ34: 208 ناجحة / 34 متجاوزة سابقاً، exit 0، في [السجل](<D:/qa/logs/trialgaps-existing-tests-final.log#L19432>).

### DEFECT-084 — سندات التحويل لا تستهلك حصة القيود اليدوية (S2 · TRIAL-TRANSFER-VOUCHERS · مُصلَح — بانتظار إعادة اختبار)
- **القرار:** المالك 17/11/2026 أقرّ F4 كما نُفّذ، وقرر في F7 احتساب سندات التحويل ضمن الخمسين؛ لم يعد استثناء التحويل سياسة مقصودة.
- **الجذر:** صف السند `transfer_receipt/transfer_payment`، لكن قيده يحمل `receipt_voucher/payment_voucher`؛ حارس اليدوي والعدّاد استبعداه مع السندات النقدية العادية.
- **red الحقيقي:** [trial_transfer_vouchers_test.dart](<test/qa_e2e/trial_transfer_vouchers_test.dart>) أعطى 12 فشلاً قبل الإصلاح: العدد 0 بدلاً من 1، API يعيد 200 بدلاً من 402، 25 يدوي +25 تحويل تُعدّ 25، والطابور ينتهي `synced` بدلاً من `dead_letter`. [السجل](<D:/qa/logs/trialF7_red2_readable.log>). الجولة السابقة أخفقت بترجمة الاختبار بسبب استيراد part؛ صُحح الاستيراد أولاً، وليست تلك الجولة دليلاً على العيب.
- **الإصلاح:** [trial_transfer_journal.dart](<lib/data/database/trial_transfer_journal.dart>) يثبت المصدر من صف السند المرتبط على المضيف دون تغيير حقول الأستاذ؛ يستعمله حارس [accounting_dao_writes.dart](<lib/data/database/daos/accounting_dao_writes.dart#L110-L113>) وعداد [trial_usage_dao.dart](<lib/data/database/daos/trial_usage_dao.dart#L10-L23>). العد اتحاد مرة واحدة، والسندات السابقة لنفس cutoff معفاة. لا استعلام تصنيف إضافي أو كتابة جديدة على التثبيت المفعّل؛ تبقى قواعد ثقة API وإعادة `globalId` كما هي.
- **green الأول:** الجديد + trial gaps + ratchet: 50 ناجحة، exit 0، [السجل](<D:/qa/logs/trialF7_green1_readable.log#L4524>). نتائج التحقق الأوسع موثقة في [تقرير F7](<.agents/qa/trialF7_report.md>)؛ هذه حالة انتظار مراجعة القائد، لا قبول مستقل. النسخ السابقة تحت `D:\qa\backup-trialF7\`، بلا رفع baselines أو commit.

### DEFECT-085 — حالة وردية البيع لا تتحدث عند العودة من التبويب (S3)
- **البيئة والخطوات:** HONOR DNP-NX9، HEAD `42ae3fd3`، QA `picpos_qa_phone10` على 55432. دخول cashier، إضافة صنف، فتح وردية بصفر من تبويب الوردية، العودة للبيع.
- **الفعلي:** الوردية تعرض #1 مفتوحة، والبيع يبقي «يجب تأكيد وردية مفتوحة قبل الدفع». [بعد فتح الوردية](<D:/qa/phone_round10/manual/001_shift_open_confirmed.png>) و[البيع المتقادم](<D:/qa/phone_round10/manual/001_sale_after_shift.png>). إعادة تشغيل التطبيق دون مسح بيانات تزيل التنبيه.
- **الجذر والإصلاح:** [sale_page.dart](<mobile_pos/lib/screens/sale_page.dart#L202-L219>) يفحص bootstrap فقط عند العودة إن كان الكتالوج محملاً؛ أُضيف استدعاء `_refreshShift(online: true)` قبل إعادة إرسال المبيعات، بنفس حارس ربط الجهاز الحالي.
- **الاختبار:** [sale_shift_visibility_test.dart](<mobile_pos/test/sale_shift_visibility_test.dart>) يغطي فتح/إغلاق الوردية خارج شاشة البيع والعودة إليها. [red](<D:/qa/logs/phone_round10_shift_red2.log>) فشل الحالتين بالتنبيه القديم؛ [green](<D:/qa/logs/phone_round10_shift_green.log>) نجح 48 اختباراً متأثراً. أول صياغة على تخطيط الهاتف لم تُظهر footer ففشلت في setup؛ صُحح الاختبار لا المنتج ثم ثبت red الصحيح على التخطيط العريض. بُني APK عادي مصحح وثُبت بـ`install -r` دون مسح البيانات؛ أعيد فتح وإغلاق ورديتي QA #4/#5 بصفر دون مبيعات. عند العودة للبيع اختفى التنبيه بعد الفتح وظهر بعد الإغلاق، مع تأكيد شجرة UI ومراجعة [صورة الفتح المستقرة](<D:/qa/phone_round10/manual/001_fixed_shift_open_settled.png>) و[صورة الإغلاق المستقرة](<D:/qa/phone_round10/manual/001_fixed_shift_closed_settled.png>). مجموعة حزمة الكاشير كاملة نجحت 348 مع 3 متخطاة؛ structural نجح 924. الصور المبكرة قبل اكتمال جلب الحالة قد تعرض الحالة القديمة لحظياً؛ الحكم على الحالة المستقرة.

### DEFECT-086 — إعادة الإقران تترك الوردية بلا مسار استعادة (S2 · مفتوح)
- **الخطوات:** افتح وردية cashier، أعد تثبيت/إقران التطبيق بهوية جهاز جديدة ثم ادخل المستخدم والفرع نفسيهما. حدث فعلياً بعد تنظيف integration runner لتثبيته؛ الوردية #2 ظلت مفتوحة في QA.
- **الفعلي:** واجهة الوردية تقول «لا توجد وردية مفتوحة. افتح وردية للبدء بالبيع.»؛ فتح أخرى يرفض: «توجد وردية مفتوحة لهذا المستخدم والفرع. حدّث الحالة بدلاً من فتح أخرى.» لا زر تحديث أو استعادة ظاهر. [الصورة والشجرة](<D:/qa/phone_round10/manual/002_re_pair_conflict.png>).
- **المتوقع:** إرشاد صريح ومسار استعادة/إغلاق مُخوّل للوردية المرتبطة بالجهاز السابق، دون اقتراح فتح وردية سيُرفض ودون إسقاط حارس ربط الجهاز.
- **السبب المرجح:** [pos_session.dart](<mobile_pos/lib/session/pos_session.dart>) ينشئ deviceId جديداً، و[api_data_m1_pos_shifts.dart](<lib/services/api/data/api_data_m1_pos_shifts.dart#L54-L77>) يخفي الوردية المرتبطة بجهاز آخر. يحتاج قرار تعافٍ آمن لا إصلاح UI بسيط؛ لم تُعدّل روابط الوردية في SQL ولم يُكتب اختبار آلي جديد.
- **فقد أول إدخال:** ملاحظة منفصلة من 9ب لم تتكرر في الإدخال اليدوي عبر SwiftKey في الجولة 10؛ بقي `ارز` كاملاً بعد بيع جديد. لا تُضم إلى هذا العيب ولا تُسجل كإعادة إنتاج مؤكدة.

### DEFECT-087 — نص زر معاينة البيع مقصوص عند خط 1.3 (S3 · مفتوح)
- **البيئة:** الجولة 11، HEAD `64bcdcf9`، APK عادي جديد `com.picpos.pos`، vivo V2202 / Android 15 / 1080×2404، لغة عربية، `font_scale=1.3`، Gboard الأصلية. لا تعميم على HONOR/SwiftKey.
- **الخطوات:** دخول cashier/manager/admin، فتح شاشة البيع، النظر إلى زر «معاينة السعر» اللاصق قبل المعاينة؛ افتح لوحة البحث وأبقها ظاهرة، ثم أخفها. تكرر في كل هذه الحالات، قبل البيع وبعد «بيع جديد».
- **الفعلي:** عنوان الزر يلتف إلى سطرين ويُقطع أسفل السطر الثاني، فيظهر «السعر» غير مكتمل. شريط الأزرار وشريط الإجمالي يظلان بكامل ارتفاعهما مع IME؛ عند أعلى تمرير مساحة بطاقات الأصناف الظاهرة نحو35px فقط. هذه الأخيرة ملاحظة تضييق للعرض وليست ادعاءً أن التمرير لا يعمل.
- **الأدلة:** [دون لوحة](<D:/qa/phone_round11/manual/001_pos_home_font130.png>)، [مع Gboard مستقرة](<D:/qa/phone_round11/manual/001_pos_gboard_settled.png>)، [بعد مبيعات متعددة](<D:/qa/phone_round11/manual/001_pos_quick_actions_scrolled.png>)؛ XML مرفق لكل صورة. البحث العربي أدخل النص الصحيح؛ لا overflow exception مثبت ولا فقد focus من هذه الملاحظة.
- **المتوقع:** عنوان كامل قابل للقراءة بخط1.3، مع شريط دفع مضغوط عند IME كما في التصميم. لم يُصلح المنتج ولم تُعدّل الاختبارات/الـgoldens؛ يحتاج اختبار تخطيط يفشل أولاً قبل أي إصلاح.
- **الحالة: مُصلَح آلياً —** في عرض ≤380dp ومقياس ≥1.2 يستخدم الزر التسمية المختصرة من `S.table`؛ اختبار الانحدار أثبت الحالة الحمراء السابقة (ارتفاع النص 62px مقابل 56px) ثم اجتاز المقاسين وإزاحات IME الست. `flutter analyze` بلا ملاحظات و`flutter test` كامل: 404 ناجح، 3 متخطاة. لا اختبار على هاتف حقيقي.

### DEFECT-088 — أمر البناء الحرفي `flutter build windows --release` ينتج exe لا يفتح قاعدته (S2 · مفتوح، مسار البناء)
- **البيئة:** HEAD `7d6f35fb`، بناء RC1 داخلي 18/11/2026، [التقرير](<.agents/qa/rc1_release_clean_arabic_report.md>).
- **الخطوات:** `flutter build windows --release` بلا `build_picpos.bat`، ثم تشغيل `PicPos.exe` على مجلد بيانات جديد (`PICPOS_DATA_DIR`).
- **الفعلي:** `sqlite3.dll` في مجلد الإصدار 1,665,536 بايت بلا علامة sqlcipher (التي يستبدلها `build_picpos.bat` الخطوة 5 بنسخة 5,427,200). التطبيق يرفض فتح القاعدة (fail-closed): `[RECONCILE-FAIL] DB_READ_ERROR` ... «المحرّك المحمَّل ليس SQLCipher»، ولا يقلع المعالج. كما أن الأمر بلا `--dart-define=APP_BRAND=picpos` يبني هوية UralCash (عنوان النافذة، `uralcash_unified.db`).
- **التقييم:** السلوك موثّق في [build_picpos.bat:107-146](<build_picpos.bat#L107-L146>) ولا يوجد حارس يمنع تسليم ناتج الأمر الخام. إجراء: لا يُسلَّم إلا ناتج `build_picpos.bat`؛ يُقترح حارس في CMake/نص ما بعد البناء. لم يُعدَّل شيء.

### DEFECT-089 — نافذة معالج الإعداد الأول لا تستجيب لطلب الإغلاق WM_CLOSE (S3 · مفتوح)
- **الخطوات:** شغّل exe Release على بيانات جديدة (تظهر «إعداد النسخة» 1 من 6)، أرسل `CloseMainWindow()` (= WM_CLOSE، مكافئ زر X) وانتظر 20 ثانية.
- **الفعلي:** العملية باقية والنافذة بلا تغيّر (لقطة بعد الإغلاق مطابقة بالهاش للأولى). السبب المرجّح: [main_desktop.dart:34](<lib/main_desktop.dart#L34>) `setPreventClose(true)` بينما `onWindowClose` في [app_main_screen.dart:230](<lib/app_main_screen.dart#L230>) لا يُركَّب قبل اكتمال الإعداد. لم يُختبر نقر X فيزيائياً؛ شاشة «يعمل بالفعل» (النسخة الثانية) لها زر «إغلاق» وقد أُغلقت به مرة، وفشل النقر الآلي مرة أخرى (غير حاسم).
- **الأثر:** لا إيقاف نظيف للتطبيق أثناء المعالج؛ في الاختبار أُنهيت العملية بـ`Stop-Process` فاختُبرت إعادة التشغيل بعد إنهاء قسري لا بعد إغلاق نظيف.
- **الحالة: مُصلَح — بانتظار إعادة اختبار على exe Release.** [first_run_window_close.dart](<lib/presentation/screens/first_run/first_run_window_close.dart>) يركّب مستمع الإغلاق داخل المعالج: حوار تأكيد، انتظار اكتمال الإعداد الجاري، حفظ المسودة (`flushForExit`) قبل إغلاق القاعدة، وتبقى النافذة مفتوحة عند فشل الحفظ. اختبارات: [window_close](<test/widget/first_run/first_run_window_close_test.dart>) و[exit_flush](<test/unit/first_run/first_run_exit_flush_test.dart>). لم يُجرَّب WM_CLOSE فعلياً على exe بعد.

### DEFECT-090 — اسم صنف أطول من 200 حرف يعيد 500 بجسم يسرّب بنية داخلية (S3 · مفتوح)
- **الخطوات:** `POST /api/products` باسم عربي من 367 حرفاً (جهاز مقترن، جلسة admin).
- **الفعلي:** HTTP 500، جسم 2211 بايت: `Failed to create product: InvalidDataException: Sorry, ProductsCompanion(...)` يتضمن كل حقول الصف وسبب `name: Must at most be 200 characters long`. المتوقع 400/422 برسالة تحقق قصيرة. الاسم ≤200 (183 حرفاً عربياً) يمر سليماً. الدليل: `overLongNameStatus` في `D:\qa\rc1_arabic_out\rc1_arabic_results.json`، والاختبار [rc1_arabic_path_test.dart](<test/rc1_arabic/rc1_arabic_path_test.dart>).
- **الحالة: مُصلَح — بانتظار إعادة اختبار على exe.** [api_text_validation.dart](<lib/services/api/api_text_validation.dart>) يعيد 422 برمز `text_too_long` وحقل ورسالة بشرية بلا كتابة؛ و`ApiErrors.middleware` صار الطبقة الخارجية ويحجب أجسام الأخطاء المسرِّبة (`*Companion(` وأنواع الاستثناءات). اختبار: [api_text_validation_regression_test.dart](<test/integration/api_text_validation_regression_test.dart>).

### DEFECT-091 — قيد مسودة معتمد من الهاتف يبقى `status='draft'` رغم `is_posted=true` (S3 · مفتوح، يحتاج فرزاً)
- **الخطوات:** جولة الهاتف 12 (HONOR): اعتماد قيد مسودة JE-2026-00010 من تطبيق الإدارة عبر `journal.approve` موقَّع؛ نفّذه `AdminCommandExecutor` على قاعدة PG (`picpos_qa_phone12_admin`).
- **الفعلي:** `journal_entries#10`: `is_posted=t, approved_by=1, approved_at` مضبوطة، لكن `status='draft'` (بينما القيود المرحَّلة الأخرى `status='posted'`، والمرفوض `status='rejected'`). `approveJournalEntry` ([accounting_dao_writes.dart](<lib/data/database/daos/accounting_dao_writes.dart>) سطر 1771) يحدّث `is_posted/needs_approval/approved_by/approved_at` ولا يمسّ `status`. [الدليل](<D:/qa/phone_round12/admin-sql.txt>).
- **الأثر المحتمل:** أي تقرير/مزامنة/استعلام يعتمد عمود `status` يرى قيداً معتمداً كمسودة. **لم أتحقق** هل المسار المكتبي اليدوي له السلوك نفسه، ولا من أن أي تقرير يعتمد `status` فعلاً. لم يُصلَح.
- **الحالة: مُصلَح — بانتظار إعادة اختبار على exe/هاتف.** الفرز: لا يوجد في `lib` أي قارئ لـ`journal_entries.status` (الأستاذ وميزان المراجعة وكل `accounting_*` والمزامنة تعتمد `is_posted`؛ والعمود خارج Drift فلا يُسلسَل بالمزامنة)، والترحيل اليدوي المباشر يأخذ الافتراضي `'posted'`؛ فالعيب في اتساق البيانات/التدقيق/الأدوات الخارجية. الإصلاح: `approveJournalEntry` يضبط `status='posted'` في الـUPDATE نفسه داخل المعاملة، و`repairApprovedDraftJournalStatus` (متعادل) يصحّح بالإقلاع القيود القديمة `draft`+`is_posted`. اختبار: [journal_approval_sets_posted_status_test.dart](<test/unit/journal_approval_sets_posted_status_test.dart>). ملاحظة غير مُصلَحة: مسودة الواجهة المكتبية (`createJournalEntry(asDraft:true)`) تبقى `status='posted'` مع `is_posted=false` (عكس العيب).

### DEFECT-092 — لا تظهر نتائج بحث الأصناف فوق SwiftKey في شاشة البيع عند خط 1.3 (S3 · مفتوح)
- **الخطوات:** HONOR، `font_scale=1.3`، SwiftKey (العربية مصري)، كاشير مقترن بوردية؛ نقر خانة البحث وكتابة `ارز`.
- **الفعلي:** الاستعلام يُدخل ويُطابق (النتائج صحيحة بـXML بعد إخفاء اللوحة) لكن أثناء الكتابة لا يظهر أي بطاقة نتيجة؛ يبقى شريط رفيع فقط بين تبويبي «الأصناف/الفاتورة» وصف الأزرار السريعة وشريط الدفع. [لقطة مع اللوحة](<D:/qa/phone_round12/manual/112_arz_items.png>) و[بعد الإخفاء](<D:/qa/phone_round12/manual/113_arz_after_back.png>). يوافق ملاحظة الجولة 11 على Gboard/vivo («شريط صغير من بطاقات النتائج»).
- لم يُصلَح.
- الحالة: أُصلح التخطيط؛ `flutter analyze` بلا مشكلات، واختبار DEFECT-092 نجح للحالات 360×640/260 و411×891/330 و393×852/420، ومجموعة `flutter test` نجحت (409 ناجح، 3 متخطاة). لم تتغير goldens؛ لم يُجرَ اختبار هاتف حقيقي.
- تحقق (متابعة بعد Luna): في `mobile_pos` نجح `flutter analyze` (بلا مشكلات) وأمر `flutter test test/quick_sale_font_scale_regression_test.dart test/defect_092_keyboard_results_test.dart` (087 عند 360×640 وkPhone بإزاحات 0/260/330 + 092 بالأحجام الثلاثة) ثم `flutter test` كاملاً: 409 ناجح، 3 متخطاة، دون تعديل أي اختبار؛ السجلات في `D:\qa\logs\d092_*.log`. لم تتغير goldens. لم يُجرَ اختبار هاتف حقيقي (يبقى: مُصلَح آلياً — بانتظار إعادة اختبار الهاتف). ملاحظة: شبكة الكتالوج تُركَن أثناء IME دائماً (حتى مع نتائج فارغة).

### DEFECT-093 — خصم السطر يُحتسب مرتين في _m1PosSale ← 422 totals_mismatch (S3 · إصلاح الخادم)
- **قبل:** معاينة `POST /api/m1/pos/sales` تقرأ `discount` كخصم فاتورة إضافي وتعيد فيه مجموع خصم السطر والفاتورة؛ إعادة الرد للإنشاء تضيف خصم السطر مرة ثانية. سطر 100 بنسبة 5% يعطي 95 في المعاينة ثم يحاول الإنشاء حساب 90. ثبت الاختبار الأحمر بعد إعداد إقران صالح: 422 `totals_mismatch` مع اختلاف الخصم والضريبة والإجمالي، لا فشل إعداد؛ [السجل](<D:/qa/logs/m1_line_discount_red.log>).
- **الإصلاح:** [api_routes_m1_pos.dart](<lib/services/api/routes/api_routes_m1_pos.dart>) يمرّر `discountIncludesLines: true` من الإنشاء فقط، فيطرح مجموع خصوم السطور من خصم الرأس بحد أدنى صفر كما يفعل المسار العام. المعاينة الأولية تحتفظ بمعنى خصم الفاتورة الإضافي؛ حقول الرد لم تتغير. الحارس يستقبل الخصم الكلي في الحالتين، فلا يُطرح خصم السطر من خصم الفاتورة عند فحص السقف في المعاينة. لم يتغير حارس `totals_mismatch` أو صلاحيات/سقوف الحارس العام.
- **بعد (متحقق آلياً):** رد المعاينة ينشئ فاتورة بالخصم والضريبة والإجمالي نفسيهما، سواء أُرسلت أرقام السطر المحسوبة أم حُذفت. رأس أقل من خصوم السطور أو إجمالي متلاعب به يبقى 422؛ خصم بلا صلاحية أو فوق السقف يبقى 403.
- **التغطية:** [m1_pos_line_discount_contract_test.dart](<test/integration_devices/m1_pos_line_discount_contract_test.dart>) يغطي غياب الخصم، السطر فقط، الرأس فقط، اجتماعهما، ضريبة 16% شاملة وغير شاملة، وJOD بثلاث خانات والخصم قبل الضريبة. مبلغ السطر الثابت 1.235 يمثَّل بالنسبة المكافئة على السطر 100 وفق عقد `items[].discount` الحالي (نسبة، لا حقل مبلغ جديد). [j16_phone_line_price_discount_http_test.dart](<test/http_e2e/j16_phone_line_price_discount_http_test.dart>) تحوّل من توقع الخلل إلى نجاح 200 مع فحص الصفوف المحفوظة، وفحص تجاوز سقف السطر والرأس.
- **التحقق النهائي:** [اختبار العقد](<D:/qa/logs/m1_line_discount_final.log>) 10/10، بما فيه حمولة الحاسبة المحلية الفعلية `PosInvoiceCalculator` (قراءة/استيراد فقط، بلا تعديل للهاتف). [عقد البيع القائم](<D:/qa/logs/m1_discount_test_integration_devices_m1_pos_sale_contract_test.log>) 7/7، [حارس API](<D:/qa/logs/m1_discount_test_integration_api_sale_price_discount_guard_test.log>) 7/7، [حارس الخصم الخالص](<D:/qa/logs/m1_discount_test_unit_server_price_discount_guard_test.log>) 15/15. شُغّلت الملفات منفردة بالأمر `& D:\qa\tools\flutter_serial.ps1 flutter test <file> --timeout=3m`.
- **حراس إضافيون:** `permission_enforcement_coverage_test` 5/5، `api_handler_perm_gate_grep_test` 12/12، `printing_characterization_test` 6/6 (كلها تحت `test/unit/`، بالأمر السابق ملفاً ملفاً).
- **HTTP/PG:** الأمر `powershell -NoProfile -ExecutionPolicy Bypass -File .\tool\pg\run_http_e2e.ps1` بلا `-ProjectRoot` شغّل المجموعة: [60 ناجحاً وفشلان](<D:/qa/logs/http_e2e_20261119_042854.log>)، خروج 1. `j16` ناجح داخلها و[منفرداً 2/2](<D:/qa/logs/m1_discount_j16_single.log>) مع `--timeout=3m --no-pub --tags needs_postgres --run-skipped --concurrency=1 -r expanded`. الفشلان خارج M1 المعدّل: `J5.1` التقط صف `shifts/open` من الصندوق ثم توقع فاتورة فوجد صفراً؛ `J11.2` فشل محلياً لأن «صنف أ» غير متوفر في أي مستودع. أعيد الملفان منفردين بنفس أعلام PG: [j05: 2/2](<D:/qa/logs/m1_discount_j05_isolated.log>) و[j11: 5/5](<D:/qa/logs/m1_discount_j11_isolated.log>)؛ لم يُصلَحا أو يُضعَّفا. المجموعة الكاملة ليست خضراء رغم نجاح الإعادتين.
- **حدود البوابة:** `& D:\qa\tools\flutter_serial.ps1 flutter test test/structural --timeout=3m` أعاد [926 ناجحاً وفشلاً واحداً](<D:/qa/logs/m1_discount_test_structural.log>) (خروج 1): `file_size_ratchet` كشف نمو ملفَي العمل الموازي [sales_report_screen.dart](<lib/presentation/screens/reports/sales_report_screen.dart>) إلى 64011 مقابل 63273، و[sales_invoice_save_edit.dart](<lib/presentation/screens/widgets/sales_invoices/sales_invoice_save_edit.dart>) إلى 57140 مقابل 47639 بايت. لم يُلمسا في هذه المهمة ولم يُرفع السقف. `& D:\qa\tools\flutter_serial.ps1 flutter analyze lib` أعاد [الملاحظتين المعروفتين فقط](<D:/qa/logs/m1_discount_analyze_lib.log>) (`use_build_context_synchronously` في purchase/sales returns، خروج 1)، بلا أخطاء أو تحذيرات إضافية.
- **الحالة:** إصلاح الخادم متحقق آلياً، مع قيود البوابة المذكورة. استُخدم PG القائم `127.0.0.1:55432` و`fsync=off` دون إيقاف/إعادة تشغيل؛ حُذفت قواعد الاختبارات الثلاث الخاصة بهذه الجلسة فقط بعد انتهائها. لا تجربة هاتف حقيقي، ولا تعديل للزر (بعد RC1)، ولا Drift/build_runner/pubspec أو commit/push، وكل تغييرات العاملين والمالك تُركت كما هي.