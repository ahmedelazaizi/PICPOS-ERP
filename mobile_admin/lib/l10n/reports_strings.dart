/// Strings of the «التقارير» tab (CON-P). Each figure carries its basis and
/// scope in small text; the basis texts below say what the office computer's
/// builder (`admin_snapshot_builder.dart`) actually computes.
const Map<String, (String, String)> reportsStrings = {
  'rpPickScope': ('الفرع', 'Branch'),
  'rpAllBranches': ('كل الفروع', 'All branches'),
  'rpBranchN': ('فرع {n}', 'Branch {n}'),
  'rpUnavailable': (
    'لا تملك صلاحية هذا التقرير أو لم يصل بعد',
    'You do not have access to this report, or it has not arrived yet',
  ),
  'rpNoScope': (
    'لا توجد تقارير وصلت لهذا الحساب بعد',
    'No reports have reached this account yet',
  ),
  'rpMonthTitle': ('الشهر حتى اليوم', 'Month to date'),
  'rpMonthSub': ('مع مقارنة أرقام اليوم', 'With today\'s figures beside them'),
  'rpBranchesTitle': ('أداء الفروع', 'Branch performance'),
  'rpBranchesSub': ('مرتّبة بالمبيعات تنازلياً', 'Sorted by sales, highest first'),
  'rpRepsTitle': ('المناديب', 'Sales reps'),
  'rpRepsSub': ('المبيعات والمرتجعات والتحصيل', 'Sales, returns and collections'),
  'rpPartiesTitle': ('الذمم', 'Receivables and payables'),
  'rpPartiesSub': ('أرصدة العملاء والموردين وأعمارها', 'Customer and supplier balances and ages'),
  'rpTrendTitle': ('مبيعات آخر 30 يوماً', 'Sales, last 30 days'),
  'rpToday': ('اليوم', 'Today'),
  'rpNetSales': ('صافي المبيعات', 'Net sales'),
  'rpInvoices': ('عدد الفواتير', 'Invoices'),
  'rpGross': ('مجمل الربح', 'Gross profit'),
  'rpReturns': ('المرتجعات', 'Returns'),
  'rpNetProfit': ('صافي الربح', 'Net profit'),
  'rpSales': ('المبيعات', 'Sales'),
  'rpCollections': ('التحصيل', 'Collections'),
  'rpInvoiceCount': ('{n} فاتورة', '{n} invoices'),
  'rpReceivables': ('المدينون (العملاء)', 'Receivables (customers)'),
  'rpPayables': ('الدائنون (الموردون)', 'Payables (suppliers)'),
  'rpTotal': ('الإجمالي', 'Total'),
  'rpAgingTitle': ('أعمار الذمم', 'Ageing'),
  'rpAge0': ('حتى 30 يوماً', '0–30 days'),
  'rpAge1': ('31–60 يوماً', '31–60 days'),
  'rpAge2': ('61–90 يوماً', '61–90 days'),
  'rpAge3': ('أكثر من 90 يوماً', 'Over 90 days'),
  'rpTop': ('أعلى 20', 'Top 20'),
  'rpNoRows': ('لا توجد صفوف', 'No rows'),
  'rpUpdated': ('آخر تحديث', 'Last update'),
  // Period of a figure.
  'rpPeriodMonth': ('الشهر حتى آخر تحديث', 'Month to the last update'),
  'rpPeriodToday': ('اليوم حتى آخر تحديث', 'Today to the last update'),
  'rpPeriodAsOf': ('حتى آخر تحديث', 'As of the last update'),
  // Basis of each figure: what the office computer's builder computes.
  'rbNetSales': ('صافي بعد المرتجعات، قبل الضريبة', 'Net of returns, before tax'),
  'rbReturns': ('قبل الضريبة', 'Before tax'),
  'rbGross': ('قبل الضريبة، بعد تكلفة البضاعة', 'Before tax, after cost of goods'),
  'rbNetProfit': ('قبل ضريبة الدخل', 'Before income tax'),
  'rbInvoices': (
    'فواتير البيع دون المرتجعات والملغاة',
    'Sales invoices, without returns and voided ones',
  ),
  'rbBranchSales': (
    'إجمالي الفواتير بعد الضريبة، الأساس كما يحسبه المكتب',
    'Invoice totals after tax; basis as the office computes it',
  ),
  'rbRepSales': (
    'إجمالي فواتير المندوب بعد الضريبة، دون خصم المرتجعات',
    'Rep invoice totals after tax, returns not deducted',
  ),
  'rbRepReturns': (
    'بعد الضريبة، الأساس كما يحسبه المكتب',
    'After tax; basis as the office computes it',
  ),
  'rbRepCollections': (
    'مقبوضات الخزينة المنسوبة للمندوب',
    'Cash receipts attributed to the rep',
  ),
  'rbBalance': ('الرصيد الكامل للطرف', 'The party\'s full balance'),
  'rbAging': (
    'المتبقي من الفواتير المفتوحة بحسب العمر، والأولى تشمل غير المستحق',
    'Open-invoice remainder by age; the first band includes not-yet-due',
  ),
};
