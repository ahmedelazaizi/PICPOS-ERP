import 'package:picpos_erp/core/i18n/tr.dart';

/// Stable identifiers for navigation entries.
///
/// The attached [index] keeps backward compatibility with the current
/// screen-index based navigation until the app is migrated completely.
/// اسمُ شاشةِ القيود — **موضعٌ واحدٌ يقرؤه الجميع**.
///
/// قرارُ المالك 2026-09-18 على تصميم الشاشة: الاسمُ يصير «اليومية العامة».
/// وكان مكتوباً في **أربعة مواضع** (المدخلُ الجانبيُّ · عنوانُ الشاشة ·
/// وسمُ التاب · بطاقةُ حاوية الحسابات)، فتغييرُ واحدٍ يترك الثلاثةَ تقول
/// غيرَه — ويقرأ المستخدمُ اسمَين لشاشةٍ واحدة.
String get journalEntriesScreenLabel => tr('اليومية العامة');

/// اسمُ شاشة الأوراق التجارية — **موضعٌ واحدٌ يقرؤه الجميع**.
///
/// قرارُ المالك 2026-09-18 على تصميم الشاشة: الاسمُ يصير «إدارة الشيكات».
/// وكان مكتوباً في ثلاثة مواضعَ بصيغتَين مختلفتَين: «الشيكات» في المدخل
/// الجانبيّ وفي المُوجِّه، و«الشيكات والأوراق التجارية» عنواناً للشاشة —
/// فيقرأ المستخدمُ اسمَين لشاشةٍ واحدة.
///
/// ⚠️ **و«إدارة» ليست زينةً**: الشاشةُ تُنشئ وتُودع وتُظهِّر وتُرتجع، لا
/// تعرض وحدَها. والاسمُ القديمُ كان يَعِد بقائمةٍ فحسب.
String get chequesScreenLabel => tr('إدارة الشيكات');

enum ScreenId {
  dashboard(0),
  pos(1),
  offers(2),
  tables(3),
  products(4),
  categories(5),
  parties(6),
  // index 7 is unused (reserved)
  inventory(8),
  purchases(9),
  treasury(10),
  reports(11),
  settings(12),
  branches(13),
  kitchen(14),
  analytics(15),
  hr(16),
  salesInvoices(17),
  activityLog(18),
  inventoryBonds(19),
  stockTransfer(20),
  scalePlu(21), // Alias for pluManager
  pluManager(21),
  eInvoice(22),
  loyalty(23),
  distribution(24),
  manufacturing(25),
  operationalExpenses(26),
  chartOfAccounts(27),
  fiscalYear(28),
  stockMovements(29),
  purchaseOrders(30),
  accountMapping(31),
  journalEntries(32),
  costCenters(33),
  commercialPapers(34),
  fixedAssets(35),
  generalLedger(36),
  salesOrders(37),
  stockRequisitions(38),
  branchPerformance(39),
  helpCenter(40),
  landedCost(41),
  cycleCounting(42), // Alias for fieldAudit
  fieldAudit(42),
  reportBuilder(43),
  salesReturns(44),
  purchaseReturns(45),
  budgeting(46),
  approvals(47),
  users(48),
  rolesAndPermissions(49),
  auditTrail(50),
  payroll(51),
  attendance(52),
  bankReconciliation(53),
  treasuryAdvanced(54),
  pricingRules(55),
  shiftClose(56),
  taxReports(57),
  syncConflicts(58),
  auditDashboard(59),
  // Phase 8: Region Layer
  regions(60),

  /// ⚠️ **الفهرسُ 61 كان لشاشة الحجوزات وحُذفت (الحجوزات أُلغيت نهائياً،
  /// قرار المالك 2026-11)**. والفهرسُ **لا يُعاد استعمالُه**: تفضيلاتُ مستخدمٍ
  /// قديمةٌ تحمله. ويحرسه `test/unit/picpos_bookings_retired_surfaces_test.dart`.

  /// القوائمُ المالية — ميزانُ المراجعة وقائمةُ الدخل والمركزُ المالي
  /// والتدفّقاتُ النقدية.
  ///
  /// ⚠️ **نُقلت إلى مجموعة الحسابات بقرار المالك 2026-08-23**، وكانت تُفتَح
  /// من داخل شاشة التقارير بلا معرِّفِ شاشةٍ خاصٍّ بها. والسببُ مقيسٌ لا
  /// ذوقيّ: `getTrialBalance` و`getIncomeStatement` و`getBalanceSheet` تُقرأ
  /// كلُّها من جدول `accounts` وسطورِ القيود في `accounting_reports_dao` —
  /// نفسِ منبعِ دفتر الأستاذ وشجرة الحسابات. ومحاسبيّاً هي مخرَجُ دورة
  /// القيد لا تقريرٌ تشغيليّ (‏IAS 1).
  ///
  /// ⚠️ ومدخلُ التقارير **باقٍ** يشير إلى نفس الشاشة — إبقاؤه مجّانيٌّ
  /// ويحفظ عادةَ من يبحث عنها هناك.
  financialStatements(62),

  /// ⚠️ **الفهرسُ 63 كان لحاوية «الحسابات» وحُذفت 2026-09-20**
  /// (أمرُ المالك): صارت تبويباتُها شاشاتٍ تحت رأسَين.
  /// والفهرسُ **لا يُعاد استعمالُه**: تفضيلاتُ مستخدمٍ
  /// قديمةٌ تحمله فتفتح شاشةً لا يعرفها صاحبُها.

  /// شاشةُ حسم القوالب — أيُّ مستندٍ يخرج بأيِّ قالبٍ على أيِّ طابعة.
  ///
  /// ⚠️ **وصلاحيّتُها `settings_printer` القائمةُ لا صلاحيةٌ جديدة**: هي
  /// عينُ ما تحرسه شاشاتُ الطابعات في الإعدادات، وإضافةُ كودٍ جديدٍ تمسّ
  /// سجلَّ التكافؤ وتترك كلَّ دورٍ قائمٍ بلا الشاشة حتى يُمنح يدويّاً.
  templateResolution(64),

  /// «فئات الأصول» — مدخلٌ جانبيٌّ مستقلٌّ بقرار المالك 2026-09-18.
  ///
  /// 🔴 **ولا تُنشأ الفئةُ في PicPos اليوم إطلاقاً**: حوارا الإنشاء والتعديل
  /// (`showCreateAssetCategoryDialog` وأختُها) **جزءٌ** من شاشة UralCash
  /// (`part 'fixed_assets_dialogs.dart';` في `fixed_assets_screen.dart`)،
  /// والفوركُ لا يبلغهما. فتبويبةُ «الفئات» تعرض جدولاً للقراءة وحدَها —
  /// و`createFixedAsset` **تشترط** `categoryId`. أي أنّ شاشةَ الأصول في
  /// PicPos لا تُسجِّل أصلاً على تنصيبةٍ جديدةٍ بلا فئاتٍ مبذورة.
  ///
  /// ⚠️ **وصلاحيّتُها `assets_view` القائمةُ**: نفسُ ما تحرسه شاشةُ الأصول،
  /// وكودٌ جديدٌ يمسّ سجلَّ التكافؤ ويترك كلَّ دورٍ قائمٍ بلا الشاشة.
  assetCategories(65),

  /// «التوزيع والمواقع» — مدخلٌ جانبيٌّ مستقلٌّ بقرار المالك 2026-09-18.
  ///
  /// 🔴 **والموقعُ نصٌّ حرّ**: «الفرع الرئيسي» و«الفرع الرئيسى» موقعان في
  /// كلّ تجميع، فيقرأ المديرُ توزيعاً لم يقع. والشاشةُ تُعيد التسميةَ على
  /// كلّ أصلٍ يحملها — وهو العلاجُ الوحيدُ بلا جدولٍ جديد.
  assetLocations(66),

  /// «سند قيد» — تصميمُ المالك `(14)`: صفحةٌ كاملةٌ بمسارها الخاصّ بدل
  /// الحوار المدفون في «اليومية العامة».
  ///
  /// ⚠️ **وصلاحيّتُها `settings_view` كأختِها اليوميةِ العامة** —
  /// و`accounting_journal` تُفحَص **عند الحفظ** كما يفعل `saveManualEntry`
  /// اليوم. وربطُ الشاشة بها كان يسحبها من كلّ دورٍ قائم: الكودُ ليس في
  /// `RoleGrantMatrix.defaultGrants` أصلاً.
  journalVoucher(67),

  /// «سند قبض» — تصميمُ المالك `(12)`/`(13)`: صفحةٌ كاملةٌ بمدخلٍ جانبيّ.
  ///
  /// ⚠️ **وصلاحيّتُها `treasury_view`** لا `treasury_receipts_create`:
  /// الثاني موجودٌ في سجلّ الصلاحيّات و**غيرُ ممنوحٍ لأيّ دور**، فربطُها به
  /// كان يسحب الشاشةَ من الجميع. والحوارُ الذي تحلّ محلَّه يُبلَغ اليومَ
  /// بـ`treasury_view` وحدَه.
  receiptVoucher(68),

  /// «سند صرف» — تصميمُ المالك `(11)`. راجع [receiptVoucher] في الصلاحية.
  paymentVoucher(69),

  /// «دفتر الشيكات» — تصميمُ المالك `(11)`: أوّلُ كاتبٍ لجدول v174.
  ///
  /// ⚠️ **وصلاحيّتُها `treasury_view`** كسندَي القبض والصرف؛ والكتابةُ
  /// داخلَها على `commercial_papers_manage` — وهي **ممنوحةٌ فعلاً**
  /// («مدير مالي»، ومديرُ النظام يملك ما ليس عمليّةً ماليّةً حرجة).
  /// و`treasury_manage` غيرُ ممنوحةٍ لأيّ دورٍ في
  /// `RoleGrantMatrix.defaultGrants` فكانت ستُخفي الأزرارَ عن الجميع.
  chequeBooks(70),

  /// «المشتريات الخارجيّة» — بندٌ أضافه المالك 2026-09-18، وأوّلُ كاتبٍ
  /// لجدول v174 `ImportPurchaseDetails`.
  ///
  /// ⚠️ **وصلاحيّتُها `purchases_create`** — عينُ صلاحيّةِ «فواتير
  /// المشتريات»: المستندُ فاتورةُ شراءٍ بأوراقٍ زائدة، لا نوعٌ آخرُ من
  /// المستندات. وصلاحيّةٌ جديدةٌ كانت ستُخفي الشاشةَ عن كلّ دورٍ قائم.
  importPurchases(71),

  /// «مصمّمُ القاعة» — بلاغُ المالك 2026-09-18 («التصميمُ والخريطةُ
  /// فيهما مشاكلُ ومش مريح»)، وأوّلُ كاتبٍ لجدول v174 `FloorPlanItems`.
  ///
  /// 🔴 **وشاشةٌ مستقلّةٌ لأنّ المستخدمَين مختلفان.** شاشةُ الطاولات
  ///    يفتحها النادلُ كلَّ دقيقة، والمصمّمَ يفتحه المُعِدُّ مرّةً
  ///    واحدةً. وحشرُ الثاني في الأوّل هو سببُ البلاغ: محرّرٌ مضغوطٌ
  ///    في بطاقةٍ داخلَ شاشةِ تشغيل، وسحبٌ حيٌّ تحت يدِ من يريد أن
  ///    ينقرَ طاولةً لا أن يُحرّكها.
  ///
  /// ⚠️ **وصلاحيّتُها `tables_manage`** لا `tables_view`: هي عينُ الصلاحيّة
  ///    التي تحرس اليومَ «إضافةَ طاولة» و«إدارةَ الأقسام» داخلَ شاشةِ
  ///    الطاولات، وصلاحيّةٌ جديدةٌ كانت ستُخفي الشاشةَ عن كلّ دورٍ قائم.
  floorPlanDesigner(72),

  /// «ميزان المراجعة» — شاشةٌ مستقلّةٌ بأمر المالك 2026-09-20.
  ///
  /// ⚠️ **ولم يكن شاشةً قطّ**: هو `FinancialStatementsView.trialBalance`
  /// (‏`slot: 0`) داخلَ شاشة القوائم المالية، وكان يُبلَغ من
  /// تبويب `tb` في حاوية «الحسابات» وحدَه. فالمعرِّفُ جديدٌ
  /// والشاشةُ قائمةٌ — `ScreenConfig` يبنيها بـ`view` مثبَّت.
  ///
  /// وصلاحيّتُه `reports_view` — عينُ ما كان يحرس التبويب،
  /// وكودٌ جديدٌ كان يترك كلَّ دورٍ قائمٍ بلا الشاشة.
  trialBalance(73),

  /// «قوالب القيود» — شاشةٌ مستقلّةٌ بأمر المالك 2026-09-20.
  ///
  /// ⚠️ **وكانت بلا معرِّفٍ ولا مدخل** — تُفتَح بدفعةٍ من شاشة
  /// اليومية وبتبويب `tpl` في الحاوية. والدفعةُ تبقى:
  /// من يحرِّر قيداً يفتح قالباً من مكانِه لا من الشريط.
  journalTemplates(74),

  /// عروض الأسعار — شاشة PicPos مستقلّة تحت فواتير المبيعات.
  quotations(75),

  /// قائمتا PicPos المنفصلتان لنفس جدول الأطراف وصلاحيّته القائمة.
  customers(76),
  suppliers(77),

  /// «إدارة المناديب والتوزيع» — PicPos (المرحلة و): المناطق والمسارات
  /// وعملاؤها والمناديب وعهدتهم. صلاحيّتُه `distribution_view` القائمة.
  repDistribution(78),

  /// J4 — «سجل الموظفين» وملفُّ الموظف (PicPos). صلاحيّتُه `hr_view`.
  hrEmployees(79),

  /// J4 — «الأقسام والمسميات» والهيكلُ التنظيميّ (PicPos). `hr_view`.
  hrOrganization(80),

  /// J4 (الجزء ٢) — «الحضور والانصراف»: اللوحةُ اليوميّة والكشفُ الشهريّ
  /// والعطلاتُ الرسميّة (PicPos). `hr_attendance_view`.
  hrAttendance(81),

  /// J4 (الجزء ٢) — «الإجازات»: الطلباتُ والأرصدةُ والأنواع (PicPos).
  /// `hr_leave_request`.
  hrLeave(82),

  /// J4 (الجزء ٢) — «الورديات» وإسنادُها (PicPos). `hr_shifts_manage`.
  hrShifts(83),

  /// J4 (الجزء ٣) — «الرواتب»: المسيّراتُ والقسائمُ وإعداداتُ الرواتب
  /// (PicPos). `hr_payroll_view`.
  hrPayroll(84),

  /// J4 (الجزء ٣) — «السلف والجزاءات»: السلفُ والقروضُ والمكافآتُ والجزاءات
  /// (PicPos). `hr_payroll_view`.
  hrAdvances(85),

  /// J4 (الجزء ٣) — «عمولات المندوبين»: الخططُ والكشوف (PicPos).
  /// `hr_payroll_view`.
  hrCommissions(86),

  /// «المؤشرات والنسب المالية» — PicPos وحدَها (مرحلة ٢ من الذكاء المالي).
  /// قراءةٌ فقط فوق محرّك `lib/domain/analytics`، وصلاحيّتُها `reports_view`
  /// كالقوائم المالية (لا كودَ جديد).
  financialIndicators(87),

  /// «الأداء المالي» — PicPos وحدَها. صلاحيّتُها `dashboard_finance_view`.
  financePerformance(88),

  /// «سند إخراج» — سندُ إخراجٍ مخزنيّ (PicPos وحدَها). `inventory_edit`.
  inventoryIssueBond(89),

  /// «بطاقة الصنف» — قراءةٌ فقط (PicPos وحدَها). `inventory_view`.
  itemCard(90),

  /// «إدارة المستودعات والمواقع» (PicPos وحدَها). `warehouses_view`.
  warehousesLocations(91),

  /// «بطاقة المستودع» (PicPos وحدَها). `warehouses_view`.
  warehouseCard(92),

  /// S3.1 — «الإهلاك الدوري»: مدخلٌ مستقلٌّ تحت رأس «الأصول الثابتة» يفتح
  /// الشاشةَ 35 على تبويب الإهلاك (PicPos وحدَها). `assets_depreciation`.
  fixedAssetsDepreciation(93),

  /// S3.1 — «الاستبعاد والبيع»: يفتح الشاشةَ 35 على تبويب الاستبعاد
  /// (PicPos وحدَها). `assets_manage` كزرّ «أصل جديد» لا كودٌ جديد.
  fixedAssetsDisposals(94),

  /// S3.1 — «تقارير المندوبين» تحت رأس «إدارة المندوبين» (PicPos وحدَها):
  /// تفتح `RepReportsPicposScreen`. `distribution_view`.
  repReports(95),

  /// S4.1 — «فاتورة مبيعات»: مدخلٌ مستقلٌّ للإنشاء يفتح النموذجَ المشترك
  /// مباشرةً (PicPos وحدَها). `sales_create`، والاستعلامُ (17) يبقى منفصلاً.
  salesInvoiceCreate(96),

  /// S4.1 — «فاتورة مشتريات»: نظيرُه في المشتريات (PicPos وحدَها).
  /// `purchases_create`.
  purchaseInvoiceCreate(97),

  /// P3-ج1 — «أذون التسليم» تحت رأس «إدارة المندوبين» (PicPos وحدَها): تفتح
  /// `DeliveryNotesPicPosScreen`. `delivery_notes_view`.
  deliveryNotes(98),

  /// 203 (ب3) — «قوائم الأسعار» تحت «الأصناف» (PicPos وحدَها): تفتح
  /// `PriceListsPicPosScreen`. `price_lists_manage`.
  priceLists(99);

  const ScreenId(this.navigationIndex);
  final int navigationIndex;

  static ScreenId? fromIndex(int index) {
    for (final value in ScreenId.values) {
      if (value.navigationIndex == index) return value;
    }
    return null;
  }
}
