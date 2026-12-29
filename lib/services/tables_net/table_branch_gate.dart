// عزلُ الفروع في الطاولات: مستخدمُ فرعٍ لا يرى طاولاتِ فرعٍ آخر ولا يعمل عليها.
//
// لا عمودَ فرعٍ في جداول الطاولات. فرعُ القاعة يُقرأ مما فوترته طاولاتُها، وفرعُ
// الطلب من قاعته ثم من فرع من فتحه (`TablesDao.tableBranches`). وما لا تقول
// البياناتُ فرعَه لا يُحجب: قاعةٌ لم تُفوتَر بعد، وقاعةٌ يفوتر عليها فرعان.
import 'package:drift/drift.dart' show BooleanExpressionOperators;

import '../../core/i18n/tr.dart';
import '../../data/database/database.dart';
import 'table_wire.dart';

class TableBranchGate {
  TableBranchGate(this._db);

  final AppDatabase _db;

  /// فروعُ [userId]؛ `null` بلا حصر (المدير، ومن لم يُسنَد إليه فرع).
  Future<Set<int>?> _allowed(int userId) async {
    final ids = await _db.getUserAccessibleBranchIds(userId);
    return ids.isEmpty ? null : ids.toSet();
  }

  static bool _foreign(Set<int> allowed, Set<int>? branches) =>
      branches != null &&
      branches.length == 1 &&
      !allowed.contains(branches.single);

  static TableApiException _denied() => TableApiException(
      TableErrorCode.permissionDenied,
      serverMessage: tr('هذه الطاولة تخص فرعاً آخر.'));

  Future<void> requireOrders(int userId, Iterable<TableOrder> orders) async {
    final allowed = await _allowed(userId);
    if (allowed == null || orders.isEmpty) return;
    final branches = await _db.tableOrderBranches(orders);
    if (branches.values.any((b) => !allowed.contains(b))) throw _denied();
  }

  /// يرمي `permission_denied` إن مسّ [command] طاولةً أو طلباً لفرعٍ آخر. وما لا
  /// يوجد يتركه للمنفّذ (`table_target_not_found`).
  Future<void> requireCommand(int userId, TableCommand command) async {
    final allowed = await _allowed(userId);
    if (allowed == null) return;
    final tableGids = <String>{};
    final orderGids = <String>{};
    final orderIds = <int>{};
    final tableIds = <int>{};
    switch (command) {
      case TableTargetCommand(:final tableGid):
        tableGids.add(tableGid);
      case TableOrderCommand(:final orderGid):
        orderGids.add(orderGid);
        if (command is TransferOrderCommand) tableGids.add(command.toTableGid);
        if (command is MergeOrdersCommand) orderGids.add(command.targetOrderGid);
      case TablePaymentCommand(:final paymentGid):
        orderIds.addAll(await _ordersOfPayment(paymentGid));
      case TableWorkOrderCommand(:final workOrderGid):
        for (final w in await (_db.select(_db.workOrders)
              ..where((w) => w.globalId.equals(workOrderGid)))
            .get()) {
          orderIds.addAll({?w.tableOrderId});
        }
      case TableBookingCommand(:final bookingGid):
        for (final b in await (_db.select(_db.tableBookings)
              ..where((b) => b.globalId.equals(bookingGid)))
            .get()) {
          tableIds.add(b.tableId);
        }
    }
    if (tableGids.isNotEmpty) {
      for (final t in await (_db.select(_db.restaurantTables)
            ..where((t) => t.globalId.isIn(tableGids)))
          .get()) {
        tableIds.add(t.id);
      }
    }
    if (tableIds.isNotEmpty) {
      final halls = await _db.tableBranches();
      if (tableIds.any((id) => _foreign(allowed, halls[id]))) throw _denied();
    }
    await requireOrders(
        userId,
        await (_db.select(_db.tableOrders)
              ..where((o) => o.globalId.isIn(orderGids) | o.id.isIn(orderIds)))
            .get());
  }

  Future<void> requirePayments(int userId, List<String> paymentGids) async {
    final ids = {for (final g in paymentGids) ...await _ordersOfPayment(g)};
    await requireOrders(
        userId,
        await (_db.select(_db.tableOrders)..where((o) => o.id.isIn(ids)))
            .get());
  }

  Future<Set<int>> _ordersOfPayment(String gid) async => {
        for (final p in await (_db.select(_db.tableOrderPayments)
              ..where((p) => p.globalId.equals(gid)))
            .get())
          p.tableOrderId,
      };

  /// [all] بلا طاولات الفروع الأخرى وطلباتِها، ولا أقسامٍ كلُّ طاولاتها لغيره.
  Future<TableLiveSnapshot> visible(int userId, TableLiveSnapshot all) async {
    final allowed = await _allowed(userId);
    if (allowed == null) return all;
    final halls = await _db.tableBranches();
    final orders = await _db.tableOrderBranches(
        await (_db.select(_db.tableOrders)
              ..where((o) => o.id.isIn([for (final o in all.orders) o.id])))
            .get());
    final tables = [
      for (final t in all.tables)
        if (!_foreign(allowed, halls[t.id])) t,
    ];
    final had = {for (final t in all.tables) ?t.sectionGid};
    final kept = {for (final t in tables) ?t.sectionGid};
    return TableLiveSnapshot(
      serverTime: all.serverTime,
      sections: [
        for (final s in all.sections)
          if (kept.contains(s.gid) || !had.contains(s.gid)) s,
      ],
      tables: tables,
      orders: [
        for (final o in all.orders)
          if (orders[o.id] == null || allowed.contains(orders[o.id])) o,
      ],
    );
  }
}
