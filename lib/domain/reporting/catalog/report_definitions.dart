import '../../../core/config/feature_key.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../report_contract.dart';
import '../report_period.dart';
import '../report_request.dart';
import 'report_definitions_finance.dart';
import 'report_definitions_people.dart';
import 'report_definitions_stock.dart';

/// كل تقارير المركز. المعرّف القديم باقٍ حيث بقي المعنى نفسه؛ وما تغيّر معناه
/// أو تكرر فمكتوب في `kReplacedReports`.
List<ReportDefinition> reportDefinitions() => [
      ..._sales(),
      ..._purchases(),
      ...stockReportDefinitions(),
      ...financeReportDefinitions(),
      ...peopleReportDefinitions(),
    ];

const _branchesInLite =
    ReportAvailability(liteFeature: FeatureKey.enterpriseBranches);

const _documentFilters = [
  'branch', 'warehouse', 'customer', 'rep', 'payment_method', 'sale_type', //
  'cost_center', 'user', 'shift', 'sales_status', 'currency',
];
const _lineFilters = [
  'branch', 'warehouse', 'category', 'product', 'customer', 'rep', //
  'payment_method', 'sale_type', 'cost_center', 'user', 'shift',
];

/// مقاييس مقارنة المبيعات بين فروع أو عملاء أو مندوبين.
const _salesTotals = [
  'sales_count', 'sales_total', 'average_invoice', 'returns_total', //
  'net_sales',
];

ReportDefinition _salesReport({
  required String id,
  required ReportLabel title,
  required ReportLabel subtitle,
  required List<String> columns,
  required List<String> measures,
  required List<String> kpis,
  required List<ReportSort> sort,
  String datasetId = 'sales_documents',
  List<String> groupBy = const [],
  List<String> filters = _documentFilters,
  Map<String, Object> locked = const {},
  List<String> permissions = const [PermissionCodes.reportsSales],
  ReportRelativePeriod defaultPeriod = ReportRelativePeriod.thisMonth,
  ReportComparison? defaultComparison,
  ReportAvailability availability = const ReportAvailability(),
}) =>
    ReportDefinition(
      id: id,
      section: ReportSection.sales,
      datasetId: datasetId,
      title: title,
      subtitle: subtitle,
      timing: ReportTiming.period,
      columns: columns,
      measures: measures,
      groupBy: groupBy,
      kpis: kpis,
      sort: sort,
      filters: filters,
      locked: locked,
      permissions: permissions,
      defaultPeriod: defaultPeriod,
      defaultComparison: defaultComparison,
      availability: availability,
    );

List<ReportDefinition> _sales() => [
      _salesReport(
        id: 'sales_main',
        title: () => tr('المبيعات التفصيلية'),
        subtitle: () => tr('كل فاتورة بضريبتها والمدفوع والمتبقي'),
        columns: const [
          'document', 'date', 'customer', 'branch', 'payment_method', //
        ],
        measures: const [
          'sales_before_tax', 'sales_tax', 'sales_total', 'sales_paid', //
          'sales_remaining',
        ],
        kpis: const [
          'sales_total', 'sales_before_tax', 'sales_tax', 'sales_count', //
          'average_invoice',
        ],
        sort: const [
          ReportSort('date', descending: true),
          ReportSort('document', descending: true),
        ],
        locked: const {'document_kind': 'invoice'},
      ),
      _salesReport(
        id: 'sales_summary',
        title: () => tr('ملخص المبيعات'),
        subtitle: () => tr('المبيعات والمرتجعات والصافي لكل يوم'),
        columns: const ['date'],
        groupBy: const ['date'],
        measures: const [
          'sales_count', 'sales_total', 'sales_before_tax', 'sales_discount', //
          'delivery_fees', 'returns_before_tax', 'net_sales', 'net_sales_tax',
        ],
        kpis: const [
          'sales_total', 'returns_total', 'net_sales', 'net_sales_tax', //
          'sales_count', 'average_invoice',
        ],
        sort: const [ReportSort('date')],
      ),
      _salesReport(
        id: 'sales_by_item',
        title: () => tr('المبيعات حسب الصنف'),
        subtitle: () => tr('الكمية بالوحدة الأساسية وصافي المبيعات لكل صنف'),
        datasetId: 'sales_lines',
        columns: const ['product', 'product_code', 'category', 'unit'],
        groupBy: const ['product'],
        measures: const [
          'sold_quantity', 'returned_quantity', 'line_discount', //
          'line_net_sales', 'sales_count',
        ],
        kpis: const ['line_net_sales', 'sales_count'],
        sort: const [ReportSort('line_net_sales', descending: true)],
        filters: _lineFilters,
        permissions: const [
          PermissionCodes.reportsSales,
          PermissionCodes.reportsProducts,
        ],
      ),
      _salesReport(
        id: 'sales_by_meal',
        title: () => tr('المبيعات حسب الوجبة'),
        subtitle: () =>
            tr('كل وجبة بعددها وقيمة مكوّناتها، وبقية الأصناف كما بيعت'),
        datasetId: 'sales_lines',
        columns: const ['sold_item'],
        groupBy: const ['sold_item'],
        measures: const [
          'sold_item_quantity', 'returned_item_quantity', 'line_discount', //
          'line_net_sales', 'line_tax', 'sales_cost', 'line_gross_profit',
          'sales_count',
        ],
        kpis: const ['line_net_sales', 'sales_count'],
        sort: const [ReportSort('line_net_sales', descending: true)],
        // بلا فلتر الصنف: يختار مكوّناً أو سطر الوجبة وحده فيكسر قيمتها.
        permissions: const [
          PermissionCodes.reportsSales,
          PermissionCodes.reportsProducts,
        ],
      ),
      _salesReport(
        id: 'sales_by_category',
        title: () => tr('المبيعات حسب التصنيف'),
        subtitle: () => tr('الكمية وصافي المبيعات لكل تصنيف'),
        datasetId: 'sales_lines',
        columns: const ['category'],
        groupBy: const ['category'],
        measures: const ['sold_quantity', 'line_net_sales', 'sales_count'],
        kpis: const ['line_net_sales', 'sales_count'],
        sort: const [ReportSort('line_net_sales', descending: true)],
        filters: _lineFilters,
      ),
      _salesReport(
        id: 'sales_by_branch',
        title: () => tr('المبيعات حسب الفرع'),
        subtitle: () => tr('مقارنة الفروع بالمبيعات ومجمل الربح'),
        columns: const ['branch'],
        groupBy: const ['branch'],
        measures: const [..._salesTotals, 'gross_profit', 'gross_margin'],
        kpis: const ['sales_total', 'net_sales', 'gross_profit', 'sales_count'],
        sort: const [ReportSort('sales_total', descending: true)],
        availability: _branchesInLite,
      ),
      _salesReport(
        id: 'sales_by_rep',
        title: () => tr('المبيعات حسب المندوب'),
        subtitle: () => tr('المبيعات والمرتجعات والصافي لكل مندوب'),
        columns: const ['rep'],
        groupBy: const ['rep'],
        measures: _salesTotals,
        kpis: const ['sales_total', 'net_sales', 'sales_count'],
        sort: const [ReportSort('net_sales', descending: true)],
      ),
      _salesReport(
        id: 'sales_by_customer',
        title: () => tr('المبيعات حسب العميل'),
        subtitle: () => tr('عدد الفواتير والمتوسط والمتبقي وآخر بيع لكل عميل'),
        columns: const ['customer', 'last_sale_date'],
        groupBy: const ['customer'],
        measures: const [..._salesTotals, 'sales_remaining'],
        kpis: const [
          'sales_total', 'net_sales', 'sales_count', 'average_invoice', //
          'sales_remaining',
        ],
        sort: const [ReportSort('sales_total', descending: true)],
      ),
      _salesReport(
        id: 'sales_by_payment',
        title: () => tr('المبيعات حسب الدفع'),
        subtitle: () =>
            tr('المبلغ لكل طريقة دفع، والدفع المتعدد موزع على طرقه'),
        datasetId: 'sales_payments',
        columns: const ['payment_method'],
        groupBy: const ['payment_method'],
        measures: const ['sales_count', 'payment_amount'],
        kpis: const ['payment_amount', 'sales_count'],
        sort: const [ReportSort('payment_amount', descending: true)],
      ),
      _salesReport(
        id: 'sales_by_type',
        title: () => tr('المبيعات حسب نوع البيع'),
        subtitle: () => tr('المحلي والتوصيل والطاولات وشركات التوصيل'),
        columns: const ['sale_type'],
        groupBy: const ['sale_type'],
        measures: _salesTotals,
        kpis: const ['sales_total', 'net_sales', 'sales_count'],
        sort: const [ReportSort('sales_total', descending: true)],
        permissions: const [
          PermissionCodes.reportsSales,
          PermissionCodes.reportsOrderType,
        ],
      ),
      _salesReport(
        id: 'sales_returns',
        title: () => tr('مرتجعات المبيعات'),
        subtitle: () => tr('كل مرتجع بتاريخه وفاتورته الأصلية'),
        columns: const [
          'document', 'date', 'original_document', 'customer', 'branch', //
          'user',
        ],
        measures: const ['returns_before_tax', 'returns_tax', 'returns_total'],
        kpis: const ['returns_total', 'returns_before_tax', 'returns_count'],
        sort: const [ReportSort('date', descending: true)],
        locked: const {'document_kind': 'return'},
      ),
      _salesReport(
        id: 'sales_comparison',
        title: () => tr('مقارنة المبيعات'),
        subtitle: () => tr('كل شهر مع الشهر نفسه من العام السابق'),
        columns: const ['month'],
        groupBy: const ['month'],
        measures: _salesTotals,
        kpis: const ['sales_total', 'net_sales', 'sales_count'],
        sort: const [ReportSort('month')],
        defaultPeriod: ReportRelativePeriod.thisYear,
        defaultComparison: ReportComparison.sameLastYear,
      ),
      _salesReport(
        id: 'tables_report',
        title: () => tr('تقرير الطاولات'),
        subtitle: () => tr('الإيراد ونصيب الضيف ومدة الجلوس لكل طاولة'),
        datasetId: 'table_sessions',
        columns: const ['table', 'table_section'],
        groupBy: const ['table'],
        measures: const [
          'table_orders_count', 'guests', 'table_revenue', 'table_discount', //
          'revenue_per_guest', 'average_sitting',
        ],
        kpis: const [
          'table_revenue', 'table_orders_count', 'revenue_per_guest', //
          'average_sitting',
        ],
        sort: const [ReportSort('table_revenue', descending: true)],
        filters: const ['branch', 'table_section', 'table', 'user'],
      ),
      _salesReport(
        id: 'cb_delivery',
        title: () => tr('تقرير التوصيل'),
        subtitle: () => tr('طلبات التوصيل ورسومها حسب السائق والشركة'),
        columns: const [
          'document', 'date', 'customer', 'delivery_company', 'courier', //
          'delivery_status',
        ],
        measures: const ['delivery_fees', 'sales_total'],
        kpis: const ['sales_count', 'delivery_fees', 'sales_total'],
        sort: const [ReportSort('date', descending: true)],
        filters: const [
          'branch', 'warehouse', 'delivery_company', 'courier', //
          'delivery_status',
        ],
        locked: const {'document_kind': 'invoice', 'sale_channel': 'delivery'},
      ),
    ];

ReportDefinition _purchaseReport({
  required String id,
  required ReportLabel title,
  required ReportLabel subtitle,
  required List<String> columns,
  required List<String> measures,
  required List<String> kpis,
  required List<ReportSort> sort,
  required List<String> filters,
  String datasetId = 'purchase_documents',
  List<String> groupBy = const [],
  Map<String, Object> locked = const {},
  List<String> permissions = const [PermissionCodes.reportsPurchases],
  ReportAvailability availability = const ReportAvailability(),
}) =>
    ReportDefinition(
      id: id,
      section: ReportSection.purchases,
      datasetId: datasetId,
      title: title,
      subtitle: subtitle,
      timing: ReportTiming.period,
      columns: columns,
      measures: measures,
      groupBy: groupBy,
      kpis: kpis,
      sort: sort,
      filters: filters,
      locked: locked,
      permissions: permissions,
      availability: availability,
    );

const _purchaseFilters = [
  'branch', 'warehouse', 'supplier', 'payment_method', 'cost_center', //
  'purchase_status', 'currency',
];
const _purchaseTotals = [
  'purchases_count', 'purchases_total', 'average_purchase', //
  'purchase_returns_total', 'net_purchases',
];

List<ReportDefinition> _purchases() => [
      _purchaseReport(
        id: 'purch_main',
        title: () => tr('المشتريات التفصيلية'),
        subtitle: () => tr('كل فاتورة شراء بضريبتها والمدفوع والمتبقي'),
        columns: const [
          'document', 'date', 'supplier', 'branch', 'status', //
        ],
        measures: const [
          'purchases_before_tax', 'purchases_tax', 'purchases_total', //
          'purchases_paid', 'purchases_remaining',
        ],
        kpis: const [
          'purchases_total', 'purchases_before_tax', 'purchases_tax', //
          'purchases_count', 'average_purchase',
        ],
        sort: const [ReportSort('date', descending: true)],
        filters: _purchaseFilters,
        locked: const {'document_kind': 'invoice'},
      ),
      _purchaseReport(
        id: 'purchases_by_item',
        title: () => tr('المشتريات حسب الصنف'),
        subtitle: () => tr('الكمية بالوحدة الأساسية والقيمة لكل صنف'),
        datasetId: 'purchase_lines',
        columns: const ['product', 'product_code', 'category', 'unit'],
        groupBy: const ['product'],
        measures: const [
          'purchased_quantity', 'purchase_line_before_tax', //
          'purchase_line_tax', 'purchase_line_total', 'purchases_count',
        ],
        kpis: const ['purchase_line_total', 'purchases_count'],
        sort: const [ReportSort('purchase_line_total', descending: true)],
        filters: const [
          'branch', 'warehouse', 'category', 'product', 'supplier', //
          'cost_center',
        ],
        permissions: const [
          PermissionCodes.reportsPurchases,
          PermissionCodes.reportsProducts,
        ],
      ),
      _purchaseReport(
        id: 'purchases_by_supplier',
        title: () => tr('المشتريات حسب المورد'),
        subtitle: () => tr('عدد الفواتير والمتوسط والمتبقي لكل مورد'),
        columns: const ['supplier'],
        groupBy: const ['supplier'],
        measures: const [..._purchaseTotals, 'purchases_remaining'],
        kpis: const [
          'purchases_total', 'net_purchases', 'purchases_count', //
          'purchases_remaining',
        ],
        sort: const [ReportSort('purchases_total', descending: true)],
        filters: _purchaseFilters,
        permissions: const [
          PermissionCodes.reportsPurchases,
          PermissionCodes.reportsSuppliers,
        ],
      ),
      _purchaseReport(
        id: 'purchases_by_branch',
        title: () => tr('المشتريات حسب الفرع'),
        subtitle: () => tr('مشتريات كل فرع ومرتجعاته وصافيه'),
        columns: const ['branch'],
        groupBy: const ['branch'],
        measures: _purchaseTotals,
        kpis: const ['purchases_total', 'net_purchases', 'purchases_count'],
        sort: const [ReportSort('purchases_total', descending: true)],
        filters: _purchaseFilters,
        availability: _branchesInLite,
      ),
      _purchaseReport(
        id: 'purchase_returns',
        title: () => tr('مرتجعات المشتريات'),
        subtitle: () => tr('كل مرتجع بقيمته هو لا بقيمة فاتورته'),
        columns: const [
          'document', 'date', 'original_document', 'supplier', 'branch', //
        ],
        measures: const ['purchase_returns_total'],
        kpis: const ['purchase_returns_total', 'purchase_returns_count'],
        sort: const [ReportSort('date', descending: true)],
        filters: const ['branch', 'warehouse', 'supplier', 'cost_center'],
        locked: const {'document_kind': 'return'},
      ),
      _purchaseReport(
        id: 'purch_orders',
        title: () => tr('أوامر الشراء'),
        subtitle: () => tr('الأوامر بحالتها وموعد تسليمها'),
        datasetId: 'purchase_orders',
        columns: const [
          'document', 'date', 'due_date', 'supplier', 'warehouse', 'status', //
        ],
        measures: const ['orders_total'],
        kpis: const ['orders_count', 'orders_total'],
        sort: const [ReportSort('date', descending: true)],
        filters: const ['branch', 'warehouse', 'supplier', 'order_status'],
      ),
    ];
