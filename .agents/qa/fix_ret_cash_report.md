# fix-ret-cash — المرتجع النقدي بلا عميل على «عميل نقدي»

الشجرة `D:\PICPOS-lanes\fix-ret-cash` (فرع `lane/fix-ret-cash` من `d049bce3`). لا commit ولا نشر.

## 1) ما وُجد (بالدليل)
- **أين يُنشأ المرتجع:** SRET-2 «بلا فاتورة» هو **مستند مرتجع سريع** يمرّ بـ`createSalesInvoice(saleType:'return')` (`sales_mutations_dao.dart`)، لا بمسار `returns_repository_impl.dart:322`. ذاك السطر (`customerId: Value(invoice.customerId)`) يخصّ مرتجع **بفاتورة** أصلية ويحمل عميلها أصلاً (شرط `if (invoice.customerId != null)` :306). مرتجع بلا فاتورة = ملاحظاته بلا `Return for invoice` (`sales_mutations_dao.dart:114`).
- **سبب غياب العميل:** `walkInCustomerFor` كان يخرج بـNULL لكل `saleType == 'return'` (`system_parties_schema.dart:210` قبل التعديل، قرار b1) فيُحفظ `customer_id NULL`. وكشف «عميل نقدي» يستبعد المرتجعات ذوات NULL عمداً (`party_transactions_dao.dart:29` `sale_type <> 'return'`)، فلا يظهر.
- **`paid`:** = قيمة الرد (20.97) والحركة `PMT-n` فئتها `return`، نوعها `payment`، وهي حركة الرد نفسه (`sales_mutations_dao.dart:819`) بلا سند صرف إضافي.
- **لماذا الفاتورة الأصلية SRET-2 نفسه و«ارتجاع جزئي»؟** **عيب عرض لا بيانات:** في `sales_dao.dart:834-839` لمستند بلا أصل: `originalInvoiceId = d.id`، `originalInvoiceNumber = d.invoiceNumber`، و`isFullReturn = orig?.status == 'returned'` ⇒ false دائماً؛ ثم `return_records_view.dart:198` يكتب «ارتجاعٌ جزئيّ». لم أغيّره (خارج النطاق المحدّد) — يُقترح إخفاء العمود/التسمية للنوع «بلا فاتورة».
- **«أخرى» للحركة PMT:** `treasury_movements_list_picpos.dart` `_categoryLabel` يرجع `l.other` لأي فئة غير معروفة، و`return` غير معروفة. والجهة تُعرض اسم الطرف إن وُجد وإلا الفئة.
- **PMT-1 (48.93 «أخرى»):** فئة غير `return` في الغالب (مصروف) — لم أعدّلها.

## 2) ما غُيّر
- `lib/data/database/system_parties_schema.dart`: `walkInCustomerFor` لا يتخطى المرتجع؛ الشرط `isBooking || remaining > 0.01 ⇒ null`. فالمرتجع المسدَّد بالكامل بلا عميل يُربط بـ«عميل نقدي» بنفس شروط البيع (مضيف فقط، مفتاح `cash_link_walk_in_sales`، تعذّر ⇒ NULL). الآجل/ذو الباقي ⇒ NULL، المسجَّل يبقى، والآجل الصريح على «عميل نقدي» يبقى مرفوضاً (`customer_required_for_credit`).
- `lib/data/repositories/return_drafts_repository.dart`: اسم العميل في سجل المرتجعات `tr('عميل نقدي')` لسجل «عميل نقدي»؛ القديم بلا عميل يبقى `null` فيُعرض «—».
- `lib/presentation/treasury_picpos/widgets/treasury_movements_list_picpos.dart`: `treasuryCategoryLabel` (الفئة `return` ⇒ `tr('رد مرتجع نقدي')` قبل الـswitch) و`treasuryMovementParty` («رد مرتجع نقدي — عميل نقدي» حين يوجد اسم).
- `assets/i18n/en.json`: مفتاح في آخره `"رد مرتجع نقدي": "Cash return refund"`.
- `test/unit/cash_link_walk_in_rule_test.dart`: T15 وفحص «صفر قراءات» كانا يُثبتان قرار b1 القديم؛ حُدّثا (مرتجع مسدَّد ⇒ `cashId`، غير المسدَّد ⇒ NULL).
- كشف الحساب: **لم يلزم تعديل** — `returnRefundEntries` (ج1) يولّد سطر الرد من المستند، والحركة `PMT` فئتها `return` فتُتخطّى أصلاً ⇒ لا ازدواج (مُختبَر).
- لا قيود/أرصدة/مخزون/ورديات تغيّرت (مُختبَر: مشغَّلاً = مطفأً في كل ذلك).

## قبل / بعد
- قبل: SRET-2 `customer_id NULL` ⇒ لا يظهر في كشف «عميل نقدي»، عمود العميل «—»، PMT «أخرى».
- بعد: `customer_id` = «عميل نقدي»؛ الكشف: مرتجع دائن 20.97 + رد مدين 20.97 والصافي 0؛ العمود «عميل نقدي»؛ الحركة «رد مرتجع نقدي».
- ملاحظة: لا ترحيل للقديم (حسب القرار) — SRET-2 القائم يبقى بلا عميل.

## الاختبارات
- جديدة: `test/unit/fix_ret_cash_test.dart` (10: ربط وكشف، عدم ازدواج PMT، تطابق القيود/الصناديق/المخزون/الوردية/الذمم بين التشغيل والإطفاء، توازن القيد، مفتاح `0`، آجل، ردّ جزئي، «عميل نقدي» صريح مع رفض الآجل، عميل مسجَّل، اسم السجل) و`test/widget/fix_ret_cash_widgets_test.dart` (جدول/تفاصيل المرتجعات، تسمية الخزينة).
- fail-first: بإعادة شرط `saleType == 'return'` القديم فشلت 3 اختبارات من الجديدة.
- **طفرات (SHA-256 مطابق بعد كل استعادة)، كلها قُتلت:** شرط «مسدَّد بالكامل» (`remaining`)، شرط «بلا عميل/المسجَّل يبقى»، مفتاح الإعداد، سطر الرد في الكشف، تسمية PMT، اسم «عميل نقدي» في السجل.
- القائمة المرتبطة: 454 ملف اختبار على 16 دفعة (بلا `_pg_`)؛ الفاشل: `cash_link_walk_in_rule_test` (حُدّث وصار 26/26 ناجحاً)، و`api_return_exchange_price_guard_test` (2) و`schema_v201/v202_migration_test` (2): **فشلها نفسه مع إعادة شرط المرتجع القديم** ⇒ سابق للتعديل (لم أتحقق من سببه).
- `test/structural` كاملاً: +1163 ~7 ناجح. بعد تحويل LF أُعيدت الجديدة + `cash_final_a` + `cash_link_ledger_reconciliation` + `cash_link_walk_in_rule`: 75 ناجحاً.
- `dart analyze lib`: 0 أخطاء (4 infos قديمة). `dart analyze` على الملفات الثلاثة الجديدة/المعدّلة للاختبار: بلا مشاكل؛ **لم أشغّل `dart analyze test` على المجلد كاملاً** (ضيق الوقت).
- `git -c core.autocrlf=false diff --ignore-cr-at-eol --numstat HEAD`: 5 ملفات (en.json، schema، repo، treasury list، walk_in_rule_test) تطابق ما غيّرته؛ + ملفان جديدان. `verify_delivery.ps1` بلا `-Fix`: **FAIL=0 WARN=0** (حوّلت ملفاتي إلى LF يدوياً).

## ما لم يتحقق
- فحص بصري للتطبيق؛ اختبارات PostgreSQL؛ `dart analyze test` كاملاً.
- العميل/المرآة (وضع العميل) يبقى بلا ربط حسب القاعدة (مضيف فقط).
- عيب «الفاتورة الأصلية = SRET نفسه / ارتجاع جزئي» لم يُصلَح (عرض فقط).
- لم يُدرس سبب فشل الاختبارات السابقة الثلاثة المذكورة.
