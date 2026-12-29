// قراءةُ جلسات الطاولات الحيّة للعرض: السطورُ وحالُها في المطبخ، والمبالغُ،
// والتذاكر. لا يكتب شيئاً، فيعمل على نسخة الفرعي كما يعمل على الرئيسي.
//
// الإجمالياتُ من `TableSessionService` والمُرسَلُ من `TableKitchenDispatch`؛ وعددُ
// الاستعلامات ثابتٌ لا يزيد بعدد الطاولات.
import 'dart:async';

import 'package:drift/drift.dart';

import '../data/database/database.dart';
import '../domain/models/line_config.dart';
import '../domain/models/order_cart_rows.dart';
import '../domain/models/table_status.dart';
import 'table_kitchen_dispatch.dart';
import 'table_session_service.dart';

class TableSessionLine {
  const TableSessionLine({
    required this.productId,
    required this.name,
    required this.quantity,
    required this.unitPrice,
    required this.total,
    required this.sentQuantity,
    required this.state,
    this.note,
  });

  final int productId;
  final String name;
  final double quantity;
  final double unitPrice;
  final double total;

  /// إضافاتُه وملاحظتُه: ما يفرّق سطرين لصنفٍ واحد.
  final String? note;

  /// ما وصل المطبخَ من هذا السطر.
  final double sentQuantity;

  /// حالُ ما أُرسل منه؛ [KitchenLineState.fresh] إن لم يُرسَل منه شيء.
  final KitchenLineState state;

  bool get partlySent =>
      sentQuantity > 1e-9 && quantity - sentQuantity > 1e-9;
}

/// تذكرةُ مطبخٍ لهذه الجلسة.
class KitchenTicketInfo {
  const KitchenTicketInfo({
    required this.gid,
    required this.number,
    required this.status,
    required this.isCancel,
    required this.createdAt,
    required this.items,
  });

  /// `null` لتذكرةٍ من إصدارٍ أقدم: لا يعرفها أمرُ إعادة الطباعة.
  final String? gid;
  final String number;

  /// `pending · preparing · ready · served · cancelled`.
  final String status;
  final bool isCancel;
  final DateTime createdAt;
  final List<({String name, double quantity, String? note})> items;
}

class TableSessionSnapshot {
  const TableSessionSnapshot({
    required this.orderId,
    required this.tableId,
    required this.guestCount,
    required this.openedAt,
    required this.subtotal,
    required this.discount,
    required this.tax,
    required this.total,
    required this.paid,
    this.sessionNo,
    this.customerId,
    this.customerName,
    this.discountType,
    this.discountValue = 0,
    this.billRequested = false,
    this.paymentPending = false,
    this.lines = const [],
    this.tickets = const [],
    this.sent = const {},
    this.states = const {},
    this.kitchenNames = const {},
  });

  final int orderId;
  final int tableId;
  final int guestCount;
  final DateTime openedAt;
  final double subtotal;
  final double discount;
  final double tax;
  final double total;
  final double paid;

  /// رقمُ الجلسة الدائم؛ `null` لجلسةٍ فُتحت قبل 203.
  final String? sessionNo;

  /// عميلُ الطلب: المسجَّلُ باسمه في بطاقته، أو اسمٌ نصّيٌّ بلا [customerId].
  final int? customerId;
  final String? customerName;
  final String? discountType;
  final double discountValue;
  final bool billRequested;

  /// دفعةٌ محجوزةٌ لم تُثبَّت بعد.
  final bool paymentPending;
  final List<TableSessionLine> lines;

  /// الأحدثُ أوّلاً.
  final List<KitchenTicketInfo> tickets;

  /// `سطرٌ ← ما وصل المطبخَ منه`، وحالُه؛ واسمُ الصنف على التذكرة.
  final Map<KitchenLineKey, double> sent;
  final Map<KitchenLineKey, KitchenLineState> states;
  final Map<int, String> kitchenNames;

  /// `T<طاولة>-<طلب>`: الرقمُ المطبوعُ على حساب الضيف.
  String get billReference => 'T$tableId-$orderId';

  double get due => total > paid ? total - paid : 0;
  bool get partlyPaid => paid > 0 && due > 0;
}

class TableSessionReader {
  TableSessionReader(this._db, this._session, this._kitchen);

  final AppDatabase _db;
  final TableSessionService _session;
  final TableKitchenDispatch _kitchen;

  /// `طاولة ← جلستُها الحيّة`، ويُعاد مع كلّ تغيير. تغييراتٌ متلاحقةٌ أثناء
  /// القراءة تُقرأ مرّةً واحدةً بعدها.
  Stream<Map<int, TableSessionSnapshot>> watch() {
    late final StreamController<Map<int, TableSessionSnapshot>> out;
    StreamSubscription<void>? updates;
    var reading = false;
    var dirty = false;

    Future<void> refresh() async {
      dirty = true;
      if (reading) return;
      reading = true;
      try {
        while (dirty && !out.isClosed) {
          dirty = false;
          final value = await read();
          if (!out.isClosed) out.add(value);
        }
      } catch (e, st) {
        if (!out.isClosed) out.addError(e, st);
      } finally {
        reading = false;
      }
    }

    out = StreamController(
      onListen: () {
        updates = _db
            .tableUpdates(TableUpdateQuery.onAllTables([
              _db.tableOrders,
              _db.tableOrderItems,
              _db.tableOrderPayments,
              _db.workOrders,
              _db.workOrderItems,
            ]))
            .listen((_) => refresh());
        unawaited(refresh());
      },
      onCancel: () async {
        await updates?.cancel();
        await out.close();
      },
    );
    return out.stream;
  }

  Future<Map<int, TableSessionSnapshot>> read() async {
    final orders = await (_db.select(_db.tableOrders)
          ..where((o) => o.status.isIn(kLiveTableOrderStatuses))
          ..orderBy([(o) => OrderingTerm.asc(o.id)]))
        .get();
    if (orders.isEmpty) return const {};
    final ids = [for (final o in orders) o.id];
    final totals = await _session.totalsForOrders(orders);
    final sent = await _kitchen.sentLinesOf(ids);
    final items = await _itemsOf(ids);
    final names = await _namesOf({for (final i in items) i.productId});
    final kitchen = await _kitchenOf(ids);
    final customers = await _customersOf({for (final o in orders) ?o.customerId});
    final pending = {
      for (final p in await (_db.select(_db.tableOrderPayments)
            ..where((p) =>
                p.tableOrderId.isIn(ids) & p.status.equals('pending')))
          .get())
        p.tableOrderId,
    };

    return {
      for (final o in orders)
        o.tableId: () {
          final t = totals[o.id]!;
          final k = kitchen[o.id]!;
          final states = {
            for (final key in sent[o.id]!.keys) key: k.stateOf(key),
          };
          return TableSessionSnapshot(
            orderId: o.id,
            tableId: o.tableId,
            guestCount: o.guestCount,
            openedAt: o.openedAt,
            subtotal: t.subtotal,
            discount: t.discount,
            tax: t.taxAmount,
            total: t.total,
            paid: o.paidAmount,
            sessionNo: o.sessionNo,
            customerId: o.customerId,
            customerName: customers[o.customerId] ?? o.customerName,
            discountType: o.discountType,
            discountValue: o.discountValue,
            billRequested: o.status == 'bill_requested',
            paymentPending: pending.contains(o.id),
            lines: _lines(
              [for (final i in items) if (i.tableOrderId == o.id) i],
              names,
              sent[o.id]!,
              states,
            ),
            tickets: k.tickets,
            sent: sent[o.id]!,
            states: states,
            kitchenNames: k.names,
          );
        }(),
    };
  }

  Future<List<TableOrderItem>> _itemsOf(List<int> orderIds) =>
      (_db.select(_db.tableOrderItems)
            ..where((i) => i.tableOrderId.isIn(orderIds))
            ..orderBy([(i) => OrderingTerm.asc(i.id)]))
          .get();

  /// الاسمُ وحدَه: صفُّ الصنف يحمل صورتَه.
  Future<Map<int, String>> _namesOf(Set<int> productIds) async {
    final id = _db.products.id, name = _db.products.name;
    final rows = await (_db.selectOnly(_db.products)
          ..addColumns([id, name])
          ..where(id.isIn(productIds)))
        .get();
    return {for (final r in rows) r.read(id)!: r.read(name)!};
  }

  Future<Map<int, String>> _customersOf(Set<int> ids) async {
    if (ids.isEmpty) return const {};
    final id = _db.parties.id, name = _db.parties.name;
    final rows = await (_db.selectOnly(_db.parties)
          ..addColumns([id, name])
          ..where(id.isIn(ids)))
        .get();
    return {for (final r in rows) r.read(id)!: r.read(name)!};
  }

  static List<TableSessionLine> _lines(
    List<TableOrderItem> items,
    Map<int, String> names,
    Map<KitchenLineKey, double> sent,
    Map<KitchenLineKey, KitchenLineState> states,
  ) {
    final keys = [
      for (final i in items)
        kitchenLineKey(
            i.productId, i.notes, unitTag(i.unitName, i.quantityInBase)),
    ];
    final shares = allocateSent([
      for (final (n, i) in items.indexed) (key: keys[n], quantity: i.quantity),
    ], sent);
    return [
      for (final (index, i) in items.indexed)
        TableSessionLine(
          productId: i.productId,
          name: lineTitle(names[i.productId] ?? '#${i.productId}', i.unitName,
              i.quantityInBase),
          quantity: i.quantity,
          unitPrice: i.unitPrice,
          total: i.total,
          sentQuantity: shares[index],
          state: shares[index] == 0
              ? KitchenLineState.fresh
              : states[keys[index]] ?? KitchenLineState.sent,
          note: (i.notes?.isEmpty ?? true) ? null : i.notes,
        ),
    ];
  }

  Future<Map<int, _Kitchen>> _kitchenOf(List<int> orderIds) async {
    final families = await _kitchen.familiesOf(orderIds);
    final tickets = await (_db.select(_db.workOrders)
          ..where((w) =>
              w.tableOrderId.isIn({for (final f in families.values) ...f}))
          ..orderBy([(w) => OrderingTerm.desc(w.id)]))
        .get();
    final items = <int, List<WorkOrderItem>>{};
    for (final i in await (_db.select(_db.workOrderItems)
          ..where((i) => i.workOrderId.isIn([for (final t in tickets) t.id]))
          ..orderBy([(i) => OrderingTerm.asc(i.id)]))
        .get()) {
      (items[i.workOrderId] ??= []).add(i);
    }
    return {
      for (final e in families.entries)
        e.key: _Kitchen.of([
          for (final t in tickets)
            if (e.value.contains(t.tableOrderId)) (t, items[t.id] ?? const []),
        ]),
    };
  }
}

class _Kitchen {
  const _Kitchen(this.tickets, this.states, this.names);

  final List<KitchenTicketInfo> tickets;
  final Map<KitchenLineKey, KitchenLineState> states;
  final Map<int, String> names;

  /// حالُ السطر؛ وما نُسب إلى سطره بالصنف وحدَه (تذكرةٌ من إصدارٍ سابق) يأخذ
  /// حالَ أبطأ تذاكر صنفه.
  KitchenLineState stateOf(KitchenLineKey key) =>
      states[key] ??
      states.entries
          .where((e) => e.key.productId == key.productId)
          .fold<KitchenLineState?>(
              null,
              (slowest, e) => slowest == null || e.value.index < slowest.index
                  ? e.value
                  : slowest) ??
      KitchenLineState.sent;

  static KitchenLineState _stateOf(String status) => switch (status) {
        'preparing' => KitchenLineState.preparing,
        'ready' => KitchenLineState.ready,
        'served' => KitchenLineState.served,
        _ => KitchenLineState.sent,
      };

  /// سطرٌ على أكثرَ من تذكرةٍ يأخذ حالَ أبطئها: «جاهز» تعني كلَّه.
  static _Kitchen of(List<(WorkOrder, List<WorkOrderItem>)> rows) {
    final states = <KitchenLineKey, KitchenLineState>{};
    final names = <int, String>{};
    final tickets = <KitchenTicketInfo>[];
    for (final (ticket, items) in rows) {
      final isCancel = ticket.orderNumber.startsWith(kKitchenCancelPrefix);
      tickets.add(KitchenTicketInfo(
        gid: ticket.globalId,
        number: ticket.orderNumber,
        status: ticket.status,
        isCancel: isCancel,
        createdAt: ticket.createdAt,
        items: [
          for (final i in items)
            (name: i.productName, quantity: i.quantity, note: i.notes),
        ],
      ));
      for (final i in items) {
        if (i.productName.isNotEmpty) {
          names.putIfAbsent(i.productId, () => i.productName);
        }
        if (isCancel || ticket.status == 'cancelled') continue;
        final onTicket = _stateOf(ticket.status);
        final onItem = _stateOf(i.status);
        final state = onItem.index > onTicket.index ? onItem : onTicket;
        final key = kitchenLineKey(i.productId, i.notes);
        final known = states[key];
        if (known == null || state.index < known.index) {
          states[key] = state;
        }
      }
    }
    return _Kitchen(tickets, states, names);
  }
}
