// صفوفُ الرئيسي ← عروضُ السلك (`TableView` و`TableOrderView` …).
//
// كلُّ معرّفٍ هنا غيرُ فارغ: صفٌّ قديمٌ بلا `global_id` يُختم لحظةَ قراءته.
import 'package:drift/drift.dart';

import '../../core/utils/uuid_v7.dart';
import '../../data/database/database.dart';
import '../../data/repositories/line_config_loader.dart';
import '../../domain/models/table_booking_rules.dart';
import '../../domain/models/table_order_totals.dart';
import '../table_booking_rows.dart';
import '../table_kitchen_dispatch.dart';
import '../table_session_service.dart';
import 'table_wire.dart';

class TableViewLoader {
  TableViewLoader(this._db, this._session)
      : _kitchen = TableKitchenDispatch(_db);

  final AppDatabase _db;
  final TableSessionService _session;
  final TableKitchenDispatch _kitchen;

  Future<List<TableSectionView>> sections() async => [
        for (final s in await (_db.select(_db.tableSections)
              ..where((s) => s.isActive.equals(true) & s.deletedAt.isNull()))
            .get())
          TableSectionView(
            gid: await _gid('table_sections', s.id, s.globalId),
            id: s.id,
            name: s.name,
            sortOrder: s.sortOrder,
          ),
      ];

  /// كلُّ الطاولات (ومنها المعطَّلة)، أو [ids] وحدَها.
  Future<List<TableView>> tables([Iterable<int>? ids]) async {
    final query = _db.select(_db.restaurantTables)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy([(t) => OrderingTerm.asc(t.id)]);
    if (ids != null) query.where((t) => t.id.isIn(ids));
    final rows = await query.get();
    final sectionGids = {
      for (final s in await sections()) s.id: s.gid,
    };
    final booked = await _db.tablesBookedAt(DateTime.now());
    return [
      for (final t in rows)
        TableView(
          gid: await _gid('restaurant_tables', t.id, t.globalId),
          id: t.id,
          sectionGid: sectionGids[t.sectionId],
          name: t.name,
          capacity: t.capacity,
          status:
              shownTableStatus(t.status, bookedNow: booked.contains(t.id)),
          isActive: t.isActive,
        ),
    ];
  }

  Future<List<TableOrderView>> orders(Iterable<int> ids) async {
    if (ids.isEmpty) return const [];
    final orders = await (_db.select(_db.tableOrders)
          ..where((o) => o.id.isIn(ids))
          ..orderBy([(o) => OrderingTerm.asc(o.id)]))
        .get();
    final tables = await (_db.select(_db.restaurantTables)
          ..where((t) => t.id.isIn({for (final o in orders) o.tableId})))
        .get();
    final tableGids = {
      for (final t in tables)
        t.id: await _gid('restaurant_tables', t.id, t.globalId),
    };
    final items = await _itemsByOrder(ids);
    final payments = await _paymentsByOrder(orders);
    final totals = await _session.totalsForOrders(orders);
    final sent = await _kitchen.sentQuantitiesOf([for (final o in orders) o.id]);
    return [
      for (final o in orders)
        await _orderView(o, tableGids[o.tableId]!, items[o.id] ?? const [],
            payments[o.id] ?? const [], totals[o.id]!, sent[o.id]!),
    ];
  }

  Future<TableOrderView> _orderView(
      TableOrder o,
      String tableGid,
      List<TableItemView> items,
      List<TablePaymentState> payments,
      TableOrderTotals totals,
      Map<int, double> sent) async {
    return TableOrderView(
      gid: await _gid('table_orders', o.id, o.globalId),
      id: o.id,
      tableGid: tableGid,
      status: o.status,
      guestCount: o.guestCount,
      waiterUserId: o.userId,
      discountType: o.discountType,
      discountValue: o.discountValue,
      taxEnabled: o.taxEnabled,
      taxRate: o.taxRate,
      paidAmount: o.paidAmount,
      subtotal: totals.subtotal,
      discount: totals.discount,
      tax: totals.taxAmount,
      total: totals.total,
      notes: o.notes,
      openedAt: o.openedAt,
      items: items,
      payments: payments,
      kitchenSent: [
        for (final e in sent.entries) KitchenSentQuantity(e.key, e.value),
      ],
    );
  }

  Future<Map<int, List<TableItemView>>> _itemsByOrder(
      Iterable<int> orderIds) async {
    final rows = await (_db.select(_db.tableOrderItems)
          ..where((i) => i.tableOrderId.isIn(orderIds))
          ..orderBy([(i) => OrderingTerm.asc(i.id)]))
        .get();
    final products = {
      for (final p in await (_db.select(_db.products)
            ..where((p) => p.id.isIn({for (final i in rows) i.productId})))
          .get())
        p.id: p,
    };
    final byOrder = <int, List<TableItemView>>{};
    for (final i in rows) {
      (byOrder[i.tableOrderId] ??= []).add(TableItemView(
        gid: await _gid('table_order_items', i.id, i.globalId),
        id: i.id,
        productId: i.productId,
        productGid: products[i.productId]?.globalId,
        productName: products[i.productId]?.name ?? '',
        quantity: i.quantity,
        unitPrice: i.unitPrice,
        taxRate: i.taxRate,
        total: i.total,
        notes: (i.notes?.isEmpty ?? true) ? null : i.notes,
        extras: i.extras,
      ));
    }
    return byOrder;
  }

  Future<Map<int, List<TablePaymentState>>> _paymentsByOrder(
      List<TableOrder> orders) async {
    final rows = await (_db.select(_db.tableOrderPayments)
          ..where((p) => p.tableOrderId.isIn([for (final o in orders) o.id]))
          ..orderBy([(p) => OrderingTerm.asc(p.id)]))
        .get();
    if (rows.isEmpty) return const {};
    final invoices = {
      for (final i in await (_db.select(_db.salesInvoices)
            ..where((i) =>
                i.id.isIn({for (final p in rows) ?p.invoiceId})))
          .get())
        i.id: i,
    };
    final orderGids = {
      for (final o in orders)
        o.id: await _gid('table_orders', o.id, o.globalId),
    };
    final byOrder = <int, List<TablePaymentState>>{};
    for (final p in rows) {
      final invoice = invoices[p.invoiceId];
      (byOrder[p.tableOrderId] ??= []).add(TablePaymentState(
        paymentGid: await _gid('table_order_payments', p.id, p.globalId),
        status: TablePaymentStatus.values.firstWhere((s) => s.wire == p.status),
        orderGid: orderGids[p.tableOrderId],
        amount: p.amount,
        splitLabel: p.splitLabel,
        invoiceId: p.invoiceId,
        invoiceGlobalId: invoice?.globalId,
        invoiceNumber: invoice?.invoiceNumber,
      ));
    }
    return byOrder;
  }

  Future<String> _gid(String table, int id, String? current) async {
    if (current != null && current.isNotEmpty) return current;
    await _db.customUpdate(
      'UPDATE $table SET global_id = ? '
      "WHERE id = ? AND (global_id IS NULL OR global_id = '')",
      variables: [Variable.withString(UuidV7.generate()), Variable.withInt(id)],
      updateKind: UpdateKind.update,
    );
    // يُعاد المخزَّنُ لا المولَّد: قد يكون كاتبٌ آخر سبق إلى ختمه.
    final row = await _db.customSelect(
      'SELECT global_id FROM $table WHERE id = ?',
      variables: [Variable.withInt(id)],
    ).getSingle();
    return row.read<String>('global_id');
  }
}
