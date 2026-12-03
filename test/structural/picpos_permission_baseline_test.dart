// خطُّ أساسٍ **إيجابيٌّ** لحراسة الصلاحيات في سطح PicPos — مستقلٌّ عن الأصول
// القديمة.
//
// ── لماذا هذا الملفّ ──────────────────────────────────────────────────────
// `picpos_permission_parity_test` يستمدّ معلومتَه من الأصل القديم: «كودٌ يذكره
// الأصلُ ولا يذكره التوأم». فحين تُحذف الأصولُ الميتة (الموجة ع-3) يفقد ذلك
// الحارسُ مصدرَه **بصمت** — يبقى أخضرَ، ويختفي من الرادار كلُّ كودٍ كان محروساً
// في التوأم ثم عُدِّل التوأمُ فأسقطه.
//
// هذا الملفّ يثبّت ما هو محروسٌ **الآن في PicPos**، فلا يضيع كودٌ بصمت:
//   · لكلّ فورك PicPos (‏41، من أزواج الموجّه) ولكلّ مجلّد توأم (‏4):
//     الأكوادُ التي يذكرها سطحُه الواصل (بعد تجريد التعليقات) مكتوبةٌ هنا
//     نصّاً؛ والاختبارُ يفشل لو سقط أحدُها.
//   · الأكوادُ التي كان الأصلُ القديم يذكرها ويحرسها التوأمُ (‏66) بالاسم
//     ومصدرها — يجب أن تبقى محروسةً في مجموع سطح PicPos.
//   · ملفّاتٌ حيّةٌ مشتركةٌ تحمل حراسةَ كلّ ما سجّله `picposParityGaps`
//     وتصله PicPos بالتنفيذ لا بالاستيراد المباشر.
//
// ⚠️ لا يقرأ هذا الاختبارُ **أيَّ أصلٍ قديم**: السطحُ المقيس هو ما يبلغه الفوركُ
// برسم الاستيراد نفسِه الذي يستعمله حارسُ التكافؤ (نفسُ القواعد: تجريدُ
// التعليقات، ذكرُ الكود سلسلةً خاماً أو `PermissionCodes.x` مؤهَّلاً، تتبُّعُ
// الحافّة فقط إن ذكر المستورِدُ رمزاً من المستورَد، و`part` جزءٌ من مكتبته).
// فيبقى صالحاً بعد حذف أيّ أصلٍ ميتٍ، لأنّ ما يبلغه فوركٌ حيٌّ لا يكون ميتاً.
//
// ⚠️ **التحديثُ اتجاهٌ واحد:** إضافةُ كودٍ محروسٍ جديدٍ إلى القوائم مسموحة.
// حذفُ كودٍ منها يعني أنّ حراسةً أُزيلت من PicPos؛ فلا يُفعل إلا بقرارٍ مكتوب.
//
// خطّ الأساس مجمَّدٌ في الدفعة B0 من الموجة ع-3 (إزالة uralcash)، على HEAD
// `26f45ca0`، بالقياس نفسه الذي يعطي فجواتِ `picposParityGaps` العشر بلا زيادة.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/permission_parity_index.dart';

/// القاسمُ المشتركُ: الأكوادُ التي يذكرها **كلُّ** سطحٍ واصلٍ كبير (الغلافُ
/// والأدواتُ المشتركةُ التي يستوردها كلُّ فورك). تُفحص لكلّ مدخلٍ علمُه `core: true`.
const _shellCore = <String>[
  'accounting_journal', 'accounting_manage', 'accounting_view',
  'approve_journal', 'assets_depreciation', 'assets_manage', 'assets_view',
  'audit_view', 'categories_view', 'commercial_papers_manage',
  'customer_refund', 'customers_view', 'delivery_courier_manage',
  'delivery_manage', 'delivery_notes_cancel', 'delivery_notes_confirm',
  'delivery_notes_issue', 'delivery_notes_view', 'delivery_view',
  'distribution_manage', 'distribution_view', 'einvoice_cancel',
  'einvoice_submit', 'einvoice_view', 'expenses_approve', 'expenses_manage',
  'hr_payroll_view', 'inventory_edit', 'inventory_transfer', 'inventory_view',
  'landed_cost_apply', 'loyalty_manage', 'loyalty_view',
  'manufacturing_manage', 'manufacturing_view', 'offers_create',
  'offers_edit', 'offers_view', 'parties_view', 'price_lists_manage',
  'products_view', 'purchase_orders_view', 'purchases_return_view',
  'purchases_view', 'quotes_edit_prices', 'quotes_manage', 'quotes_view',
  'reports_customers', 'reports_export', 'reports_inventory',
  'reports_products', 'reports_purchases', 'reports_sales',
  'reports_suppliers', 'reports_treasury', 'reports_view', 'returns_view',
  'roles_manage', 'sales_orders_approve', 'sales_orders_attach',
  'sales_orders_cancel', 'sales_orders_convert', 'sales_orders_create',
  'sales_orders_delete', 'sales_orders_edit', 'sales_orders_edit_approved',
  'sales_orders_view', 'sales_return_view', 'sales_view', 'settings_edit',
  'settings_view', 'stock_audit', 'stock_view', 'suppliers_view',
  'system_audit_log', 'treasury_balance_view', 'treasury_manage',
  'treasury_transactions_view', 'treasury_view', 'user_permissions_manage',
  'users_manage', 'warehouses_manage', 'warehouses_view',
];

typedef _Entry = ({bool core, List<String> extra});

/// فوركاتُ PicPos (‏اسمُ الصنف ← أكوادُه الزائدةُ على القلب المشترك).
/// المفتاحُ اسمُ صنف الشاشة؛ يُحَلّ إلى ملفّه وقتَ التشغيل.
const _forkBaseline = <String, _Entry>{
  'PicPosPosScreen': (core: true, extra: [
    'pos_add_product', 'pos_clear_cart', 'pos_closing_view_details',
    'pos_customer_add', 'pos_customer_select', 'pos_delete_held',
    'pos_delivery', 'pos_discount', 'pos_exchange', 'pos_expense',
    'pos_expense_delete', 'pos_expense_description',
    'pos_expense_type_select', 'pos_grid_toggle', 'pos_hold_order',
    'pos_item_minus', 'pos_item_plus', 'pos_note_add', 'pos_open_drawer',
    'pos_payment_card', 'pos_payment_cash', 'pos_payment_credit',
    'pos_payment_multiple', 'pos_payment_transfer', 'pos_previous_invoices',
    'pos_price_edit', 'pos_print', 'pos_quantity_edit', 'pos_remove_item',
    'pos_restore_held', 'pos_return', 'pos_return_price_edit', 'pos_save',
    'pos_search', 'pos_shift_close', 'pos_shift_force_close',
    'pos_shift_open', 'pos_tax_toggle', 'pos_weight_dialog', 'pos_work_order',
    'products_add', 'products_edit', 'sales_return_create',
  ]),
  'OffersPicPosScreen': (core: true, extra: [
    'offers_delete',
  ]),
  'TablesPicposScreen': (core: true, extra: [
    'tables_manage',
  ]),
  'ProductsPicposScreen': (core: true, extra: [
    'kitchen_view', 'products_add', 'products_cost_view', 'products_expiry',
    'products_export', 'products_image', 'products_import', 'products_lock',
    'products_price_view', 'products_stock_view', 'sales_amounts_view',
    'tables_view',
  ]),
  'CategoriesPicposScreen': (core: true, extra: []),
  'PartiesPicposScreen': (core: true, extra: [
    'customer_message_send', 'customers_add', 'customers_delete',
    'customers_edit', 'kitchen_view', 'products_cost_view',
    'products_price_view', 'products_stock_view', 'sales_amounts_view',
    'suppliers_add', 'suppliers_delete', 'suppliers_edit', 'tables_view',
    'treasury_commission', 'treasury_payments_create',
    'treasury_receipts_create',
  ]),
  'InventoryPicposScreen': (core: true, extra: [
    'kitchen_view', 'products_cost_view', 'products_price_view',
    'products_stock_view', 'sales_amounts_view', 'tables_view',
  ]),
  'PurchasesPicposScreen': (core: true, extra: [
    'kitchen_view', 'products_cost_view', 'products_price_view',
    'products_stock_view', 'purchases_cost_edit', 'purchases_create',
    'purchases_edit', 'purchases_print', 'sales_amounts_view', 'tables_view',
  ]),
  'TreasuryPicposScreen': (core: true, extra: [
    'treasury_commission', 'treasury_payments_create',
    'treasury_receipts_create', 'view_daily_closing_details',
  ]),
  'ReportsPicposScreen': (core: true, extra: [
    'allow', 'pos_add_product', 'pos_barcode_scan', 'pos_discount',
    'pos_item_minus', 'pos_item_plus', 'pos_quick_pay', 'pos_search',
    'reports_category_profit', 'reports_delivery_recon', 'reports_order_type',
    'reports_taxes', 'treasury_commission', 'users_manage_cross_branch',
  ]),
  'SettingsPicposScreen': (core: true, extra: [
    'allow', 'hr_manage', 'inventory_reclassify', 'kds_settings',
    'modifiers_manage', 'pos_payment_card', 'pos_payment_cash',
    'pos_payment_credit', 'pos_payment_multiple', 'pos_payment_transfer',
    'settings_backup', 'settings_company', 'settings_currency',
    'settings_pos_edit', 'settings_printer', 'settings_tax',
    'settings_zero_cost_policy_edit', 'system_database', 'system_license',
    'tables_manage', 'users_manage_cross_branch',
  ]),
  'BranchesPicposScreen': (core: true, extra: []),
  'AnalyticsPicposScreen': (core: false, extra: []),
  'SalesInvoicesPicposScreen': (core: true, extra: [
    'customer_message_send', 'dashboard_profit', 'kitchen_view',
    'override_credit_limit', 'products_cost_view', 'products_expiry',
    'products_image', 'products_price_view', 'products_stock_view',
    'sales_amounts_view', 'sales_create', 'sales_print', 'sales_return_print',
    'tables_view',
  ]),
  'ActivityLogPicposScreen': (core: true, extra: [
    'pos_add_product', 'pos_barcode_scan', 'pos_discount', 'pos_item_minus',
    'pos_item_plus', 'pos_quick_pay', 'pos_search',
  ]),
  'InventoryBondsPicposScreen': (core: true, extra: []),
  'ItemCardPicposScreen': (core: true, extra: [
    'products_barcode', 'products_cost_view', 'products_edit',
    'products_expiry', 'products_image', 'products_price_view',
    'products_units',
  ]),
  'WarehousesLocationsPicposScreen': (core: true, extra: []),
  'WarehouseCardPicposScreen': (core: true, extra: []),
  'StockTransferPicposScreen': (core: true, extra: []),
  'ScalePluPicposScreen': (core: true, extra: []),
  'EInvoicingPicposScreen': (core: false, extra: [
    'einvoice_cancel', 'einvoice_submit', 'settings_tax',
  ]),
  'DistributionPicposScreen': (core: false, extra: []),
  'ManufacturingPicposScreen': (core: false, extra: [
    'manufacturing_manage',
  ]),
  'OpexPicposScreen': (core: false, extra: [
    'expenses_approve', 'expenses_manage',
  ]),
  'ChartOfAccountsPicPosScreen': (core: true, extra: []),
  'AccountMappingPicPosScreen': (core: false, extra: []),
  'JournalEntriesPicPosScreen': (core: true, extra: []),
  'CostCentersPicPosScreen': (core: true, extra: []),
  'ChequesPicposScreen': (core: true, extra: []),
  'FixedAssetsPicposScreen': (core: false, extra: [
    'assets_depreciation', 'assets_manage', 'assets_view', 'categories_view',
    'customers_view', 'distribution_view', 'einvoice_view', 'inventory_view',
    'kitchen_view', 'loyalty_view', 'manufacturing_view', 'offers_view',
    'products_cost_view', 'products_price_view', 'products_stock_view',
    'purchases_return_view', 'purchases_view', 'sales_amounts_view',
    'sales_return_view', 'sales_view', 'suppliers_view', 'tables_view',
  ]),
  'GeneralLedgerPicPosScreen': (core: true, extra: []),
  'LandedCostPicposScreen': (core: false, extra: [
    'landed_cost_apply',
  ]),
  'CycleCountPicposScreen': (core: true, extra: []),
  'ReportBuilderPicposScreen': (core: false, extra: []),
  'SalesReturnRecordsPicPosScreen': (core: true, extra: [
    'kitchen_view', 'products_cost_view', 'products_price_view',
    'products_stock_view', 'sales_amounts_view', 'sales_return_approve',
    'sales_return_delete', 'sales_return_print', 'tables_view',
  ]),
  'PurchaseReturnRecordsPicPosScreen': (core: true, extra: [
    'kitchen_view', 'products_cost_view', 'products_price_view',
    'products_stock_view', 'purchases_return_approve',
    'purchases_return_delete', 'purchases_return_edit',
    'purchases_return_print', 'sales_amounts_view', 'tables_view',
  ]),
  'ShiftClosePicposScreen': (core: true, extra: [
    'pos_closing_view_details', 'pos_shift_close', 'pos_shift_force_close',
  ]),
  'FinancialStatementsPicPosScreen': (core: true, extra: []),
  'FinancialIndicatorsPicPosScreen': (core: false, extra: []),
  'FinancePerformancePicposScreen': (core: false, extra: [
    'dashboard_chart', 'dashboard_finance_view',
  ]),
};

/// مجلّداتُ التوأم الأربعةُ تحت `lib/presentation/` (‏سطحُها كلُّ مجلّدٍ + ما يبلغه).
const _dirBaseline = <String, _Entry>{
  'pos_picpos': (core: true, extra: [
    'pos_add_product', 'pos_clear_cart', 'pos_closing_view_details',
    'pos_customer_add', 'pos_customer_select', 'pos_delete_held',
    'pos_delivery', 'pos_discount', 'pos_exchange', 'pos_expense',
    'pos_expense_delete', 'pos_expense_description',
    'pos_expense_type_select', 'pos_grid_toggle', 'pos_hold_order',
    'pos_item_minus', 'pos_item_plus', 'pos_note_add', 'pos_open_drawer',
    'pos_payment_card', 'pos_payment_cash', 'pos_payment_credit',
    'pos_payment_multiple', 'pos_payment_transfer', 'pos_previous_invoices',
    'pos_price_edit', 'pos_print', 'pos_quantity_edit', 'pos_remove_item',
    'pos_restore_held', 'pos_return', 'pos_return_price_edit', 'pos_save',
    'pos_search', 'pos_shift_close', 'pos_shift_force_close',
    'pos_shift_open', 'pos_tax_toggle', 'pos_weight_dialog', 'pos_work_order',
    'products_add', 'products_edit', 'sales_return_create',
  ]),
  'products_picpos': (core: true, extra: [
    'kitchen_view', 'products_add', 'products_cost_view', 'products_expiry',
    'products_export', 'products_image', 'products_import', 'products_lock',
    'products_price_view', 'products_stock_view', 'sales_amounts_view',
    'tables_view',
  ]),
  'settings_picpos': (core: true, extra: [
    'allow', 'conditional', 'hr_manage', 'inventory_reclassify',
    'kds_settings', 'modifiers_manage', 'pos_payment_card',
    'pos_payment_cash', 'pos_payment_credit', 'pos_payment_multiple',
    'pos_payment_transfer', 'settings_backup', 'settings_company',
    'settings_currency', 'settings_pos_edit', 'settings_printer',
    'settings_tax', 'settings_zero_cost_policy_edit', 'system_database',
    'system_license', 'tables_manage', 'users_manage_cross_branch',
  ]),
  'treasury_picpos': (core: true, extra: [
    'treasury_commission', 'treasury_payments_create',
    'treasury_receipts_create', 'view_daily_closing_details',
  ]),
};

/// كودٌ ← الأصلُ القديمُ الذي كان يذكره، ويحرسه توأمُ PicPos اليوم.
/// (توثيقُ مصدرٍ فقط؛ الاختبارُ لا يقرأ الأصلَ — يقيس الكودَ في سطح PicPos.)
const _legacyOriginGuarded = <String, String>{
  'accounting_journal': 'JournalEntriesScreen',
  'assets_depreciation': 'FixedAssetsScreen',
  'assets_manage': 'FixedAssetsScreen',
  'delivery_manage': 'SettingsScreen',
  'einvoice_cancel': 'EInvoiceDashboardScreen',
  'einvoice_submit': 'EInvoiceDashboardScreen',
  'kds_settings': 'SettingsScreen',
  'modifiers_manage': 'SettingsScreen',
  'offers_create': 'OffersScreen',
  'pos_add_product': 'ActivityLogScreen, pos/',
  'pos_barcode_scan': 'ActivityLogScreen',
  'pos_clear_cart': 'pos/',
  'pos_closing_view_details': 'pos/',
  'pos_customer_add': 'pos/',
  'pos_customer_select': 'pos/',
  'pos_delete_held': 'pos/',
  'pos_delivery': 'pos/',
  'pos_discount': 'ActivityLogScreen, pos/',
  'pos_exchange': 'pos/',
  'pos_expense': 'pos/',
  'pos_expense_delete': 'pos/',
  'pos_expense_description': 'pos/',
  'pos_expense_type_select': 'pos/',
  'pos_grid_toggle': 'pos/',
  'pos_hold_order': 'pos/',
  'pos_item_minus': 'ActivityLogScreen, pos/',
  'pos_item_plus': 'ActivityLogScreen, pos/',
  'pos_note_add': 'pos/',
  'pos_open_drawer': 'pos/',
  'pos_payment_card': 'pos/',
  'pos_payment_cash': 'pos/',
  'pos_payment_credit': 'pos/',
  'pos_payment_multiple': 'pos/',
  'pos_payment_transfer': 'pos/',
  'pos_previous_invoices': 'pos/',
  'pos_price_edit': 'pos/',
  'pos_print': 'pos/',
  'pos_quantity_edit': 'pos/',
  'pos_quick_pay': 'ActivityLogScreen',
  'pos_remove_item': 'pos/',
  'pos_restore_held': 'pos/',
  'pos_return': 'pos/',
  'pos_save': 'pos/',
  'pos_search': 'ActivityLogScreen, pos/',
  'pos_shift_close': 'ShiftCloseScreen, pos/',
  'pos_tax_toggle': 'pos/',
  'pos_weight_dialog': 'pos/',
  'pos_work_order': 'pos/',
  'products_add': 'pos/',
  'purchases_edit': 'PurchaseInvoicesScreen',
  'purchases_print': 'PurchaseInvoicesScreen',
  'reports_category_profit': 'ReportsScreen',
  'reports_sales': 'ReportsScreen',
  'reports_suppliers': 'ReportsScreen',
  'reports_taxes': 'ReportsScreen',
  'reports_treasury': 'ReportsScreen',
  'roles_manage': 'SettingsScreen',
  'settings_backup': 'SettingsScreen',
  'settings_printer': 'SettingsScreen',
  'tables_manage': 'TablesScreen',
  'treasury_commission': 'treasury/',
  'treasury_payments_create': 'treasury/',
  'treasury_receipts_create': 'treasury/',
  'users_manage': 'SettingsScreen',
  'view_daily_closing_details': 'treasury/',
  'warehouses_view': 'BranchManagementScreen',
};

/// الأكوادُ المسجَّلةُ في `picposParityGaps` لحظةَ التجميد (لا ميزةَ PicPos تحرسها
/// أو حراستُها في ملفّاتٍ مشتركةٍ خارج رسم الفورك). للعلم؛ لا تُفحص هنا.
const _gapsAtFreeze = <String>[
  'pos_deleted_items', 'pos_keyboard', 'pos_low_stock_alert',
  'pos_notifications', 'pos_offers', 'pos_table_bill', 'pos_table_select',
  'tables_add_items', 'tables_cancel', 'tables_checkout',
];

/// ملفّاتٌ **حيّةٌ مشتركةٌ** تحرس أكوادَ الطاولات التي تصلها PicPos عبر
/// `TableActionsRunner` وملخّصِ طاولة نقطة البيع لا عبر استيرادٍ مباشرٍ من
/// الفورك (لذلك تُسجَّل في `picposParityGaps`، ولا يراها رسمُ الاستيراد).
/// هذه الملفّاتُ لا تُحذف مع الأصول الميتة — وإن حُذف أحدُها أو أُسقط كودُه
/// ضاعت حراسةٌ تعمل اليوم على المسار الحيّ.
const _liveSharedGuards = <String, List<String>>{
  'lib/presentation/pos/widgets/table_pos/table_pos_summary.dart': [
    'tables_add_items',
    'tables_cancel',
    'tables_checkout',
  ],
  'lib/presentation/screens/tables/table_order_dialogs.dart': [
    'tables_add_items',
    'tables_checkout',
    'tables_merge',
  ],
  'lib/presentation/screens/tables/table_operations.dart': [
    'tables_cancel',
    'tables_print_bill',
  ],
};

// ── آليّةُ القياس (نسخةٌ مستقلّةٌ من قواعد حارس التكافؤ) ──────────────────

bool _isDefinitionFile(String p) {
  final n = p.replaceAll(r'\', '/');
  return n.endsWith('lib/core/permissions/permission_codes.dart') ||
      n.endsWith('lib/core/permissions/role_grant_matrix.dart') ||
      n.endsWith('lib/core/permissions/permission_enforcement_registry.dart') ||
      n.endsWith('lib/core/permissions/screen_access_resolver.dart') ||
      n.endsWith('lib/core/permissions/permission_categories.dart') ||
      n.contains('lib/data/database/database_seeder');
}

final Map<String, String> _sources = () {
  final out = <String, String>{};
  for (final f in Directory('lib').listSync(recursive: true)) {
    if (f is! File || !f.path.endsWith('.dart')) continue;
    final p = f.path.replaceAll(r'\', '/');
    if (_isDefinitionFile(p)) continue;
    out[p] = f.readAsStringSync();
  }
  return out;
}();

/// نصٌّ بلا تعليقات (`//` و`/* */`). السلاسلُ النصّيةُ لا تُلمس: ماسحٌ يدويٌّ
/// لها قد يبتلع بقيّةَ الملفّ فيُخفي حراسةً قائمة — اتجاهُ الخطأ الخطر.
String _stripComments(String src) {
  final out = StringBuffer();
  var i = 0;
  while (i < src.length) {
    final c = src[i];
    if (c == '/' && i + 1 < src.length && src[i + 1] == '/') {
      while (i < src.length && src[i] != '\n') {
        i++;
      }
      continue;
    }
    if (c == '/' && i + 1 < src.length && src[i + 1] == '*') {
      i += 2;
      while (i + 1 < src.length && !(src[i] == '*' && src[i + 1] == '/')) {
        i++;
      }
      i += 2;
      continue;
    }
    out.write(c);
    i++;
  }
  return out.toString();
}

final Map<String, String> _codeOnlyCache = {};
String _codeOnly(String path) => _codeOnlyCache.putIfAbsent(
  path,
  () => _stripComments(_sources[path] ?? ''),
);

final _importRe = RegExp("(?:import|part)\\s+'([^']+\\.dart)'");

String? _resolveImport(String from, String raw) {
  if (raw.startsWith('dart:')) return null;
  if (raw.startsWith('package:')) {
    const self = 'package:picpos_erp/';
    if (!raw.startsWith(self)) return null;
    return 'lib/${raw.substring(self.length)}';
  }
  final segments = from.split('/')..removeLast();
  for (final part in raw.split('/')) {
    if (part == '.' || part.isEmpty) continue;
    if (part == '..') {
      if (segments.isNotEmpty) segments.removeLast();
      continue;
    }
    segments.add(part);
  }
  return segments.join('/');
}

/// نصُّ الملفّ مع أجزائه — المكتبةُ وحدةُ القياس.
final Map<String, String> _withPartsCache = {};
String _codeOnlyWithParts(String path) => _withPartsCache.putIfAbsent(path, () {
  final own = _codeOnly(path);
  final buf = StringBuffer(own);
  for (final m in RegExp("part\\s+'([^']+\\.dart)'").allMatches(own)) {
    final p = _resolveImport(path, m.group(1)!);
    if (p != null && _sources.containsKey(p)) buf.write(_codeOnly(p));
  }
  return buf.toString();
});

final Map<String, Set<String>> _declaredCache = {};
Set<String> _declaredTypes(String path) => _declaredCache.putIfAbsent(path, () {
  final src = _sources[path];
  if (src == null) return <String>{};
  final re = RegExp(r'\b(?:class|mixin|enum|extension|typedef)\s+(\w+)');
  return {for (final m in re.allMatches(src)) m.group(1)!};
});

final Map<String, Set<String>> _tokensCache = {};
Set<String> _tokensOf(String path) =>
    _tokensCache.putIfAbsent(path, () => wordTokens(_codeOnlyWithParts(path)));

/// الحافّةُ تُتبَع فقط إن ذكرت المكتبةُ المستورِدةُ رمزاً معرَّفاً في المستورَد —
/// وإلا جرّ البرميلُ رسماً كاملاً فعُدَّ محروساً ما لا يُرسم.
bool _referencesSymbolOf(String importer, String imported) {
  final declared = _declaredTypes(imported);
  if (declared.isEmpty) return true;
  final tokens = _tokensOf(importer);
  return declared.any(tokens.contains);
}

final Map<String, List<String>> _edgesCache = {};
List<String> _followedImports(String path) => _edgesCache.putIfAbsent(path, () {
  final text = _codeOnlyWithParts(path);
  final out = <String>[];
  for (final m in _importRe.allMatches(text)) {
    final resolved = _resolveImport(path, m.group(1)!);
    if (resolved == null) continue;
    if (_referencesSymbolOf(path, resolved)) out.add(resolved);
  }
  return out;
});

/// كلُّ ملفٍّ يبلغه [seeds] برسم الاستيراد (البذورُ نفسُها داخلة).
Set<String> _closure(Iterable<String> seeds) {
  final seen = <String>{};
  final queue = <String>[];
  void enqueue(String path) {
    if (!_sources.containsKey(path)) return;
    if (!seen.add(path)) return;
    queue.add(path);
  }

  seeds.forEach(enqueue);
  while (queue.isNotEmpty) {
    _followedImports(queue.removeLast()).forEach(enqueue);
  }
  return seen;
}

/// موضعُ حراسةٍ مُحتمَل = طبقةُ العرض أو النواة (لا الخدماتُ ولا الترحيلاتُ).
bool _isEnforcementSurface(String path) =>
    path.startsWith('lib/presentation/') || path.startsWith('lib/core/');

final Map<String, CodeMentions> _mentionsCache = {};
CodeMentions _mentionsOf(String path) =>
    _mentionsCache.putIfAbsent(path, () => CodeMentions(_codeOnly(path)));

final Map<String, String> _constByCode = () {
  final src = File('lib/core/permissions/permission_codes.dart')
      .readAsStringSync();
  final re = RegExp(r"static const String (\w+) = '([a-z0-9_]+)';");
  return {for (final m in re.allMatches(src)) m.group(2)!: m.group(1)!};
}();

/// الأكوادُ من [codes] التي **لا** يذكرها أيٌّ من ملفّات [files] (على السطح).
List<String> _unmentioned(Iterable<String> files, Iterable<String> codes) {
  final surface = [
    for (final f in files)
      if (_isEnforcementSurface(f)) _mentionsOf(f),
  ];
  return [
    for (final c in codes)
      if (!surface.any((m) => m.mentions(c, _constByCode[c]))) c,
  ]..sort();
}

String? _fileOfClass(String cls) {
  final re = RegExp('\\b(?:class|mixin|enum|extension|typedef)\\s+$cls\\b');
  for (final e in _sources.entries) {
    if (!e.key.startsWith('lib/presentation/')) continue;
    if (re.hasMatch(e.value)) return e.key;
  }
  return null;
}

List<String> _dirSeeds(String dir) => [
  for (final k in _sources.keys)
    if (k == 'lib/presentation/$dir' || k.startsWith('lib/presentation/$dir/'))
      k,
];

List<String> _codesOf(_Entry e) => [if (e.core) ..._shellCore, ...e.extra];

void main() {
  group('آليّةُ القياس تعمل (وإلا فالأخضرُ كاذب)', () {
    test('الذكرُ الخامُ والمؤهَّلُ يُحتسبان، واللونُ المتصادمُ لا', () {
      final raw = CodeMentions("final x = 'pos_save';");
      expect(raw.mentions('pos_save', 'posSave'), isTrue);
      final qualified = CodeMentions('permission: PermissionCodes.\n posSave,');
      expect(qualified.mentions('pos_save', 'posSave'), isTrue);
      final colour = CodeMentions('static const Color posDiscount = error;');
      expect(colour.mentions('pos_discount', 'posDiscount'), isFalse);
    });

    test('التعليقُ ليس حراسة', () {
      final stripped = _stripComments(
        "// 'pos_save'\n/// PermissionCodes.posSave\n/* 'pos_save' */\nint x = 1;",
      );
      final m = CodeMentions(stripped);
      expect(m.mentions('pos_save', 'posSave'), isFalse);
      expect(stripped.contains('int x = 1;'), isTrue);
    });

    test('ما يُقاس هو سطحُ العرض والنواة فقط', () {
      expect(
        _isEnforcementSurface('lib/services/api/api_sales_handler.dart'),
        isFalse,
      );
      expect(
        _isEnforcementSurface('lib/presentation/pos_picpos/x.dart'),
        isTrue,
      );
    });
  });

  group('بنيةُ خطّ الأساس', () {
    test('كلُّ فوركٍ مثبَّتٍ يُحَلّ إلى ملفّه (لا انكماشَ صامت)', () {
      expect(_forkBaseline.length, 41);
      final missing = [
        for (final cls in _forkBaseline.keys)
          if (_fileOfClass(cls) == null) cls,
      ];
      expect(
        missing,
        isEmpty,
        reason:
            'صنفٌ حُذف أو أُعيدت تسميتُه — سقط مدى الحراسة عنه: $missing',
      );
    });

    test('مجلّداتُ التوأم الأربعةُ موجودةٌ وغيرُ فارغة', () {
      expect(_dirBaseline.length, 4);
      for (final dir in _dirBaseline.keys) {
        expect(
          _dirSeeds(dir),
          isNotEmpty,
          reason: 'المجلّد «$dir» اختفى أو فرغ',
        );
      }
    });

    test('القاسمُ المشتركُ كاملٌ (83 كوداً)', () {
      expect(_shellCore.length, 83);
    });

    test('كلُّ كودٍ في خطّ الأساس ما زال معرَّفاً في PermissionCodes', () {
      final all = <String>{
        ..._shellCore,
        for (final e in _forkBaseline.values) ...e.extra,
        for (final e in _dirBaseline.values) ...e.extra,
        ..._legacyOriginGuarded.keys,
      };
      final unknown = all.where((c) => !_constByCode.containsKey(c)).toList()
        ..sort();
      expect(
        unknown,
        isEmpty,
        reason:
            'كودٌ حُذف أو أُعيدت تسميتُه في `permission_codes.dart` — حدِّث خطّ '
            'الأساس عن قصدٍ لا صامتاً.',
      );
    });

    test('المجموعُ لا ينقص عمّا جُمّد (191 كوداً محروساً في PicPos)', () {
      final union = <String>{
        ..._shellCore,
        for (final e in _forkBaseline.values) ...e.extra,
        for (final e in _dirBaseline.values) ...e.extra,
      };
      expect(union.length, greaterThanOrEqualTo(191));
    });
  });

  group('كلُّ كودٍ محروسٍ في فوركٍ ما زال محروساً فيه', () {
    for (final e in _forkBaseline.entries) {
      test(e.key, () {
        final file = _fileOfClass(e.key);
        expect(file, isNotNull, reason: 'الفورك «${e.key}» غيرُ مقروء');
        final lost = _unmentioned(_closure([file!]), _codesOf(e.value));
        expect(
          lost,
          isEmpty,
          reason:
              'الفورك «${e.key}» ($file) لم يعد يذكر هذه الأكوادَ في سطحه '
              'الواصل — حراسةٌ أُزيلت أو انقطع استيرادُها: $lost',
        );
      });
    }
  });

  group('كلُّ كودٍ محروسٍ في مجلّد توأم ما زال محروساً فيه', () {
    for (final e in _dirBaseline.entries) {
      test(e.key, () {
        final lost = _unmentioned(_closure(_dirSeeds(e.key)), _codesOf(e.value));
        expect(
          lost,
          isEmpty,
          reason:
              'المجلّد «${e.key}» لم يعد يذكر هذه الأكوادَ في سطحه الواصل: '
              '$lost',
        );
      });
    }
  });

  group('الأكوادُ التي كان الأصلُ القديمُ يحرسها وتحرسها PicPos اليوم', () {
    test('كلٌّ منها ما زال مذكوراً في سطح PicPos الواصل (دون قراءة الأصل)', () {
      final surface = <String>{
        for (final cls in _forkBaseline.keys)
          if (_fileOfClass(cls) != null) ..._closure([_fileOfClass(cls)!]),
        for (final dir in _dirBaseline.keys) ..._closure(_dirSeeds(dir)),
      };
      final lost = _unmentioned(surface, _legacyOriginGuarded.keys);
      final detail = [for (final c in lost) '$c <- ${_legacyOriginGuarded[c]}'];
      expect(
        lost,
        isEmpty,
        reason:
            'أكوادٌ كان أصلٌ قديمٌ يحرسها وتوأمُها يحرسها، ثمّ اختفت من سطح '
            'PicPos: $detail',
      );
    });
  });

  group('حراسةُ الطاولات في الملفّات الحيّة المشتركة', () {
    for (final e in _liveSharedGuards.entries) {
      test(e.key, () {
        expect(
          _sources.containsKey(e.key),
          isTrue,
          reason: 'الملفّ الحارسُ ${e.key} اختفى — حراسةُ ${e.value} ضاعت',
        );
        final lost = _unmentioned([e.key], e.value);
        expect(
          lost,
          isEmpty,
          reason: '${e.key} لم يعد يذكر: $lost',
        );
      });
    }
  });

  test('الأكوادُ المسجَّلةُ فجواتٍ لحظةَ التجميد معروفةٌ (للعلم)', () {
    expect(_gapsAtFreeze, isNotEmpty);
  });
}
