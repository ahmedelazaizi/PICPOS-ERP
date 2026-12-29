import '../report_contract.dart';
import '../report_grain.dart';

ReportDataset _dataset(
  String id,
  ReportGrain grain, {
  ReportBasis basis = ReportBasis.documents,
  required List<String> fields,
  required List<String> measures,
  List<String> filters = const [],
}) =>
    ReportDataset(
      id: id,
      grain: grain,
      basis: basis,
      fieldIds: fields,
      measureIds: measures,
      filterIds: filters,
    );

const _salesFilters = [
  'branch', 'warehouse', 'cost_center', 'customer', 'rep', 'payment_method', //
  'sale_type', 'shift', 'user', 'sales_status', 'currency',
];

/// مصادر البيانات المعتمدة. لا يُقرأ تقرير من غيرها.
///
/// فلتر الصنف والتصنيف على مصادر الأسطر وحدها: على مصدر المستندات يعيد إجمالي
/// الفاتورة كاملاً لمجرد احتوائها الصنف.
List<ReportDataset> reportDatasets() => [
      ..._salesDatasets(),
      ..._purchaseDatasets(),
      ..._stockDatasets(),
      ..._cashDatasets(),
      ..._ledgerDatasets(),
      ..._partyDatasets(),
      ..._operationDatasets(),
    ];

List<ReportDataset> _salesDatasets() => [
      _dataset('sales_documents', ReportGrain.salesDocument, fields: [
        'date', 'month', 'due_date', 'document', 'document_kind', //
        'original_document', 'status', 'currency', 'exchange_rate',
        'branch', 'warehouse', 'user', 'cost_center', 'customer', 'rep',
        'payment_method', 'sale_type', 'last_sale_date', 'customer_segment',
        'rfm_score', 'courier', 'delivery_company', 'delivery_status',
      ], measures: [
        'sales_total', 'sales_before_tax', 'sales_tax', 'sales_discount', //
        'delivery_fees', 'sales_paid', 'sales_remaining', 'returns_total',
        'returns_before_tax', 'returns_tax', 'net_sales', 'net_sales_tax',
        'sales_count', 'returns_count', 'average_invoice', 'sales_cost',
        'gross_profit', 'gross_margin',
      ], filters: [
        ..._salesFilters, 'document_kind', 'sale_channel', 'delivery_status', //
        'delivery_company', 'courier',
      ]),
      _dataset('sales_lines', ReportGrain.salesLine, fields: [
        'date', 'month', 'document', 'branch', 'warehouse', 'user', //
        'customer', 'rep', 'product', 'product_code', 'category', 'unit',
        'sold_item',
      ], measures: [
        'sold_quantity', 'returned_quantity', 'line_net_sales', //
        'line_discount', 'line_tax', 'sales_count', 'sales_cost',
        'line_gross_profit', 'line_margin', 'sold_item_quantity',
        'returned_item_quantity',
      ], filters: [
        ..._salesFilters, 'category', 'product', //
      ]),
      _dataset('sales_payments', ReportGrain.salesPayment, fields: [
        'date', 'month', 'document', 'branch', 'user', 'customer', //
        'payment_method',
      ], measures: [
        'payment_amount', 'sales_count',
      ], filters: _salesFilters),
      _dataset('material_consumption', ReportGrain.materialConsumption,
          fields: [
            'date', 'document', 'branch', 'warehouse', 'material', //
            'product', 'category', 'unit',
          ],
          measures: ['consumed_quantity', 'consumed_cost', 'sales_count'],
          filters: ['branch', 'warehouse', 'category', 'product']),
      _dataset('table_sessions', ReportGrain.tableSession, fields: [
        'date', 'table', 'table_section', 'branch', 'user', //
      ], measures: [
        'table_orders_count', 'guests', 'table_revenue', 'table_discount', //
        'revenue_per_guest', 'sitting_minutes', 'closed_sessions',
        'average_sitting',
      ], filters: [
        'branch', 'table_section', 'table', 'user',
      ]),
    ];

List<ReportDataset> _purchaseDatasets() => [
      _dataset('purchase_documents', ReportGrain.purchaseDocument, fields: [
        'date', 'month', 'due_date', 'document', 'document_kind', //
        'original_document', 'status', 'currency', 'exchange_rate', 'branch',
        'warehouse', 'cost_center', 'supplier', 'payment_method',
      ], measures: [
        'purchases_total', 'purchases_before_tax', 'purchases_tax', //
        'purchases_paid', 'purchases_remaining', 'purchase_returns_total',
        'net_purchases', 'purchases_count', 'purchase_returns_count',
        'average_purchase',
      ], filters: [
        'branch', 'warehouse', 'cost_center', 'supplier', 'payment_method', //
        'purchase_status', 'currency', 'document_kind',
      ]),
      _dataset('purchase_lines', ReportGrain.purchaseLine, fields: [
        'date', 'month', 'document', 'branch', 'warehouse', 'supplier', //
        'product', 'product_code', 'category', 'unit', 'batch', 'expiry_date',
      ], measures: [
        'purchased_quantity', 'purchase_line_before_tax', //
        'purchase_line_tax', 'purchase_line_total', 'purchases_count',
      ], filters: [
        'branch', 'warehouse', 'cost_center', 'supplier', 'category', //
        'product', 'purchase_status', 'currency',
      ]),
      _dataset('purchase_orders', ReportGrain.purchaseOrder, fields: [
        'date', 'due_date', 'document', 'supplier', 'warehouse', 'status', //
        'cost_center',
      ], measures: [
        'orders_count', 'orders_total',
      ], filters: [
        'branch', 'warehouse', 'supplier', 'order_status', 'cost_center', //
      ]),
    ];

List<ReportDataset> _stockDatasets() => [
      _dataset('stock_balances', ReportGrain.stockBalance, fields: [
        'product', 'product_code', 'category', 'unit', 'warehouse', //
        'branch',
      ], measures: [
        'products_count', 'stock_quantity', 'stock_unit_cost', 'stock_value', //
        'stock_sale_value', 'expected_profit',
      ], filters: [
        'branch', 'warehouse', 'category', 'product', //
      ]),
      // حد الطلب والركود يخصان الصنف كله لا كل مستودع، فحبيبته الصنف.
      _dataset('stock_products', ReportGrain.product, fields: [
        'product', 'product_code', 'category', 'unit', 'last_sale_date', //
        'last_movement_date',
      ], measures: [
        'products_count', 'stock_quantity', 'stock_unit_cost', 'stock_value', //
        'minimum_quantity', 'shortage_quantity', 'days_since_last_sale',
        'turnover_cost', 'average_stock_value', 'turnover_rate',
      ], filters: [
        'branch', 'warehouse', 'category', 'product', 'stock_state', //
        'days_without_sale',
      ]),
      _dataset('stock_batches', ReportGrain.stockBatch, fields: [
        'product', 'product_code', 'category', 'unit', 'warehouse', //
        'branch', 'batch', 'expiry_date',
      ], measures: [
        'products_count', 'batch_quantity', 'batch_value', 'days_left', //
      ], filters: [
        'branch', 'warehouse', 'category', 'product', 'expiry_state', //
        'days_to_expiry',
      ]),
      _dataset('stock_movements', ReportGrain.stockMovement, fields: [
        'date_time', 'date', 'movement_type', 'document', 'product', //
        'product_code', 'unit', 'warehouse', 'branch', 'user', 'description',
      ], measures: [
        'movements_count', 'quantity_in', 'quantity_out', //
        'movement_unit_cost', 'movement_value', 'quantity_after',
      ], filters: [
        'branch', 'warehouse', 'category', 'product', 'movement_type', //
        'user',
      ]),
      _dataset('stocktake_lines', ReportGrain.stocktakeLine, fields: [
        'stocktake', 'date', 'product', 'product_code', 'warehouse', //
        'branch', 'user', 'status',
      ], measures: [
        'expected_quantity', 'counted_quantity', 'stocktake_difference', //
      ], filters: [
        'branch', 'warehouse', 'category', 'product', 'user', //
      ]),
    ];

List<ReportDataset> _cashDatasets() => [
      _dataset('cash_movements', ReportGrain.cashMovement, fields: [
        'date', 'document', 'safe', 'safe_kind', 'voucher_kind', 'branch', //
        'user', 'cost_center', 'description', 'currency', 'exchange_rate',
      ], measures: [
        'receipts', 'payments', 'net_cash', 'safe_balance_after', //
      ], filters: [
        'branch', 'safe', 'user', 'cost_center', 'currency', //
      ]),
      _dataset('safe_balances', ReportGrain.safe,
          fields: ['safe', 'safe_kind', 'branch', 'currency'],
          measures: ['liquidity'],
          filters: ['branch', 'safe']),
      _dataset('shifts', ReportGrain.shift, fields: [
        'shift', 'user', 'branch', 'opened_at', 'closed_at', 'status', //
      ], measures: [
        'shifts_count', 'opening_float', 'expected_cash', 'counted_cash', //
        'cash_shortage', 'cash_surplus',
      ], filters: [
        'branch', 'user',
      ]),
      _dataset('expenses', ReportGrain.expense, fields: [
        'date', 'month', 'document', 'expense_category', 'payment_method', //
        'branch', 'user', 'cost_center', 'description',
      ], measures: [
        'expenses_count', 'expenses_amount', 'average_expense', //
      ], filters: [
        'branch', 'expense_category', 'user', 'cost_center', //
        'payment_method',
      ]),
    ];

List<ReportDataset> _ledgerDatasets() => [
      _dataset('journal_lines', ReportGrain.journalLine,
          basis: ReportBasis.ledger,
          fields: [
            'date', 'month', 'entry', 'document', 'account_code', 'account', //
            'branch', 'cost_center', 'description', 'user',
          ],
          measures: [
            'debit', 'credit', 'account_balance_after', 'center_revenue', //
            'center_expense', 'center_result',
          ],
          filters: [
            'branch', 'account', 'cost_center', 'user', //
          ]),
      _dataset('ledger_accounts', ReportGrain.ledgerAccount,
          basis: ReportBasis.ledger,
          fields: ['account_code', 'account', 'statement_section'],
          measures: [
            'opening_debit', 'opening_credit', 'period_debit', //
            'period_credit', 'closing_debit', 'closing_credit',
            'statement_amount', 'ledger_net_sales', 'ledger_gross_profit',
            'operating_expenses', 'net_profit', 'total_assets',
            'total_liabilities', 'total_equity',
          ],
          filters: [
            'branch', 'cost_center', 'statement', //
          ]),
      _dataset('tax_entries', ReportGrain.taxEntry, fields: [
        'date', 'document', 'tax_direction', 'tax_rate', 'party', 'branch', //
      ], measures: [
        'taxable_amount', 'output_tax', 'input_tax', 'tax_due', //
      ], filters: [
        'branch', 'warehouse', 'tax_direction',
      ]),
      _dataset('ledger_reconciliation', ReportGrain.reconciliationLine,
          basis: ReportBasis.ledger,
          fields: [
            'reconciliation_item', 'date', 'document', 'document_kind', //
            'entry', 'status',
          ],
          measures: ['documents_amount', 'ledger_amount', 'difference_amount'],
          filters: ['branch', 'reconciliation']),
      _dataset('einvoice_submissions', ReportGrain.einvoiceSubmission, fields: [
        'date_time', 'document', 'platform', 'status', 'error', //
      ], measures: [
        'submissions_count',
      ], filters: [
        'branch', 'submission_status',
      ]),
    ];

List<ReportDataset> _partyDatasets() => [
      _dataset('party_balances', ReportGrain.party,
          basis: ReportBasis.ledger,
          fields: ['party', 'party_role', 'account_code'],
          measures: [
            'parties_count', 'receivable_balance', 'payable_balance', //
            'advance_balance', 'credit_limit',
          ],
          filters: ['branch', 'customer', 'supplier', 'party_role']),
      _dataset('party_open_items', ReportGrain.openItem, fields: [
        'party', 'document', 'date', 'due_date', 'branch', //
      ], measures: [
        'parties_count', 'open_amount', 'age_0_30', 'age_31_60', //
        'age_61_90', 'age_over_90',
      ], filters: [
        'branch', 'customer', 'supplier', 'party_role', //
      ]),
      _dataset('party_movements', ReportGrain.partyMovement, fields: [
        'date', 'document', 'document_kind', 'description', 'party', //
        'branch', 'status',
      ], measures: [
        'party_debit', 'party_credit', 'party_balance_after', //
      ], filters: [
        'branch', 'customer', 'supplier', 'party_role', //
      ]),
      _dataset('party_checks', ReportGrain.party,
          fields: ['match_group', 'party', 'party_role', 'account_code'],
          measures: ['parties_count', 'receivable_balance', 'payable_balance'],
          filters: ['party_check']),
      _dataset('rep_performance', ReportGrain.rep, fields: [
        'rep',
      ], measures: [
        'rep_invoices', 'rep_sales', 'rep_returns', 'rep_net_sales', //
        'rep_collections', 'rep_field_collections', 'rep_handed_over',
      ], filters: [
        'branch', 'rep',
      ]),
      _dataset('rep_documents', ReportGrain.repDocument, fields: [
        'date', 'document_kind', 'document', 'rep', 'customer', 'route', //
        'location',
      ], measures: [
        'rep_document_amount', 'rep_document_paid', 'rep_document_remaining', //
      ], filters: [
        'branch', 'rep', 'route', 'customer', //
      ]),
      _dataset('route_customers', ReportGrain.routeCustomer, fields: [
        'route', 'area', 'rep', 'visit_order', 'customer', //
        'last_visit_date', 'last_sale_date',
      ], measures: [
        'route_customers', 'route_customer_balance',
      ], filters: [
        'branch', 'rep', 'route',
      ]),
      _dataset('van_stock', ReportGrain.vanStock, fields: [
        'rep', 'warehouse', 'product', 'product_code', 'unit', //
      ], measures: [
        'van_quantity', 'van_value',
      ], filters: [
        'branch', 'rep', 'product', //
      ]),
      _dataset('commissions', ReportGrain.commission, fields: [
        'rep', 'payroll_month', 'branch',
      ], measures: [
        'commission_base', 'commission_amount',
      ], filters: [
        'branch', 'rep',
      ]),
    ];

List<ReportDataset> _operationDatasets() => [
      _dataset('production_orders', ReportGrain.productionOrder, fields: [
        'document', 'date', 'product', 'warehouse', 'branch', 'status', //
      ], measures: [
        'production_count', 'ordered_quantity', 'produced_quantity', //
        'additional_cost', 'production_cost', 'unit_production_cost',
      ], filters: [
        'branch', 'warehouse', 'product', 'production_status', //
      ]),
      _dataset('assets', ReportGrain.asset, fields: [
        'asset', 'asset_category', 'purchase_date', 'cost_center', 'status', //
      ], measures: [
        'assets_count', 'asset_cost', 'accumulated_depreciation', //
        'book_value',
      ], filters: [
        'asset_category', 'cost_center',
      ]),
      _dataset('asset_depreciations', ReportGrain.assetDepreciation, fields: [
        'date', 'asset', 'asset_category', 'cost_center', 'entry', //
      ], measures: [
        'depreciation_amount', 'assets_count',
      ], filters: [
        'asset_category', 'cost_center',
      ]),
      _dataset('attendance_days', ReportGrain.attendanceDay, fields: [
        'date', 'employee', 'department', 'branch', 'status', //
      ], measures: [
        'attended_days', 'absent_days', 'worked_minutes', 'late_minutes', //
      ], filters: [
        'branch', 'department', 'employee',
      ]),
      _dataset('payroll_lines', ReportGrain.payrollLine, fields: [
        'payroll_month', 'employee', 'department', 'branch', 'status', //
      ], measures: [
        'paid_employees', 'gross_salary', 'salary_deductions', 'net_salary', //
      ], filters: [
        'branch', 'department', 'employee',
      ]),
      _dataset('activity_log', ReportGrain.activity, fields: [
        'date_time', 'action', 'document', 'details', 'user', 'user_role', //
        'branch',
      ], measures: [
        'operations_count',
      ], filters: [
        'branch', 'user', 'action', 'activity_kind', //
      ]),
    ];
