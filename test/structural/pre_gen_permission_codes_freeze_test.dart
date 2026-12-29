// البند 14 من فحوص ما قبل توليد 202: تجميد خريطة الرموز الـ279
// (`.agents/qa/permission_codes_unification_impact.md:349`،
// `.agents/qa/schema_202_design_v9.md` §4-أ).
//
// القائمة أدناه **نصّ الاختبار لا ناتج مولِّد**: نُسخت مرة واحدة من
// `test/structural/perm_registry_map.snapshot.txt` (الرمز والفئة) عند
// القاعدة 42934fe4. لذلك لا يُسكتها إعادة تشغيل `tool/gen_perm_registry.dart`
// (التي تعيد توليد اللقطة والحزمة معاً فيخضرّ اختبارا perm_registry).
//
// يفشل عند أي إضافة أو حذف أو إعادة تسمية أو تغيير فئة في
// `PermissionCodes.masterList` أثناء نافذة التوليد. يُرفع (أو يُحدَّث عمداً)
// بعد إغلاق النافذة، مع الدفعة 2/4 من توحيد الرموز لا قبلها.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';

/// code|category for the 279 codes of masterList (frozen 2026-12-06).
const _frozen = <String>[
  'pos_access|pos', 'pos_discount|pos', 'pos_return|pos', 'pos_exchange|pos',
  'pos_hold_order|pos', 'pos_manage_held_orders|pos', 'pos_restore_held|pos',
  'pos_delete_held|pos', 'pos_closing_view_details|pos',
  'pos_work_order|pos', 'pos_open_drawer|pos', 'pos_save|pos',
  'pos_print|pos', 'pos_price_edit|pos', 'pos_return_price_edit|pos',
  'pos_tax_toggle|pos', 'pos_expense|pos', 'pos_expense_type_select|pos',
  'pos_expense_description|pos', 'pos_expense_delete|pos',
  'pos_deleted_items|pos', 'pos_previous_invoices|pos',
  'pos_daily_closing|pos', 'view_daily_closing_details|pos',
  'pos_edit_invoice|pos', 'pos_cancel_invoice|pos', 'pos_delivery|pos',
  'pos_payment_methods|pos', 'pos_split_payment|pos', 'pos_customer_add|pos',
  'pos_customer_select|pos', 'pos_view_cost|pos', 'pos_view_profit|pos',
  'pos_note_add|pos', 'pos_quantity_edit|pos', 'pos_remove_item|pos',
  'pos_weight_dialog|pos', 'pos_shift_open|pos',
  'pos_shift_force_close|treasury', 'pos_shift_close|treasury',
  'pos_clear_cart|pos', 'pos_search|pos', 'pos_quick_pay|pos',
  'pos_item_plus|pos', 'pos_item_minus|pos', 'pos_payment_cash|pos',
  'pos_payment_card|pos', 'pos_payment_credit|pos',
  'pos_payment_transfer|pos', 'pos_payment_multiple|pos',
  'pos_table_select|pos', 'pos_grid_toggle|pos', 'pos_offers|pos',
  'pos_table_bill|pos', 'pos_keyboard|pos', 'pos_notifications|pos',
  'pos_low_stock_alert|pos', 'pos_barcode_scan|pos', 'pos_add_product|pos',
  'dashboard_access|dashboard', 'mobile_admin_access|dashboard',
  'dashboard_sales_today|dashboard', 'dashboard_sales_total|dashboard',
  'dashboard_profit|dashboard', 'dashboard_customers|dashboard',
  'dashboard_chart|dashboard', 'dashboard_top_products|dashboard',
  'dashboard_alerts|dashboard', 'dashboard_pending_orders|dashboard',
  'dashboard_finance_view|dashboard', 'inventory_view|inventory',
  'inventory_edit|inventory', 'inventory_transfer|inventory',
  'warehouses_manage|inventory', 'products_view|products',
  'products_add|products', 'products_edit|products',
  'products_delete|products', 'products_import|products',
  'products_export|products', 'products_barcode|products',
  'products_image|products', 'products_units|products',
  'products_expiry|products', 'products_lock|products',
  'products_price_view|products', 'products_cost_view|products',
  'products_stock_view|products', 'products_scale_upload|products',
  'price_lists_manage|products', 'categories_view|categories',
  'categories_add|categories', 'categories_edit|categories',
  'categories_delete|categories', 'categories_scale_upload|categories',
  'customers_view|customers', 'customers_add|customers',
  'customers_edit|customers', 'customers_delete|customers',
  'customer_message_send|customers', 'suppliers_view|suppliers',
  'suppliers_add|suppliers', 'suppliers_edit|suppliers',
  'suppliers_delete|suppliers', 'purchases_cost_edit|purchases',
  'purchases_view|purchases', 'purchases_create|purchases',
  'purchases_edit|purchases', 'purchases_delete|purchases',
  'purchases_print|purchases', 'purchases_return_view|purchases',
  'purchases_return_create|purchases', 'purchases_return_edit|purchases',
  'purchases_return_delete|purchases', 'purchases_return_print|purchases',
  'purchases_return_approve|purchases', 'purchase_orders_view|purchases',
  'sales_view|sales', 'sales_create|sales', 'sales_edit|sales',
  'sales_delete|sales', 'sales_print|sales', 'sales_amounts_view|sales',
  'sales_return_view|sales', 'sales_return_create|sales',
  'sales_return_edit|sales', 'sales_return_delete|sales',
  'sales_return_print|sales', 'sales_return_approve|sales',
  'sales_orders_view|sales', 'offers_view|offers', 'offers_create|offers',
  'offers_edit|offers', 'offers_delete|offers', 'delivery_view|delivery',
  'delivery_manage|delivery', 'delivery_courier_manage|delivery',
  'tables_view|tables', 'tables_manage|tables', 'tables_pos_access|tables',
  'tables_add_items|tables', 'tables_checkout|tables',
  'tables_transfer|tables', 'tables_cancel|tables',
  'tables_print_bill|tables', 'tables_discount|tables',
  'tables_merge|tables', 'tables_split_bill|tables', 'kitchen_view|kitchen',
  'kitchen_manage|kitchen', 'kds_settings|kitchen', 'treasury_view|treasury',
  'treasury_manage|treasury', 'treasury_receipts_create|treasury',
  'treasury_payments_create|treasury', 'treasury_transfer|treasury',
  'treasury_balance_view|treasury', 'treasury_transactions_view|treasury',
  'treasury_commission|treasury', 'commercial_papers_manage|treasury',
  'hr_view|hr', 'hr_manage|hr', 'hr_advance_record|hr',
  'hr_payroll_process|hr', 'hr_attendance_view|hr', 'hr_attendance_edit|hr',
  'hr_leave_request|hr', 'hr_leave_approve|hr', 'hr_shifts_manage|hr',
  'hr_payroll_view|hr', 'hr_payroll_edit|hr', 'hr_payroll_approve|hr',
  'hr_payroll_post|hr', 'hr_advances_manage|hr', 'hr_commissions_manage|hr',
  'reports_view|reports', 'reports_export|reports', 'reports_sales|reports',
  'reports_purchases|reports', 'reports_inventory|reports',
  'reports_treasury|reports', 'reports_customers|reports',
  'reports_suppliers|reports', 'reports_profit|reports',
  'reports_products|reports', 'reports_shifts|reports',
  'reports_taxes|reports', 'reports_category_profit|reports',
  'reports_delivery_recon|reports', 'reports_order_type|reports',
  'settings_view|settings', 'settings_edit|settings',
  'settings_company|settings', 'settings_receipt|settings',
  'settings_printer|settings', 'settings_scale|settings',
  'settings_backup|settings', 'settings_restore|settings',
  'settings_tax|settings', 'settings_currency|settings',
  'users_manage|users', 'roles_manage|users',
  'users_manage_cross_branch|users', 'system_audit_log|system',
  'system_database|system', 'system_license|system', 'system_updates|system',
  'system_sidebar_open|system', 'system_sidebar_collapse|system',
  'system_sidebar_hide|system', 'system_sidebar_show|system',
  'audit_view|audit', 'audit_shift_blind|audit',
  'audit_invoice_unlock|audit', 'parties_credit_limit_bypass|audit',
  'loyalty_view|loyalty', 'loyalty_manage|loyalty',
  'distribution_view|distribution', 'distribution_manage|distribution',
  'delete_posted_journal|critical_financial',
  'void_paid_invoice|critical_financial',
  'modify_locked_invoice|critical_financial',
  'delete_fiscal_year|critical_financial',
  'modify_closed_period|critical_financial',
  'override_credit_limit|critical_financial',
  'approve_high_value_return|pos', 'einvoice_view|einvoice',
  'einvoice_submit|einvoice', 'einvoice_cancel|einvoice',
  'accounting_view|accounting', 'accounting_manage|accounting',
  'accounting_journal|accounting', 'approve_journal|accounting',
  'inventory_reclassify|accounting', 'manufacturing_view|manufacturing',
  'manufacturing_manage|manufacturing', 'assets_view|assets',
  'assets_manage|assets', 'assets_depreciation|assets',
  'expenses_manage|accounting', 'expenses_approve|accounting',
  'landed_cost_apply|purchases', 'analytics_view|analytics',
  'branches_manage|branches', 'quotes_view|sales', 'returns_view|sales',
  'warehouses_view|inventory', 'stock_view|inventory',
  'stock_audit|inventory', 'parties_view|customers',
  'settings_access|settings', 'settings_pos_edit|settings',
  'settings_zero_cost_policy_edit|settings', 'modifiers_manage|settings',
  'delivery_notes_view|distribution', 'delivery_notes_issue|distribution',
  'delivery_notes_confirm|distribution',
  'delivery_notes_cancel|distribution', 'sales_orders_create|sales',
  'sales_orders_edit|sales', 'sales_orders_delete|sales',
  'sales_orders_convert|sales', 'sales_orders_approve|sales',
  'sales_orders_cancel|sales', 'sales_orders_edit_approved|sales',
  'sales_orders_attach|sales', 'quotes_manage|sales',
  'quotes_edit_prices|sales', 'sales_invoice_correct_payment|sales',
  'customer_refund|customers', 'user_permissions_manage|users',
  'fiscal_period_close|accounting', 'fiscal_year_close|accounting',
  'devices_pair_manage|warehouse_mobile',
  'warehouse_mobile_access|warehouse_mobile',
  'goods_receipt_mobile|warehouse_mobile',
  'stock_count_submit|warehouse_mobile',
  'stock_adjust_approve|warehouse_mobile', 'mirror_console|warehouse_mobile',
  // POS-1: added on purpose (customer request; schema-202 is generated).
  'pos_customer_receipt|pos',
  // Report center: added on purpose (owner decision 28-12; 203 is generated).
  'reports_schedule|reports', 'reports_share|reports',
  'reports_design|reports',
];

const _freezeHint = 'Permission codes are FROZEN for the schema-202 generation '
    'window (item 14). Do not add/remove/rename codes or change a category '
    'until the window closes; then update this list on purpose.';

void main() {
  final master = <String, String>{
    for (final row in PermissionCodes.masterList) row['code']!: row['category']!,
  };

  test('frozen list itself: 283 unique codes', () {
    expect(_frozen.length, 283);
    final codes = _frozen.map((e) => e.split('|').first).toList();
    expect(codes.toSet().length, 283, reason: 'duplicate in the frozen list');
  });

  test('masterList has exactly 283 unique codes', () {
    expect(PermissionCodes.masterList.length, 283, reason: _freezeHint);
    expect(master.length, 283, reason: 'duplicate code in masterList');
  });

  test('no code added to masterList', () {
    final frozen = _frozen.map((e) => e.split('|').first).toSet();
    final added = master.keys.where((c) => !frozen.contains(c)).toList();
    expect(added, isEmpty, reason: _freezeHint);
  });

  test('no code removed or renamed', () {
    final removed = _frozen
        .map((e) => e.split('|').first)
        .where((c) => !master.containsKey(c))
        .toList();
    expect(removed, isEmpty, reason: _freezeHint);
  });

  test('no category changed', () {
    final changed = <String>[];
    for (final e in _frozen) {
      final p = e.split('|');
      final now = master[p[0]];
      if (now != null && now != p[1]) changed.add('${p[0]}: ${p[1]} -> $now');
    }
    expect(changed, isEmpty, reason: _freezeHint);
  });

  test('PermissionCodes source: 277 String constants (274 codes + 3 markers)',
      () {
    final text = File('lib/core/permissions/permission_codes.dart')
        .readAsStringSync()
        .replaceAll('\r\n', '\n');
    final n = RegExp(r"static const String (\w+)\s*=\s*'([^']*)'\s*;")
        .allMatches(text)
        .length;
    expect(n, 277, reason: _freezeHint);
  });
}
