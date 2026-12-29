// DEFECT-026 — service-layer gates for two oversized classes whose files sit at
// their size-ratchet ceiling: the gate lives in a subclass built by the
// providers, so every UI/service consumer gets it without growing the originals.
import '../core/permissions/permission_codes.dart';
import '../data/database/database.dart';
import '../data/database/sync_interceptor.dart';
import '../data/repositories/returns_repository_impl.dart';
import 'accounting_service.dart';
import 'table_session_service.dart';

/// 	ables_cancel on [TableSessionService.cancelOrder] (a manager approval
/// collected by the UI counts via the ledger; no signed-in user = system).
class GuardedTableSessionService extends TableSessionService {
  // ignore: use_super_parameters
  GuardedTableSessionService(AppDatabase db)
      : _gateDb = db,
        super(db);
  final AppDatabase _gateDb;

  @override
  Future<void> cancelOrder({
    required int tableId,
    required int? userId,
    required String userName,
    String? reason,
  }) async {
    await _gateDb.permissionEnforcer.requireAmbient(
      ambientUserId: userId ?? SyncInterceptor.currentUserId,
      code: PermissionCodes.tablesCancel,
      what: 'إلغاء طلب الطاولة',
    );
    return super.cancelOrder(
        tableId: tableId, userId: userId, userName: userName, reason: reason);
  }
}

/// sales_return_delete on [ReturnsRepositoryImpl.cancelSalesReturn]; the actor
/// is the explicit userId (strict), with the manager-approval ledger honoured.
class GuardedReturnsRepository extends ReturnsRepositoryImpl {
  // ignore: use_super_parameters
  GuardedReturnsRepository(AppDatabase db, AccountingService accounting)
      : _gateDb = db,
        super(db, accounting);
  final AppDatabase _gateDb;

  @override
  Future<void> cancelSalesReturn({
    required SalesInvoiceData invoice,
    required int userId,
    required String userName,
    String? reason,
  }) async {
    await _gateDb.permissionEnforcer.requireCode(
      userId: userId,
      code: PermissionCodes.salesReturnDelete,
      what: 'إلغاء مرتجع مبيعات',
    );
    return super.cancelSalesReturn(
        invoice: invoice, userId: userId, userName: userName, reason: reason);
  }
}
