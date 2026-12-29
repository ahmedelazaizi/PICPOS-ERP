// منفّذُ أوامر الطاولات على الرئيسي.
//
// القواعدُ والحراسُ والسجلُّ في `TableSessionService`؛ وهنا ما يخصّ السلك:
// المعرّفُ العامّ ← الصفّ، والقفلُ على كلِّ ما يمسّه الأمرُ دفعةً، ومفتاحُ
// التكرار ([TableCommandRunner])، ولقطةُ ما تغيّر.
//
// ⚠️ لا يفحص صلاحيةً: المسارُ يفحص `TableOp.permission` قبل النداء.
import 'package:drift/drift.dart';

import '../../core/i18n/tr.dart';
import '../../data/database/database.dart';
import '../../domain/models/default_tax_rate.dart';
import '../../domain/models/table_status.dart';
import '../table_booking_service.dart';
import '../table_kitchen_dispatch.dart';
import '../table_session_meta_service.dart';
import '../table_session_service.dart';
import 'table_command_runner.dart';
import 'table_hold_info.dart';
import 'table_locks.dart';
import 'table_views.dart';
import 'table_wire.dart';

part 'table_booking_commands.dart';
part 'table_session_meta_commands.dart';

/// ما مسّه أمر: تُبنى منه لقطةُ النتيجة.
class _Touched {
  const _Touched(this.orders,
      {this.subject, this.mergeDiscount, this.tables = const {}});

  /// معرّفاتُ الطلبات المتغيّرة. طاولاتُها تُضاف إلى النتيجة.
  final Set<int> orders;

  /// الطلبُ المقصودُ (`TableCommandResult.orderGid`).
  final int? subject;
  final MergeDiscountPlan? mergeDiscount;

  /// طاولاتٌ تغيّر عرضُها ولا طلبَ يدلّ عليها.
  final Set<int> tables;
}

class TableCommandService implements TableCommandsApi {
  TableCommandService(
    this._db, {
    void Function(List<String> tables)? onCommitted,
  })  : _session = TableSessionService(_db),
        _runner = TableCommandRunner(_db, onCommitted: onCommitted);

  final AppDatabase _db;
  final TableSessionService _session;
  final TableCommandRunner _runner;
  late final TableViewLoader _views = TableViewLoader(_db, _session);

  @override
  Future<TableLiveSnapshot> live(
    TableActor actor, {
    List<String> alsoOrderGids = const [],
  }) async {
    final wanted = await (_db.select(_db.tableOrders)
          ..where((o) =>
              o.status.isIn(kLiveTableOrderStatuses) |
              o.globalId.isIn(alsoOrderGids)))
        .get();
    return TableLiveSnapshot(
      serverTime: DateTime.now(),
      sections: await _views.sections(),
      tables: await _views.tables(),
      orders: await _views.orders([for (final o in wanted) o.id]),
    );
  }

  @override
  Future<TableCommandResult> open(TableActor actor, OpenTableCommand command) =>
      _run(command, () async {
        final table = await _table(command.tableGid);
        await _requireUser(command.waiterUserId);
        final taxRate = await readDefaultTaxFraction(_db.getSettingValue);
        if (!command.onPaidTable) {
          final opened = await _session.openTable(
            tableId: table.id,
            guestCount: command.guestCount,
            userId: actor.userId,
            userName: actor.userName,
            waiterId: command.waiterUserId,
            taxRate: taxRate,
          );
          return _Touched({opened}, subject: opened);
        }
        await _db.lockRestaurantTables([table.id]);
        final paid = await _db.getActiveOrderForTable(table.id);
        final opened = await _session.openNewOrderOnPaidTable(
          tableId: table.id,
          guestCount: command.guestCount,
          userId: actor.userId,
          userName: actor.userName,
          waiterId: command.waiterUserId,
          taxRate: taxRate,
        );
        return _Touched({?paid?.id, opened}, subject: opened);
      });

  @override
  Future<TableCommandResult> setStatus(
          TableActor actor, SetTableStatusCommand command) =>
      _run(command, () async {
        await _session.setTableStatus(
          tableId: (await _table(command.tableGid)).id,
          status: command.status,
          userId: actor.userId,
          userName: actor.userName,
        );
        return const _Touched({});
      }, tableGid: command.tableGid);

  @override
  Future<TableCommandResult> discardEmptyOrder(
          TableActor actor, DiscardEmptyOrderCommand command) =>
      _onLiveOrder(command, (order) async {
        await _requireNoPayment(order.id);
        if (order.paidAmount > 0) {
          throw TableTransitionException(tr('لا يُمسح طلب دُفع منه شيء.'));
        }
        final sent =
            await TableKitchenDispatch(_db).sentQuantities(order.id);
        if (sent.isNotEmpty) {
          throw TableTransitionException(
              tr('وصل المطبخَ شيء من هذا الطلب. ألغِه بدل مسحه.'));
        }
        await _db.clearTableOrderItems(order.id);
        await _session.cancelOrder(
          tableId: order.tableId,
          userId: actor.userId,
          userName: actor.userName,
        );
      });

  @override
  Future<TableCommandResult> setDiscount(
          TableActor actor, SetOrderDiscountCommand command) =>
      _onLiveOrder(command, (order) async {
        await _requireNoPayment(order.id);
        await _session.setOrderDiscount(
          orderId: order.id,
          type: command.type,
          value: command.value,
          userId: actor.userId,
          userName: actor.userName,
        );
      });

  @override
  Future<TableCommandResult> setTax(
          TableActor actor, SetOrderTaxCommand command) =>
      _onLiveOrder(command, (order) async {
        await _requireNoPayment(order.id);
        await _session.setOrderTax(
          orderId: order.id,
          enabled: command.enabled,
          userId: actor.userId,
          userName: actor.userName,
        );
      });

  @override
  Future<TableCommandResult> setItemNotes(
          TableActor actor, SetItemNotesCommand command) =>
      _onLiveOrder(command, (order) async {
        final item = (await _itemsByGid(order.id))[command.itemGid];
        if (item == null) throw TableApiException(TableErrorCode.notFound);
        await _session.setItemNotes(
            orderItemId: item.id, notes: command.notes);
        await _db.logActivity(
          userId: actor.userId,
          userName: actor.userName,
          action: 'table_item_notes',
          entityType: 'table',
          entityId: order.tableId,
          description: 'ملاحظةُ بندٍ على الطلب #${order.id}',
          oldValue: item.notes,
          newValue: command.notes,
        );
      });

  @override
  Future<TableCommandResult> requestBill(
          TableActor actor, RequestBillCommand command) =>
      _onLiveOrder(
          command,
          (order) => _session.requestBill(
                orderId: order.id,
                userId: actor.userId,
                userName: actor.userName,
              ));

  @override
  Future<TableCommandResult> transfer(
          TableActor actor, TransferOrderCommand command) =>
      _run(command, () async {
        final to = await _table(command.toTableGid);
        final source =
            await _lockLiveOrder(command.orderGid, alsoTables: [to.id]);
        await _requireNoPayment(source.id);
        final quantities = command.itemQuantities;
        if (quantities == null) {
          await _session.transferOrder(
            fromTableId: source.tableId,
            toTableId: to.id,
            userId: actor.userId,
            userName: actor.userName,
          );
          return _Touched({source.id}, subject: source.id);
        }
        final receiving = await _db.getActiveOrderForTable(to.id);
        if (receiving != null) await _requireNoPayment(receiving.id);
        await _session.partialTransferOrder(
          fromTableId: source.tableId,
          toTableId: to.id,
          itemQuantities: await _movable(source.id, quantities),
          userId: actor.userId,
          userName: actor.userName,
        );
        final target = await _db.getActiveOrderForTable(to.id);
        return _Touched({source.id, target!.id}, subject: target.id);
      }, tableGid: command.toTableGid);

  @override
  Future<TableCommandResult> merge(
          TableActor actor, MergeOrdersCommand command) =>
      _run(command, () async {
        final target = await _order(command.targetOrderGid);
        final source =
            await _lockLiveOrder(command.orderGid, alsoTables: [target.tableId]);
        final targetNow = await _order(command.targetOrderGid);
        _requireLive(targetNow);
        if (targetNow.tableId != target.tableId) {
          throw TableApiException(TableErrorCode.busy);
        }
        await _requireNoPayment(source.id);
        await _requireNoPayment(target.id);
        final outcome = await _session.mergeOrders(
          sourceTableId: source.tableId,
          targetTableId: target.tableId,
          userId: actor.userId,
          userName: actor.userName,
          canDiscount: actor.canDiscount,
        );
        return _Touched({source.id, target.id},
            subject: target.id, mergeDiscount: outcome.plan);
      });

  @override
  Future<TableCommandResult> cancel(
          TableActor actor, CancelOrderCommand command) =>
      _onLiveOrder(command, (order) async {
        await _requireNoPayment(order.id);
        await _session.cancelOrder(
          tableId: order.tableId,
          userId: actor.userId,
          userName: actor.userName,
          reason: command.reason,
        );
      });

  @override
  Future<TableCommandResult> close(
          TableActor actor, CloseOrderCommand command) =>
      _onLiveOrder(command, (order) async {
        await _requireNoPayment(order.id);
        await _session.closeTable(
          tableId: order.tableId,
          userId: actor.userId,
          userName: actor.userName,
        );
      });

  // ── الغلاف ────────────────────────────────────────────────────────────────

  Future<TableCommandResult> _onLiveOrder(TableOrderCommand command,
          Future<void> Function(TableOrder order) body) =>
      _run(command, () async {
        final order = await _lockLiveOrder(command.orderGid);
        await body(order);
        return _Touched({order.id}, subject: order.id);
      });

  /// [tableGid] طاولةٌ تُعاد ولو لم يبقَ عليها طلب.
  Future<TableCommandResult> _run(
    TableCommand command,
    Future<_Touched> Function() body, {
    String? tableGid,
  }) async {
    final json = await _runner.run(command, () async {
      // طاولةُ المصدر قبل النقل تتغيّر حالتُها ولا يبقى عليها طلبٌ يدلّ عليها.
      final before = command is TableOrderCommand
          ? (await _order(command.orderGid)).tableId
          : null;
      final touched = await body();
      final orders = await _views.orders(touched.orders);
      final tableIds = {
        ?before,
        ...touched.tables,
        if (tableGid != null) (await _table(tableGid)).id,
        for (final o in await _ordersById(touched.orders)) o.tableId,
      };
      return TableCommandResult(
        tables: await _views.tables(tableIds),
        orders: orders,
        orderGid: orders
            .where((o) => o.id == touched.subject)
            .map((o) => o.gid)
            .firstOrNull,
        mergeDiscount: touched.mergeDiscount,
      ).toJson();
    });
    return TableCommandResult.fromJson(json);
  }

  // ── القراءةُ بالمعرّف العامّ ──────────────────────────────────────────────

  Future<RestaurantTable> _table(String gid) async =>
      await (_db.select(_db.restaurantTables)
            ..where((t) => t.globalId.equals(gid) & t.deletedAt.isNull()))
          .getSingleOrNull() ??
      (throw TableApiException(TableErrorCode.notFound));

  Future<TableOrder> _order(String gid) async =>
      await (_db.select(_db.tableOrders)..where((o) => o.globalId.equals(gid)))
          .getSingleOrNull() ??
      (throw TableApiException(TableErrorCode.notFound));

  Future<List<TableOrder>> _ordersById(Set<int> ids) =>
      (_db.select(_db.tableOrders)..where((o) => o.id.isIn(ids))).get();

  Future<Map<String, TableOrderItem>> _itemsByGid(int orderId) async => {
        for (final i in await _db.getTableOrderItems(orderId))
          ?i.globalId: i,
      };

  /// يقفل طاولةَ الطلب و[alsoTables] **معاً** (بالترتيب الواحد)، ثم يعيد الطلبَ
  /// كما صار بعد القفل.
  Future<TableOrder> _lockLiveOrder(String gid,
      {List<int> alsoTables = const []}) async {
    final before = await _order(gid);
    await _db.lockRestaurantTables([before.tableId, ...alsoTables],
        orderIds: [before.id]);
    final order = await _order(gid);
    _requireLive(order);
    if (order.tableId != before.tableId) {
      throw TableApiException(TableErrorCode.busy);
    }
    return order;
  }

  static void _requireLive(TableOrder order) {
    if (!kLiveTableOrderStatuses.contains(order.status)) {
      throw TableTransitionException(
          tr('أُغلق هذا الطلب أو أُلغي من جهاز آخر.'));
    }
  }

  /// حارسُ الخدمة يرفض الحجزَ المعلّقَ أيضاً؛ وهنا يأخذ كودَه على السلك.
  Future<void> _requireNoPayment(int orderId) async {
    final held = (await _session.pendingReservations(orderId)).firstOrNull;
    if (held != null) throw await _db.tablePaymentInProgress(held);
  }

  Future<void> _requireUser(int? userId) async {
    if (userId == null) return;
    final user = await (_db.select(_db.users)
          ..where((u) => u.id.equals(userId)))
        .getSingleOrNull();
    if (user == null) throw TableApiException(TableErrorCode.validationFailed);
  }

  /// `itemGid → كمّية` إلى معرّفات الصفوف. بندٌ غاب أو كمّيةٌ تفوق الباقي تعني
  /// أن جهازاً آخر غيّر الطلب.
  Future<Map<int, double>> _movable(
      int orderId, Map<String, double> quantities) async {
    if (quantities.isEmpty || quantities.values.any((q) => q <= 0)) {
      throw TableApiException(TableErrorCode.validationFailed);
    }
    final items = await _itemsByGid(orderId);
    final byId = <int, double>{};
    for (final e in quantities.entries) {
      final item = items[e.key];
      if (item == null || e.value > item.quantity) {
        throw TableApiException(TableErrorCode.orderChanged);
      }
      byId[item.id] = e.value;
    }
    return byId;
  }
}
