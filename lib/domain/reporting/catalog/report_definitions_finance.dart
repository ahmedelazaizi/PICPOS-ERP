import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../report_contract.dart';
import '../report_request.dart';

const _hiddenInLite = ReportAvailability(hiddenInLite: true);

/// المحاسبة والضرائب والخزينة، ثم الأرباح والتكاليف.
List<ReportDefinition> financeReportDefinitions() => [
      ..._statements(),
      ..._cashAndTax(),
      ..._reconciliations(),
      ..._profit(),
    ];

ReportDefinition _statement({
  required String id,
  required String statement,
  required ReportLabel title,
  required ReportLabel subtitle,
  required List<String> columns,
  required List<String> measures,
  List<String> kpis = const [],
  ReportTiming timing = ReportTiming.period,
  List<String> permissions = const [],
}) =>
    ReportDefinition(
      id: id,
      section: ReportSection.accounting,
      datasetId: 'ledger_accounts',
      title: title,
      subtitle: subtitle,
      timing: timing,
      columns: columns,
      measures: measures,
      kpis: kpis,
      // القوائم بترتيب أسطرها؛ الميزان وحده برقم الحساب.
      sort: statement == 'trial_balance'
          ? const [ReportSort('account_code')]
          : const [],
      filters: const ['branch', 'cost_center'],
      locked: {'statement': statement},
      permissions: permissions,
      availability: _hiddenInLite,
      orientation: ReportOrientation.portrait,
    );

/// تغليف لاستعلامات الأستاذ القائمة، لا إعادة كتابة لها. بلا رمز إضافي كمدخلها
/// القديم، إلا قائمة الدخل فبرمز الأرباح.
List<ReportDefinition> _statements() => [
      _statement(
        id: 'trial_balance',
        statement: 'trial_balance',
        title: () => tr('ميزان المراجعة'),
        subtitle: () => tr('الافتتاحي والحركة والختامي لكل حساب'),
        columns: const ['account_code', 'account'],
        measures: const [
          'opening_debit', 'opening_credit', 'period_debit', //
          'period_credit', 'closing_debit', 'closing_credit',
        ],
        kpis: const ['closing_debit', 'closing_credit'],
      ),
      _statement(
        id: 'income_statement',
        statement: 'income',
        title: () => tr('قائمة الدخل'),
        subtitle: () => tr('من صافي المبيعات إلى صافي الربح'),
        columns: const ['statement_section', 'account_code', 'account'],
        measures: const ['statement_amount'],
        kpis: const [
          'ledger_net_sales', 'ledger_gross_profit', 'operating_expenses', //
          'net_profit',
        ],
        permissions: const [PermissionCodes.reportsProfit],
      ),
      _statement(
        id: 'balance_sheet',
        statement: 'position',
        title: () => tr('المركز المالي'),
        subtitle: () => tr('الأصول والالتزامات وحقوق الملكية في تاريخ'),
        timing: ReportTiming.asOf,
        columns: const ['statement_section', 'account_code', 'account'],
        measures: const ['statement_amount'],
        kpis: const ['total_assets', 'total_liabilities', 'total_equity'],
      ),
      _statement(
        id: 'cash_flow',
        statement: 'cash_flow',
        title: () => tr('التدفقات النقدية'),
        subtitle: () => tr('حركة النقد التشغيلية والاستثمارية والتمويلية'),
        columns: const ['statement_section', 'account_code', 'account'],
        measures: const ['statement_amount'],
      ),
      ReportDefinition(
        id: 'account_statement',
        section: ReportSection.accounting,
        datasetId: 'journal_lines',
        title: () => tr('كشف حساب'),
        subtitle: () => tr('حركات حساب من الأستاذ برصيد جارٍ'),
        timing: ReportTiming.period,
        columns: const ['date', 'entry', 'document', 'description', 'branch'],
        measures: const ['debit', 'credit', 'account_balance_after'],
        kpis: const ['debit', 'credit'],
        sort: const [ReportSort('date'), ReportSort('entry')],
        filters: const ['branch', 'account', 'cost_center'],
        requiredFilters: const ['account'],
        permissions: const [],
        availability: _hiddenInLite,
      ),
    ];

List<ReportDefinition> _cashAndTax() => [
      ReportDefinition(
        id: 'cb_treasury',
        section: ReportSection.accounting,
        datasetId: 'cash_movements',
        title: () => tr('حركة الخزينة'),
        subtitle: () => tr('المقبوضات والمدفوعات بسنداتها ورصيد الصندوق'),
        timing: ReportTiming.period,
        columns: const [
          'date', 'document', 'safe', 'voucher_kind', 'user', 'description', //
        ],
        measures: const ['receipts', 'payments', 'safe_balance_after'],
        kpis: const ['receipts', 'payments', 'net_cash'],
        sort: const [ReportSort('date'), ReportSort('document')],
        filters: const ['branch', 'safe', 'user', 'cost_center', 'currency'],
        permissions: const [PermissionCodes.reportsTreasury],
      ),
      ReportDefinition(
        id: 'liquidity_report',
        section: ReportSection.accounting,
        datasetId: 'safe_balances',
        title: () => tr('السيولة النقدية'),
        subtitle: () => tr('أرصدة الصناديق والبنوك ومحافظ كليك في تاريخ'),
        timing: ReportTiming.asOf,
        columns: const ['safe', 'safe_kind', 'branch'],
        measures: const ['liquidity'],
        kpis: const ['liquidity'],
        sort: const [ReportSort('safe_kind'), ReportSort('safe')],
        filters: const ['branch', 'safe'],
        permissions: const [PermissionCodes.reportsTreasury],
        orientation: ReportOrientation.portrait,
      ),
      ReportDefinition(
        id: 'cb_shifts',
        section: ReportSection.accounting,
        datasetId: 'shifts',
        title: () => tr('تقرير الورديات'),
        subtitle: () => tr('المتوقع والفعلي والعجز والزيادة لكل وردية'),
        timing: ReportTiming.period,
        columns: const [
          'shift', 'user', 'branch', 'opened_at', 'closed_at', 'status', //
        ],
        measures: const [
          'opening_float', 'expected_cash', 'counted_cash', 'cash_shortage', //
          'cash_surplus',
        ],
        kpis: const ['shifts_count', 'cash_shortage', 'cash_surplus'],
        sort: const [ReportSort('opened_at', descending: true)],
        filters: const ['branch', 'user'],
        permissions: const [
          PermissionCodes.reportsSales,
          PermissionCodes.reportsShifts,
        ],
      ),
      ReportDefinition(
        id: 'tx_main',
        section: ReportSection.accounting,
        datasetId: 'tax_entries',
        title: () => tr('ضريبة المبيعات والمشتريات'),
        subtitle: () => tr('الوعاء والضريبة لكل نسبة وصافي المستحق'),
        timing: ReportTiming.period,
        columns: const ['tax_direction', 'tax_rate'],
        groupBy: const ['tax_direction', 'tax_rate'],
        measures: const ['taxable_amount', 'output_tax', 'input_tax'],
        kpis: const ['output_tax', 'input_tax', 'tax_due'],
        sort: const [ReportSort('tax_direction'), ReportSort('tax_rate')],
        filters: const ['branch', 'warehouse', 'tax_direction'],
        permissions: const [PermissionCodes.reportsTaxes],
        orientation: ReportOrientation.portrait,
      ),
      ReportDefinition(
        id: 'tx_einvoice',
        section: ReportSection.accounting,
        datasetId: 'einvoice_submissions',
        title: () => tr('الفوترة الإلكترونية'),
        subtitle: () => tr('حالة إرسال كل فاتورة وسبب الرفض'),
        timing: ReportTiming.period,
        columns: const ['date_time', 'document', 'platform', 'status', 'error'],
        measures: const [],
        kpis: const ['submissions_count'],
        sort: const [ReportSort('date_time', descending: true)],
        filters: const ['branch', 'submission_status'],
        permissions: const [PermissionCodes.reportsTaxes],
        availability: const ReportAvailability(
          hiddenInLite: true,
          needsEInvoicePlatform: true,
        ),
      ),
    ];

ReportDefinition _reconciliation({
  required String id,
  required String subject,
  required ReportLabel title,
  required ReportLabel subtitle,
  required List<String> permissions,
  ReportSection section = ReportSection.accounting,
  ReportTiming timing = ReportTiming.current,
  List<String> columns = const ['reconciliation_item'],
  List<String> filters = const [],
}) =>
    ReportDefinition(
      id: id,
      section: section,
      datasetId: 'ledger_reconciliation',
      title: title,
      subtitle: subtitle,
      timing: timing,
      columns: columns,
      measures: const ['documents_amount', 'ledger_amount', 'difference_amount'],
      kpis: const ['difference_amount'],
      sort: [ReportSort(columns.first)],
      filters: filters,
      locked: {'reconciliation': subject},
      permissions: permissions,
      availability: _hiddenInLite,
      orientation: ReportOrientation.portrait,
    );

/// المطابقات الثلاث الأولى على الشركة كلها كما اليوم، فلا فلتر فرع لها.
List<ReportDefinition> _reconciliations() => [
      _reconciliation(
        id: 'inv_gl_reconciliation',
        subject: 'stock',
        section: ReportSection.inventory,
        title: () => tr('مطابقة المخزون مع الأستاذ'),
        subtitle: () => tr('قيمة المخزون وحسابه في الأستاذ ومصادر الفرق'),
        permissions: const [
          PermissionCodes.reportsInventory,
          PermissionCodes.productsCostView,
        ],
      ),
      _reconciliation(
        id: 'cust_reconciliation',
        subject: 'receivables',
        title: () => tr('مطابقة ذمم العملاء مع الأستاذ'),
        subtitle: () => tr('مجموع أرصدة العملاء وحساب الذمم'),
        permissions: const [PermissionCodes.reportsCustomers],
      ),
      _reconciliation(
        id: 'tx_vat_recon',
        subject: 'vat',
        timing: ReportTiming.period,
        title: () => tr('مطابقة ضريبة القيمة المضافة'),
        subtitle: () => tr('ضريبة الفواتير وحساباها في الأستاذ'),
        permissions: const [PermissionCodes.reportsTaxes],
      ),
      _reconciliation(
        id: 'posting_reconciliation',
        subject: 'posting',
        timing: ReportTiming.period,
        title: () => tr('مطابقة ترحيل المستندات'),
        subtitle: () => tr('كل مستند وقيده والفرق بينهما'),
        columns: const [
          'document', 'date', 'document_kind', 'entry', 'status', //
        ],
        filters: const ['branch'],
        permissions: const [],
      ),
    ];

const _lineFilters = [
  'branch', 'warehouse', 'category', 'product', 'customer', 'rep', //
  'cost_center',
];
const _lineProfit = [
  'line_net_sales', 'sales_cost', 'line_gross_profit', 'line_margin', //
];

List<ReportDefinition> _profit() => [
      ReportDefinition(
        id: 'gross_profit_report',
        section: ReportSection.profit,
        datasetId: 'sales_documents',
        title: () => tr('مجمل الربح'),
        subtitle: () => tr('الصافي والتكلفة التاريخية والربح لكل مستند'),
        timing: ReportTiming.period,
        columns: const [
          'document', 'date', 'document_kind', 'customer', 'branch', //
        ],
        measures: const [
          'net_sales', 'sales_cost', 'gross_profit', 'gross_margin', //
        ],
        kpis: const ['net_sales', 'sales_cost', 'gross_profit', 'gross_margin'],
        sort: const [ReportSort('date', descending: true)],
        filters: const [
          'branch', 'warehouse', 'customer', 'rep', 'cost_center', 'user', //
        ],
        permissions: const [PermissionCodes.reportsProfit],
      ),
      ReportDefinition(
        id: 'profit_by_item',
        section: ReportSection.profit,
        datasetId: 'sales_lines',
        title: () => tr('ربحية الأصناف'),
        subtitle: () => tr('مجمل ربح كل صنف وهامشه، الأعلى ربحاً أولاً'),
        timing: ReportTiming.period,
        columns: const ['product', 'product_code', 'category'],
        groupBy: const ['product'],
        measures: const ['sold_quantity', ..._lineProfit],
        kpis: _lineProfit,
        sort: const [
          ReportSort('line_gross_profit', descending: true),
          ReportSort('product'),
        ],
        filters: _lineFilters,
        permissions: const [PermissionCodes.reportsProfit],
      ),
      ReportDefinition(
        id: 'category_profit',
        section: ReportSection.profit,
        datasetId: 'sales_lines',
        title: () => tr('ربحية التصنيفات'),
        subtitle: () => tr('مجمل ربح كل تصنيف وهامشه'),
        timing: ReportTiming.period,
        columns: const ['category'],
        groupBy: const ['category'],
        measures: _lineProfit,
        kpis: _lineProfit,
        sort: const [
          ReportSort('line_gross_profit', descending: true),
          ReportSort('category'),
        ],
        filters: _lineFilters,
        permissions: const [PermissionCodes.reportsCategoryProfit],
      ),
      ReportDefinition(
        id: 'consumption',
        section: ReportSection.profit,
        datasetId: 'material_consumption',
        title: () => tr('استهلاك الخامات'),
        subtitle: () => tr('ما استهلكته الوصفات المباعة بتكلفته وقت البيع'),
        timing: ReportTiming.period,
        columns: const ['material', 'unit'],
        groupBy: const ['material'],
        measures: const ['consumed_quantity', 'consumed_cost', 'sales_count'],
        kpis: const ['consumed_cost', 'sales_count'],
        sort: const [
          ReportSort('consumed_cost', descending: true),
          ReportSort('material'),
        ],
        filters: const ['branch', 'warehouse', 'category', 'product'],
        permissions: const [PermissionCodes.reportsCategoryProfit],
      ),
      ReportDefinition(
        id: 'cost_center_profit',
        section: ReportSection.profit,
        datasetId: 'journal_lines',
        title: () => tr('مراكز التكلفة'),
        subtitle: () => tr('إيراد كل مركز ومصروفه ونتيجته من الأستاذ'),
        timing: ReportTiming.period,
        columns: const ['cost_center'],
        groupBy: const ['cost_center'],
        measures: const ['center_revenue', 'center_expense', 'center_result'],
        kpis: const ['center_revenue', 'center_expense', 'center_result'],
        sort: const [ReportSort('center_result', descending: true)],
        filters: const ['branch', 'cost_center'],
        permissions: const [PermissionCodes.reportsProfit],
        availability: _hiddenInLite,
        orientation: ReportOrientation.portrait,
      ),
      ReportDefinition(
        id: 'cb_expenses',
        section: ReportSection.profit,
        datasetId: 'expenses',
        title: () => tr('المصروفات التشغيلية'),
        subtitle: () => tr('كل مصروف بفئته وفرعه ومن سجّله'),
        timing: ReportTiming.period,
        columns: const [
          'date', 'expense_category', 'payment_method', 'branch', 'user', //
          'description',
        ],
        measures: const ['expenses_amount'],
        kpis: const ['expenses_amount', 'expenses_count', 'average_expense'],
        sort: const [ReportSort('date', descending: true)],
        filters: const [
          'branch', 'expense_category', 'user', 'cost_center', //
          'payment_method',
        ],
        permissions: const [PermissionCodes.reportsTreasury],
      ),
    ];
