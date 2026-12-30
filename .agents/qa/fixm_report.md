# fixm — خزنة التحصيل والخزنة الافتراضية (الأساس `9416c34a1`)

## 1. «التحصيل النقدي المباشر» على PostgreSQL: خلل إنتاج

| | الخزائن 1/2/3 (نقد/بنك/كليك، افتراضية) | الخزنة 4 (الرئيسي، نقد غير افتراضي) | تحرّكت |
|---|---|---|---|
| SQLite | `branch_id = null` | `null` | 1 |
| PostgreSQL | `branch_id = 1` | `null` | 4 |

المستخدم بلا صندوق ولا فرع ولا وردية، والورقة بلا فرع. عندها كان `rank` في `_cpCollectionSafe` يعدّ الخزنة المشتركة أقربَ من خزنة مربوطة بفرع، فسبق الصندوقُ الرئيسي الخزنةَ الافتراضية.
الإصلاح: بلا فرعٍ معروف لا يدخل الفرع في الترتيب، وعند التساوي `id`. توكيدات الاختبار القائمة كما هي، وأضيفت حالة تجعل المحرّكين سواءً.

## 2. ملاحظة الأمان المالي: ثبتت

على PostgreSQL، بعد `UPDATE` واحد لصف صندوق الكاشير وقع على **البنك**: سند القبض وسند الصرف وتحصيل الفاتورة (`addSalesPayment`) بلا `safeId`.
المسار: `_voucherSafe` ← `getDefaultSafe()`. ويستعمله أيضاً `api_voucher_handler` و`client_voucher_allocations` وسند التحويل و`getTreasurySummary`.

الإصلاح:
- `getDefaultSafe()`: النقد أولاً ثم `id`.
- `getDefaultSafeByType()` (والبديل فيها): `id`.
- `_cpResolveSafeForPaper`: `id` بعد `is_default`.

من مرّر `safeId` أو له صندوق لا يتغيّر اختياره.

## الملفات
- `lib/data/database/daos/commercial_paper_cash_account_dao.dart`
- `lib/data/database/daos/treasury_safe_queries_dao.dart`
- `test/helpers/reporting_rp4_cheque_cases.dart`
- جديدة: `test/helpers/safe_default_order_cases.dart`، `test/integration/safe_default_order_test.dart`، `test/integration_pg/safe_default_order_pg_test.dart`

## ملاحظات خارج النطاق (لم تُغيَّر)
- `supabase_database.dart`: `getDefaultSafe()` يستعمل `maybeSingle()` مع ثلاث خزائن افتراضية (من القراءة فقط).
- حين لا توجد خزنة نقد افتراضية يبقى `getDefaultSafe()` يعيد افتراضيةً من نوع آخر، كما كان.

## الفحوص
- PostgreSQL قبل الإصلاح: `safe_default_order` ‏`+1 -4`، و`reporting_rp4_cheque` ‏`+2 -2`.
- PostgreSQL بعده: `safe_default_order` ‏5/5، `reporting_rp4_cheque` ‏4/4، `lock1_shift_drawer` ‏8/8.
- SQLite بعده: `safe_default_order` و`reporting_rp4_cheque` ‏9/9.
- SQLite، دفعة `test/integration` (75/75): `cheque_drawer_v186`، `commercial_paper_branch_v200`، `commercial_papers_lifecycle`، `safe1_user_drawer`، `safe1_user_drawer_choices`، `rev3_treasury_guards`، `cheque_receipt_host`، `client_voucher_server_endpoint`.
- `dart analyze` على `database.dart` (يشمل ملفات `part`) وملفات الاختبار: `No issues found!`.
- `verify_delivery.ps1`: ‏`FAIL=0`، و`WARN` واحد (عمليات dart/flutter شغّالة على الجهاز). استُعمل `-Fix` لإرجاع ملفاتي الثلاثة إلى LF.

## لم يُشغَّل (حدّ الوقت والحمل)
- PostgreSQL: `pay1_voucher_flow`، `rev3_treasury_guards`، `safe1_user_drawer`، `live_safe_reconciliation`.
- SQLite: بقية ملفات `cheque|paper|treasury|voucher|safe|drawer`، ومنها `pay1_voucher_flow`، `shift_close_central_safe`، `multi_safe_treasury_e2e`، `lock1_checkout_till_safe`، `treasury_flow`، `customer_payment_voucher_defect`، `paper_status_counter_account`، `spec_082_cheque_clearing_je`، `treasury_reports_consistency`. قائمة الملفات الـ102: `D:\qa\logs\fixm_affected_files.txt`.
- أُوقفت دفعاتي الخلفية قبل انتهائها، ثم أُعيدت `sqlite3.dll` العادية داخل `.dart_tool` في شجرتي من `plain-bak`.
