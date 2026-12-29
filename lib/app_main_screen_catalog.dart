part of 'app_main_screen.dart';

extension _MainScreenCatalog on _MainScreenState {
  List<ScreenConfig> buildAllScreens() {
    return [
      ScreenConfig(
        appScreen: AppScreen.dashboard,
        builder: (_) => DashboardPicposScreen(
          onNavigate: (index) => _navigateToScreen(index),
        ),
        label: tr('الشاشة الرئيسية'),
        icon: PhosphorIconsBold.house,
      ),
      ScreenConfig(
        appScreen: AppScreen.pos,
        // ملاحظةُ الشركة ١: البيعُ السريعُ (وما يشاركه من الطاولات) بالقديم.
        builder: (_) =>
            // ignore: prefer_const_constructors
            QuickSaleClassicScope(child: const PicPosPosScreen()),
        label: tr('البيع السريع'),
        icon: PhosphorIconsBold.shoppingCart,
      ),
      ScreenConfig(
        appScreen: AppScreen.offers,
        builder: (_) => const OffersPicPosScreen(),
        label: tr('العروض'),
        icon: PhosphorIconsBold.tag,
      ),
      ScreenConfig(
        appScreen: AppScreen.tables,
        builder: (_) =>
            // ignore: prefer_const_constructors
            QuickSaleClassicScope(child: const TablesPicposScreen()),
        label: tr('الطاولات'),
        icon: PhosphorIconsBold.circlesThree,
      ),
      ScreenConfig(
        appScreen: AppScreen.products,
        builder: (_) => const ProductsPicposScreen(),
        label: tr('الأصناف'),
        icon: PhosphorIconsBold.package,
      ),
      ScreenConfig(
        appScreen: AppScreen.categories,
        builder: (_) => const CategoriesPicposScreen(),
        label: tr('التصنيفات'),
        icon: PhosphorIconsBold.squaresFour,
      ),
      ScreenConfig(
        appScreen: AppScreen.parties,
        builder: (_) => const PartiesPicposScreen(),
        label: tr('العملاء والموردين'),
        icon: PhosphorIconsBold.usersThree,
      ),
      ScreenConfig(
        appScreen: AppScreen.customers,
        builder: (_) => const PartiesPicposScreen.customers(),
        label: tr('العملاء'),
        icon: PhosphorIconsBold.user,
      ),
      ScreenConfig(
        appScreen: AppScreen.suppliers,
        builder: (_) => const PartiesPicposScreen.suppliers(),
        label: tr('الموردون'),
        icon: PhosphorIconsBold.truck,
      ),
      ScreenConfig(
        appScreen: AppScreen.repDistribution,
        builder: (_) => const RepDistributionPicPosScreen(),
        label: tr('إدارة المناديب والتوزيع'),
        icon: PhosphorIconsBold.truck,
      ),
      // S3.1 — تقارير المندوبين تحت رأس «إدارة المندوبين» (PicPos وحدَها).
      ScreenConfig(
        appScreen: AppScreen.repReports,
        builder: (_) => const RepReportsPicposScreen(),
        label: tr('تقارير المندوبين'),
        icon: PhosphorIconsBold.chartBar,
      ),
      // P3-ج1 — «أذون التسليم» تحت «إدارة المندوبين» (PicPos وحدَها)، بصلاحية
      // `delivery_notes_view`.
      ScreenConfig(
        appScreen: AppScreen.deliveryNotes,
        builder: (_) => const DeliveryNotesPicPosScreen(),
        label: tr('أذون التسليم'),
        icon: PhosphorIconsBold.truck,
      ),
      ScreenConfig(
        appScreen: AppScreen.inventory,
        builder: (_) => SecurityScreenGate(
          settingKey: 'inventory_access_password',
          title: tr('المخازن'),
          child: const InventoryPicposScreen(),
        ),
        label: tr('أرصدة المخزون'),
        icon: PhosphorIconsBold.warehouse,
      ),
      ScreenConfig(
        appScreen: AppScreen.purchases,
        builder: (_) => SecurityScreenGate(
          settingKey: 'purchases_access_password',
          title: tr('المشتريات'),
          child: const PurchasesPicposScreen(),
        ),
        label: tr('المشتريات'),
        icon: PhosphorIconsBold.receipt,
      ),
      ScreenConfig(
        appScreen: AppScreen.treasury,
        builder: (_) => SecurityScreenGate(
          settingKey: 'accounting_access_password',
          title: tr('الحسابات والمالية'),
          child: const TreasuryPicposScreen(),
        ),
        label: tr('الخزينة'),
        icon: PhosphorIconsBold.wallet,
      ),
      ScreenConfig(
        appScreen: AppScreen.reports,
        builder: (_) => SecurityScreenGate(
          settingKey: 'reports_access_password',
          title: tr('التقارير'),
          child: const ReportsCenterScreen(),
        ),
        label: tr('التقارير'),
        icon: PhosphorIconsBold.chartBar,
      ),
      ScreenConfig(
        appScreen: AppScreen.settings,
        builder: (_) => const SettingsPicposScreen(),
        label: tr('الإعدادات'),
        icon: PhosphorIconsBold.gear,
      ),
      ScreenConfig(
        appScreen: AppScreen.branches,
        builder: (_) => const BranchesPicposScreen(),
        label: tr('الفروع والمخازن'),
        icon: PhosphorIconsBold.buildings,
      ),
      ScreenConfig(
        appScreen: AppScreen.regions,
        builder: (_) => const RegionManagementScreen(),
        label: tr('المناطق'),
        icon: PhosphorIconsBold.mapPin,
      ),
      ScreenConfig(
        appScreen: AppScreen.kitchen,
        builder: (_) => const KitchenDisplayScreen(),
        label: tr('المطبخ'),
        icon: PhosphorIconsBold.cookingPot,
      ),
      ScreenConfig(
        appScreen: AppScreen.analytics,
        builder: (_) => const AnalyticsPicposScreen(),
        label: tr('التحليلات'),
        icon: PhosphorIconsBold.chartPie,
      ),
      ScreenConfig(
        appScreen: AppScreen.hr,
        builder: (_) => SecurityScreenGate(
          settingKey: 'hr_access_password',
          title: tr('شؤون الموظفين'),
          child: const HRScreen(),
        ),
        label: tr('الحضور والرواتب'),
        icon: PhosphorIconsBold.users,
      ),
      ScreenConfig(
        appScreen: AppScreen.hrEmployees,
        builder: (_) => SecurityScreenGate(
          settingKey: 'hr_access_password',
          title: tr('شؤون الموظفين'),
          child: const HrEmployeesPicPosScreen(),
        ),
        label: tr('سجل الموظفين'),
        icon: PhosphorIconsBold.identificationCard,
      ),
      ScreenConfig(
        appScreen: AppScreen.hrOrganization,
        builder: (_) => SecurityScreenGate(
          settingKey: 'hr_access_password',
          title: tr('شؤون الموظفين'),
          child: const HrOrganizationPicPosScreen(),
        ),
        label: tr('الأقسام والمسميات الوظيفية'),
        icon: PhosphorIconsBold.treeStructure,
      ),
      ScreenConfig(
        appScreen: AppScreen.hrAttendance,
        builder: (_) => SecurityScreenGate(
          settingKey: 'hr_access_password',
          title: tr('شؤون الموظفين'),
          child: const HrAttendancePicPosScreen(),
        ),
        label: tr('الحضور والانصراف'),
        icon: PhosphorIconsBold.fingerprint,
      ),
      ScreenConfig(
        appScreen: AppScreen.hrLeave,
        builder: (_) => SecurityScreenGate(
          settingKey: 'hr_access_password',
          title: tr('شؤون الموظفين'),
          child: const HrLeavePicPosScreen(),
        ),
        label: tr('الإجازات'),
        icon: PhosphorIconsBold.airplaneTilt,
      ),
      ScreenConfig(
        appScreen: AppScreen.hrShifts,
        builder: (_) => SecurityScreenGate(
          settingKey: 'hr_access_password',
          title: tr('شؤون الموظفين'),
          child: const HrShiftsPicPosScreen(),
        ),
        label: tr('الورديات'),
        icon: PhosphorIconsBold.clockClockwise,
      ),
      ScreenConfig(
        appScreen: AppScreen.hrPayroll,
        builder: (_) => SecurityScreenGate(
          settingKey: 'hr_access_password',
          title: tr('شؤون الموظفين'),
          child: const HrPayrollPicPosScreen(),
        ),
        label: tr('الرواتب'),
        icon: PhosphorIconsBold.money,
      ),
      ScreenConfig(
        appScreen: AppScreen.hrAdvances,
        builder: (_) => SecurityScreenGate(
          settingKey: 'hr_access_password',
          title: tr('شؤون الموظفين'),
          child: const HrAdvancesPicPosScreen(),
        ),
        label: tr('السلف والجزاءات'),
        icon: PhosphorIconsBold.handCoins,
      ),
      ScreenConfig(
        appScreen: AppScreen.hrCommissions,
        builder: (_) => SecurityScreenGate(
          settingKey: 'hr_access_password',
          title: tr('شؤون الموظفين'),
          child: const HrCommissionsPicPosScreen(),
        ),
        label: tr('عمولات المندوبين'),
        icon: PhosphorIconsBold.percent,
      ),
      ScreenConfig(
        appScreen: AppScreen.salesInvoices,
        builder: (_) => const SalesInvoicesPicposScreen(),
        label: tr('فواتير المبيعات'),
        icon: PhosphorIconsBold.fileText,
      ),
      // S4.1 — مدخلا «فاتورة مبيعات/مشتريات» يفتحان نموذجَ الإنشاء القائم
      // (PicPos وحدَها: لا مدخلَ لهما ولا نطاقَ في UralCash).
      ScreenConfig(
        appScreen: AppScreen.salesInvoiceCreate,
        builder: (_) => const SalesInvoiceCreatePage(),
        label: tr('فاتورة مبيعات'),
        icon: PhosphorIconsBold.filePlus,
      ),
      ScreenConfig(
        appScreen: AppScreen.purchaseInvoiceCreate,
        builder: (_) => const PurchaseInvoiceCreatePage(),
        label: tr('فاتورة مشتريات'),
        icon: PhosphorIconsBold.filePlus,
      ),
      ScreenConfig(
        appScreen: AppScreen.quotations,
        builder: (_) => const QuotationsPicposScreen(),
        label: tr('عروض الأسعار'),
        icon: PhosphorIconsBold.fileText,
      ),
      ScreenConfig(
        appScreen: AppScreen.activityLog,
        builder: (_) => const ActivityLogPicposScreen(),
        label: tr('سجل العمليات'),
        icon: PhosphorIconsBold.clipboardText,
      ),
      ScreenConfig(
        appScreen: AppScreen.inventoryBonds,
        builder: (_) => const InventoryBondsPicposScreen(),
        label: tr('سند إدخال'),
        icon: PhosphorIconsBold.arrowCircleDown,
      ),
      ScreenConfig(
        appScreen: AppScreen.inventoryIssueBond,
        builder: (_) => const InventoryBondsPicposScreen(isIssue: true),
        label: tr('سند إخراج'),
        icon: PhosphorIconsBold.arrowCircleUp,
      ),
      ScreenConfig(
        appScreen: AppScreen.priceLists,
        builder: (_) => const PriceListsPicPosScreen(),
        label: tr('قوائم الأسعار'),
        icon: PhosphorIconsBold.currencyCircleDollar,
      ),
      ScreenConfig(
        appScreen: AppScreen.itemCard,
        builder: (_) => const ItemCardPicposScreen(),
        label: tr('بطاقة الصنف'),
        icon: PhosphorIconsBold.identificationCard,
      ),
      ScreenConfig(
        appScreen: AppScreen.warehousesLocations,
        builder: (_) => const WarehousesLocationsPicposScreen(),
        label: tr('إدارة المستودعات والمواقع'),
        icon: PhosphorIconsBold.mapPin,
      ),
      ScreenConfig(
        appScreen: AppScreen.warehouseCard,
        builder: (_) => const WarehouseCardPicposScreen(),
        label: tr('بطاقة المستودع'),
        icon: PhosphorIconsBold.buildings,
      ),
      ScreenConfig(
        appScreen: AppScreen.stockTransfer,
        builder: (_) => const StockTransferPicposScreen(),
        label: tr('سند تحويل اصناف'),
        icon: PhosphorIconsBold.arrowsLeftRight,
      ),
      ScreenConfig(
        appScreen: AppScreen.stockRequisitions,
        builder: (_) => const StockRequisitionsScreen(),
        label: tr('طلبات الصرف'),
        icon: PhosphorIconsBold.truck,
      ),
      ScreenConfig(
        appScreen: AppScreen.scalePlu,
        builder: (_) => const ScalePluPicposScreen(),
        label: tr('ميزان التسعير'),
        icon: PhosphorIconsBold.scales,
      ),
      ScreenConfig(
        appScreen: AppScreen.eInvoice,
        // المفتاحُ الرئيسيّ مطفأ ⇒ تُخفى قوائمُ الإرسال والمتابعة (بيانٌ بالسبب).
        // حارسُ الكتالوج (picpos_permission_parity_test) يطلب الحرفيَّ
        // «const EInvoicingPicposScreen(» فيبقى `const` على الابن.
        builder: (_) =>
            // ignore: prefer_const_constructors
            EInvoiceGateScope(child: const EInvoicingPicposScreen()),
        label: tr('الفوترة الإلكترونية'),
        icon: PhosphorIconsBold.invoice,
      ),
      ScreenConfig(
        appScreen: AppScreen.loyalty,
        builder: (_) => const LoyaltyScreen(),
        label: tr('نقاط العملاء'),
        icon: PhosphorIconsBold.trophy,
      ),
      ScreenConfig(
        appScreen: AppScreen.distribution,
        builder: (_) => const DistributionPicposScreen(),
        label: tr('التوزيع'),
        icon: PhosphorIconsBold.truck,
      ),
      ScreenConfig(
        appScreen: AppScreen.manufacturing,
        builder: (_) => const ManufacturingPicposScreen(),
        label: tr('التصنيع'),
        icon: PhosphorIconsBold.factory,
      ),
      ScreenConfig(
        appScreen: AppScreen.operationalExpenses,
        builder: (_) => const OpexPicposScreen(),
        label: tr('المصروفات التشغيلية'),
        icon: PhosphorIconsBold.coins,
      ),
      ScreenConfig(
        appScreen: AppScreen.chartOfAccounts,
        builder: (_) => SecurityScreenGate(
          settingKey: 'accounting_access_password',
          title: tr('دليل الحسابات'),
          child: const ChartOfAccountsPicPosScreen(),
        ),
        label: tr('دليل الحسابات'),
        icon: PhosphorIconsBold.treeStructure,
      ),
      ScreenConfig(
        appScreen: AppScreen.fiscalYear,
        builder: (_) => const FiscalYearScreen(),
        label: tr('السنوات المالية'),
        icon: PhosphorIconsBold.calendar,
      ),
      ScreenConfig(
        appScreen: AppScreen.stockMovements,
        builder: (_) => const StockMovementsScreen(),
        label: tr('حركة المخزون'),
        icon: PhosphorIconsBold.arrowsDownUp,
      ),
      ScreenConfig(
        appScreen: AppScreen.purchaseOrders,
        builder: (_) => const PurchaseOrdersScreen(),
        label: tr('أوامر الشراء'),
        icon: PhosphorIconsBold.clipboardText,
      ),
      ScreenConfig(
        appScreen: AppScreen.accountMapping,
        builder: (_) => const AccountMappingPicPosScreen(),
        label: tr('ربط الحسابات'),
        icon: PhosphorIconsBold.link,
      ),
      ScreenConfig(
        appScreen: AppScreen.journalEntries,
        builder: (_) => SecurityScreenGate(
          settingKey: 'accounting_access_password',
          title: journalEntriesScreenLabel,
          child: const JournalEntriesPicPosScreen(),
        ),
        label: journalEntriesScreenLabel,
        icon: PhosphorIconsBold.notebook,
      ),
      ScreenConfig(
        appScreen: AppScreen.costCenters,
        builder: (_) => const CostCentersPicPosScreen(),
        label: tr('مراكز التكلفة'),
        icon: PhosphorIconsBold.treeStructure,
      ),
      ScreenConfig(
        appScreen: AppScreen.commercialPapers,
        builder: (_) => const ChequesPicposScreen(),
        label: chequesScreenLabel,
        icon: PhosphorIconsBold.receipt,
      ),
      ScreenConfig(
        appScreen: AppScreen.fixedAssets,
        builder: (_) => const FixedAssetsPicposScreen(),
        label: tr('الأصول الثابتة'),
        icon: PhosphorIconsBold.buildings,
      ),
      // S3.1 — مدخلان تحت رأس «الأصول الثابتة» يفتحان الشاشة 35 على تبويبَيهما
      // (PicPos وحدَها: لا مدخلَ لهما ولا نطاقَ في UralCash).
      ScreenConfig(
        appScreen: AppScreen.fixedAssetsDepreciation,
        builder: (_) => const FixedAssetsPicposScreen(initialTab: 1),
        label: tr('الإهلاك الدوري'),
        icon: PhosphorIconsBold.arrowDownRight,
      ),
      ScreenConfig(
        appScreen: AppScreen.fixedAssetsDisposals,
        builder: (_) => const FixedAssetsPicposScreen(initialTab: 2),
        label: tr('الاستبعاد والبيع'),
        icon: PhosphorIconsBold.trash,
      ),
      ScreenConfig(
        appScreen: AppScreen.generalLedger,
        builder: (_) => SecurityScreenGate(
          settingKey: 'accounting_access_password',
          title: tr('دفتر الأستاذ'),
          child: const GeneralLedgerPicPosScreen(),
        ),
        label: tr('دفتر الأستاذ'),
        icon: PhosphorIconsBold.book,
      ),
      ScreenConfig(
        appScreen: AppScreen.salesOrders,
        builder: (_) => const SalesOrdersScreen(),
        label: tr('طلبات البيع'),
        icon: PhosphorIconsBold.fileText,
      ),
      ScreenConfig(
        appScreen: AppScreen.branchPerformance,
        builder: (_) => const BranchPerformanceScreen(),
        label: tr('أداء الفروع'),
        icon: PhosphorIconsBold.chartBar,
      ),
      ScreenConfig(
        appScreen: AppScreen.helpCenter,
        builder: (_) => const HelpCenterScreen(),
        label: tr('مركز المساعدة'),
        icon: PhosphorIconsBold.question,
      ),
      ScreenConfig(
        appScreen: AppScreen.landedCost,
        builder: (_) => const LandedCostPicposScreen(),
        label: tr('التكاليف المحملة'),
        icon: PhosphorIconsBold.money,
      ),
      ScreenConfig(
        appScreen: AppScreen.cycleCounting,
        builder: (_) => const CycleCountPicposScreen(),
        label: tr('الجرد الدوري'),
        icon: PhosphorIconsBold.listChecks,
      ),
      ScreenConfig(
        appScreen: AppScreen.reportBuilder,
        builder: (_) => SecurityScreenGate(
          settingKey: 'reports_access_password',
          title: tr('التقارير'),
          child: const ReportsCenterScreen.designer(),
        ),
        label: tr('اعداد وتصميم التقارير'),
        icon: PhosphorIconsBold.chartBar,
      ),
      ScreenConfig(
        appScreen: AppScreen.salesReturns,
        builder: (_) => const SalesReturnRecordsPicPosScreen(),
        label: tr('مرتجع المبيعات'),
        icon: PhosphorIconsBold.arrowUUpLeft,
      ),
      ScreenConfig(
        appScreen: AppScreen.purchaseReturns,
        builder: (_) => const PurchaseReturnRecordsPicPosScreen(),
        label: tr('مرتجع المشتريات'),
        icon: PhosphorIconsBold.arrowUUpLeft,
      ),
      ScreenConfig(
        appScreen: AppScreen.shiftClose,
        builder: (_) => const ShiftClosePicposScreen(),
        label: tr('إغلاق الوردية'),
        icon: PhosphorIconsBold.lockKey,
      ),
      ScreenConfig(
        appScreen: AppScreen.financialStatements,
        builder: (_) => const FinancialStatementsPicPosScreen(),
        label: tr('القوائم المالية'),
        icon: PhosphorIconsBold.scales,
      ),
      ScreenConfig(
        appScreen: AppScreen.financialIndicators,
        builder: (_) => const FinancialIndicatorsPicPosScreen(),
        label: tr('المؤشرات والنسب المالية'),
        icon: PhosphorIconsBold.chartLineUp,
      ),
      ScreenConfig(
        appScreen: AppScreen.financePerformance,
        builder: (_) => const FinancePerformancePicposScreen(),
        label: tr('الأداء المالي'),
        icon: PhosphorIconsBold.chartLineUp,
      ),
      ScreenConfig(
        appScreen: AppScreen.bankReconciliation,
        builder: (_) => const BankReconciliationPicposScreen(),
        label: tr('المطابقة البنكية'),
        icon: PhosphorIconsBold.bank,
      ),
      ScreenConfig(
        appScreen: AppScreen.trialBalance,
        builder: (_) => const FinancialStatementsPicPosScreen(
          view: FinancialStatementsView.trialBalance,
        ),
        label: tr('ميزان المراجعة'),
        icon: PhosphorIconsBold.scales,
      ),
      ScreenConfig(
        appScreen: AppScreen.journalTemplates,
        builder: (_) => const JournalTemplatesPicPosScreen(),
        label: tr('قوالب القيود'),
        icon: PhosphorIconsBold.stack,
      ),
      ScreenConfig(
        appScreen: AppScreen.templateResolution,
        builder: (_) => const TemplateResolutionPicposScreen(),
        label: tr('حسم القوالب'),
        icon: PhosphorIconsBold.gitFork,
      ),
      ScreenConfig(
        appScreen: AppScreen.assetCategories,
        builder: (_) => const AssetCategoriesPicposScreen(),
        label: tr('فئات الأصول'),
        icon: PhosphorIconsBold.folders,
      ),
      ScreenConfig(
        appScreen: AppScreen.assetLocations,
        builder: (_) => const AssetLocationsPicposScreen(),
        label: tr('التوزيع والمواقع'),
        icon: PhosphorIconsBold.mapPin,
      ),
      ScreenConfig(
        appScreen: AppScreen.journalVoucher,
        builder: (_) => const JournalVoucherPicposScreen(),
        label: tr('سند قيد'),
        icon: PhosphorIconsBold.notePencil,
      ),
      ScreenConfig(
        appScreen: AppScreen.receiptVoucher,
        builder: (_) => const VoucherRecordsPicPosScreen(
          direction: VoucherDirection.receipt,
        ),
        label: tr('سند قبض'),
        icon: PhosphorIconsBold.arrowCircleDown,
      ),
      ScreenConfig(
        appScreen: AppScreen.paymentVoucher,
        builder: (_) => const VoucherRecordsPicPosScreen(
          direction: VoucherDirection.payment,
        ),
        label: tr('سند صرف'),
        icon: PhosphorIconsBold.arrowCircleUp,
      ),
      ScreenConfig(
        appScreen: AppScreen.chequeBooks,
        builder: (_) => const ChequeBooksPicposScreen(),
        label: tr('دفتر الشيكات'),
        icon: PhosphorIconsBold.checkSquareOffset,
      ),
      ScreenConfig(
        appScreen: AppScreen.importPurchases,
        builder: (_) => const ImportPurchasesPicposScreen(),
        label: tr('المشتريات الخارجية'),
        icon: PhosphorIconsBold.globeHemisphereEast,
      ),
      ScreenConfig(
        appScreen: AppScreen.floorPlanDesigner,
        builder: (_) => const FloorPlanDesignerPicposScreen(),
        label: tr('مصمم القاعة'),
        icon: PhosphorIconsBold.squaresFour,
      ),
      ScreenConfig(
        appScreen: AppScreen.syncConflicts,
        builder: (_) => const SyncConflictsScreen(),
        label: tr('تعارضات المزامنة'),
        icon: PhosphorIconsBold.arrowsClockwise,
      ),
      ScreenConfig(
        appScreen: AppScreen.auditDashboard,
        builder: (_) => const AuditDashboardScreen(),
        label: tr('لوحة التدقيق'),
        icon: PhosphorIconsBold.shieldCheck,
      ),
    ];
  }
}
