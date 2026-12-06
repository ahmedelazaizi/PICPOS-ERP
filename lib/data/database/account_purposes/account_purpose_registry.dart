// WP3a — سجلٌّ مُنمَّط واحد لأغراض الحسابات (posting_engine_design.md B.3).
//
// ملفٌّ نقيٌّ: لا يستورد قاعدة البيانات. مصدرُ الرموز التي يعمل بها الترحيل
// اليوم يبقى `AccountingDao.accountPurposes`؛ وهذا السجلُّ **يصفها ويُدقّق
// فيها** ولا يغيّر سلوكاً (اختبارُ السجلّ يثبّت تطابقَ الرموز مع الخريطة،
// فأيُّ انحرافٍ بين الاثنين يُكتشف).
//
// نموذج «غرض واحد ↔ حساب واحد»: كلُّ غرضٍ حسابٌ خاصٌّ به. غرضان على حسابٍ
// واحد = تعارضٌ، إلا ما سُمح به صراحةً في [AccountPurposeSpec.mayShareWith]
// (فارغٌ لكلّ الأغراض الآن). المعالجة (WP3b) لا تُطبَّق هنا: `recommendedCode`
// و`mergeInto` توصيةٌ فقط.

/// مجموعة الغرض (للعرض والتقارير).
enum AccountPurposeGroupKind {
  cash,
  receivables,
  inventory,
  taxes,
  liabilities,
  equity,
  revenue,
  contraRevenue,
  cost,
  expenses,
  system,
}

/// أنواع الحساب (`accounts.accountType`) المقبولة لكلّ غرض.
const Set<String> kAssetTypes = {'asset'};
const Set<String> kLiabilityTypes = {'liability'};
const Set<String> kEquityTypes = {'equity'};
const Set<String> kRevenueTypes = {'revenue'};
const Set<String> kContraRevenueTypes = {'contra_revenue'};
const Set<String> kExpenseTypes = {'expense'};

/// حسابٌ يقبل الترحيل = ليس `view`؛ والتجميعي (لا يُرحَّل عليه) = `view`
/// (نفس معيار `getLeafAccountByPurpose` في الـDAO).
const String kPostingNature = 'detail';
const String kSummaryNature = 'view';

class AccountPurposeSpec {
  /// مفتاح الغرض كما يُخزَّن في `account_mappings.purpose`.
  final String key;

  /// رمز الحساب الافتراضي في الدليل المزروع، أو `null` فقط حين
  /// [needsNewAccount] (لا حساب مزروع بعد).
  final String? defaultCode;

  /// الرمز الموصى به بعد الفصل (WP3b) — لا يُطبَّق الآن.
  final String? recommendedCode;

  /// إن كان الغرض مكرّراً يُوصى بدمجه في غرضٍ آخر (يُحذف هو).
  final String? mergeInto;

  /// لازمٌ للتشغيل التجاري (B.3 عمود «إلزامي متى»: دائماً).
  final bool mandatory;

  /// شرطُ الإلزام حين لا يكون «دائماً» (وصفٌ للقارئ).
  final String? requiredWhen;

  final Set<String> allowedTypes;
  final AccountPurposeGroupKind group;

  /// المستندات التي تستعمل الغرض (مختصرات).
  final List<String> documents;

  /// الغرض يحتاج حساباً جديداً غير مزروع (لا يُنشأ في WP3a).
  final bool needsNewAccount;

  /// الغرض موجودٌ في `AccountingDao.accountPurposes` (يُربط ويُستعمل اليوم).
  /// الأغراض الجديدة المقترحة (تغليف/نصف مصنّع/تام/الولاء/فروق العملة) لا.
  final bool inDaoMap;

  /// نوع الصنف (`products.productType`) الذي يُشتق منه غرض المخزون.
  final String? inventoryProductType;

  /// أغراضٌ مسموحٌ لها بمشاركة الحساب نفسه (فارغ = لا مشاركة).
  final Set<String> mayShareWith;

  final String? note;

  const AccountPurposeSpec({
    required this.key,
    required this.group,
    required this.allowedTypes,
    this.defaultCode,
    this.recommendedCode,
    this.mergeInto,
    this.mandatory = false,
    this.requiredWhen,
    this.documents = const [],
    this.needsNewAccount = false,
    this.inDaoMap = true,
    this.inventoryProductType,
    this.mayShareWith = const {},
    this.note,
  });
}

/// السجلّ الكامل. الترتيب للعرض فقط.
const List<AccountPurposeSpec> kAccountPurposeRegistry = [
  // ── النقدية والذمم ─────────────────────────────────────────────────────
  AccountPurposeSpec(
    key: 'cash',
    defaultCode: '1111',
    mandatory: true,
    group: AccountPurposeGroupKind.cash,
    allowedTypes: kAssetTypes,
    documents: ['sales_invoice', 'purchase_invoice', 'vouchers', 'shift_close'],
    note: 'النقدية الفعلية يجب أن تُرحَّل على حساب الخزنة (safes.linkedAccountId) '
        'لا على الغرض؛ الغرض احتياطيٌّ.',
  ),
  AccountPurposeSpec(
    key: 'petty_cash',
    defaultCode: '1112',
    group: AccountPurposeGroupKind.cash,
    allowedTypes: kAssetTypes,
    documents: ['vouchers', 'op_expenses'],
  ),
  AccountPurposeSpec(
    key: 'bank',
    defaultCode: '1113',
    mandatory: true,
    group: AccountPurposeGroupKind.cash,
    allowedTypes: kAssetTypes,
    documents: ['sales_invoice', 'vouchers', 'treasury'],
    note: 'احتياطيّ لحساب خزنة البنك.',
  ),
  AccountPurposeSpec(
    key: 'bank2',
    defaultCode: '1114',
    group: AccountPurposeGroupKind.cash,
    allowedTypes: kAssetTypes,
    documents: ['treasury'],
  ),
  AccountPurposeSpec(
    key: 'click',
    defaultCode: '1116',
    group: AccountPurposeGroupKind.cash,
    allowedTypes: kAssetTypes,
    documents: ['sales_invoice', 'shift_close'],
  ),
  AccountPurposeSpec(
    key: 'receivables',
    defaultCode: '1121',
    mandatory: true,
    group: AccountPurposeGroupKind.receivables,
    allowedTypes: kAssetTypes,
    documents: ['sales_invoice', 'sales_return', 'receipt_voucher', 'cheque'],
    note: 'حساب مراقبة؛ الرصيدُ الفعلي على الحسابات الفرعية للعملاء.',
  ),
  AccountPurposeSpec(
    key: 'foreign_receivables',
    defaultCode: '1122',
    group: AccountPurposeGroupKind.receivables,
    allowedTypes: kAssetTypes,
    documents: ['fx_revaluation'],
  ),
  AccountPurposeSpec(
    key: 'notes_receivable',
    defaultCode: '1123',
    group: AccountPurposeGroupKind.receivables,
    allowedTypes: kAssetTypes,
    documents: ['cheque'],
  ),

  // ── المخزون حسب نوع الصنف (القرار 2-ب) ───────────────────────────────
  AccountPurposeSpec(
    key: 'raw_materials',
    defaultCode: '1131',
    mandatory: true,
    group: AccountPurposeGroupKind.inventory,
    allowedTypes: kAssetTypes,
    inventoryProductType: 'raw_material',
    documents: ['purchase_invoice', 'manufacturing_issue'],
  ),
  AccountPurposeSpec(
    key: 'packaging',
    defaultCode: '1132',
    group: AccountPurposeGroupKind.inventory,
    allowedTypes: kAssetTypes,
    inventoryProductType: 'packaging',
    requiredWhen: 'تغليف مخزَّن (يتطلب قيمة productType جديدة)',
    note: 'WP3b: مربوط؛ الشراء/التسوية/التحويل يشتقّان الحساب من نوع الصنف.',
  ),
  AccountPurposeSpec(
    key: 'semi_finished',
    defaultCode: '1139',
    group: AccountPurposeGroupKind.inventory,
    allowedTypes: kAssetTypes,
    inventoryProductType: 'semi_finished',
    requiredWhen: 'التصنيع مفعّل',
    note: 'WP3b: الحساب 1139 «مخزون نصف مصنّع» يُنشأ بالبذر/الإصلاح.',
  ),
  AccountPurposeSpec(
    key: 'finished_goods',
    defaultCode: '1134',
    group: AccountPurposeGroupKind.inventory,
    allowedTypes: kAssetTypes,
    inventoryProductType: 'finished_goods',
    requiredWhen: 'التصنيع مفعّل',
    note: 'WP3b: إتمام الأمر والشراء يدينان 1134 للمنتج التام؛ وجانب المبيعات '
        '(COGS ومرتجع البيع/الشراء) يقيّد التام على 1134 أيضاً (DEFECT-096).',
  ),
  AccountPurposeSpec(
    key: 'inventory',
    defaultCode: '1136',
    mandatory: true,
    group: AccountPurposeGroupKind.inventory,
    allowedTypes: kAssetTypes,
    inventoryProductType: 'general',
    documents: [
      'purchase_invoice',
      'sales_invoice',
      'sales_return',
      'purchase_return',
      'inventory_adjustment',
      'transfer',
    ],
    note: 'هو «trade_goods» في نموذج B.3 (البضاعة التجارية).',
  ),
  AccountPurposeSpec(
    key: 'wip',
    defaultCode: '1133',
    group: AccountPurposeGroupKind.inventory,
    allowedTypes: kAssetTypes,
    requiredWhen: 'التصنيع مفعّل',
    documents: ['manufacturing_issue', 'manufacturing_complete'],
  ),
  AccountPurposeSpec(
    key: 'goods_in_transit',
    defaultCode: '1138',
    group: AccountPurposeGroupKind.inventory,
    allowedTypes: kAssetTypes,
    requiredWhen: 'التحويل المرحلي بين المستودعات',
    documents: ['transfer'],
  ),
  AccountPurposeSpec(
    key: 'inventory_shrinkage',
    defaultCode: '6216',
    mandatory: true,
    group: AccountPurposeGroupKind.expenses,
    allowedTypes: kExpenseTypes,
    documents: ['inventory_adjustment', 'cycle_count', 'sales_return'],
  ),
  AccountPurposeSpec(
    key: 'inventory_surplus',
    defaultCode: '4317',
    group: AccountPurposeGroupKind.revenue,
    allowedTypes: kRevenueTypes,
    documents: ['inventory_adjustment', 'cycle_count'],
  ),

  // ── الضرائب ────────────────────────────────────────────────────────────
  AccountPurposeSpec(
    key: 'input_vat',
    defaultCode: '1141',
    mandatory: true,
    requiredWhen: 'الضريبة مفعّلة',
    group: AccountPurposeGroupKind.taxes,
    allowedTypes: kAssetTypes,
    documents: ['purchase_invoice', 'purchase_return'],
  ),
  AccountPurposeSpec(
    key: 'output_vat',
    defaultCode: '2121',
    mandatory: true,
    requiredWhen: 'الضريبة مفعّلة',
    group: AccountPurposeGroupKind.taxes,
    allowedTypes: kLiabilityTypes,
    documents: ['sales_invoice', 'sales_return'],
  ),
  AccountPurposeSpec(
    key: 'income_tax',
    defaultCode: '2122',
    group: AccountPurposeGroupKind.taxes,
    allowedTypes: kLiabilityTypes,
  ),

  // ── أصول أخرى ──────────────────────────────────────────────────────────
  AccountPurposeSpec(
    key: 'prepaid_expenses',
    defaultCode: '1143',
    group: AccountPurposeGroupKind.system,
    allowedTypes: kAssetTypes,
  ),
  AccountPurposeSpec(
    key: 'employee_advances',
    defaultCode: '1146',
    group: AccountPurposeGroupKind.system,
    allowedTypes: kAssetTypes,
    documents: ['hr_advances'],
  ),
  AccountPurposeSpec(
    key: 'fixed_assets',
    defaultCode: '1211',
    group: AccountPurposeGroupKind.system,
    allowedTypes: kAssetTypes,
    documents: ['fixed_assets'],
    note: 'الافتراضي «الأراضي» (أول أصل ثابت)، يُحدَّد غالباً لكل فئة أصل.',
  ),

  // ── الالتزامات ─────────────────────────────────────────────────────────
  AccountPurposeSpec(
    key: 'payables',
    defaultCode: '2111',
    mandatory: true,
    group: AccountPurposeGroupKind.liabilities,
    allowedTypes: kLiabilityTypes,
    documents: ['purchase_invoice', 'purchase_return', 'payment_voucher'],
    note: 'حساب مراقبة؛ الرصيدُ على الحسابات الفرعية للموردين.',
  ),
  AccountPurposeSpec(
    key: 'foreign_payables',
    defaultCode: '2112',
    group: AccountPurposeGroupKind.liabilities,
    allowedTypes: kLiabilityTypes,
    documents: ['fx_revaluation'],
  ),
  AccountPurposeSpec(
    key: 'notes_payable',
    defaultCode: '2113',
    group: AccountPurposeGroupKind.liabilities,
    allowedTypes: kLiabilityTypes,
    documents: ['cheque'],
  ),
  AccountPurposeSpec(
    key: 'accrued_salaries',
    defaultCode: '2131',
    group: AccountPurposeGroupKind.liabilities,
    allowedTypes: kLiabilityTypes,
    documents: ['payroll'],
  ),
  AccountPurposeSpec(
    key: 'deferred_revenue',
    defaultCode: '2133',
    requiredWhen: 'التوصيل المؤجل',
    group: AccountPurposeGroupKind.liabilities,
    allowedTypes: kLiabilityTypes,
    documents: ['sales_invoice_delivery'],
  ),
  AccountPurposeSpec(
    key: 'customer_advances',
    defaultCode: '2134',
    requiredWhen: 'الحجوزات/العربون',
    group: AccountPurposeGroupKind.liabilities,
    allowedTypes: kLiabilityTypes,
    documents: ['bookings'],
  ),
  AccountPurposeSpec(
    key: 'loyalty_liability',
    defaultCode: '2136',
    group: AccountPurposeGroupKind.liabilities,
    allowedTypes: kLiabilityTypes,
    requiredWhen: 'الولاء مفعّل (القرار 8)',
    documents: ['sales_invoice', 'sales_return', 'loyalty_earn'],
    note: 'الحساب 2136: دائنٌ عند الكسب (مقابل loyalty_deferral)، ومدينٌ عند '
        'استبدال النقاط كخصمٍ قبل الضريبة (بدل خصم المبيعات)، ودائنٌ عند '
        'إعادة النقاط في المرتجع.',
  ),
  AccountPurposeSpec(
    key: 'loyalty_deferral',
    defaultCode: '4213',
    group: AccountPurposeGroupKind.contraRevenue,
    allowedTypes: kContraRevenueTypes,
    requiredWhen: 'الولاء مفعّل (القرار 8)',
    documents: ['loyalty_earn'],
    note: 'إيراد مؤجل لنقاط الولاء (مقابل إيراد تحت 42): مدينٌ عند كسب النقاط '
        '(نقاط × قيمة النقطة) مقابل دائن loyalty_liability؛ يُنشأ بالإصلاح '
        'الإقلاعيّ.',
  ),
  AccountPurposeSpec(
    key: 'loyalty_breakage_revenue',
    defaultCode: '415',
    group: AccountPurposeGroupKind.revenue,
    allowedTypes: kRevenueTypes,
    requiredWhen: 'الولاء مفعّل (القرار 8)',
    documents: ['loyalty_expire'],
    note: 'إيراد نقاط ولاء منتهية (تحت 41): دائنٌ عند انتهاء صلاحية النقاط '
        'مقابل مدين loyalty_liability؛ يُنشأ بالإصلاح الإقلاعيّ.',
  ),
  AccountPurposeSpec(
    key: 'loans_payable',
    defaultCode: '2141',
    group: AccountPurposeGroupKind.liabilities,
    allowedTypes: kLiabilityTypes,
  ),
  AccountPurposeSpec(
    key: 'cheque_drift_clearing',
    defaultCode: '2135',
    group: AccountPurposeGroupKind.system,
    allowedTypes: kLiabilityTypes,
    documents: ['cheque_drift_repair'],
    note: 'حساب تسوية ميزانيّ لإصلاح انجراف الشيكات.',
  ),

  // ── حقوق الملكية ───────────────────────────────────────────────────────
  AccountPurposeSpec(
    key: 'capital',
    defaultCode: '311',
    group: AccountPurposeGroupKind.equity,
    allowedTypes: kEquityTypes,
  ),
  AccountPurposeSpec(
    key: 'retained_earnings',
    defaultCode: '313',
    mandatory: true,
    group: AccountPurposeGroupKind.equity,
    allowedTypes: kEquityTypes,
    documents: ['fiscal_close', 'inventory_opening', 'party_opening'],
  ),
  AccountPurposeSpec(
    key: 'opening_equity',
    defaultCode: '318',
    requiredWhen: 'الأرصدة الافتتاحية',
    group: AccountPurposeGroupKind.equity,
    allowedTypes: kEquityTypes,
    documents: ['inventory_opening'],
    note: 'WP3b: حسابٌ منفصل 318 «أرصدة افتتاحية» (كان يشارك 313). على قاعدةٍ '
        'قديمة عليها قيود يبقى الربط القديم ويحذّر التدقيق.',
  ),
  AccountPurposeSpec(
    key: 'owner_equity',
    defaultCode: '315',
    group: AccountPurposeGroupKind.equity,
    allowedTypes: kEquityTypes,
  ),

  // ── الإيرادات ──────────────────────────────────────────────────────────
  AccountPurposeSpec(
    key: 'sales',
    defaultCode: '4121',
    mandatory: true,
    group: AccountPurposeGroupKind.revenue,
    allowedTypes: kRevenueTypes,
    documents: ['sales_invoice'],
    note: 'يمكن تجاوزه بحساب إيراد الفاتورة (revenueAccountId).',
  ),
  AccountPurposeSpec(
    key: 'export_sales',
    defaultCode: '4122',
    group: AccountPurposeGroupKind.revenue,
    allowedTypes: kRevenueTypes,
  ),
  AccountPurposeSpec(
    key: 'delivery_revenue',
    defaultCode: '414',
    requiredWhen: 'التوصيل مفعّل',
    group: AccountPurposeGroupKind.revenue,
    allowedTypes: kRevenueTypes,
    documents: ['sales_invoice'],
  ),
  AccountPurposeSpec(
    key: 'service_revenue',
    defaultCode: '4131',
    group: AccountPurposeGroupKind.revenue,
    allowedTypes: kRevenueTypes,
  ),
  AccountPurposeSpec(
    key: 'sales_return',
    defaultCode: '4211',
    mandatory: true,
    group: AccountPurposeGroupKind.contraRevenue,
    allowedTypes: kContraRevenueTypes,
    documents: ['sales_return'],
    note: 'مردودات المبيعات (contra revenue). WP3b: البذرة والإصلاح يضبطان '
        'النوع contra_revenue (كان revenue في البذرة).',
  ),
  AccountPurposeSpec(
    key: 'sales_discount',
    defaultCode: '4212',
    mandatory: true,
    group: AccountPurposeGroupKind.contraRevenue,
    allowedTypes: kContraRevenueTypes,
    documents: ['sales_invoice'],
    note: 'contra_revenue (WP3b) كـ sales_return.',
  ),
  AccountPurposeSpec(
    key: 'purchase_discount',
    defaultCode: '4316',
    group: AccountPurposeGroupKind.revenue,
    allowedTypes: kRevenueTypes,
    documents: ['purchase_invoice_rebuild', 'payment_voucher'],
    note: 'الغرض المعتمد لخصم المشتريات/التسوية (يُسمّى purchase_settlement_discount '
        'في التصميم).',
  ),
  AccountPurposeSpec(
    key: 'other_income',
    defaultCode: '4315',
    group: AccountPurposeGroupKind.revenue,
    allowedTypes: kRevenueTypes,
  ),
  AccountPurposeSpec(
    key: 'cash_surplus',
    defaultCode: '4318',
    requiredWhen: 'الورديات',
    group: AccountPurposeGroupKind.revenue,
    allowedTypes: kRevenueTypes,
    documents: ['shift_close'],
  ),
  AccountPurposeSpec(
    // لا يُكتب آلياً بعد ح-5 (ج) — يبقى للقيود التاريخية والتقارير.
    key: 'rounding_difference',
    defaultCode: '4319',
    requiredWhen: 'التقريب مفعّل',
    group: AccountPurposeGroupKind.revenue,
    allowedTypes: kRevenueTypes,
    documents: ['journal_writer'],
  ),
  // DEFECT-217: تقريب النقد المقصود (0.05/0.25/1.00) غرضٌ مستقلٌّ عن باقي
  // الحساب `rounding_difference` فيخلو الأخير من أي ترحيل آلي للسياسة.
  AccountPurposeSpec(
    key: 'cash_rounding',
    defaultCode: '4320',
    requiredWhen: 'سياسة تقريب النقد مفعّلة',
    group: AccountPurposeGroupKind.revenue,
    allowedTypes: kRevenueTypes,
    documents: ['sales_invoice', 'sales_return'],
  ),

  // ── التكلفة ────────────────────────────────────────────────────────────
  AccountPurposeSpec(
    key: 'cogs',
    defaultCode: '5211',
    mandatory: true,
    group: AccountPurposeGroupKind.cost,
    allowedTypes: kExpenseTypes,
    documents: ['sales_invoice', 'sales_return', 'purchase_payments'],
  ),
  AccountPurposeSpec(
    key: 'purchase_return',
    defaultCode: '5214',
    group: AccountPurposeGroupKind.cost,
    allowedTypes: kExpenseTypes,
    documents: ['purchase_return'],
  ),
  AccountPurposeSpec(
    key: 'applied_overhead',
    defaultCode: '5138',
    requiredWhen: 'التصنيع مفعّل',
    group: AccountPurposeGroupKind.cost,
    allowedTypes: kExpenseTypes,
    documents: ['manufacturing_complete'],
  ),

  // ── المصروفات ──────────────────────────────────────────────────────────
  AccountPurposeSpec(
    key: 'salary_expense',
    defaultCode: '621',
    group: AccountPurposeGroupKind.expenses,
    allowedTypes: kExpenseTypes,
    documents: ['payroll'],
  ),
  AccountPurposeSpec(
    key: 'rent_expense',
    defaultCode: '623',
    group: AccountPurposeGroupKind.expenses,
    allowedTypes: kExpenseTypes,
  ),
  AccountPurposeSpec(
    key: 'discount_allowed',
    defaultCode: '6215',
    group: AccountPurposeGroupKind.expenses,
    allowedTypes: kExpenseTypes,
    documents: ['receipt_voucher', 'cheque'],
  ),
  AccountPurposeSpec(
    key: 'cash_shortage',
    defaultCode: '6217',
    requiredWhen: 'الورديات',
    group: AccountPurposeGroupKind.expenses,
    allowedTypes: kExpenseTypes,
    documents: ['shift_close'],
  ),
  AccountPurposeSpec(
    key: 'misc_expense',
    defaultCode: '6214',
    group: AccountPurposeGroupKind.expenses,
    allowedTypes: kExpenseTypes,
    documents: ['op_expenses', 'purchase_return', 'cycle_count'],
  ),
  AccountPurposeSpec(
    key: 'fx_gain_loss',
    defaultCode: '6313',
    group: AccountPurposeGroupKind.expenses,
    allowedTypes: kExpenseTypes,
    requiredWhen: 'تعدد العملات',
    documents: ['fx_revaluation'],
    note: 'WP3b: fx_revaluation_dao يقرأ الغرض بدل الرمز الثابت 6313. حسابٌ '
        'واحد للأرباح والخسائر (صافٍ)؛ فصلهما قرارٌ لاحق.',
  ),
];

/// أغراضٌ حُذفت في WP3b (نُسخٌ مكرّرة على حسابٍ مشترك) ← الغرض الباقي
/// (`null` = لا بديل: غير مستعمل في أي ترحيل). يستعملها إصلاح الإقلاع لحذف
/// صفوف الربط القديمة بعد نقل أي تخصيص يدوي إلى الغرض الباقي.
const Map<String, String?> kRetiredPurposes = {
  'purchases': null, // الجرد المستمر: الشراء يدين المخزون لا «مشتريات»
  'discount_received': 'purchase_discount',
  'op_expenses': 'misc_expense',
};

/// غرض المخزون الذي يُرحَّل عليه الصنف عند **الترحيل**: نوعٌ مجهول/عام
/// يقع على `inventory` (سلوك اليوم) ولا يرمي.
String inventoryPurposeForPosting(String? productType) =>
    inventoryPurposeKeyForProductType(productType) ?? 'inventory';

/// سجلّ مفهرس بالمفتاح.
final Map<String, AccountPurposeSpec> kAccountPurposeByKey = {
  for (final s in kAccountPurposeRegistry) s.key: s,
};

/// أغراض المخزون الخمسة بترتيب B.3.
const List<String> kInventoryPurposeKeys = [
  'raw_materials',
  'packaging',
  'semi_finished',
  'finished_goods',
  'inventory',
];

/// غرض المخزون حسب نوع الصنف — **المحلّل الوحيد** (WP3b). يعتمده
/// `inventoryAccountPurposeForProduct` وكلّ مساعدات الترحيل المخزنية خارج
/// ملفات المبيعات (شراء، تصنيع، سندات، تسوية/جرد، تحويل). `null` لنوعٍ غير
/// مخزَّن (خدمة) أو مجهول؛ للترحيل استعمل [inventoryPurposeForPosting].
String? inventoryPurposeKeyForProductType(String? productType) {
  switch (productType) {
    case 'raw_material':
      return 'raw_materials';
    case 'packaging':
      return 'packaging';
    case 'semi_finished':
      return 'semi_finished';
    case 'finished_goods':
      return 'finished_goods';
    case 'general':
      return 'inventory';
    default:
      return null;
  }
}
