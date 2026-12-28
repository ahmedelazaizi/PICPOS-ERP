import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../report_contract.dart';
import '../report_request.dart';

const _stockFilters = ['branch', 'warehouse', 'category', 'product'];
const _balancePermissions = [
  PermissionCodes.inventoryView,
  PermissionCodes.reportsInventory,
];
const _movementPermissions = [
  PermissionCodes.stockView,
  PermissionCodes.reportsInventory,
];

ReportDefinition _stockReport({
  required String id,
  required ReportLabel title,
  required ReportLabel subtitle,
  required String datasetId,
  required List<String> columns,
  required List<String> measures,
  required List<String> kpis,
  required List<ReportSort> sort,
  ReportTiming timing = ReportTiming.current,
  List<String> groupBy = const [],
  List<String> filters = _stockFilters,
  Map<String, Object> defaults = const {},
  Map<String, Object> locked = const {},
  List<String> permissions = const [PermissionCodes.reportsInventory],
}) =>
    ReportDefinition(
      id: id,
      section: ReportSection.inventory,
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
      defaults: defaults,
      locked: locked,
      permissions: permissions,
    );

List<ReportDefinition> stockReportDefinitions() => [
      _stockReport(
        id: 'inv_current',
        title: () => tr('أرصدة المخزون'),
        subtitle: () => tr('رصيد كل صنف في كل مستودع الآن'),
        datasetId: 'stock_balances',
        columns: const [
          'product', 'product_code', 'category', 'unit', 'warehouse', //
        ],
        measures: const [
          'stock_quantity', 'stock_unit_cost', 'stock_value', //
          'stock_sale_value', 'expected_profit',
        ],
        kpis: const [
          'products_count', 'stock_value', 'stock_sale_value', //
          'expected_profit',
        ],
        sort: const [ReportSort('product')],
        permissions: _balancePermissions,
      ),
      _stockReport(
        id: 'stock_valuation',
        title: () => tr('تقييم المخزون'),
        subtitle: () => tr('قيمة المخزون بالتكلفة لكل مستودع وتصنيف في تاريخ'),
        datasetId: 'stock_balances',
        timing: ReportTiming.asOf,
        columns: const ['warehouse', 'category'],
        groupBy: const ['warehouse', 'category'],
        measures: const ['products_count', 'stock_value'],
        kpis: const ['stock_value', 'products_count'],
        sort: const [ReportSort('warehouse'), ReportSort('category')],
        permissions: _balancePermissions,
      ),
      _stockReport(
        id: 'inv_movement',
        title: () => tr('حركة الأصناف'),
        subtitle: () => tr('كل وارد وصادر بمستنده والرصيد بعده'),
        datasetId: 'stock_movements',
        timing: ReportTiming.period,
        columns: const [
          'date_time', 'movement_type', 'document', 'product', 'warehouse', //
        ],
        measures: const [
          'quantity_in', 'quantity_out', 'quantity_after', //
          'movement_unit_cost', 'movement_value',
        ],
        kpis: const ['movements_count', 'quantity_in', 'quantity_out'],
        sort: const [ReportSort('date_time', descending: true)],
        filters: const [..._stockFilters, 'movement_type', 'user'],
        permissions: _movementPermissions,
      ),
      _stockReport(
        id: 'br_transfers',
        title: () => tr('التحويلات بين الفروع'),
        subtitle: () => tr('الصادر والوارد بالتحويل بين المستودعات'),
        datasetId: 'stock_movements',
        timing: ReportTiming.period,
        columns: const [
          'date_time', 'movement_type', 'document', 'product', 'warehouse', //
          'branch', 'user',
        ],
        measures: const ['quantity_in', 'quantity_out', 'movement_value'],
        kpis: const ['movements_count', 'quantity_in', 'quantity_out'],
        sort: const [ReportSort('date_time', descending: true)],
        filters: const [..._stockFilters, 'user'],
        locked: const {
          'movement_type': ['transfer_in', 'transfer_out'],
        },
        permissions: _movementPermissions,
      ),
      _stockReport(
        id: 'stagnant_stock',
        title: () => tr('الأصناف الراكدة'),
        subtitle: () => tr('أصناف لها رصيد ولم تُبع خلال المدة المحددة'),
        datasetId: 'stock_products',
        columns: const [
          'product', 'product_code', 'category', 'unit', 'last_sale_date', //
        ],
        measures: const [
          'stock_quantity', 'days_since_last_sale', 'stock_value', //
        ],
        kpis: const ['products_count', 'stock_value'],
        sort: const [ReportSort('days_since_last_sale', descending: true)],
        filters: const [..._stockFilters, 'days_without_sale'],
        defaults: const {'days_without_sale': 90},
        locked: const {'stock_state': 'stagnant'},
      ),
      _stockReport(
        id: 'low_stock',
        title: () => tr('إعادة الطلب'),
        subtitle: () => tr('أصناف وصل رصيدها حد الطلب أو نزل عنه'),
        datasetId: 'stock_products',
        columns: const ['product', 'product_code', 'category', 'unit'],
        measures: const [
          'stock_quantity', 'minimum_quantity', 'shortage_quantity', //
        ],
        kpis: const ['products_count', 'shortage_quantity'],
        sort: const [ReportSort('shortage_quantity', descending: true)],
        locked: const {'stock_state': 'below_minimum'},
      ),
      _stockReport(
        id: 'expired_products',
        title: () => tr('أصناف منتهية الصلاحية'),
        subtitle: () => tr('دفعات انتهت صلاحيتها ولها رصيد'),
        datasetId: 'stock_batches',
        columns: const ['product', 'batch', 'warehouse', 'expiry_date'],
        measures: const ['batch_quantity', 'batch_value'],
        kpis: const ['products_count', 'batch_quantity', 'batch_value'],
        sort: const [ReportSort('expiry_date')],
        locked: const {'expiry_state': 'expired'},
      ),
      _stockReport(
        id: 'expiring_products',
        title: () => tr('أصناف قاربت على الانتهاء'),
        subtitle: () => tr('دفعات تنتهي صلاحيتها خلال المدة المحددة'),
        datasetId: 'stock_batches',
        columns: const ['product', 'batch', 'warehouse', 'expiry_date'],
        measures: const ['days_left', 'batch_quantity', 'batch_value'],
        kpis: const ['products_count', 'batch_quantity', 'batch_value'],
        sort: const [ReportSort('expiry_date')],
        filters: const [..._stockFilters, 'days_to_expiry'],
        defaults: const {'days_to_expiry': 30},
        locked: const {'expiry_state': 'expiring'},
      ),
      _stockReport(
        id: 'inv_stocktake',
        title: () => tr('تقرير الجرد'),
        subtitle: () => tr('الدفتري والفعلي والفرق لكل صنف'),
        datasetId: 'stocktake_lines',
        timing: ReportTiming.period,
        columns: const [
          'stocktake', 'date', 'product', 'product_code', 'warehouse', //
          'user',
        ],
        measures: const [
          'expected_quantity', 'counted_quantity', 'stocktake_difference', //
        ],
        kpis: const ['stocktake_difference'],
        sort: const [
          ReportSort('date', descending: true),
          ReportSort('product'),
        ],
        filters: const [..._stockFilters, 'user'],
      ),
      _stockReport(
        id: 'an_inventory',
        title: () => tr('دوران المخزون'),
        subtitle: () => tr('تكلفة المبيع على متوسط المخزون لكل صنف'),
        datasetId: 'stock_products',
        timing: ReportTiming.period,
        columns: const ['product', 'product_code', 'category'],
        measures: const [
          'turnover_cost', 'average_stock_value', 'turnover_rate', //
        ],
        kpis: const ['turnover_cost', 'average_stock_value', 'turnover_rate'],
        sort: const [ReportSort('turnover_rate'), ReportSort('product')],
      ),
    ];
