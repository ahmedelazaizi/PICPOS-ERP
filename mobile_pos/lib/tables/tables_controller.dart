/// The floor as the main reports it and the writes of this phone. Everything
/// here lives in memory: nothing of the tables is stored or queued.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:picpos_api_client/picpos_api_client.dart';

import '../session/pos_session.dart';

/// A picked product that was not sent yet.
class TablePendingLine {
  TablePendingLine({
    required this.productId,
    this.productGid,
    required this.name,
  });
  final int productId;
  final String? productGid;
  final String name;
  int quantity = 0;
}

/// What this phone still holds for one order.
class TableOrderDraft {
  final Map<int, TablePendingLine> added = {};

  /// A send whose outcome is unknown. Only this very object may be sent again
  /// (same idempotency key), so the items can not be added twice.
  M1TableCommand<M1TableCartResult>? unanswered;
  final List<M1KitchenTicket> unprinted = [];

  /// Unanswered reprints by work order, for the same reason.
  final Map<String, M1TableCommand<M1KitchenTicket>> reprints = {};
}

class TablesController extends ChangeNotifier {
  TablesController(this.session);

  final PosSession session;

  /// Design §1.8: every 3-5 s while the screen is shown.
  static const pollEvery = Duration(seconds: 4);

  List<M1TableSection> sections = const [];
  List<M1Table> tables = const [];
  final Map<String, M1TableOrder> orders = {};
  final Map<String, TableOrderDraft> _drafts = {};
  DateTime? updatedAt;

  /// Stable code of the last failed read; null when the floor is current.
  String? errorCode;
  bool busy = false;

  Timer? _timer;
  bool _reading = false;
  bool _disposed = false;

  /// Raised by every write: a read started before it is out of date.
  int _generation = 0;

  bool get offline => errorCode != null;

  TableOrderDraft draft(String orderGid) =>
      _drafts.putIfAbsent(orderGid, TableOrderDraft.new);

  M1TableOrder? orderOnTable(String tableGid) =>
      orders.values.where((o) => o.tableGid == tableGid).firstOrNull;

  void setActive(bool active) {
    if (active == (_timer != null)) return;
    _timer?.cancel();
    _timer = null;
    if (!active) return;
    _timer = Timer.periodic(pollEvery, (_) => unawaited(refresh()));
    unawaited(refresh());
  }

  Future<void> refresh() async {
    final api = session.tablesApi;
    if (api == null || _reading) return;
    _reading = true;
    final generation = _generation;
    try {
      final snapshot = await api.live();
      if (generation != _generation) return;
      sections = [...snapshot.sections]
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      tables = [...snapshot.tables];
      orders
        ..clear()
        ..addEntries(snapshot.orders.map((o) => MapEntry(o.gid, o)));
      updatedAt = DateTime.now();
      errorCode = null;
    } on Object catch (e) {
      errorCode = posErrorCode(e);
      unawaited(session.handleCallFailure(e));
    } finally {
      _reading = false;
      _changed();
    }
  }

  Future<T> _write<T>(M1TableCommand<T> command) async {
    final api = session.tablesApi;
    if (api == null) throw M1PosApiError(ApiError.network('signed out'));
    busy = true;
    _generation++;
    _changed();
    try {
      return await api.send(command);
    } on M1PosApiError catch (e) {
      unawaited(session.handleCallFailure(e));
      rethrow;
    } finally {
      _generation++;
      busy = false;
      _changed();
    }
  }

  void _apply(List<M1Table> changedTables, List<M1TableOrder> changedOrders) {
    final byGid = {for (final t in changedTables) t.gid: t};
    tables = [for (final t in tables) byGid[t.gid] ?? t];
    for (final order in changedOrders) {
      orders[order.gid] = order;
    }
    _changed();
  }

  /// Opens [tableGid]; returns the new order.
  Future<String?> open(
    String tableGid, {
    required int guestCount,
    required bool onPaidTable,
  }) async {
    final result = await _write(
      M1TableCommands.open(
        tableGid,
        guestCount: guestCount,
        onPaidTable: onPaidTable,
      ),
    );
    _apply(result.tables, result.orders);
    return result.orderGid ?? orderOnTable(tableGid)?.gid;
  }

  Future<void> discard(String orderGid) async {
    final result = await _write(M1TableCommands.discardEmptyOrder(orderGid));
    orders.remove(orderGid);
    _drafts.remove(orderGid);
    _apply(result.tables, result.orders);
  }

  Future<void> requestBill(String orderGid) async {
    final result = await _write(M1TableCommands.requestBill(orderGid));
    _apply(result.tables, result.orders);
  }

  /// Sends the order with the picked items to the kitchen, or sends the
  /// unanswered command again.
  Future<M1TableCartResult> sendCart(M1TableOrder order) async {
    final held = draft(order.gid);
    final command =
        held.unanswered ??
        M1TableCommands.cart(
          order.gid,
          base: order.quantities,
          lines: [
            for (final item in order.items)
              M1TableCartLine(
                productId: item.productId,
                productGid: item.productGid,
                productName: item.productName,
                quantity: item.quantity,
                note: item.notes,
              ),
            for (final line in held.added.values)
              M1TableCartLine(
                productId: line.productId,
                productGid: line.productGid,
                productName: line.name,
                quantity: line.quantity.toDouble(),
              ),
          ],
        );
    try {
      final result = await _write(command);
      held.unanswered = null;
      held.added.clear();
      held.unprinted.addAll(result.tickets.where((t) => !t.printed));
      _apply(const [], [result.order]);
      return result;
    } on Object catch (e) {
      // A refusal is an answer; anything else may have been executed.
      final refused = e is M1PosApiError && !e.error.desktopUnavailable;
      held.unanswered = refused ? null : command;
      _changed();
      rethrow;
    }
  }

  /// Gives the unanswered send up. Its items are dropped too: they may already
  /// be on the order, which the waiter now checks.
  void abandonSend(String orderGid) {
    final held = draft(orderGid);
    held.unanswered = null;
    held.added.clear();
    _changed();
    unawaited(refresh());
  }

  /// Reprints every unprinted ticket of the order, one command each.
  Future<void> reprint(String orderGid) async {
    final held = draft(orderGid);
    for (final ticket in [...held.unprinted]) {
      final gid = ticket.workOrderGid;
      final command = held.reprints.putIfAbsent(
        gid,
        () => M1TableCommands.reprint(gid),
      );
      try {
        final result = await _write(command);
        held.reprints.remove(gid);
        final at = held.unprinted.indexWhere((t) => t.workOrderGid == gid);
        if (result.printed) {
          held.unprinted.removeAt(at);
        } else {
          held.unprinted[at] = result;
        }
        _changed();
      } on M1PosApiError catch (e) {
        if (!e.error.desktopUnavailable) held.reprints.remove(gid);
        rethrow;
      }
    }
  }

  void addItem(String orderGid, Map<String, Object?> product) {
    final id = (product['id'] as num).toInt();
    final line = draft(orderGid).added.putIfAbsent(
      id,
      () => TablePendingLine(
        productId: id,
        productGid: product['globalId'] as String?,
        name: '${product['name']}',
      ),
    );
    line.quantity++;
    _changed();
  }

  void removeItem(String orderGid, int productId) {
    final added = draft(orderGid).added;
    final line = added[productId];
    if (line == null) return;
    if (--line.quantity <= 0) added.remove(productId);
    _changed();
  }

  void dropPending(String orderGid) {
    draft(orderGid).added.clear();
    _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
