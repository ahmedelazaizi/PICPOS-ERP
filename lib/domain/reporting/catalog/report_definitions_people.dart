import '../../../core/config/feature_key.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../report_contract.dart';
import '../report_request.dart';

const _hr = ReportAvailability(
  hiddenInLite: true,
  feature: FeatureKey.enterpriseHr,
);

/// الأطراف والمندوبون، ثم التصنيع والأصول والموارد، ثم الرقابة.
List<ReportDefinition> peopleReportDefinitions() => [
      ..._partyReports(isCustomer: true),
      ..._partyReports(isCustomer: false),
      ..._customers(),
      ..._reps(),
      ..._operations(),
      ..._control(),
    ];

/// العميل والمورد بنية واحدة، ولكل منهما صلاحيته. طرف له الصفتان يظهر رصيد كل
/// صفة في تقريرها وحده.
List<ReportDefinition> _partyReports({required bool isCustomer}) {
  final role = isCustomer ? 'customer' : 'supplier';
  final balance = isCustomer ? 'receivable_balance' : 'payable_balance';
  final locked = <String, Object>{'party_role': role};
  final permissions = [
    isCustomer
        ? PermissionCodes.reportsCustomers
        : PermissionCodes.reportsSuppliers,
  ];
  return [
    ReportDefinition(
      id: isCustomer ? 'customer_balances' : 'supplier_balances',
      section: ReportSection.parties,
      datasetId: 'party_balances',
      title: () => isCustomer ? tr('أرصدة العملاء') : tr('أرصدة الموردين'),
      subtitle: () => tr('الرصيد من الأستاذ في تاريخ، والمقدم بعمود مستقل'),
      timing: ReportTiming.asOf,
      columns: const ['party', 'account_code'],
      measures: [balance, 'advance_balance', if (isCustomer) 'credit_limit'],
      kpis: ['parties_count', balance, 'advance_balance'],
      sort: [ReportSort(balance, descending: true), const ReportSort('party')],
      filters: ['branch', role],
      locked: locked,
      permissions: permissions,
      orientation: ReportOrientation.portrait,
    ),
    ReportDefinition(
      id: isCustomer ? 'cust_aging' : 'sup_aging',
      section: ReportSection.parties,
      datasetId: 'party_open_items',
      title: () =>
          isCustomer ? tr('أعمار ذمم العملاء') : tr('أعمار ذمم الموردين'),
      subtitle: () => tr('المبالغ المفتوحة بحسب أيام التأخر عن الاستحقاق'),
      timing: ReportTiming.asOf,
      columns: const ['party'],
      groupBy: const ['party'],
      measures: const [
        'age_0_30', 'age_31_60', 'age_61_90', 'age_over_90', 'open_amount', //
      ],
      kpis: const [
        'open_amount', 'age_0_30', 'age_31_60', 'age_61_90', 'age_over_90', //
      ],
      sort: const [ReportSort('open_amount', descending: true)],
      filters: ['branch', role],
      locked: locked,
      permissions: permissions,
    ),
    ReportDefinition(
      id: isCustomer ? 'cust_statement' : 'sup_statement',
      section: ReportSection.parties,
      datasetId: 'party_movements',
      title: () => isCustomer ? tr('كشف حساب العميل') : tr('كشف حساب المورد'),
      subtitle: () => tr('كل حركة بمستندها والرصيد بعدها'),
      timing: ReportTiming.period,
      columns: const ['date', 'document', 'document_kind', 'description'],
      measures: const ['party_debit', 'party_credit', 'party_balance_after'],
      kpis: const ['party_debit', 'party_credit'],
      sort: const [ReportSort('date'), ReportSort('document')],
      filters: ['branch', role],
      requiredFilters: [role],
      locked: locked,
      permissions: permissions,
      orientation: ReportOrientation.portrait,
    ),
  ];
}

List<ReportDefinition> _customers() => [
      ReportDefinition(
        id: 'an_customers',
        section: ReportSection.parties,
        datasetId: 'sales_documents',
        title: () => tr('شرائح العملاء'),
        subtitle: () => tr('الحداثة والتكرار والقيمة لكل عميل في الفترة'),
        timing: ReportTiming.period,
        columns: const [
          'customer', 'customer_segment', 'rfm_score', 'last_sale_date', //
        ],
        groupBy: const ['customer'],
        measures: const ['sales_count', 'sales_total'],
        kpis: const ['sales_total', 'sales_count'],
        sort: const [ReportSort('sales_total', descending: true)],
        filters: const ['branch', 'customer', 'rep'],
        permissions: const [PermissionCodes.reportsCustomers],
      ),
      ReportDefinition(
        id: 'cust_duplicates',
        section: ReportSection.parties,
        datasetId: 'party_checks',
        title: () => tr('الأسماء المكررة'),
        subtitle: () => tr('أسماء متطابقة، وأطراف هي عميل ومورد معاً'),
        timing: ReportTiming.current,
        columns: const ['match_group', 'party', 'party_role', 'account_code'],
        measures: const ['receivable_balance', 'payable_balance'],
        kpis: const ['parties_count'],
        sort: const [ReportSort('match_group'), ReportSort('party')],
        filters: const ['party_check'],
        defaults: const {'party_check': 'duplicate_names'},
        permissions: const [PermissionCodes.reportsCustomers],
      ),
    ];

ReportDefinition _repReport({
  required String id,
  required String datasetId,
  required ReportLabel title,
  required ReportLabel subtitle,
  required List<String> columns,
  required List<String> measures,
  required List<String> kpis,
  required List<ReportSort> sort,
  required List<String> filters,
  ReportTiming timing = ReportTiming.period,
  List<String> permissions = const [PermissionCodes.distributionView],
  ReportAvailability availability = const ReportAvailability(),
}) =>
    ReportDefinition(
      id: id,
      section: ReportSection.parties,
      datasetId: datasetId,
      title: title,
      subtitle: subtitle,
      timing: timing,
      columns: columns,
      measures: measures,
      kpis: kpis,
      sort: sort,
      filters: filters,
      permissions: permissions,
      availability: availability,
    );

List<ReportDefinition> _reps() => [
      _repReport(
        id: 'rep_summary',
        datasetId: 'rep_performance',
        title: () => tr('أداء المندوبين'),
        subtitle: () => tr('مبيعات كل مندوب وتحصيلاته وما سلّمه للخزينة'),
        columns: const ['rep'],
        measures: const [
          'rep_invoices', 'rep_sales', 'rep_returns', 'rep_net_sales', //
          'rep_collections', 'rep_field_collections', 'rep_handed_over',
        ],
        kpis: const ['rep_net_sales', 'rep_collections', 'rep_handed_over'],
        sort: const [ReportSort('rep_net_sales', descending: true)],
        filters: const ['branch', 'rep'],
      ),
      _repReport(
        id: 'rep_detail',
        datasetId: 'rep_documents',
        title: () => tr('حركات المندوبين'),
        subtitle: () => tr('كل فاتورة وتحصيل بالعميل والمسار'),
        columns: const [
          'date', 'document_kind', 'document', 'rep', 'customer', 'route', //
          'location',
        ],
        measures: const [
          'rep_document_amount', 'rep_document_paid', //
          'rep_document_remaining',
        ],
        kpis: const ['rep_document_amount', 'rep_document_remaining'],
        sort: const [ReportSort('date', descending: true)],
        filters: const ['branch', 'rep', 'route', 'customer'],
      ),
      _repReport(
        id: 'rep_coverage',
        datasetId: 'route_customers',
        title: () => tr('تغطية المسارات'),
        subtitle: () => tr('عملاء كل مسار وآخر زيارة وآخر بيع'),
        timing: ReportTiming.current,
        columns: const [
          'route', 'area', 'rep', 'visit_order', 'customer', //
          'last_visit_date', 'last_sale_date',
        ],
        measures: const ['route_customer_balance'],
        kpis: const ['route_customers', 'route_customer_balance'],
        sort: const [ReportSort('route'), ReportSort('visit_order')],
        filters: const ['branch', 'rep', 'route'],
      ),
      _repReport(
        id: 'rep_van_stock',
        datasetId: 'van_stock',
        title: () => tr('مخزون سيارات المندوبين'),
        subtitle: () => tr('كمية كل صنف مع كل مندوب الآن'),
        timing: ReportTiming.current,
        columns: const ['rep', 'warehouse', 'product', 'product_code', 'unit'],
        measures: const ['van_quantity', 'van_value'],
        kpis: const ['van_quantity', 'van_value'],
        sort: const [ReportSort('rep'), ReportSort('product')],
        filters: const ['branch', 'rep', 'product'],
      ),
      _repReport(
        id: 'rep_commissions',
        datasetId: 'commissions',
        title: () => tr('عمولات المندوبين'),
        subtitle: () => tr('أساس العمولة وقيمتها لكل مندوب وشهر'),
        columns: const ['rep', 'payroll_month', 'branch'],
        measures: const ['commission_base', 'commission_amount'],
        kpis: const ['commission_amount'],
        sort: const [ReportSort('payroll_month'), ReportSort('rep')],
        filters: const ['branch', 'rep'],
        permissions: const [
          PermissionCodes.distributionView,
          PermissionCodes.hrPayrollView,
        ],
        availability: _hr,
      ),
    ];

ReportDefinition _operation({
  required String id,
  required String datasetId,
  required ReportLabel title,
  required ReportLabel subtitle,
  required List<String> columns,
  required List<String> measures,
  required List<String> kpis,
  required List<ReportSort> sort,
  required List<String> filters,
  required String permission,
  required ReportAvailability availability,
  ReportTiming timing = ReportTiming.period,
  List<String> groupBy = const [],
}) =>
    ReportDefinition(
      id: id,
      section: ReportSection.operations,
      datasetId: datasetId,
      title: title,
      subtitle: subtitle,
      timing: timing,
      columns: columns,
      measures: measures,
      groupBy: groupBy,
      kpis: kpis,
      sort: sort,
      filters: filters,
      permissions: [permission],
      availability: availability,
    );

List<ReportDefinition> _operations() => [
      _operation(
        id: 'production_orders',
        datasetId: 'production_orders',
        title: () => tr('أوامر الإنتاج وتكاليفها'),
        subtitle: () => tr('المطلوب والمنتج والتكلفة الفعلية لكل أمر'),
        columns: const ['document', 'date', 'product', 'warehouse', 'status'],
        measures: const [
          'ordered_quantity', 'produced_quantity', 'additional_cost', //
          'production_cost', 'unit_production_cost',
        ],
        kpis: const ['production_count', 'produced_quantity', 'production_cost'],
        sort: const [ReportSort('date', descending: true)],
        filters: const ['branch', 'warehouse', 'product', 'production_status'],
        permission: PermissionCodes.manufacturingView,
        // متاح في «لايت» عمداً، ومفتاح ميزته مطفأ فيه، فلا يُشترط هنا.
        availability: const ReportAvailability(),
      ),
      _operation(
        id: 'assets_register',
        datasetId: 'assets',
        title: () => tr('سجل الأصول'),
        subtitle: () => tr('التكلفة ومجمع الإهلاك والقيمة الدفترية في تاريخ'),
        timing: ReportTiming.asOf,
        columns: const [
          'asset', 'asset_category', 'purchase_date', 'cost_center', 'status', //
        ],
        measures: const [
          'asset_cost', 'accumulated_depreciation', 'book_value', //
        ],
        kpis: const [
          'assets_count', 'asset_cost', 'accumulated_depreciation', //
          'book_value',
        ],
        sort: const [ReportSort('asset')],
        filters: const ['asset_category', 'cost_center'],
        permission: PermissionCodes.assetsView,
        availability: const ReportAvailability(hiddenInLite: true),
      ),
      _operation(
        id: 'assets_depreciation_report',
        datasetId: 'asset_depreciations',
        title: () => tr('إهلاك الأصول'),
        subtitle: () => tr('أقساط الإهلاك المسجلة وقيودها'),
        columns: const [
          'date', 'asset', 'asset_category', 'cost_center', 'entry', //
        ],
        measures: const ['depreciation_amount'],
        kpis: const ['depreciation_amount', 'assets_count'],
        sort: const [ReportSort('date'), ReportSort('asset')],
        filters: const ['asset_category', 'cost_center'],
        permission: PermissionCodes.assetsView,
        availability: const ReportAvailability(hiddenInLite: true),
      ),
      _operation(
        id: 'attendance_report',
        datasetId: 'attendance_days',
        title: () => tr('الحضور'),
        subtitle: () => tr('أيام الحضور والغياب والتأخير لكل موظف'),
        columns: const ['employee', 'department', 'branch'],
        groupBy: const ['employee'],
        measures: const [
          'attended_days', 'absent_days', 'worked_minutes', 'late_minutes', //
        ],
        kpis: const ['attended_days', 'absent_days', 'late_minutes'],
        sort: const [ReportSort('employee')],
        filters: const ['branch', 'department', 'employee'],
        permission: PermissionCodes.hrAttendanceView,
        availability: _hr,
      ),
      _operation(
        id: 'payroll_report',
        datasetId: 'payroll_lines',
        title: () => tr('الرواتب'),
        subtitle: () => tr('الإجمالي والاقتطاعات والصافي لكل موظف وشهر'),
        columns: const [
          'payroll_month', 'employee', 'department', 'branch', 'status', //
        ],
        measures: const ['gross_salary', 'salary_deductions', 'net_salary'],
        kpis: const [
          'paid_employees', 'gross_salary', 'salary_deductions', //
          'net_salary',
        ],
        sort: const [ReportSort('payroll_month'), ReportSort('employee')],
        filters: const ['branch', 'department', 'employee'],
        permission: PermissionCodes.hrPayrollView,
        availability: _hr,
      ),
    ];

ReportDefinition _activity({
  required String id,
  required ReportLabel title,
  required ReportLabel subtitle,
  String? kind,
}) =>
    ReportDefinition(
      id: id,
      section: ReportSection.control,
      datasetId: 'activity_log',
      title: title,
      subtitle: subtitle,
      timing: ReportTiming.period,
      columns: const [
        'date_time', 'action', 'document', 'details', 'user', 'branch', //
      ],
      measures: const [],
      kpis: const ['operations_count'],
      sort: const [ReportSort('date_time', descending: true)],
      filters: ['branch', 'user', if (kind == null) 'action'],
      locked: {'activity_kind': ?kind},
      permissions: const [PermissionCodes.auditView],
    );

/// كلها من سجل النشاط، وفيه مبالغ رواتب وسلف، فكلها برمز التدقيق.
List<ReportDefinition> _control() => [
      _activity(
        id: 'a_ops',
        title: () => tr('سجل العمليات'),
        subtitle: () => tr('كل ما جرى على النظام'),
      ),
      _activity(
        id: 'a_edits',
        kind: 'edit',
        title: () => tr('سجل التعديلات'),
        subtitle: () => tr('تعديلات وقعت على مستندات صادرة'),
      ),
      _activity(
        id: 'a_void',
        kind: 'void',
        title: () => tr('العمليات الملغاة'),
        subtitle: () => tr('ما أُلغي أو حُذف ومن نفّذه'),
      ),
      _activity(
        id: 'a_print',
        kind: 'print',
        title: () => tr('سجل الطباعة'),
        subtitle: () => tr('كل طباعة بوقتها ومن نفّذها'),
      ),
      _activity(
        id: 'u_login',
        kind: 'login',
        title: () => tr('سجل دخول المستخدمين'),
        subtitle: () => tr('من دخل ومتى خرج'),
      ),
      ReportDefinition(
        id: 'u_activity',
        section: ReportSection.control,
        datasetId: 'activity_log',
        title: () => tr('نشاط المستخدمين'),
        subtitle: () => tr('عدد العمليات لكل مستخدم في الفترة'),
        timing: ReportTiming.period,
        columns: const ['user', 'user_role'],
        groupBy: const ['user'],
        measures: const ['operations_count'],
        kpis: const ['operations_count'],
        sort: const [ReportSort('operations_count', descending: true)],
        filters: const ['branch', 'user'],
        permissions: const [PermissionCodes.auditView],
        orientation: ReportOrientation.portrait,
      ),
    ];
