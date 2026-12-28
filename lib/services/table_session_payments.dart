part of 'table_session_service.dart';

/// حصّةٌ تُحجَز. [paymentGid] يولّده الجهازُ المرسِل؛ و`null` ⇒ يولّده الرئيسي.
typedef TableReservePart = ({
  double amount,
  String? splitLabel,
  String? paymentGid,
});

/// حصصُ البنود من المستحقّ، والضريبةُ الداخلةُ في أسعارها (فارغةٌ حين تُضاف فوقها).
typedef TableLineShares = ({
  Map<int, double> totals,
  Map<int, double> includedTaxes,
});

/// إجمالياتُ عدّة طلباتٍ باستعلاماتٍ ثابتة العدد لا باستعلامات لكلّ طلب: اللقطةُ الحيّةُ تُقرأ
/// كلَّ بضع ثوانٍ من كلّ جهاز، وقاعدةُ الرئيسي اتصالٌ واحدٌ يخدم الجميع.
extension TableSessionBatchTotals on TableSessionService {
  Future<Map<int, TableOrderTotals>> totalsForOrders(
      List<TableOrder> orders) async {
    final items = await (_db.select(_db.tableOrderItems)
          ..where((i) => i.tableOrderId.isIn([for (final o in orders) o.id]))
          ..orderBy([(i) => OrderingTerm.asc(i.id)]))
        .get();
    final exempt = await _exemptIdsOf(items);
    final pricesIncludeTax = await _pricesIncludeTax();
    final byOrder = <int, List<TableOrderItem>>{};
    for (final i in items) {
      (byOrder[i.tableOrderId] ??= []).add(i);
    }
    return {
      for (final o in orders)
        o.id: TableSessionService._totalsOfItems(
            o, byOrder[o.id] ?? const [], exempt, pricesIncludeTax),
    };
  }
}

/// كتاباتُ الدفع — تعمل داخل معاملةِ المستدعي.
extension _TablePaymentWrites on TableSessionService {
  static int _units(double value) => TableSessionService._units(value);

  /// يحجز [parts] **كلَّها أو لا شيءَ منها**، بحارسٍ واحدٍ على مجموعها.
  ///
  /// فاتورةُ التقسيم بالتساوي واحدةٌ لعدّة حصص، فحصصُها حجزٌ واحد. حجزُها
  /// واحدةً واحدةً كان يصطدم بحارس «حجزٌ معلّقٌ واحد» عند الحصّة الثانية؛
  /// والحارسُ باقٍ كما هو لكلّ حجزٍ من خارج المجموعة.
  Future<List<int>> _reserve({
    required int orderId,
    required List<TableReservePart> parts,
    required int? userId,
    required String? userName,
    required String action,
    required String Function(TableReservePart part) describe,
  }) async {
    if (parts.isEmpty || parts.any((p) => _units(p.amount) <= 0)) {
      throw const TableTransitionException('الدفعةُ يجب أن تكون موجبة');
    }

    // P-1/2: على PG تقرأ المعاملتان المتزامنتان «لا حجزَ معلّقاً» معاً فتُدخلان
    // حجزَين. القفلُ يُسلسلهما: الثانيةُ تنتظر التزامَ الأولى ثم ترى حجزَها
    // المعلّق فتُرفض. على SQLite المعاملةُ تسلسليّةٌ أصلاً.
    final order = await _db.lockTableOrder(orderId);
    if (!kLiveTableOrderStatuses.contains(order.status)) {
      throw TableTransitionException(
          'لا تُسجَّل دفعةٌ على طلبٍ حالتُه ${order.status}');
    }

    await _requireNoPendingPayment(orderId);

    final due = _units((await _totalsOf(order)).total);
    final already = _units(order.paidAmount);
    final asked = parts.fold<int>(0, (sum, p) => sum + _units(p.amount));
    if (already + asked > due) {
      throw TableTransitionException(
          'الدفعةُ ${asked / TableSessionService._factor} تتجاوز المتبقّي '
          '${(due - already) / TableSessionService._factor}');
    }

    final ids = <int>[];
    for (final part in parts) {
      ids.add(await _db.into(_db.tableOrderPayments).insert(
            TableOrderPaymentsCompanion.insert(
              tableOrderId: orderId,
              amount: part.amount,
              splitLabel: Value(part.splitLabel),
              paidAt: Value(DateTime.now()),
              status: const Value('pending'),
              globalId: Value(part.paymentGid ?? UuidV7.generate()),
            ),
          ));
      await _log(
        userId: userId,
        userName: userName ?? 'مجهول',
        action: action,
        tableId: order.tableId,
        description: describe(part),
        amount: part.amount,
      );
    }

    await (_db.update(_db.tableOrders)..where((o) => o.id.equals(orderId)))
        .write(TableOrdersCompanion(
            paidAmount:
                Value((already + asked) / TableSessionService._factor)));
    if (already + asked >= due) {
      await _db.updateTableStatus(order.tableId, TableStatus.paid);
    }
    return ids;
  }

  /// حجزٌ معلّقٌ يعني ترحيلاً جارياً أو انهياراً تركه. حجزٌ ثانٍ فوقه يُراكم
  /// مالاً لا سندَ له، وإغلاقٌ أو نقلٌ أو دمجٌ تحته يفصل المالَ عن بنوده:
  /// يُثبَّت أو يُحرَّر قبل أيٍّ منها.
  Future<void> _requireNoPendingPayment(int orderId) async {
    final pending = (await pendingReservations(orderId)).firstOrNull;
    if (pending == null) return;
    throw TableTransitionException(
        'على هذا الطلب حجزٌ معلّقٌ (#${pending.id}) — '
        '${await _db.describeTableHold(pending)} — ثبّته أو حرّره أوّلاً');
  }

  Future<bool> _isSettledOn(int reservationId, int invoiceId) async =>
      await (_db.select(_db.tableOrderPayments)
            ..where((p) =>
                p.id.equals(reservationId) & p.invoiceId.equals(invoiceId)))
          .getSingleOrNull() !=
      null;

  Future<TableOrderPayment> _confirm({
    required int reservationId,
    required int invoiceId,
  }) async {
    final confirmed = await (_db.update(_db.tableOrderPayments)
          ..where(
              (p) => p.id.equals(reservationId) & p.status.equals('pending')))
        .writeReturning(TableOrderPaymentsCompanion(
      invoiceId: Value(invoiceId),
      status: const Value('settled'),
    ));
    if (confirmed.isEmpty) {
      throw TableTransitionException(
          'لا حجزَ معلّقٌ بالرقم #$reservationId ليُثبَّت');
    }
    return confirmed.single;
  }

  Future<void> _release({
    required int reservationId,
    required String reason,
    required int? userId,
    required String? userName,
  }) async {
    Future<TableOrderPayment> pending() async =>
        await (_db.select(_db.tableOrderPayments)
              ..where((p) =>
                  p.id.equals(reservationId) & p.status.equals('pending')))
            .getSingleOrNull() ??
        (throw TableTransitionException(
            'لا حجزَ معلّقٌ بالرقم #$reservationId ليُحرَّر'));

    final order = await _db.lockTableOrder((await pending()).tableOrderId);
    // يُعاد السؤالُ بعد القفل: تحريران متزامنان كانا يردّان المبلغَ مرّتين.
    final row = await pending();

    await (_db.delete(_db.tableOrderPayments)
          ..where((p) => p.id.equals(reservationId)))
        .go();

    final restored = _units(order.paidAmount) - _units(row.amount);
    await (_db.update(_db.tableOrders)..where((o) => o.id.equals(order.id)))
        .write(TableOrdersCompanion(
            paidAmount: Value(
                restored < 0 ? 0 : restored / TableSessionService._factor)));

    // الحالةُ تُشتقّ من جديدٍ لا تُفترَض: الطاولةُ قد تكون قُلبت «مدفوعة» عند
    // الحجز، وردُّ المبلغِ يُعيدها مشغولةً ما لم تبلغها دفعاتٌ أخرى.
    if (restored < _units((await _totalsOf(order)).total)) {
      await _db.updateTableStatus(order.tableId, TableStatus.occupied);
    }

    await _log(
      userId: userId,
      userName: userName ?? 'مجهول',
      action: 'table_payment_released',
      tableId: order.tableId,
      description: 'تحريرُ حجزٍ #$reservationId — $reason',
      amount: row.amount,
    );
  }

  /// يُلغي طلباً حيّاً فارغاً تُرك على طاولةٍ «متاحة» (الخروجُ من شاشة الطاولة
  /// بسلّةٍ فارغةٍ يقلب الحالةَ وحدَها)، قبل أن تستقبل الطاولةُ طلباً آخر —
  /// وإلا صار عليها طلبان حيّان. وإن حمل بنوداً أو مالاً يُرفَض.
  Future<void> _retireAbandonedOrder(RestaurantTable table) async {
    final left = await _db.getActiveOrderForTable(table.id);
    if (left == null) return;
    if (left.paidAmount > 0 ||
        (await _db.getTableOrderItems(left.id)).isNotEmpty) {
      throw TableTransitionException(
          'على ${table.name} الطلبُ #${left.id} ما زال مفتوحاً');
    }
    await (_db.update(_db.tableOrders)..where((o) => o.id.equals(left.id)))
        .write(TableOrdersCompanion(
      status: const Value('cancelled'),
      closedAt: Value(DateTime.now()),
    ));
  }
}
