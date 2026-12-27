// خدمةُ الطاولات على كلّ جهاز: الفرعي يرسل الأمرَ إلى الرئيسي، والرئيسي والمستقلّ
// يعملان على قاعدتهما كما كانا (`super`).
//
// القراءةُ (`totalsFor`، `amountDue`، `paymentsFor` …) موروثةٌ: من النسخة المحلية.
//
// الدفع: الحجزُ على الرئيسي بمعرّفاتٍ يولّدها هذا الجهاز، والفاتورةُ تثبّتها في
// معاملتها (`takeHeldPaymentGids` ← `tablePaymentGids`)، فالتثبيتُ هنا لا يرسل
// شيئاً بعد فاتورةٍ صدرت.
import '../../core/i18n/tr.dart';
import '../../core/utils/financial_utils.dart';
import '../../data/database/database.dart';
import '../guarded_service_overrides.dart';
import '../table_session_service.dart';
import 'branch_table_gateway.dart';
import 'remote_table_apis.dart';
import 'table_wire.dart';

/// حجزٌ أرسله هذا الجهاز ولم يُعرف أنه حُرِّر أو ثُبِّت.
class _Hold {
  _Hold({required this.gid, required this.orderGid});
  final String gid;
  final String orderGid;

  /// سافر مع فاتورة: نجاحُها يعني أنه ثُبِّت.
  bool sentWithSale = false;
}

class RemoteTableSessionService extends GuardedTableSessionService {
  // ignore: use_super_parameters
  RemoteTableSessionService(AppDatabase db)
      : _db = db,
        _gateway = BranchTableGateway(db),
        super(db);

  final AppDatabase _db;
  final BranchTableGateway _gateway;

  /// بمقبضٍ سالبٍ يعود من [reservePayments]، فلا يلتبس بمعرّف صفٍّ محلّيّ.
  final Map<int, _Hold> _holds = {};
  int _nextHandle = -1;

  bool get _remote => BranchTableGateway.isBranch;

  // ── الطاولةُ والطلب ───────────────────────────────────────────────────────

  @override
  Future<int> openTable({
    required int tableId,
    required int guestCount,
    required int? userId,
    required String userName,
    int? waiterId,
    double taxRate = 0,
  }) =>
      _remote
          ? _open(tableId, guestCount, waiterId, onPaidTable: false)
          : super.openTable(
              tableId: tableId,
              guestCount: guestCount,
              userId: userId,
              userName: userName,
              waiterId: waiterId,
              taxRate: taxRate,
            );

  @override
  Future<int> openNewOrderOnPaidTable({
    required int tableId,
    required int guestCount,
    required int? userId,
    required String userName,
    int? waiterId,
    double taxRate = 0,
  }) =>
      _remote
          ? _open(tableId, guestCount, waiterId, onPaidTable: true)
          : super.openNewOrderOnPaidTable(
              tableId: tableId,
              guestCount: guestCount,
              userId: userId,
              userName: userName,
              waiterId: waiterId,
              taxRate: taxRate,
            );

  /// يعيد المعرّفَ **المحلّيَّ** للطلب كما وصل بالسحب.
  Future<int> _open(int tableId, int guestCount, int? waiterId,
      {required bool onPaidTable}) async {
    final command = OpenTableCommand(
      idempotencyKey: newTableCommandKey(),
      tableGid: await _gateway.tableGid(tableId),
      guestCount: guestCount,
      waiterUserId: waiterId,
      onPaidTable: onPaidTable,
    );
    final result = await _gateway
        .command(() => _gateway.commands.open(_gateway.actor, command));
    final order = await (_db.select(_db.tableOrders)
          ..where((o) => o.globalId.equals(result.orderGid ?? '')))
        .getSingleOrNull();
    if (order == null) {
      throw TableTransitionException(tr(
          'نُفّذت العملية على الجهاز الرئيسي ولم تصل نسختها إلى هذا الجهاز بعد. انتظر لحظة ثم أعد فتح الطاولة.'));
    }
    return order.id;
  }

  @override
  Future<void> closeTable({
    required int tableId,
    required int? userId,
    required String userName,
  }) async {
    if (!_remote) {
      return super
          .closeTable(tableId: tableId, userId: userId, userName: userName);
    }
    final command = CloseOrderCommand(
      idempotencyKey: newTableCommandKey(),
      orderGid: await _gateway.liveOrderGidOn(tableId),
    );
    await _gateway
        .command(() => _gateway.commands.close(_gateway.actor, command));
  }

  @override
  Future<void> cancelOrder({
    required int tableId,
    required int? userId,
    required String userName,
  }) async {
    if (!_remote) {
      return super
          .cancelOrder(tableId: tableId, userId: userId, userName: userName);
    }
    final command = CancelOrderCommand(
      idempotencyKey: newTableCommandKey(),
      orderGid: await _gateway.liveOrderGidOn(tableId),
    );
    await _gateway
        .command(() => _gateway.commands.cancel(_gateway.actor, command));
  }

  @override
  Future<void> setTableStatus({
    required int tableId,
    required String status,
    required int? userId,
    required String userName,
  }) async {
    if (!_remote) {
      return super.setTableStatus(
          tableId: tableId, status: status, userId: userId, userName: userName);
    }
    final command = SetTableStatusCommand(
      idempotencyKey: newTableCommandKey(),
      tableGid: await _gateway.tableGid(tableId),
      status: status,
    );
    await _gateway
        .command(() => _gateway.commands.setStatus(_gateway.actor, command));
  }

  @override
  Future<MergeOutcome> mergeOrders({
    required int sourceTableId,
    required int targetTableId,
    required int? userId,
    required String userName,
    bool canDiscount = true,
  }) async {
    if (!_remote) {
      return super.mergeOrders(
        sourceTableId: sourceTableId,
        targetTableId: targetTableId,
        userId: userId,
        userName: userName,
        canDiscount: canDiscount,
      );
    }
    final command = MergeOrdersCommand(
      idempotencyKey: newTableCommandKey(),
      orderGid: await _gateway.liveOrderGidOn(sourceTableId),
      targetOrderGid: await _gateway.liveOrderGidOn(targetTableId),
    );
    final result = await _gateway
        .command(() => _gateway.commands.merge(_gateway.actor, command));
    return MergeOutcome(plan: result.mergeDiscount!);
  }

  @override
  Future<void> transferOrder({
    required int fromTableId,
    required int toTableId,
    required int? userId,
    required String userName,
  }) async {
    if (!_remote) {
      return super.transferOrder(
          fromTableId: fromTableId,
          toTableId: toTableId,
          userId: userId,
          userName: userName);
    }
    await _transfer(fromTableId, toTableId);
  }

  @override
  Future<void> partialTransferOrder({
    required int fromTableId,
    required int toTableId,
    required Map<int, double> itemQuantities,
    required int? userId,
    required String userName,
  }) async {
    if (!_remote) {
      return super.partialTransferOrder(
          fromTableId: fromTableId,
          toTableId: toTableId,
          itemQuantities: itemQuantities,
          userId: userId,
          userName: userName);
    }
    await _transfer(fromTableId, toTableId, items: {
      for (final e in itemQuantities.entries)
        await _gateway.itemGid(e.key): e.value,
    });
  }

  Future<void> _transfer(int fromTableId, int toTableId,
      {Map<String, double>? items}) async {
    final command = TransferOrderCommand(
      idempotencyKey: newTableCommandKey(),
      orderGid: await _gateway.liveOrderGidOn(fromTableId),
      toTableGid: await _gateway.tableGid(toTableId),
      itemQuantities: items,
    );
    await _gateway
        .command(() => _gateway.commands.transfer(_gateway.actor, command));
  }

  @override
  Future<void> setOrderDiscount({
    required int orderId,
    required String? type,
    required double value,
    required int? userId,
    required String userName,
  }) async {
    if (!_remote) {
      return super.setOrderDiscount(
          orderId: orderId,
          type: type,
          value: value,
          userId: userId,
          userName: userName);
    }
    final command = SetOrderDiscountCommand(
      idempotencyKey: newTableCommandKey(),
      orderGid: await _gateway.orderGid(orderId),
      type: type,
      value: value,
    );
    await _gateway
        .command(() => _gateway.commands.setDiscount(_gateway.actor, command));
  }

  @override
  Future<void> setOrderTax({
    required int orderId,
    required bool enabled,
    required int? userId,
    required String userName,
  }) async {
    if (!_remote) {
      return super.setOrderTax(
          orderId: orderId,
          enabled: enabled,
          userId: userId,
          userName: userName);
    }
    final command = SetOrderTaxCommand(
      idempotencyKey: newTableCommandKey(),
      orderGid: await _gateway.orderGid(orderId),
      enabled: enabled,
    );
    await _gateway
        .command(() => _gateway.commands.setTax(_gateway.actor, command));
  }

  @override
  Future<void> requestBill({
    required int orderId,
    required int? userId,
    required String userName,
  }) async {
    if (!_remote) {
      return super
          .requestBill(orderId: orderId, userId: userId, userName: userName);
    }
    final command = RequestBillCommand(
      idempotencyKey: newTableCommandKey(),
      orderGid: await _gateway.orderGid(orderId),
    );
    await _gateway
        .command(() => _gateway.commands.requestBill(_gateway.actor, command));
  }

  @override
  Future<void> setItemNotes({
    required int orderItemId,
    required String? notes,
  }) async {
    if (!_remote) {
      return super.setItemNotes(orderItemId: orderItemId, notes: notes);
    }
    final item = await (_db.select(_db.tableOrderItems)
          ..where((i) => i.id.equals(orderItemId)))
        .getSingleOrNull();
    if (item == null) throw TableApiException(TableErrorCode.notFound);
    final command = SetItemNotesCommand(
      idempotencyKey: newTableCommandKey(),
      orderGid: await _gateway.orderGid(item.tableOrderId),
      itemGid: await _gateway.itemGid(orderItemId),
      notes: notes,
    );
    await _gateway
        .command(() => _gateway.commands.setItemNotes(_gateway.actor, command));
  }

  // ── الدفع ─────────────────────────────────────────────────────────────────

  @override
  Future<void> recordPayment({
    required int orderId,
    required int invoiceId,
    required double amount,
    String? splitLabel,
    int? userId,
    String? userName,
  }) async {
    if (!_remote) {
      return super.recordPayment(
          orderId: orderId,
          invoiceId: invoiceId,
          amount: amount,
          splitLabel: splitLabel,
          userId: userId,
          userName: userName);
    }
    final [handle] = await reservePayments(orderId: orderId, parts: [
      (amount: amount, splitLabel: splitLabel, paymentGid: null),
    ]);
    await confirmPayment(reservationId: handle, invoiceId: invoiceId);
  }

  @override
  Future<List<int>> reservePayments({
    required int orderId,
    required List<TableReservePart> parts,
    int? userId,
    String? userName,
  }) async {
    if (!_remote) {
      return super.reservePayments(
          orderId: orderId, parts: parts, userId: userId, userName: userName);
    }
    final orderGid = await _gateway.orderGid(orderId);
    await _resolveLeftOvers(orderGid);
    final shown = await _balance(orderId);

    final command = ReservePaymentCommand(
      idempotencyKey: newTableCommandKey(),
      orderGid: orderGid,
      parts: [
        for (final p in parts)
          TablePaymentPart(
            paymentGid: p.paymentGid ?? newPaymentGid(),
            amount: p.amount,
            splitLabel: p.splitLabel,
          ),
      ],
    );
    // تُحفظ قبل الإرسال: حجزٌ ضاع ردُّه يبقى معروفاً لهذا الجهاز.
    final handles = <int>[];
    for (final part in command.parts) {
      handles.add(_nextHandle);
      _holds[_nextHandle--] = _Hold(gid: part.paymentGid, orderGid: orderGid);
    }
    final TableOrderView held;
    try {
      held = (await _gateway.run(
              () => _gateway.payments.reserve(_gateway.actor, command),
              (result) => [?result.order]))
          .order!;
    } on TableApiException catch (e) {
      if (e.code == TableErrorCode.outcomeUnknown) {
        await _releaseQuietly(handles);
      } else {
        handles.forEach(_holds.remove);
      }
      rethrow;
    }

    // الفاتورةُ تُبنى مما يعرضه هذا الجهاز. إن اختلف حسابُه عن الرئيسي فقد غيّر
    // جهازٌ آخر الطلبَ ولم يصل التغييرُ بعد: لا تُحصَّل فاتورةٌ ناقصة.
    final asked =
        parts.fold<int>(0, (sum, p) => sum + _units(p.amount));
    if (_units(held.total) != shown.total ||
        _units(held.paidAmount) != shown.paid + asked) {
      await _releaseQuietly(handles);
      throw TableApiException(TableErrorCode.orderChanged);
    }
    return handles;
  }

  @override
  List<String> takeHeldPaymentGids(String saleType) {
    if (saleType != kTableSaleType) return const [];
    // طلبٌ واحدٌ يُحصَّل في كلّ وقت: آخرُ ما حُجز.
    final order = _holds.values.lastOrNull?.orderGid;
    final held = [
      for (final h in _holds.values)
        if (h.orderGid == order) h..sentWithSale = true,
    ];
    return [for (final h in held) h.gid];
  }

  /// بعد فاتورةٍ حملت الحجزَ لا يبقى ما يُرسَل. والأمرُ للاستئناف: حصّةٌ تُثبَّت
  /// على فاتورةٍ صدرت من قبل.
  @override
  Future<void> confirmPayment({
    required int reservationId,
    required int invoiceId,
    int? userId,
    String? userName,
  }) async {
    if (!_remote) {
      return super.confirmPayment(
          reservationId: reservationId,
          invoiceId: invoiceId,
          userId: userId,
          userName: userName);
    }
    final hold = _holds[reservationId];
    if (hold != null && hold.sentWithSale) {
      _holds.remove(reservationId);
      // مرّةً بعد آخر حصّة.
      if (!_holds.values.any((h) => h.orderGid == hold.orderGid)) {
        await _gateway.refresh();
      }
      return;
    }
    final command = ConfirmPaymentCommand(
      idempotencyKey: newTableCommandKey(),
      paymentGid: hold?.gid ?? await _gateway.paymentGid(reservationId),
      invoiceGlobalId: await _gateway.invoiceGid(invoiceId),
    );
    await _gateway.run(
        () => _gateway.payments.confirm(_gateway.actor, command),
        (result) => [?result.order]);
    _holds.remove(reservationId);
  }

  /// [reservationId] مقبضُ حجزٍ من هنا، أو معرّفُ صفٍّ معلّقٍ في النسخة المحلية
  /// (حجزٌ بقي من انقطاعٍ سابق ويحسمه إنسان).
  @override
  Future<void> releaseReservation({
    required int reservationId,
    required String reason,
    int? userId,
    String? userName,
  }) async {
    if (!_remote) {
      return super.releaseReservation(
          reservationId: reservationId,
          reason: reason,
          userId: userId,
          userName: userName);
    }
    await _releaseOnHost(reservationId, reason);
  }

  Future<void> _releaseOnHost(int reservationId, String reason) async {
    final command = ReleasePaymentCommand(
      idempotencyKey: newTableCommandKey(),
      paymentGid: _holds[reservationId]?.gid ??
          await _gateway.paymentGid(reservationId),
      reason: reason,
    );
    try {
      await _gateway.run(
          () => _gateway.payments.release(_gateway.actor, command),
          (result) => [?result.order]);
    } on TableApiException catch (e) {
      if (e.code == TableErrorCode.paymentAlreadySettled) {
        _holds.remove(reservationId);
      }
      rethrow;
    }
    _holds.remove(reservationId);
  }

  Future<void> _releaseQuietly(List<int> handles) async {
    for (final handle in handles) {
      try {
        await _releaseOnHost(handle, 'لم تُصدَر فاتورةٌ للحصّة');
      } on TableApiException {
        // يبقى في [_holds] ويُحسم عند الحجز التالي على الطلب.
      }
    }
  }

  /// حجزٌ سابقٌ على الطلب لم يُعرف مصيرُه (انقطع الرئيسي): يُستعلَم عنه بمعرّفه
  /// قبل أيّ تحصيلٍ جديد. إن صدرت فاتورتُه فلا يُحصَّل مرّةً ثانية.
  Future<void> _resolveLeftOvers(String orderGid) async {
    for (final e in {..._holds}.entries) {
      if (e.value.orderGid != orderGid) continue;
      final state = await resendUntilAnswered(
          () => _gateway.payments.status(_gateway.actor, e.value.gid));
      switch (state.status) {
        case TablePaymentStatus.notFound:
          _holds.remove(e.key);
        case TablePaymentStatus.pending:
          await _releaseOnHost(e.key, 'لم تُصدَر فاتورةٌ للحصّة');
        case TablePaymentStatus.settled:
          _holds.remove(e.key);
          await _gateway.refresh();
          throw TableTransitionException(tr(
              'صدرت فاتورة الدفعة السابقة على هذا الطلب ({p0}). راجع الطاولة ولا تحصّل مرة ثانية.',
              {'p0': state.invoiceNumber ?? ''}));
      }
    }
  }

  static int _units(double amount) => FinancialUtils.toMinorUnits(amount);

  /// حسابُ الطلب كما يعرضه هذا الجهاز.
  Future<({int total, int paid})> _balance(int orderId) async {
    final order = await (_db.select(_db.tableOrders)
          ..where((o) => o.id.equals(orderId)))
        .getSingle();
    return (
      total: _units(await effectiveTotal(orderId)),
      paid: _units(order.paidAmount),
    );
  }
}
