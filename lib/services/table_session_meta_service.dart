// بياناتُ رأس الطلب على الرئيسي والمستقلّ: عددُ الضيوف والعميل. لا أثرَ لها على
// المبالغ. على الفرعي `RemoteTableSessionMetaService`.
import 'package:drift/drift.dart';

import '../core/i18n/tr.dart';
import '../data/database/database.dart';
import '../domain/models/table_status.dart';
import 'table_session_service.dart';
import 'tables_net/table_locks.dart';

/// أطولُ اسمٍ نصّيٍّ لعميل الطلب.
const int kMaxTableCustomerName = 120;

class TableSessionMetaService {
  TableSessionMetaService(this._db);

  final AppDatabase _db;

  /// تجاوزُ سعة الطاولة مقبولٌ هنا: التنبيهُ والموافقةُ على الشاشة.
  Future<void> setGuestCount({
    required int orderId,
    required int guestCount,
    required int? userId,
    required String userName,
  }) async {
    if (guestCount < 1) {
      throw TableTransitionException(tr('عدد الضيوف واحد على الأقل.'));
    }
    await _db.transaction(() async {
      final order = await _live(orderId);
      if (order.guestCount == guestCount) return;
      await _write(orderId, TableOrdersCompanion(guestCount: Value(guestCount)));
      await _db.logActivity(
        userId: userId,
        userName: userName,
        action: 'table_guests',
        entityType: 'table',
        entityId: order.tableId,
        description: 'عدد ضيوف الطلب #$orderId',
        oldValue: '${order.guestCount}',
        newValue: '$guestCount',
      );
    });
  }

  /// عميلُ الطلب: مسجَّلٌ ([customerId])، أو اسمٌ يُطبع فقط ([customerName]) بلا
  /// طرفٍ ولا ذمّة، أو لا هذا ولا ذاك (عميلٌ نقديّ).
  Future<void> setCustomer({
    required int orderId,
    int? customerId,
    String? customerName,
    required int? userId,
    required String userName,
  }) async {
    final typed = customerId == null ? customerName?.trim() ?? '' : '';
    if (typed.length > kMaxTableCustomerName) {
      throw TableTransitionException(tr('اسم العميل طويل.'));
    }
    await _db.transaction(() async {
      final order = await _live(orderId);
      final party = customerId == null ? null : await _customer(customerId);
      final name = typed.isEmpty ? null : typed;
      if (order.customerId == customerId && order.customerName == name) return;
      await _write(
          orderId,
          TableOrdersCompanion(
              customerId: Value(customerId), customerName: Value(name)));
      await _db.logActivity(
        userId: userId,
        userName: userName,
        action: 'table_customer',
        entityType: 'table',
        entityId: order.tableId,
        description: 'عميل الطلب #$orderId',
        oldValue: order.customerName ??
            (order.customerId == null ? null : '#${order.customerId}'),
        newValue: party?.name ?? name,
      );
    });
  }

  Future<TableOrder> _live(int orderId) async {
    final order = await _db.lockTableOrder(orderId);
    if (!kLiveTableOrderStatuses.contains(order.status)) {
      throw TableTransitionException(
          tr('أُغلق هذا الطلب أو أُلغي من جهاز آخر.'));
    }
    return order;
  }

  Future<Party> _customer(int id) async {
    final party = await (_db.select(_db.parties)
          ..where((p) => p.id.equals(id) & p.deletedAt.isNull()))
        .getSingleOrNull();
    if (party == null || !party.isCustomer) {
      throw TableTransitionException(tr('هذا العميل غير موجود.'));
    }
    return party;
  }

  Future<void> _write(int orderId, TableOrdersCompanion change) =>
      (_db.update(_db.tableOrders)..where((o) => o.id.equals(orderId)))
          .write(change);
}
