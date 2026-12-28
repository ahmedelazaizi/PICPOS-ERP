// MTOOL: which tables «zero data» empties and which it keeps.
//
// Every table of the database is in exactly one of the two sets;
// `test/structural/maintenance_tables_classified_test.dart` fails when a new
// table is in neither. `parties`, `accounts` and `attachments` are kept tables
// that lose only part of their rows (see `zero_data.dart`).

/// Movements, documents and their balances: emptied by «zero data».
const Set<String> kZeroDataWipedTables = {
  // Sales
  'sales_invoices', 'sales_invoice_items', 'sales_invoice_payment_parts',
  'sale_bom_consumptions', 'sales_orders', 'sales_order_items', 'quotations',
  'quotation_items', 'held_orders', 'held_order_items', 'delivery_notes',
  'delivery_note_items', 'return_drafts', 'e_invoice_submissions',
  'e_invoice_status_log', 'table_orders', 'table_order_items',
  'table_order_payments', 'work_orders', 'work_order_items', 'm1_pos_holds',
  'm1_pos_hold_events', 'm1_pos_shift_open_claims', 'm1_pos_shift_operations',
  'cloud_sync_documents', 'table_bookings',
  // Purchases
  'purchase_invoices', 'purchase_invoice_items', 'purchase_returns',
  'purchase_orders', 'purchase_order_items', 'import_purchase_details',
  'landed_cost_sheets', 'landed_cost_items', 'landed_cost_allocations',
  'supplier_claims',
  // Stock
  'stock_movements', 'inventory_balances', 'location_stock', 'product_batches',
  'inventory_bonds', 'inventory_bond_items', 'stock_audits',
  'stock_audit_items', 'cycle_count_plans', 'cycle_count_tasks',
  'cycle_count_items', 'stock_requisitions', 'stock_requisition_items',
  'wh_mobile_docs', 'wh_mobile_doc_lines', 'wh_mobile_doc_events',
  'manufacturing_orders', 'mfg_order_costs', 'butchery_orders',
  'butchery_order_lines',
  // Money and ledger
  'journal_entries', 'journal_entry_lines', 'safe_transactions', 'payments',
  'payment_allocations', 'treasury_vouchers', 'treasury_voucher_parts',
  'op_expenses', 'commercial_papers', 'paper_movements',
  'paper_status_history', 'bank_reconciliations', 'bank_statement_lines',
  'deferred_schedules', 'deferred_entries', 'intercompany_transactions',
  'fixed_assets', 'asset_depreciations', 'asset_disposals', 'restatements',
  'restatement_lines', 'shifts', 'failed_autoposts',
  // Parties
  'customer_loyalty_points', 'loyalty_transactions', 'party_follow_ups',
  'party_dedup_suspects', 'route_customers', 'route_visits',
  'sales_rep_collections',
  // Staff movements
  'employee_transactions', 'employee_attendance', 'employee_leaves',
  'overtime_records', 'salary_payments', 'hr_employee_advances',
  'hr_advance_repayments', 'hr_attendance_days', 'hr_leave_requests',
  'hr_payroll_adjustments', 'hr_payroll_items', 'hr_payroll_lines',
  'hr_payroll_runs',
  // Approvals and queues of the documents above
  'approval_requests', 'approval_decisions', 'wf_instances', 'wf_tasks',
  'wf_events', 'wf_notifications', 'notifications', 'saved_report_runs',
  'report_runs', 'sync_outbox', 'sync_conflict_log',
};

/// Definitions, settings, people who sign in, audit trails: never emptied.
const Set<String> kZeroDataKeptTables = {
  // Items and prices
  'products', 'product_barcodes', 'product_units', 'warehouse_prices',
  'categories', 'category_branches', 'category_station_mappings', 'units',
  'price_lists', 'price_list_items', 'offers', 'offer_items',
  'bill_of_materials', 'bom_components', 'butchery_templates',
  'butchery_template_lines', 'modifier_groups', 'modifier_items',
  'product_modifier_groups', 'product_locations', 'warehouse_locations',
  'combo_groups', 'combo_items', 'product_channels', 'product_stations',
  // Company set-up
  'settings', 'receipt_settings', 'branches', 'regions', 'warehouses', 'safes',
  'cost_centers', 'cost_center_splits', 'currencies', 'exchange_rate_history',
  'entities', 'entity_mappings', 'delivery_companies', 'couriers',
  'pos_terminals', 'printers', 'label_scales', 'kitchen_stations',
  'restaurant_tables', 'table_sections', 'floor_plan_items', 'activity_profiles',
  'loyalty_programs', 'party_groups', 'distribution_areas', 'sales_routes',
  'route_rep_history', 'rep_resources', 'sales_rep_targets',
  'invoice_templates', 'invoice_template_elements', 'invoice_table_settings',
  'template_bindings', 'custom_reports', 'document_sequences', 'cheque_books',
  'report_views', 'report_user_state', 'report_schedules',
  'cheque_locations', 'voucher_books', 'voucher_book_leaves_cancelled',
  'e_invoice_configs', 'tax_types', 'tax_subtypes', 'work_holidays',
  // Accounting set-up
  'accounts', 'account_mappings', 'account_access_rules', 'fiscal_years',
  'accounting_periods', 'budgets', 'budget_lines', 'journal_entry_templates',
  'journal_entry_template_lines', 'op_expense_categories',
  'field_expense_categories', 'asset_categories',
  // Users, permissions, devices
  'users', 'roles', 'permissions', 'role_permissions', 'user_branch_access',
  'user_branch_permissions', 'user_region_access', 'user_warehouse_access',
  'api_keys', 'admin_device_keys', 'lan_paired_devices',
  'lan_branch_terminal_codes', 'fingerprint_devices', 'remote_commands',
  'approval_workflows', 'approval_steps', 'wf_definitions',
  'wf_definition_versions', 'wf_delegations', 'wf_stage_members',
  'sod_conflicts', 'sod_violations', 'compliance_checks',
  // Staff files
  'employees', 'employee_contracts', 'employee_allowances',
  'employee_documents', 'employee_history', 'leave_balances',
  'performance_goals', 'performance_reviews', 'hr_commission_plans',
  'hr_departments', 'hr_job_titles', 'hr_leave_entitlements',
  'hr_leave_types', 'hr_payroll_settings', 'hr_public_holidays',
  'hr_salary_components', 'hr_shifts', 'hr_shift_assignments',
  // Audit trails; and the record of requests already answered, which keeps a
  // late retry from a device from bringing an erased document back.
  'activity_logs', 'field_audit_logs', 'processed_messages',
  'remote_id_mappings',
  // Partly emptied
  'parties', 'attachments', 'attachment_blobs',
};

/// Arabic names of the tables an operator recognises; the rest are supporting
/// rows and are shown together.
const Map<String, String> kMaintenanceTableLabels = {
  'sales_invoices': 'فواتير البيع ومرتجعاتها',
  'sales_invoice_items': 'بنود فواتير البيع',
  'purchase_invoices': 'فواتير المشتريات',
  'purchase_invoice_items': 'بنود فواتير المشتريات',
  'purchase_returns': 'مرتجعات المشتريات',
  'journal_entries': 'قيود اليومية',
  'journal_entry_lines': 'سطور القيود',
  'stock_movements': 'حركات المخزون',
  'inventory_balances': 'أرصدة المخزون',
  'safe_transactions': 'حركات الصناديق والسندات',
  'payment_allocations': 'توزيع السندات على الفواتير',
  'payments': 'سجلات الدفعات',
  'commercial_papers': 'الشيكات والأوراق التجارية',
  'op_expenses': 'المصاريف التشغيلية',
  'parties': 'العملاء والموردون',
  'accounts': 'الحسابات الفرعية للأطراف المحذوفة',
  'products': 'الأصناف',
  'categories': 'التصنيفات',
  'shifts': 'الورديات',
  'landed_cost_sheets': 'كشوف التكاليف الواردة',
  'loyalty_transactions': 'حركات نقاط الولاء',
  'delivery_notes': 'سندات التسليم',
  'e_invoice_submissions': 'إرساليات الفوترة الإلكترونية',
  'quotations': 'عروض الأسعار',
  'sales_orders': 'طلبات البيع',
  'purchase_orders': 'أوامر الشراء',
  'inventory_bonds': 'سندات المخزون',
  'stock_audits': 'مستندات الجرد',
  'fixed_assets': 'الأصول الثابتة',
};
