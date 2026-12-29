# RP4 — ت3-ج: المحاسبة والضريبة والأصول والتصنيع والموارد والرقابة

الشجرة `D:\PICPOS-lanes\rp4`، الفرع `lane/rp4`، الأساس `8ea840469`. بلا commit. لا شاشة جديدة ولا مخطط ولا `pubspec`.

## ما أضيف

`lib/data/reporting/datasets/adapters/`:

| المصدر | يغلّف |
|---|---|
| `ledger_accounts` | `getTrialBalance`، `getIncomeStatement`، `getBalanceSheet`، `getCashFlowStatement` |
| `journal_lines` | `getAccountLedger`؛ ومراكز التكلفة من `getIncomeStatement(costCenterId:)` |
| `tax_entries` | `getTaxReport`، `getSalesTaxByRate` |
| `ledger_reconciliation` (غير المخزون) | `getArReconciliation`، `getVatReconciliationData`، `getPostingReconciliation` |
| `einvoice_submissions`، `production_orders` | قراءة مباشرة؛ تكلفة الإنتاج المكتوبة على الأمر |
| `assets`، `asset_depreciations` | أرقام شاشة الأصول ولقطة `getAssetSnapshotsAsOf` |
| `attendance_days`، `payroll_lines` | `employeeAttendanceDays`، `listPayrollRuns`/`listPayrollLines` |
| `activity_log` | `getActivityLogs` |

التسجيل: `adapterReportSources(db)` مع `stockReportSources(db, reconciliations: LedgerReconciliationSource(db))`. لا تُسجَّل المطابقات منفردة.

## تعديلات على ملفات قائمة

- **تحصيل الشيك** (`commercial_papers_dao.dart`): يكتب الآن سطر `safe_transactions` (`receipt`/`payment`) مع تحريك الرصيد، باسم المنفّذ وبلا `partyId`. القيد لم يتغير. لا يُكتب على الجهاز الفرعي. أُثبت الخلل أولاً على SQLite (`Bad state: No element`)، ثم نجح الاختبار على المحركين. على PostgreSQL لم يُشغَّل قبل الإصلاح.
- **معدل الدوران**: المحرك يخرج 2.5 لا 250. وعُدّل `report_value_format.dart` ليعرض «2.50»، و`report_kpi_row.dart` كي لا يقص الكسر عند حساب التغير. وأضيف استثناء معلّل في `ui2_money_display_guard_test.dart` لأنه ليس مبلغاً.
- **خلل في المحرك وجدته**: مبلغ ÷ كمية (تكلفة الوحدة المنتجة) كان يخرج صفراً.
- `accounting_reports_dao.dart`: أسطر قائمة الدخل والمركز المالي تحمل `code`.
- `report_definitions_finance.dart`: قوائم الدخل والمركز والتدفقات بترتيب أسطرها لا برقم الحساب.
- `en.json`: ‏5 مفاتيح (CRLF)، ونسختها في `rp4_i18n_keys.json`.

## التشغيل

- **SQLite:** ملفات ت2 وت3-أ/ب وت3-ج معاً: 59 ناجحاً. وبعد آخر تعديل: ملفا ت3 وملف الشيك وحارس المنزلتين 39 ناجحاً.
- **PostgreSQL** (`picpos_qa_conam_rp4`): خمسة ملفات، 62 ناجحاً. بعده تغيّرت `en.json` ودالة العرض وتأكيد العرض في حالات ت3.
- **البوابة:** `test/structural` و`test/unit/reporting` و`test/unit/reports_center` و31 ملفاً قائماً للشيكات والقوائم المالية: 1599 ناجحاً، 37 متخطاة، وفشل واحد (حارس المنزلتين). أصلحته وأعدت ملفه وحده فنجح؛ ولم أُعد البوابة كاملة.
- `dart analyze lib test`: صفر أخطاء؛ الخروج 2 (468 ملاحظة، منها 56 تحذيراً)، ولا سطر منها في ملفاتي.
- `verify_delivery.ps1`: أول تشغيل FAIL=9 (نهايات أسطر CRLF كتبتها أداة التعديل)، أصلحها `-Fix`، والنتيجة FAIL=0. التحذير: عمليات dart/flutter قائمة على الجهاز. بعد الإصلاح أعدت حارس الحجم وحراس ملف الشيكات واختبار الشيك: 17 ناجحاً.
- السجلات في `.dart_tool/rp4_logs`.
- لم يُشغَّل: بقية `test/unit` و`test/integration` و`test/print_audit` و`test/integration_pg`.

## قرارات للمراجعة

1. **القوائم بنطاق الشاشة:** القيد بلا فرع يظهر لمستخدم الفرع، خلافاً لقاعدة المحرك في المستندات.
2. **ضريبة النسب:** المؤشرات من الأستاذ. توزيع النسب للمبيعات فقط (لا حساب قائم لنسب المشتريات)، والفرق سطر «خارج النسب».
3. **مطابقة الضريبة** شهرية: تعرض كل شهر تمسه الفترة كاملاً.
4. **مراكز التكلفة:** بلا فلتر تُعرض المراكز العليا وحدها، لأن المركز يشمل أبناءه.
5. **كشف الحساب** يقرأ الفترة كلها؛ الشاشة تقتطع عند 1000 سطر فتخالفه فوقها.
6. **العمليات الملغاة** تشمل كل `delete_*` و`*_delete`.

## حدود

- أوراق حُصّلت **قبل** الإصلاح بلا سطر: رصيدها الحالي صحيح، والرصيد الجاري قبل تحصيلها يبقى مختلاً. لا ترحيل تصحيحياً.
- ارتداد ورقة بعد تحصيلها مرفوض في `allowedTransitions`، ففرع عكس الصندوق لا يُبلَغ؛ يكتب سطره إن فُتح، ولم يُختبر.
- النقد المحصَّل بشيك صار يظهر في مقبوضات إغلاق الوردية لصندوقه.
- تسميات سجل النشاط للرموز الشائعة وحدها؛ الباقي يظهر برمزه (القاموس الكامل داخل الشاشة).
- «المستند» في كشف الحساب لفواتير البيع والشراء والأوراق التجارية فقط.
- الحضور يعيد التحميل لكل موظف؛ لم يُقس الأداء.
- سجل الأصول لا يُقيَّد بفرع (لا عمود)، كشاشته.
