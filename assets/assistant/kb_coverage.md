# تغطية قاعدة معرفة المساعد (مولَّد: لا تعدّله يدوياً)

مولَّد بـ`dart run tool/gen_assistant_kb.dart`.

## العدّ

- إجمالي البطاقات: 601
- مولَّدة: 439، يدوية: 162
- نوع screen: 89
- نوع permission: 279
- نوع message: 43
- نوع purpose: 58
- نوع status: 10
- نوع procedure: 75
- نوع concept: 33
- نوع limit: 14

## المصادر المغطاة

- الشاشات: `lib/app_main_screen_catalog.dart` (الاسم والمعرّف) + `lib/core/enums/app_screen.dart` (الرقم) + خرائط صلاحيات الشاشات في `lib/data/providers/` (الصلاحية المطلوبة).
- الصلاحيات: السجل المركزي `packages/picpos_permissions` (الاسمان، الفئة، رقم المصفوفة أو المقترح، الحرجة).
- أغراض الحسابات: `account_purpose_registry.dart` + أسماؤها العربية من `account_mapping_purposes.dart`.
- الرسائل: `friendly_error.dart` (كل التصنيفات) وثماني رسائل رفض مسمّاة (قيد غير متوازن، تسلسل الإقفال وإعادة الفتح) بقوالبها بلا قيم، كل جزء منها مفحوص حرفياً في مصدره عند التوليد.
- الحالات: حالات مستند التحويل المخزني من `transfer_status_bar.dart`.

## غير مغطى (وسببه)

- مسار الشاشة في القوائم ومجموعة القائمة: تركيب القوائم موزَّع على ملفات ديناميكية (ترتيب/إخفاء بحسب النشاط)؛ لا استخراج نصي آمن.
- من يملك الصلاحية افتراضياً بحسب الدور: `RoleGrantMatrix` يستعمل ثوابت `Perm` وتوسعات وملف v201 داخل `lib/`؛ لا يُستورد من المولِّد ولا يُحلَّل نصياً بأمان. يُترك الحقل فارغاً ولا يُخترع.
- رسائل `assets/i18n/en.json` الآلاف وربطها بشاشتها (`catalog_ar.json`): لم تُصنَّف الرسائل الدالة على المنع بلا تخمين؛ تأتي في دفعة لاحقة بقائمة صريحة.
- بنود كتالوج التقارير (`reports_picpos_catalog_*`): لم تُحلَّل في د-1.
- حالات الفوترة الإلكترونية، مسارات التشغيل الأول، سلّم الضريبة، حالات الدفع: لا تعريفات مركزية تحققتُ من أمان استخراجها.
- رسائل DAO الأخرى غير المترجمة (نصوص رُميت من الـDAO): غير مغطاة عدا ما ذُكر.
- الشاشات في خرائط الصلاحيات وليست في الكتالوج (مسارات فرعية): 0 معرّفاً؛ لا بطاقة لها.
- شاشات الكتالوج بلا صلاحية في الخرائط: 0.
- أغراض بلا اسم عربي في شاشة الربط: 14 (تُعرض بمفتاحها).

## ملاحظات التوليد
- الشاشة dashboard: التسمية في الكتالوج "Dashboard" ليست عربية
- شاشات الكتالوج بلا بطاقة لأن لا باقة PicPos تبلغها (مستبدَلة أو متقاعدة في screen_registry.dart): parties، hr، stockRequisitions، distribution، cycleCounting، syncConflicts، auditDashboard

## السيناريوهات وبطاقاتها (كتالوج التصميم §1)

- S01: 4 بطاقة: msg.period_close_sequence، perm.fiscal_period_close، proc.close_month، screen.fiscalYear
- S02: 4 بطاقة: msg.year_close_open_periods، msg.year_close_sequence، perm.fiscal_year_close، screen.fiscalYear
- S03: 6 بطاقة: concept.close_sequence_rule، msg.period_close_sequence، msg.period_close_year_closed، msg.period_reopen_sequence، msg.purchase_return_period_closed، proc.close_month
- S04: 6 بطاقة: msg.period_reopen_sequence، msg.period_reopen_year_closed، msg.reopen_permission_denied، perm.modify_closed_period، proc.reopen_period، screen.fiscalYear
- S05: — (لا بطاقة بعد)
- S06: — (لا بطاقة بعد)
- S07: — (لا بطاقة بعد)
- S08: — (لا بطاقة بعد)
- S09: 2 بطاقة: concept.minor_unit_balance، msg.journal_unbalanced
- S10: 2 بطاقة: concept.minor_unit_balance، msg.journal_unbalanced
- S11: 60 بطاقة: msg.stock_count_account_unlinked، purpose.accrued_salaries، purpose.applied_overhead، purpose.bank، purpose.bank2، purpose.capital، …
- S12: 4 بطاقة: msg.stock_count_account_unlinked، purpose.goods_in_transit، purpose.inventory، screen.accountMapping
- S13: — (لا بطاقة بعد)
- S14: 1 بطاقة: concept.ar_reconciliation
- S15: — (لا بطاقة بعد)
- S16: — (لا بطاقة بعد)
- S17: 4 بطاقة: screen.financialStatements، screen.generalLedger، screen.journalEntries، screen.trialBalance
- S18: 1 بطاقة: purpose.cash_rounding
- S19: 1 بطاقة: limit.phase1_guidance_only
- S20: — (لا بطاقة بعد)
- S21: — (لا بطاقة بعد)
- S22: — (لا بطاقة بعد)
- S23: 1 بطاقة: concept.tax_inclusive_prices
- S24: — (لا بطاقة بعد)
- S25: 1 بطاقة: screen.eInvoice
- S26: 1 بطاقة: screen.eInvoice
- S27: 1 بطاقة: limit.no_legal_advice
- S28: 2 بطاقة: concept.cost_hidden_from_cashier، perm.products_cost_view
- S29: 3 بطاقة: concept.cost_hidden_from_cashier، perm.roles_manage، proc.grant_permission
- S30: — (لا بطاقة بعد)
- S31: 1 بطاقة: perm.roles_manage
- S32: — (لا بطاقة بعد)
- S33: — (لا بطاقة بعد)
- S34: — (لا بطاقة بعد)
- S35: 1 بطاقة: proc.import_products_excel
- S36: 2 بطاقة: msg.import_products_errors، proc.opening_balances
- S37: 12 بطاقة: proc.stock_transfer، screen.stockTransfer، status.transfer.approved، status.transfer.cancelled، status.transfer.closed، status.transfer.draft، …
- S38: 13 بطاقة: concept.goods_in_transit، purpose.goods_in_transit، screen.stockTransfer، status.transfer.approved، status.transfer.cancelled، status.transfer.closed، …
- S39: 3 بطاقة: msg.transfer_self_approval، perm.stock_adjust_approve، screen.stockTransfer
- S40: 1 بطاقة: concept.stock_vouchers
- S41: 1 بطاقة: proc.stock_count
- S42: 1 بطاقة: concept.zero_cost_policy
- S43: 6 بطاقة: proc.add_party، report.customer_statement، report.supplier_statement، screen.customers، screen.party_statement، screen.reports
- S44: 3 بطاقة: concept.purchase_amounts_hidden، screen.reports، screen.today_sales
- S45: 1 بطاقة: screen.reports
- S46: 1 بطاقة: screen.financePerformance
- S47: 2 بطاقة: perm.audit_view، screen.activityLog
- S48: — (لا بطاقة بعد)
- S49: 1 بطاقة: screen.branches
- S50: — (لا بطاقة بعد)
- S51: — (لا بطاقة بعد)
- S52: — (لا بطاقة بعد)
- S53: — (لا بطاقة بعد)
- S54: — (لا بطاقة بعد)
- S55: — (لا بطاقة بعد)
- S56: — (لا بطاقة بعد)
- S57: — (لا بطاقة بعد)
- S58: — (لا بطاقة بعد)
- S59: 1 بطاقة: limit.phase1_guidance_only
- S60: 1 بطاقة: limit.phase1_guidance_only
