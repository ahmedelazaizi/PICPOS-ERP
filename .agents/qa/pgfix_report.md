# تقرير pgfix — فشل منح الصلاحية الفردية على PostgreSQL (23502 على created_at)

الفرع lane/pgfix من 940f975. لا commit.

## السبب الجذري
- lib/services/user_branch_permissions_service.dart دالة writeGrant (فرع الإدراج، ≈ السطر 235): UserBranchPermissionsCompanion.insert(...) لا يمرّر createdAt، فيحذف Drift العمود من INSERT ويعتمد على DEFAULT في قاعدة البيانات.
- تعريف Drift (lib/data/database/tables/user_branch_permission_tables.dart:31): dateTime().withDefault(currentDateAndTime).
- DDL على PG لجدول جديد (_createAllForPostgres Phase 2 في database_pg_create.dart و_buildPgCreateTableSql في database_pg_parity.dart): "created_at" BIGINT NOT NULL DEFAULT (EXTRACT(EPOCH FROM NOW())::bigint). تحقّقتُ على مخطط PG جديد: كل أعمدة Drift ذات الافتراضي (758 عموداً) لها DEFAULT في PG (0 ناقص)، والجدول يعمل.
- مطابقة PG (_ensurePostgresSchemaParity) تضيف الأعمدة الناقصة وتفحص النوع وقابلية NULL فقط؛ **لا تفحص ولا تُصلح DEFAULT لعمود موجود**. فجدول PG قائم ينقصه DEFAULT على created_at يبقى هكذا، فيصل الإدراج NULL ويفشل 23502.
- لم أستطع فحص قاعدة المالك (ممنوع مسّ بياناته)، فلا أعرف **لماذا** ينقص DEFAULT هناك. هذا غير مُثبَت. المُثبَت: النص الحرفي للخطأ يُعاد إنتاجه تماماً عند غياب DEFAULT، والإصلاح يعالجه.

## النطاق: (أ) خاص أم (ب) عام؟
- على مخطط PG جديد: ليس عيباً عاماً (758/758 افتراضياً موجود). 
- على جدول PG قائم بلا DEFAULT: **عام بالقوة** — يصيب كل إدراج يعتمد على DEFAULT. الفحص الساكن (استدلالي بالتعبيرات النمطية، قد يخطئ بالزيادة/النقص): 112 جدولاً فيها createdAt بافتراضي currentDateAndTime، و220 موضع XxxCompanion.insert( بلا createdAt ظاهر في 116 ملفاً تقريباً (الأكثر: SafeTransactions 37، InvoiceTemplates 17، Parties 15، Roles 13، Products 7).
- لم أثبت أن أي جدول آخر ينقصه DEFAULT عند المالك؛ المنح الفردي هو الذي ظهر.

## ما غُيّر
- lib/services/user_branch_permissions_service.dart: سطران (createdAt: Value(now) مع تعليق). هذا الموضع الوحيد الذي يُدرج في الجدول (المضيف pi_user_permissions_handler.dart يمرّ عبر writeGrant نفسها).
- 	est/integration_pg/pg_user_branch_permissions_grant_pg_test.dart (جديد): حالتان على PG حقيقي.
- لا Drift/مخطط/database.dart/*.g.dart/pubspec/رموز صلاحية.

## قبل/بعد
- قبل: حالة «جدول بلا DEFAULT» تفشل بـ Severity.error 23502: null value in column "created_at" of relation "user_branch_permissions"... (مطابق لنص المالك).
- بعد: الحالتان تنجحان (+2).

## الاختبارات
- قاعدة مؤقتة picpos_pgfix_<طابع> على 127.0.0.1:55432 (حاوية المشروع)، أُنشئت وحُذفت بعد كل تشغيل؛ لم تُمسّ picpos_cloud ولا 5432/5433/55433. كلمة المرور قُرئت داخل العملية فقط.
- الاختبار الجديد: الحالة 1 (مخطط جديد): منح stock_view فردياً، الصف مكتوب وcreated_at غير فارغ، load يعيده، userHasPermission من false إلى true، سطر ield_audit_logs يُكتب، ثم المنع (deny → false)، ثم الإرجاع للمجموعة (deleted_at يُملأ، load لا يعيده، false). الحالة 2: ALTER ... DROP DEFAULT لمحاكاة DDL قديم ثم المنح. يُتخطّى عند غياب PG_TEST_DSN بسبب مكتوب.
- الطفرة: حذف سطر createdAt ⇒ الحالة 2 تفشل بـ 23502؛ بعد الاسترجاع SHA-256 مطابق قبل/بعد الطفرة. (لاحقاً حُوّلت نهايات الأسطر إلى LF لأن أداة التحرير كتبتها CRLF؛ المحتوى نفسه.)
- القائمة: user_branch_permissions_repository_impl_test، pi_branch_permission_test، user_branch_permission_row_state_test، ثلاثة اختبارات widget للشاشة، user_branch_grant_stock_view_flow/host، user_permissions_routes: كلها نجحت. ملاحظة: في تشغيل واحد فشل مرة pi_branch_permission_test «008 مجموعة فرع المستخدم تُحسب مجموعته هو أيضاً» ضمن دفعة، ونجح في العزل وفي إعادتين للدفعة؛ لم أحقق في سبب التذبذب (تبدو متقطعة، لا صلة ظاهرة بتغييري).
- 	est/structural (164 ملفاً، 3 دفعات): نجحت كلها.
- dart analyze lib وdart analyze test: 0 أخطاء (تنبيهات info/warning سابقة).
- erify_delivery.ps1 بلا -Fix: FAIL=0 (تحذير واحد: عمليات dart أخرى تعمل على الجهاز). git diff --numstat: ملف الخدمة 2/0 + اختبار جديد غير متعقَّب.

## ما لم يتحقق
- لم أفحص قاعدة المالك الفعلية، فسبب غياب DEFAULT عندها غير معروف.
- لم أشغّل بقية 	est/integration_pg/** (الاختبار الجديد وحده)؛ ولا اختبارات الشاشة بـ PG.
- لم أراجع يدوياً مواضع الإدراج الـ220.

## التوصية
- أضيق إصلاح مطبَّق (المنح الفردي). الأعمّ: إضافة خطوة إلى _ensurePostgresSchemaParity تقارن column_default الحي بافتراضي Drift وتنفّذ ALTER COLUMN ... SET DEFAULT عند غيابه (DDL وقت التشغيل فقط، بلا تغيير مخطط Drift)؛ اقتراح لنافذة 203، أو تُنفَّذ كتمريرة معزولة بلا خطر لأن SET DEFAULT لا يلمس الصفوف.
- قبل ذلك: استعلام قراءة فقط على قاعدة المالك: SELECT table_name FROM information_schema.columns WHERE column_name='created_at' AND is_nullable='NO' AND column_default IS NULL لمعرفة النطاق الفعلي.

## مواضع الإدراج بلا createdAt صريح (استدلالي)
- `lib/core/utils/journal_entry_gid.dart`: JournalEntries×1
- `lib/data/database/account_purposes/inventory_account_resolver.dart`: StockAudits×1
- `lib/data/database/daos/accounting_autopost_purchase_return_dao.dart`: PurchaseReturns×1
- `lib/data/database/daos/accounting_dao_writes.dart`: ActivityProfiles×2، CostCenters×2، JournalEntries×1
- `lib/data/database/daos/accounting_fiscal_dao.dart`: AccountingPeriods×1، FiscalYears×1
- `lib/data/database/daos/api_key_dao.dart`: ApiKeys×1
- `lib/data/database/daos/approval_workflow_dao.dart`: ApprovalRequests×1، ApprovalWorkflows×1
- `lib/data/database/daos/asset_disposals_dao.dart`: AssetDisposals×1، SafeTransactions×1
- `lib/data/database/daos/bank_reconciliation_dao.dart`: BankReconciliations×1، BankStatementLines×1
- `lib/data/database/daos/bin_stock_ledger.dart`: StockMovements×1
- `lib/data/database/daos/bin_transfer_lots.dart`: ProductBatches×1
- `lib/data/database/daos/budgeting_dao.dart`: Budgets×1
- `lib/data/database/daos/cheque_books_dao.dart`: ChequeBooks×1
- `lib/data/database/daos/commercial_papers_dao.dart`: CommercialPapers×1
- `lib/data/database/daos/compliance_dashboard_dao.dart`: ComplianceChecks×1
- `lib/data/database/daos/consolidated_statements_dao.dart`: Entities×1
- `lib/data/database/daos/cycle_count_dao.dart`: CycleCountPlans×1، CycleCountTasks×1
- `lib/data/database/daos/deferred_schedule_dao.dart`: DeferredSchedules×1
- `lib/data/database/daos/distribution_rep_ops_dao.dart`: SafeTransactions×2
- `lib/data/database/daos/e_invoicing_dao.dart`: EInvoiceConfigs×1، EInvoiceSubmissions×2
- `lib/data/database/daos/fixed_asset_cash_routing_dao.dart`: SafeTransactions×1
- `lib/data/database/daos/fixed_assets_dao_ext.dart`: AssetDepreciations×1، FixedAssets×1
- `lib/data/database/daos/fk_resolver_dao.dart`: RemoteIdMappings×1
- `lib/data/database/daos/floor_plan_dao.dart`: FloorPlanItems×1
- `lib/data/database/daos/import_purchases_dao.dart`: ImportPurchaseDetails×1
- `lib/data/database/daos/intercompany_dao.dart`: IntercompanyTransactions×1
- `lib/data/database/daos/inventory_batch_dao.dart`: ProductBatches×1
- `lib/data/database/daos/inventory_dao.dart`: StockAudits×1، StockMovements×1
- `lib/data/database/daos/inventory_transfers_dao.dart`: InventoryBonds×1
- `lib/data/database/daos/invoice_template_dao.dart`: InvoiceTemplates×2، TemplateBindings×1
- `lib/data/database/daos/invoice_template_seeder_dao.dart`: InvoiceTemplates×13
- `lib/data/database/daos/journal_template_dao.dart`: JournalEntryTemplates×1
- `lib/data/database/daos/kitchen_dao.dart`: WorkOrders×1
- `lib/data/database/daos/landed_cost_dao.dart`: LandedCostSheets×1
- `lib/data/database/daos/loyalty_flow_dao.dart`: LoyaltyTransactions×1
- `lib/data/database/daos/manufacturing_dao.dart`: BillOfMaterials×1، ManufacturingOrders×1، MfgOrderCosts×1، SaleBomConsumptions×1
- `lib/data/database/daos/multi_currency_dao.dart`: Currencies×2، ExchangeRateHistory×1
- `lib/data/database/daos/multi_currency_pricelist_dao.dart`: PriceLists×2
- `lib/data/database/daos/notification_dao.dart`: Notifications×1
- `lib/data/database/daos/operational_expenses_dao.dart`: OpExpenseCategories×1، OpExpenses×1، SafeTransactions×1
- `lib/data/database/daos/party_group_dao.dart`: PartyGroups×1
- `lib/data/database/daos/payment_allocations_dao.dart`: Payments×1
- `lib/data/database/daos/permissions_dao.dart`: Roles×1
- `lib/data/database/daos/printer_dao.dart`: Printers×1
- `lib/data/database/daos/purchase_dao.dart`: ProductBatches×1، PurchaseInvoices×1
- `lib/data/database/daos/purchase_insert_support_dao.dart`: PurchaseInvoices×1، SafeTransactions×1
- `lib/data/database/daos/purchase_orders_dao.dart`: PurchaseOrders×1
- `lib/data/database/daos/purchase_update_dao.dart`: ProductBatches×1
- `lib/data/database/daos/purchase_void_dao.dart`: SafeTransactions×1
- `lib/data/database/daos/quotations_dao.dart`: SalesOrders×1
- `lib/data/database/daos/report_builder_dao.dart`: CustomReports×1
- `lib/data/database/daos/restatement_dao.dart`: Restatements×1
- `lib/data/database/daos/sales_actions_dao.dart`: SafeTransactions×1
- `lib/data/database/daos/sales_invoice_edit_dao.dart`: SafeTransactions×3
- `lib/data/database/daos/sales_mutations_dao.dart`: SafeTransactions×2، SalesInvoices×1
- `lib/data/database/daos/sales_orders_dao.dart`: SalesOrders×1
- `lib/data/database/daos/scale_barcode_template_seeder.dart`: InvoiceTemplates×1
- `lib/data/database/daos/settings_dao.dart`: ReceiptSettings×2
- `lib/data/database/daos/tables_dao.dart`: RestaurantTables×1، TableSections×1
- `lib/data/database/daos/template_binding_dao.dart`: TemplateBindings×1
- `lib/data/database/daos/treasury_shift_dao.dart`: Shifts×1
- `lib/data/database/daos/treasury_voucher_dao.dart`: SafeTransactions×1
- `lib/data/database/daos/user_dao.dart`: Users×1
- `lib/data/database/daos/voucher_account_transfer_dao.dart`: SafeTransactions×1
- `lib/data/database/daos/work_holidays_dao.dart`: WorkHolidays×1
- `lib/data/database/database_seeder.dart`: Parties×4
- `lib/data/database/database_seeder_permissions.dart`: Roles×9
- `lib/data/database/database_seeder_postgres.dart`: Roles×1
- `lib/data/database/database_startup.dart`: KitchenStations×1
- `lib/data/database/distribution_model_schema.dart`: SalesRoutes×1
- `lib/data/database/extensions/distribution_dao.dart`: SalesRepTargets×1
- `lib/data/database/extensions/hr_extensions.dart`: EmployeeAttendance×5، EmployeeContracts×1، EmployeeLeaves×1، EmployeeTransactions×2، OvertimeRecords×1، Payments×1، PerformanceGoals×1، PerformanceReviews×1، SafeTransactions×2، SalaryPayments×1
- `lib/data/database/extensions/loyalty_dao.dart`: LoyaltyTransactions×3
- `lib/data/database/loyalty_award_repair.dart`: FailedAutoposts×1
- `lib/data/repositories/drift_product_repository.dart`: Products×1
- `lib/data/repositories/drift_quotations_repository.dart`: Quotations×1
- `lib/data/repositories/inventory_repository_impl.dart`: StockRequisitions×1
- `lib/data/repositories/kitchen_repository_impl.dart`: KitchenStations×1
- `lib/data/repositories/label_layout_writer.dart`: InvoiceTemplates×1
- `lib/data/repositories/parties_repository_impl.dart`: PartyFollowUps×1، SupplierClaims×1
- `lib/data/repositories/purchases_repository_impl.dart`: SafeTransactions×5، StockMovements×1
- `lib/data/repositories/returns_repository_impl.dart`: SafeTransactions×3، SalesInvoices×1
- `lib/data/repositories/template_layout_writer.dart`: TemplateBindings×1
- `lib/data/repositories/treasury_repository_impl.dart`: SafeTransactions×1
- `lib/data/services/excel_product_import.dart`: Products×1
- `lib/data/services/excel_service.dart`: Parties×3، Products×1
- `lib/domain/usecases/parties/manage_party_usecase.dart`: Parties×1
- `lib/presentation/distribution_picpos/screens/dm_targets_tab.dart`: SalesRepCollections×1
- `lib/presentation/offers_picpos/offer_dialogs_picpos.dart`: Offers×1
- `lib/presentation/parties_picpos/dialogs/add_party_dialog_picpos.dart`: Parties×1
- `lib/presentation/pos/widgets/customer_selector_v2.dart`: Parties×1
- `lib/presentation/products/providers/products_controller.dart`: Products×1
- `lib/presentation/screens/delivery_management_screen.dart`: Couriers×1، DeliveryCompanies×1
- `lib/presentation/screens/parties/party_dialogs.dart`: Parties×1
- `lib/presentation/screens/setup_wizard/setup_finish_runner.dart`: Products×1
- `lib/presentation/screens/widgets/dialogs/party_edit_dialog.dart`: Parties×1
- `lib/presentation/widgets/dialogs/add_product_dialog.dart`: Products×1
- `lib/services/admin_commands/admin_command_alerts.dart`: Notifications×1
- `lib/services/api/api_handler_base.dart`: Parties×2، ProcessedMessages×1، Products×1، Roles×1
- `lib/services/api/api_purchase_handler.dart`: ProcessedMessages×2، SafeTransactions×6
- `lib/services/api/api_terminals_handler.dart`: PosTerminals×1
- `lib/services/api/data/api_data_documents.dart`: PriceLists×1، PurchaseOrders×1، Quotations×1، SalesOrders×1
- `lib/services/api/data/api_data_inventory.dart`: InventoryBonds×1
- `lib/services/api/data/api_data_operations.dart`: LandedCostSheets×1
- `lib/services/api/data/api_data_system.dart`: PartyGroups×1، Printers×1
- `lib/services/api/data/api_data_treasury.dart`: SafeTransactions×3
- `lib/services/api/m1_wh/wh_transfer_service.dart`: ProductBatches×1
- `lib/services/api/m1_wh/wh_voucher_service.dart`: ProductBatches×1
- `lib/services/auto_posting_service.dart`: FailedAutoposts×1
- `lib/services/delivery_note_service.dart`: DeliveryNotes×1
- `lib/services/interceptor/cwi_commerce.dart`: Parties×1، SafeTransactions×1
- `lib/services/interceptor/cwi_vouchers.dart`: SafeTransactions×1
- `lib/services/inventory_service.dart`: InventoryBonds×2
- `lib/services/sync/strategies/shift_sync_strategy.dart`: Shifts×1
- `lib/services/table_session_service.dart`: Payments×1
- `lib/services/warehouse_roles_seeder.dart`: Roles×1