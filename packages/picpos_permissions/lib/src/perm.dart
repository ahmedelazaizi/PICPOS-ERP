// GENERATED CODE - DO NOT MODIFY BY HAND.
// Source of truth: packages/picpos_permissions (lib/src/data/*.dart).
// Regenerate with: dart run tool/gen_permission_codes.dart
// Adding a permission: docs/permissions/ADDING_A_PERMISSION.md
//
// `Perm.x` is the same text as `PermissionCodes.x` (legacy values, verbatim),
// for code that cannot import the root app: the cloud server, the phone apps,
// picpos_api_client and tool/. Inside lib/ prefer `PermissionCodes.x`.

abstract final class Perm {
  Perm._();

  static const String posAccess = 'pos_access';

  static const String posDiscount = 'pos_discount';

  static const String posReturn = 'pos_return';

  static const String posExchange = 'pos_exchange';

  static const String posHoldOrder = 'pos_hold_order';

  static const String posManageHeldOrders = 'pos_manage_held_orders';

  static const String posRestoreHeld = 'pos_restore_held';

  static const String posDeleteHeld = 'pos_delete_held';

  static const String posClosingViewDetails = 'pos_closing_view_details';

  static const String posWorkOrder = 'pos_work_order';

  static const String posOpenDrawer = 'pos_open_drawer';

  static const String posSave = 'pos_save';

  static const String posPrint = 'pos_print';

  static const String posPriceEdit = 'pos_price_edit';

  static const String posReturnPriceEdit = 'pos_return_price_edit';

  static const String posTaxToggle = 'pos_tax_toggle';

  static const String posExpense = 'pos_expense';

  static const String posExpenseTypeSelect = 'pos_expense_type_select';

  static const String posExpenseDescription = 'pos_expense_description';

  static const String posExpenseDelete = 'pos_expense_delete';

  static const String posDeletedItems = 'pos_deleted_items';

  static const String posPreviousInvoices = 'pos_previous_invoices';

  static const String posDailyClosing = 'pos_daily_closing';

  static const String viewDailyClosingDetails = 'view_daily_closing_details';

  static const String posEditInvoice = 'pos_edit_invoice';

  static const String posCancelInvoice = 'pos_cancel_invoice';

  static const String posDelivery = 'pos_delivery';

  static const String posPaymentMethods = 'pos_payment_methods';

  static const String posSplitPayment = 'pos_split_payment';

  static const String posCustomerAdd = 'pos_customer_add';

  static const String posCustomerSelect = 'pos_customer_select';

  static const String posViewCost = 'pos_view_cost';

  static const String posViewProfit = 'pos_view_profit';

  static const String posNoteAdd = 'pos_note_add';

  static const String posQuantityEdit = 'pos_quantity_edit';

  static const String posRemoveItem = 'pos_remove_item';

  static const String posWeightDialog = 'pos_weight_dialog';

  static const String posShiftOpen = 'pos_shift_open';

  static const String posShiftForceClose = 'pos_shift_force_close';

  static const String posShiftClose = 'pos_shift_close';

  static const String posClearCart = 'pos_clear_cart';

  static const String posSearch = 'pos_search';

  static const String posQuickPay = 'pos_quick_pay';

  static const String posItemPlus = 'pos_item_plus';

  static const String posItemMinus = 'pos_item_minus';

  static const String posPaymentCash = 'pos_payment_cash';

  static const String posPaymentCard = 'pos_payment_card';

  static const String posPaymentCredit = 'pos_payment_credit';

  static const String posPaymentTransfer = 'pos_payment_transfer';

  static const String posPaymentMultiple = 'pos_payment_multiple';

  static const String posTableSelect = 'pos_table_select';

  static const String posGridToggle = 'pos_grid_toggle';

  static const String posOffers = 'pos_offers';

  static const String posTableBill = 'pos_table_bill';

  static const String posKeyboard = 'pos_keyboard';

  static const String posNotifications = 'pos_notifications';

  static const String posLowStockAlert = 'pos_low_stock_alert';

  static const String posBarcodeScan = 'pos_barcode_scan';

  static const String posAddProduct = 'pos_add_product';

  static const String dashboardAccess = 'dashboard_access';

  static const String mobileAdminAccess = 'mobile_admin_access';

  static const String dashboardSalesToday = 'dashboard_sales_today';

  static const String dashboardSalesTotal = 'dashboard_sales_total';

  static const String dashboardProfit = 'dashboard_profit';

  static const String dashboardCustomers = 'dashboard_customers';

  static const String dashboardChart = 'dashboard_chart';

  static const String dashboardTopProducts = 'dashboard_top_products';

  static const String dashboardAlerts = 'dashboard_alerts';

  static const String dashboardPendingOrders = 'dashboard_pending_orders';

  static const String dashboardFinanceView = 'dashboard_finance_view';

  static const String inventoryView = 'inventory_view';

  static const String inventoryEdit = 'inventory_edit';

  static const String inventoryTransfer = 'inventory_transfer';

  static const String warehousesManage = 'warehouses_manage';

  static const String productsView = 'products_view';

  static const String productsAdd = 'products_add';

  static const String productsEdit = 'products_edit';

  static const String productsDelete = 'products_delete';

  static const String productsImport = 'products_import';

  static const String productsExport = 'products_export';

  static const String productsBarcode = 'products_barcode';

  static const String productsImage = 'products_image';

  static const String productsUnits = 'products_units';

  static const String productsExpiry = 'products_expiry';

  static const String productsLock = 'products_lock';

  static const String productsPriceView = 'products_price_view';

  static const String productsCostView = 'products_cost_view';

  static const String productsStockView = 'products_stock_view';

  static const String productsScaleUpload = 'products_scale_upload';

  static const String priceListsManage = 'price_lists_manage';

  static const String categoriesView = 'categories_view';

  static const String categoriesAdd = 'categories_add';

  static const String categoriesEdit = 'categories_edit';

  static const String categoriesDelete = 'categories_delete';

  static const String categoriesScaleUpload = 'categories_scale_upload';

  static const String customersView = 'customers_view';

  static const String customersAdd = 'customers_add';

  static const String customersEdit = 'customers_edit';

  static const String customersDelete = 'customers_delete';

  static const String customerMessageSend = 'customer_message_send';

  static const String suppliersView = 'suppliers_view';

  static const String suppliersAdd = 'suppliers_add';

  static const String suppliersEdit = 'suppliers_edit';

  static const String suppliersDelete = 'suppliers_delete';

  static const String purchasesCostEdit = 'purchases_cost_edit';

  static const String purchasesView = 'purchases_view';

  static const String purchasesCreate = 'purchases_create';

  static const String purchasesEdit = 'purchases_edit';

  static const String purchasesDelete = 'purchases_delete';

  static const String purchasesPrint = 'purchases_print';

  static const String purchasesReturnView = 'purchases_return_view';

  static const String purchasesReturnCreate = 'purchases_return_create';

  static const String purchasesReturnEdit = 'purchases_return_edit';

  static const String purchasesReturnDelete = 'purchases_return_delete';

  static const String purchasesReturnPrint = 'purchases_return_print';

  static const String purchasesReturnApprove = 'purchases_return_approve';

  static const String purchaseOrdersView = 'purchase_orders_view';

  static const String salesView = 'sales_view';

  static const String salesCreate = 'sales_create';

  static const String salesEdit = 'sales_edit';

  static const String salesDelete = 'sales_delete';

  static const String salesPrint = 'sales_print';

  static const String salesAmountsView = 'sales_amounts_view';

  static const String salesReturnView = 'sales_return_view';

  static const String salesReturnCreate = 'sales_return_create';

  static const String salesReturnEdit = 'sales_return_edit';

  static const String salesReturnDelete = 'sales_return_delete';

  static const String salesReturnPrint = 'sales_return_print';

  static const String salesReturnApprove = 'sales_return_approve';

  static const String salesOrdersView = 'sales_orders_view';

  static const String offersView = 'offers_view';

  static const String offersCreate = 'offers_create';

  static const String offersEdit = 'offers_edit';

  static const String offersDelete = 'offers_delete';

  static const String deliveryView = 'delivery_view';

  static const String deliveryManage = 'delivery_manage';

  static const String deliveryCourierManage = 'delivery_courier_manage';

  static const String tablesView = 'tables_view';

  static const String tablesManage = 'tables_manage';

  static const String tablesPosAccess = 'tables_pos_access';

  static const String tablesAddItems = 'tables_add_items';

  static const String tablesCheckout = 'tables_checkout';

  static const String tablesTransfer = 'tables_transfer';

  static const String tablesCancel = 'tables_cancel';

  static const String tablesPrintBill = 'tables_print_bill';

  static const String tablesDiscount = 'tables_discount';

  static const String tablesMerge = 'tables_merge';

  static const String tablesSplitBill = 'tables_split_bill';

  static const String kitchenView = 'kitchen_view';

  static const String kitchenManage = 'kitchen_manage';

  static const String kdsSettings = 'kds_settings';

  static const String treasuryView = 'treasury_view';

  static const String treasuryManage = 'treasury_manage';

  static const String treasuryReceiptsCreate = 'treasury_receipts_create';

  static const String treasuryPaymentsCreate = 'treasury_payments_create';

  static const String treasuryTransfer = 'treasury_transfer';

  static const String treasuryBalanceView = 'treasury_balance_view';

  static const String treasuryTransactionsView = 'treasury_transactions_view';

  static const String treasuryCommission = 'treasury_commission';

  static const String commercialPapersManage = 'commercial_papers_manage';

  static const String hrView = 'hr_view';

  static const String hrManage = 'hr_manage';

  static const String hrAdvanceRecord = 'hr_advance_record';

  static const String hrPayrollProcess = 'hr_payroll_process';

  static const String hrAttendanceView = 'hr_attendance_view';

  static const String hrAttendanceEdit = 'hr_attendance_edit';

  static const String hrLeaveRequest = 'hr_leave_request';

  static const String hrLeaveApprove = 'hr_leave_approve';

  static const String hrShiftsManage = 'hr_shifts_manage';

  static const String hrPayrollView = 'hr_payroll_view';

  static const String hrPayrollEdit = 'hr_payroll_edit';

  static const String hrPayrollApprove = 'hr_payroll_approve';

  static const String hrPayrollPost = 'hr_payroll_post';

  static const String hrAdvancesManage = 'hr_advances_manage';

  static const String hrCommissionsManage = 'hr_commissions_manage';

  static const String reportsView = 'reports_view';

  static const String reportsExport = 'reports_export';

  static const String reportsSales = 'reports_sales';

  static const String reportsPurchases = 'reports_purchases';

  static const String reportsInventory = 'reports_inventory';

  static const String reportsTreasury = 'reports_treasury';

  static const String reportsCustomers = 'reports_customers';

  static const String reportsSuppliers = 'reports_suppliers';

  static const String reportsProfit = 'reports_profit';

  static const String reportsProducts = 'reports_products';

  static const String reportsShifts = 'reports_shifts';

  static const String reportsTaxes = 'reports_taxes';

  static const String reportsCategoryProfit = 'reports_category_profit';

  static const String reportsDeliveryRecon = 'reports_delivery_recon';

  static const String reportsOrderType = 'reports_order_type';

  static const String settingsView = 'settings_view';

  static const String settingsEdit = 'settings_edit';

  static const String settingsCompany = 'settings_company';

  static const String settingsReceipt = 'settings_receipt';

  static const String settingsPrinter = 'settings_printer';

  static const String settingsScale = 'settings_scale';

  static const String settingsBackup = 'settings_backup';

  static const String settingsRestore = 'settings_restore';

  static const String settingsTax = 'settings_tax';

  static const String settingsCurrency = 'settings_currency';

  static const String usersManage = 'users_manage';

  static const String rolesManage = 'roles_manage';

  static const String usersManageCrossBranch = 'users_manage_cross_branch';

  static const String systemAuditLog = 'system_audit_log';

  static const String systemDatabase = 'system_database';

  static const String systemLicense = 'system_license';

  static const String systemUpdates = 'system_updates';

  static const String systemSidebarOpen = 'system_sidebar_open';

  static const String systemSidebarCollapse = 'system_sidebar_collapse';

  static const String systemSidebarHide = 'system_sidebar_hide';

  static const String systemSidebarShow = 'system_sidebar_show';

  static const String auditView = 'audit_view';

  static const String auditShiftBlind = 'audit_shift_blind';

  static const String auditInvoiceUnlock = 'audit_invoice_unlock';

  static const String partiesCreditLimitBypass = 'parties_credit_limit_bypass';

  static const String loyaltyView = 'loyalty_view';

  static const String loyaltyManage = 'loyalty_manage';

  static const String distributionView = 'distribution_view';

  static const String distributionManage = 'distribution_manage';

  static const String approveHighValueReturn = 'approve_high_value_return';

  static const String einvoiceView = 'einvoice_view';

  static const String einvoiceSubmit = 'einvoice_submit';

  static const String einvoiceCancel = 'einvoice_cancel';

  static const String accountingView = 'accounting_view';

  static const String accountingManage = 'accounting_manage';

  static const String accountingJournal = 'accounting_journal';

  static const String accountingJournalApprove = 'approve_journal';

  static const String inventoryReclassify = 'inventory_reclassify';

  static const String manufacturingView = 'manufacturing_view';

  static const String manufacturingManage = 'manufacturing_manage';

  static const String assetsView = 'assets_view';

  static const String assetsManage = 'assets_manage';

  static const String assetsDepreciation = 'assets_depreciation';

  static const String expensesManage = 'expenses_manage';

  static const String expensesApprove = 'expenses_approve';

  static const String landedCostApply = 'landed_cost_apply';

  static const String analyticsView = 'analytics_view';

  static const String branchesManage = 'branches_manage';

  static const String quotesView = 'quotes_view';

  static const String returnsView = 'returns_view';

  static const String warehousesView = 'warehouses_view';

  static const String stockView = 'stock_view';

  static const String stockAudit = 'stock_audit';

  static const String partiesView = 'parties_view';

  static const String settingsAccess = 'settings_access';

  static const String settingsPosEdit = 'settings_pos_edit';

  static const String settingsZeroCostPolicyEdit = 'settings_zero_cost_policy_edit';

  static const String modifiersManage = 'modifiers_manage';

  static const String deletePostedJournal = 'delete_posted_journal';

  static const String voidPaidInvoice = 'void_paid_invoice';

  static const String modifyLockedInvoice = 'modify_locked_invoice';

  static const String deleteFiscalYear = 'delete_fiscal_year';

  static const String modifyClosedPeriod = 'modify_closed_period';

  static const String fiscalPeriodClose = 'fiscal_period_close';

  static const String fiscalYearClose = 'fiscal_year_close';

  static const String overrideCreditLimit = 'override_credit_limit';

  static const String deliveryNotesView = 'delivery_notes_view';

  static const String deliveryNotesIssue = 'delivery_notes_issue';

  static const String deliveryNotesConfirm = 'delivery_notes_confirm';

  static const String deliveryNotesCancel = 'delivery_notes_cancel';

  static const String salesOrdersCreate = 'sales_orders_create';

  static const String salesOrdersEdit = 'sales_orders_edit';

  static const String salesOrdersDelete = 'sales_orders_delete';

  static const String salesOrdersConvert = 'sales_orders_convert';

  static const String salesOrdersApprove = 'sales_orders_approve';

  static const String salesOrdersCancel = 'sales_orders_cancel';

  static const String salesOrdersEditApproved = 'sales_orders_edit_approved';

  static const String salesOrdersAttach = 'sales_orders_attach';

  static const String quotesManage = 'quotes_manage';

  static const String quotesEditPrices = 'quotes_edit_prices';

  static const String salesInvoiceCorrectPayment = 'sales_invoice_correct_payment';

  static const String customerRefund = 'customer_refund';

  static const String userPermissionsManage = 'user_permissions_manage';

  static const String devicesPairManage = 'devices_pair_manage';

  static const String warehouseMobileAccess = 'warehouse_mobile_access';

  static const String goodsReceiptMobile = 'goods_receipt_mobile';

  static const String stockCountSubmit = 'stock_count_submit';

  static const String stockAdjustApprove = 'stock_adjust_approve';

  static const String mirrorConsole = 'mirror_console';

  static const String posCustomerReceipt = 'pos_customer_receipt';

  static const String reportsSchedule = 'reports_schedule';

  static const String reportsShare = 'reports_share';

  static const String reportsDesign = 'reports_design';
}
