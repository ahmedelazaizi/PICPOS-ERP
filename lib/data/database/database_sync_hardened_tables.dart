part of 'database.dart';

// القائمة المعتمدة لجداول «تقوية المزامنة» (تُركَّب لها مشغِّلات الختم على SQLite
// وPG). نُقلت من AppDatabase (سقف حجم database.dart)؛ يقرؤها الصنف عبر
// AppDatabase._syncHardenedTables. التاريخ والمبرّرات: database_pg_sync_infra.dart.
//
// v201: خرجت الجداول الخمسة للحجوزات من القائمة (أصنافها أُزيلت من Drift وجداولها
// باقية فعلياً حتى الإسقاط المؤجَّل، §7-أ) ودخلت الجداول الثلاثة الجديدة.
const List<String> _kSyncHardenedTables = <String>[
  'party_groups', 'parties', 'purchase_invoices', 'purchase_invoice_items',
  'sales_invoices', 'sales_invoice_items', 'held_orders', 'held_order_items',
  'purchase_orders',
  'purchase_order_items',
  'sales_orders',
  'sales_order_items',
  'payments', 'payment_allocations',
  'accounts',
  'journal_entries',
  'cost_centers',
  'fiscal_years',
  'accounting_periods',
  'roles', 'users',
  'commercial_papers', 'cheque_books',
  'currencies', 'price_lists', 'price_list_items',
  'regions', 'branches', 'warehouses', 'stock_movements',
  'units', 'categories', 'products', 'product_barcodes', 'product_units',
  // v176 — الإضافاتُ والخيارات. وبلا هذا يُولَد صفُّها على PostgreSQL
  // بختمٍ فارغٍ (‏`fn_bump_row_version` هو الوحيدُ الذي يختم عند
  // الإدراج) فلا يصل عميلاً بعد أوّل سحب.
  'modifier_groups', 'modifier_items', 'product_modifier_groups',
  'quotations', 'quotation_items',
  'safes', 'safe_transactions', 'printers',
  'shifts',

  // v166 / المرحلة ٢ — مستنداتُ الأثر المحاسبيّ (كانت غائبةً هنا).
  'asset_categories', 'op_expense_categories', 'bill_of_materials',
  'fixed_assets', 'manufacturing_orders', 'bom_components',
  'butchery_templates',
  'butchery_template_lines',
  'butchery_orders',
  'butchery_order_lines',
  'op_expenses', 'asset_depreciations', 'mfg_order_costs',
  'landed_cost_sheets', 'landed_cost_items', 'landed_cost_allocations',
  // v175 / المرحلة ٧ — طلبُ استبعاد أصل.
  'asset_disposals',
  // v174 / المرحلة ٨ — وسمُ الاستيراد.
  'import_purchase_details',
  // §٦‑٢ (v172)
  'purchase_returns',
  // v167 / المرحلة ٣ — الفئةُ التشغيليّة (كانت غائبةً هنا).
  'employees',
  'table_sections', 'restaurant_tables', 'floor_plan_items',
  'table_orders',
  'table_order_items', 'table_order_payments',
  'kitchen_stations', 'category_station_mappings',
  'work_orders', 'work_order_items',
  'sales_routes', 'route_visits', 'sales_rep_targets',
  'sales_rep_collections',

  // v173 / المرحلة ٤ — السجلُّ الرقابيُّ والتشغيلُ العابرُ للأجهزة.
  'loyalty_programs', 'delivery_companies', 'couriers',
  'customer_loyalty_points', 'loyalty_transactions',
  'warehouse_prices',
  'cycle_count_plans', 'cycle_count_tasks', 'cycle_count_items',
  'stock_audits', 'stock_audit_items',
  'stock_requisitions', 'stock_requisition_items',
  'bank_reconciliations', 'bank_statement_lines',
  'e_invoice_submissions', 'e_invoice_status_log',
  'field_audit_logs', 'failed_autoposts',
  'approval_workflows', 'approval_steps', 'approval_requests',
  'approval_decisions', 'sod_conflicts', 'sod_violations',
  'compliance_checks',

  // v176 / §٨ — المرفقات. والعقدُ: كلُّ جدولٍ في `pullTables` هنا.
  'attachments',

  // v184 — دفاترُ السندات (المرحلة هـ / E3).
  'voucher_books', 'voucher_book_leaves_cancelled',

  // v185 — نموذجُ التوزيع (المرحلة و).
  'distribution_areas', 'route_customers', 'route_rep_history',
  'rep_resources',
  'warehouse_locations', 'location_stock', 'product_locations',

  // v189 — مسوّداتُ المرتجعات (J2).
  'return_drafts',

  // v191 — ملفُّ الموظف (J4).
  'hr_departments', 'hr_job_titles', 'employee_allowances',
  'employee_documents', 'employee_history',

  // v192 — الورديّاتُ والحضورُ والإجازات (J4 الجزء ٢).
  'hr_shifts', 'hr_shift_assignments', 'hr_public_holidays',
  'hr_leave_types', 'hr_leave_requests', 'hr_leave_entitlements',
  'hr_attendance_days',

  // v193 — الرواتبُ والسلفُ والعمولات (J4 الجزء ٣).
  'hr_payroll_settings', 'hr_salary_components', 'hr_commission_plans',
  'hr_employee_advances', 'hr_advance_repayments', 'hr_payroll_adjustments',
  'hr_payroll_runs', 'hr_payroll_lines', 'hr_payroll_items',

  // v201 — إذن التسليم والصلاحيات الفردية لكل فرع (schema_201_spec_v2).
  'delivery_notes', 'delivery_note_items', 'user_branch_permissions',

  // v203: الكومبو وإتاحة الصنف ومحطته وحجز الطاولة.
  'combo_groups', 'combo_items', 'product_channels', 'product_stations',
  'table_bookings',
];
