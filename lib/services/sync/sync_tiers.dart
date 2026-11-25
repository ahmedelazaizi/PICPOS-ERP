import '../../data/database/database.dart';
import 'strategies/account_mapping_sync_strategy.dart';
import 'strategies/account_sync_strategy.dart';
import 'strategies/accounting_period_sync_strategy.dart';
import 'strategies/branch_sync_strategy.dart';
import 'strategies/category_sync_strategy.dart';
import 'strategies/commercial_paper_sync_strategy.dart';
import 'strategies/cost_center_sync_strategy.dart';
import 'strategies/document_sequence_sync_strategy.dart';
import 'strategies/fiscal_year_sync_strategy.dart';
import 'strategies/inventory_balance_sync_strategy.dart';
import 'strategies/journal_sync_strategy.dart';
import 'strategies/offers_sync_strategy.dart';
import 'strategies/party_follow_up_sync_strategy.dart';
import 'strategies/party_sync_strategy.dart';
import 'strategies/payment_allocation_sync_strategy.dart';
import 'strategies/payment_sync_strategy.dart';
import 'strategies/permission_sync_strategy.dart';
import 'strategies/pos_terminal_sync_strategy.dart';
import 'strategies/product_barcode_sync_strategy.dart';
import 'strategies/product_batch_sync_strategy.dart';
import 'strategies/product_sync_strategy.dart';
import 'strategies/product_unit_sync_strategy.dart';
import 'strategies/purchase_order_sync_strategy.dart';
import 'strategies/purchase_sync_strategy.dart';
import 'strategies/region_sync_strategy.dart';
import 'strategies/role_permission_sync_strategy.dart';
import 'strategies/role_sync_strategy.dart';
import 'strategies/safe_sync_strategy.dart';
import 'strategies/safe_transaction_sync_strategy.dart';
import 'strategies/sale_bom_consumption_sync_strategy.dart';
import 'strategies/sales_held_order_items_sync_strategy.dart';
import 'strategies/sales_held_orders_sync_strategy.dart';
import 'strategies/sales_sync_strategy.dart';
import 'strategies/setting_sync_strategy.dart';
import 'strategies/shift_sync_strategy.dart';
import 'strategies/stock_movement_sync_strategy.dart';
import 'strategies/supplier_claim_sync_strategy.dart';
import 'strategies/unit_sync_strategy.dart';
import 'strategies/user_branch_access_sync_strategy.dart';
import 'strategies/user_region_access_sync_strategy.dart';
import 'strategies/user_sync_strategy.dart';
import 'strategies/user_warehouse_access_sync_strategy.dart';
import 'strategies/warehouse_sync_strategy.dart';
import 'sync_strategy.dart';

/// The full-sync registry grouped by FK-dependency tier (H-1 FIX).
///
/// A tier runs in parallel (`Future.wait`) and the next tier starts only when
/// it is done. Hence **a table and the parent it references (the client
/// enforces FKs) must NEVER share a tier**: whichever HTTP answer arrives first
/// would be written first (DEFECT-100: accounting_periods → fiscal_years,
/// warehouses/safes → branches, product_barcodes/units → products failed with
/// SqliteException 787 under load). The LAST tier is the transactional one
/// (skipped on a paired client unless it pulls transactions).
List<List<SyncStrategy>> buildSyncTiers(AppDatabase localDb) => [
      // ── Tier 0: No FK dependencies ──
      [
        RegionSyncStrategy(localDb),
        CostCenterSyncStrategy(localDb),
        AccountSyncStrategy(localDb),
        CategorySyncStrategy(localDb),
        UnitSyncStrategy(localDb),
        SettingSyncStrategy(localDb),
        RoleSyncStrategy(localDb),
        PermissionSyncStrategy(localDb),
        FiscalYearSyncStrategy(localDb),
        DocumentSequenceSyncStrategy(localDb),
      ],
      // ── Tier 1: Depend on Tier 0 only ──
      [
        BranchSyncStrategy(localDb), // → Regions, CostCenters
        AccountingPeriodSyncStrategy(localDb), // → FiscalYears
        RolePermissionSyncStrategy(localDb), // → Roles, Permissions
        UserSyncStrategy(localDb), // → Roles
        AccountMappingSyncStrategy(localDb), // → Accounts
        PartySyncStrategy(localDb), // → Accounts
      ],
      // ── Tier 2: Depend on Tier 1 ──
      [
        WarehouseSyncStrategy(localDb), // → Branches
        SafeSyncStrategy(localDb), // → Branches, Accounts, CostCenters
        PosTerminalSyncStrategy(localDb), // → Branches  (T012c, FR-034)
        UserBranchAccessSyncStrategy(localDb), // → Users, Branches
        UserRegionAccessSyncStrategy(localDb), // → Users, Regions
      ],
      // ── Tier 3: Depend on Tier 2 ──
      [
        ProductSyncStrategy(localDb), // → Categories, Units, Warehouses
        UserWarehouseAccessSyncStrategy(localDb), // → Users, Warehouses
      ],
      // ── Tier 4: Depend on Tier 3 ──
      [
        ProductBarcodeSyncStrategy(localDb), // → Products
        ProductUnitSyncStrategy(localDb), // → Products
        ProductBatchSyncStrategy(localDb), // → Products, Warehouses
        OffersSyncStrategy(localDb), // → Products
      ],
      // ── Tier 5 (last): Transactional data ──
      [
        ShiftSyncStrategy(localDb),
        SalesSyncStrategy(localDb),
        PurchaseSyncStrategy(localDb),
        JournalSyncStrategy(localDb),
        SafeTransactionSyncStrategy(localDb),
        StockMovementSyncStrategy(localDb),
        InventoryBalanceSyncStrategy(localDb),
        CommercialPaperSyncStrategy(localDb),
        SalesHeldOrdersSyncStrategy(localDb),
        SalesHeldOrderItemsSyncStrategy(localDb),
        PaymentSyncStrategy(localDb), // → Parties, Safes
        PaymentAllocationSyncStrategy(localDb), // → Payments
        // v201 §5-ج: SalesOrderSyncStrategy سقطت — الطلب دلتا فقط كالعرض
        // (deltaOnlyTables)، فأعمدته الجديدة تصل من أول سحب كامل.
        PurchaseOrderSyncStrategy(localDb), // → Parties, Products, Warehouses
        // T012b: server-authored consumption log for auto-deplete sales.
        SaleBomConsumptionSyncStrategy(localDb),
        // v165 — follow-up logs of `parties` (synced in an earlier tier).
        // Scoped like their parent but NOT in `_branchScopedFullSyncEndpoints`
        // (those are transactions the server zeroes tokenless).
        PartyFollowUpSyncStrategy(localDb), // → Parties
        SupplierClaimSyncStrategy(localDb), // → Parties
      ],
    ];
