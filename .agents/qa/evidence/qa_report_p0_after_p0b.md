# تقرير الجودة الآلي — PicPos ERP

> مولَّد آلياً بـ`tool/qa_report.dart` — لا يُعدَّل يدوياً.

| البند | القيمة |
|---|---|
| التاريخ | 2026-11-13T18:44:37.396914 |
| commit | `e3ca6160` (فرع `feat/invoice-designer-phase1-20261108`) · ملفات غير ملتزمة في الشجرة: 23 |
| Flutter | Flutter 3.41.2 • channel stable • https://github.com/flutter/flutter.git |
| النظام | windows "Windows 11 Pro" 10.0 (Build 26300) |
| الأمر | `flutter test --reporter json test/qa_e2e/mst_retail_chain_test.dart test/qa_e2e/int_scenarios_test.dart test/scenarios/sc_a_cash_sale_cycle_test.dart test/scenarios/sc_b_credit_sale_receipts_test.dart test/scenarios/sc_n_api_sale_test.dart test/scenarios/sc_c_sales_return_void_test.dart test/scenarios/sc_c2_cancel_sales_return_test.dart test/scenarios/sc_c3_return_link_by_gid_test.dart test/scenarios/sc_c4_voided_after_return_report_test.dart test/scenarios/picpos_quick_return_cart_test.dart test/scenarios/no_invoice_return_sold_cap_test.dart test/scenarios/quick_return_cost_and_log_test.dart test/scenarios/qa_sales_return_cancel_test.dart test/scenarios/qa_sales_return_accounting_test.dart test/scenarios/qa_quotation_conversion_test.dart test/scenarios/qa_quotation_edit_test.dart test/scenarios/qa_sales_order_flow_test.dart test/scenarios/sc_d_purchase_cycle_test.dart test/scenarios/sc_f_inventory_test.dart test/scenarios/sc_m_bins_fefo_test.dart test/scenarios/sc_h_shift_test.dart test/scenarios/sc_j_fiscal_period_test.dart test/scenarios/sc_k_trial_balance_test.dart test/scenarios/sc_l_permissions_test.dart test/qa_e2e/p0b_money_stock_test.dart test/qa_e2e/p0b_controls_test.dart test/qa_e2e/p0b_flows_test.dart test/qa_e2e/p0b_hunt_test.dart` |
| المجموعة | `--suite p0` |
| المدة | 3m 10s |
| exit code (flutter test) | 0 |

## الإجمالي

| passed | failed | skipped (عيب) | skipped (أخرى) | load errors |
|---|---|---|---|---|
| 202 | 0 | 7 | 1 | 0 |

## الأقسام

| القسم | الأولوية | الوصف | passed | failed | skipped | عيوب مفتوحة |
|---|---|---|---|---|---|---|
| MST | p0 | السلسلة الرئيسية للتجزئة (MST-001…017) | 40 | 0 | 0 | 0 |
| INT | p0 | سيناريوهات التكامل (INT-001…015) | 7 | 0 | 0 | 0 |
| SAL | p0 | المبيعات والبيع النقدي/الآجل/API | 13 | 0 | 2 | 2 |
| RET | p0 | مرتجعات المبيعات والاستبدال | 47 | 0 | 1 | 1 |
| QUO | p0 | عروض الأسعار وطلبات البيع | 27 | 0 | 1 | 1 |
| PUR | p0 | المشتريات ومرتجعها | 6 | 0 | 2 | 2 |
| INV | p0 | المخزون والمواقع/الصلاحية | 8 | 0 | 1 | 0 |
| SHF | p0 | الورديات | 10 | 0 | 0 | 0 |
| ACC | p0 | المحاسبة: فترات وميزان | 18 | 0 | 0 | 0 |
| SEC | p0 | الصلاحيات | 7 | 0 | 0 | 0 |
| P0B | p0 | تكميلي P0-B (المال/المخزون/الضوابط) — تُصنَّف حالاتها على الأقسام بمعرّف السيناريو في اسمها | 0 | 0 | 0 | 0 |
| PRR | p0 | مرتجع المشتريات | 2 | 0 | 0 | 0 |
| PTY | p0 | العملاء والموردون | 5 | 0 | 0 | 0 |
| TRF | p0 | التحويلات المخزنية | 4 | 0 | 0 | 0 |
| PRD | p0 | الأصناف والأسعار | 1 | 0 | 0 | 0 |
| TRS | p0 | الخزينة والسندات | 3 | 0 | 1 | 1 |
| RPT | p0 | التقارير | 4 | 0 | 0 | 0 |

## الاختبارات الفاشلة

لا شيء.

## العيوب المفتوحة (اختبارات `skip: DEFECT-…`)

| العيب | القسم | الاختبار | السبب | الخطورة (السجل) |
|---|---|---|---|---|
| DEFECT-010 | SAL | [SAL-004] دفع متعدد (نقدي 200 + بطاقة 160) [SAL-004] [DEFECT-010] (استثنائي) دفع ناقص في «مختلط» بلا عميل يجب أن يُرفض بلا أثر | DEFECT-010: فاتورة بلا عميل بدفع ناقص/آجل تُحفظ وتُنشئ مديونية 1121 بلا طرف | S2 |
| DEFECT-010 | SAL | [SAL-004] دفع متعدد (نقدي 200 + بطاقة 160) [SAL-004] [DEFECT-010] بيع آجل بلا عميل يجب أن يُرفض (لا ذمة بلا طرف) | DEFECT-010: فاتورة بلا عميل بدفع ناقص/آجل تُحفظ وتُنشئ مديونية 1121 بلا طرف | S2 |
| DEFECT-011 | QUO | [QUO-001] إنشاء عرض سعر بأصناف وخصم [QUO-001] [DEFECT-011] أرقام العروض فريدة حتى بعد حذف عرض قديم (لا تصادم count+1) | DEFECT-011: ترقيم العرض count+1 يكرّر رقماً بعد حذف عرض قديم (لا فهرس فريد) | S3 |
| DEFECT-012 | RET | [RET-011] استبدال/مرتجع فاتورة بطاقة [RET-011] [DEFECT-012] مرتجع فاتورة بطاقة: خزنة البنك = حسابها في الأستاذ | DEFECT-012: مرتجع الجزء البنكي يُقيَّد على الحساب المعيَّن 1113 لا على حساب خزنة البنك المرتبطة | S2 |
| DEFECT-012 | TRS | [TRS-008] مراجعة الأرصدة: الصندوق = الأستاذ [TRS-008] [DEFECT-012] مرتجع فاتورة «مختلطة»: خزنة البنك = حسابها في الأستاذ | DEFECT-012: مرتجع الجزء البنكي يُقيَّد على الحساب المعيَّن 1113 لا على حساب خزنة البنك المرتبطة | S2 |
| DEFECT-013 | PUR | [PUR-005] (استثنائي) شراء بتكلفة صفر أو كمية صفر [PUR-005] [DEFECT-013] كمية صفر تُرفض بلا أثر | DEFECT-013: الخدمة تقبل شراءً بكمية 0 (فاتورة فارغة)؛ الرفض 422 على API فقط | S3 |
| DEFECT-013 | PUR | [PUR-005] (استثنائي) شراء بتكلفة صفر أو كمية صفر [PUR-005] [DEFECT-013] تكلفة صفر تُرفض ولا تخفض متوسط التكلفة | DEFECT-013: الخدمة تقبل تكلفة وحدة 0 فيهبط WAC من 60 إلى 49.83؛ الرفض 422 على API فقط | S3 |

> ℹ عيوب مفتوحة في السجل بلا اختبار `skip` ظاهر في هذا التشغيل: DEFECT-001, DEFECT-002, DEFECT-003, DEFECT-004, DEFECT-005, DEFECT-006, DEFECT-007, DEFECT-008, DEFECT-009

## حالات skip أخرى (بلا رقم عيب)

- **INV** — بيع عبر الـorchestrator يصرف من أقرب دفعة انتهاءً ويطابق قيد التكلفة بتكلفة الدفعة — مغطّى في test/integration/mc1_bins_fefo_test.dart (وbatch_fefo_expiry_order_test.dart)؛ لم يُكرَّر. الجزء غير المغطّى: ربط تكلفة الدفعة الفعلية بقيد COGS من الـorchestrator.

## بوابة الإصدار (qa_master_plan §9)

| # | البند | النتيجة | الدليل |
|---|---|---|---|
| G1 | كل سيناريوهات P0 المؤتمتة خضراء | ☑ آلي: اجتاز | P0: 210 حالة، فاشل=0 |
| G2 | سلسلة MST خضراء (S فقط هنا؛ H+C والهاتف يدوياً) | ☐ جزئي: S أخضر | MST-017 غير مؤتمت |
| G3 | تشغيل الحزمة الكاملة | ☐ يدوي | هذا التقرير: --suite p0 (28 هدف) |
| G4 | known_failures فارغة لأقسام P0 | ☑ آلي: اجتاز | الملف غير موجود (= فارغة) |
| G5 | اختبارات Postgres `pg` | ☐ يدوي | خارج نطاق هذا السكربت |
| G6 | `flutter analyze lib tool` بلا أخطاء | ☑ آلي: اجتاز | 3 issues found. (ran in 19.8s) — errors=0 warnings=0 infos=3 |
| G7 | لا عيب S1/S2 مفتوح | ☒ آلي: فشل | DEFECT-001(S2), DEFECT-002(S2), DEFECT-003(S2), DEFECT-006(S2), DEFECT-007(S2), DEFECT-010(S2), DEFECT-012(S2) |
| G8 | كل إصلاح له تأكيد إعادة اختبار | ☐ يدوي | عمود «دليل إعادة الاختبار» في السجل |
| G9 | قائمة التحقق اليدوية موقعة | ☐ يدوي | طابعة/تثبيت/APK/48 ساعة |
| G10–G12 | تجميع/ملاحظات الإصدار/الاعتماد | ☐ يدوي | — |

## كتلة التوقيع

| الدور | الاسم | التوقيع | التاريخ |
|---|---|---|---|
| المطوّر الرئيسي — «التنفيذ اكتمل والتقرير مولَّد آلياً» | | | |
| مسؤول الجودة الداخلي — «البوابة G1–G11 مجتازة» | | | |
| مالك المنتج — «النطاق والقرارات كما اتُّفق» | | | |
| مختبِر الجودة — «الاستلام» ثم «القبول/الرفض» | | | |
