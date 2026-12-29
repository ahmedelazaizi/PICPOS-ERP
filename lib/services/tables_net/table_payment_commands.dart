// أوامرُ الدفع على الرئيسي: حجزٌ بمعرّف الجهاز، واستعلام، وتحرير، وتثبيت؛
// والرابطُ الذي يثبّت الحجزَ داخل معاملة الفاتورة (`POST /api/sales`).
//
// حسابُ المال والسجلُّ في `TableSessionService`؛ وهنا ما يخصّ السلك: المعرّفُ
// العامّ ← الصفّ، وأكوادُ الرفض، ومفتاحُ التكرار ([TableCommandRunner]).
//
// كلُّ قرارٍ يُبنى على ما يُقرأ **بعد** قفل الطلب: قبله قد يكون جهازٌ آخر ثبّت
// الحجزَ أو حرّره.
//
// ⚠️ لا يُفحص صلاحيةً: المسارُ يفحص `TableOp.permission` قبل النداء.
import 'package:drift/drift.dart';

import '../../core/i18n/tr.dart';
import '../../core/utils/financial_utils.dart';
import '../../data/database/database.dart';
import '../../domain/models/table_status.dart';
import '../table_billing.dart';
import '../table_session_service.dart';
import 'table_branch_gate.dart';
import 'table_command_runner.dart';
import 'table_hold_info.dart';
import 'table_locks.dart';
import 'table_views.dart';
import 'table_wire.dart';

class TablePaymentCommands implements TablePaymentApi, TableSaleLink {
  TablePaymentCommands(
    this._db, {
    void Function(List<String> tables)? onCommitted,
  })  : _session = TableSessionService(_db),
        _runner = TableCommandRunner(_db, onCommitted: onCommitted);

  final AppDatabase _db;
  final TableSessionService _session;
  final TableCommandRunner _runner;
  late final TableViewLoader _views = TableViewLoader(_db, _session);

  static int _units(double amount) => FinancialUtils.toMinorUnits(amount);

  static int _sum(Iterable<TableOrderPayment> rows) =>
      rows.fold(0, (sum, p) => sum + _units(p.amount));

  @override
  Future<TablePaymentResult> reserve(
      TableActor actor, ReservePaymentCommand command) async {
    final parts = command.parts;
    final gids = [for (final p in parts) p.paymentGid];
    if (parts.isEmpty || gids.toSet().length != gids.length) {
      throw TableApiException(TableErrorCode.validationFailed);
    }
    return _run(command, () async {
      final order = await _lockOrder(command.orderGid);
      final held = await _payments(gids);
      if (held.isEmpty) {
        await _requireRoom(order, parts);
        await _session.reservePayments(
          orderId: order.id,
          parts: [
            for (final p in parts)
              (
                amount: p.amount,
                splitLabel: p.splitLabel,
                paymentGid: p.paymentGid,
              ),
          ],
          userId: actor.userId,
          userName: actor.userName,
        );
      } else {
        _requireSameHold(order, parts, held);
      }
      return _result(order.id, gids);
    });
  }

  @override
  Future<TablePaymentState> status(TableActor actor, String paymentGid) async {
    final row = (await _payments([paymentGid])).firstOrNull;
    if (row == null) return _absent(paymentGid);
    final state =
        (await _result(row.tableOrderId, [paymentGid])).payments.single;
    if (state.status != TablePaymentStatus.pending) return state;
    final unlinked = await _db.unlinkedTableInvoice(
        await _session.pendingReservations(row.tableOrderId));
    return TablePaymentState(
      paymentGid: state.paymentGid,
      status: state.status,
      orderGid: state.orderGid,
      amount: state.amount,
      splitLabel: state.splitLabel,
      heldBy: await _db.tableHolderName(row),
      heldAt: row.paidAt,
      unlinkedInvoiceGid: unlinked?.globalId,
      unlinkedInvoiceNumber: unlinked?.invoiceNumber,
    );
  }

  @override
  Future<TablePaymentResult> release(
          TableActor actor, ReleasePaymentCommand command) =>
      _run(command, () async {
        final held = await _lockPayment(command.paymentGid);
        if (held == null) {
          return TablePaymentResult(payments: [_absent(command.paymentGid)]);
        }
        if (_isSettled(held)) {
          throw TableApiException(TableErrorCode.paymentAlreadySettled);
        }
        await _session.releaseReservation(
          reservationId: held.id,
          reason: command.reason,
          userId: actor.userId,
          userName: actor.userName,
        );
        return _result(held.tableOrderId, [command.paymentGid]);
      });

  @override
  Future<TablePaymentResult> resolve(
          TableActor actor, ResolvePaymentCommand command) =>
      _run(command, () async {
        final held = await _lockPayment(command.paymentGid);
        if (held == null) {
          return TablePaymentResult(payments: [_absent(command.paymentGid)]);
        }
        if (_isSettled(held)) {
          throw TableApiException(TableErrorCode.paymentAlreadySettled);
        }
        // حصصُ الفاتورة الواحدة حُجزت معاً فتُحسَم معاً.
        final group = await _session.pendingReservations(held.tableOrderId);
        final invoiceGid = command.invoiceGlobalId;
        if (invoiceGid == null) {
          await _releaseByHand(actor, group, command.reason);
        } else {
          await _linkByHand(actor, group, invoiceGid);
        }
        return _result(
            held.tableOrderId, [for (final p in group) ?p.globalId]);
      });

  Future<void> _releaseByHand(
      TableActor actor, List<TableOrderPayment> group, String reason) async {
    final issued = await _db.unlinkedTableInvoice(group);
    if (issued != null) {
      throw TableApiException(TableErrorCode.transitionRejected,
          serverMessage: tr(
              'صدرت الفاتورة {p0} بمبلغ هذه الدفعة ولم تُربط بها. اربط الدفعة بالفاتورة بدل تحريرها.',
              {'p0': issued.invoiceNumber}));
    }
    final who = await _db.describeTableHold(group.first);
    for (final p in group) {
      await _session.releaseReservation(
        reservationId: p.id,
        reason: 'تحريرٌ يدويّ: $reason ($who)',
        userId: actor.userId,
        userName: actor.userName,
      );
    }
  }

  Future<void> _linkByHand(TableActor actor, List<TableOrderPayment> group,
      String invoiceGlobalId) async {
    final invoice = await _lockTableInvoice(invoiceGlobalId);
    if (_sum(group) != _units(invoice.total)) {
      throw TableApiException(TableErrorCode.paymentMismatch);
    }
    for (final p in group) {
      await _requireUncovered(invoice, p);
      await _settle(actor, p, invoice.id);
    }
  }

  @override
  Future<TablePaymentResult> confirm(
          TableActor actor, ConfirmPaymentCommand command) =>
      _run(command, () async {
        final held = await _lockPayment(command.paymentGid);
        if (held == null) {
          throw TableApiException(TableErrorCode.paymentNotReserved);
        }
        final invoice = await _lockTableInvoice(command.invoiceGlobalId);
        if (!_isSettled(held)) {
          await _requireUncovered(invoice, held);
          await _settle(actor, held, invoice.id);
        } else if (held.invoiceId != invoice.id) {
          throw TableApiException(TableErrorCode.paymentAlreadySettled);
        }
        return _result(held.tableOrderId, [command.paymentGid]);
      });

  /// يقفل طلبَ [paymentGids] ويعيد حجوزَها المعلّقة، أو يرمي سببَ الرفض.
  ///
  /// تُنادى في **أوّل** معاملة الفاتورة: الطاولةُ تُقفل قبل صفوف البيع كما في
  /// كلِّ أمر طاولة، والفاتورةُ المرفوضةُ تُرفض قبل أن تكتب شيئاً.
  Future<List<TableOrderPayment>> lockForSale(List<String> paymentGids) async {
    if (paymentGids.isEmpty) {
      throw TableApiException(TableErrorCode.paymentRequired);
    }
    if (paymentGids.toSet().length != paymentGids.length) {
      throw TableApiException(TableErrorCode.paymentMismatch);
    }
    final orders = {
      for (final p in await _payments(paymentGids)) p.tableOrderId,
    };
    if (orders.isEmpty) {
      throw TableApiException(TableErrorCode.paymentNotReserved);
    }
    if (orders.length > 1) {
      throw TableApiException(TableErrorCode.paymentMismatch);
    }
    await _db.lockTableOrder(orders.single);
    final held = await _payments(paymentGids);
    if (held.length != paymentGids.length || held.any(_isSettled)) {
      throw TableApiException(TableErrorCode.paymentNotReserved);
    }
    return held;
  }

  @override
  Future<void> settleWithinSale({
    required TableActor actor,
    required List<String> paymentGids,
    required int invoiceId,
    required double invoiceTotal,
  }) async {
    final held = await lockForSale(paymentGids);
    if (_sum(held) != _units(invoiceTotal)) {
      throw TableApiException(TableErrorCode.paymentMismatch);
    }
    final orderId = held.first.tableOrderId;
    final order = await _db.lockTableOrder(orderId);
    if (actor.origin != TableOrigin.host) {
      await TableBranchGate(_db).requireOrders(actor.userId, [order]);
    }
    // المبلغُ وحدَه لا يقول ما بيع: 10 مياه بـ1.000 تساوي ستيكاً بـ10.000.
    final billing = await TableBilling.of(_db, order, allBut: invoiceId);
    if (!await billing.accepts(_db, invoiceId,
        last: await _session.amountDue(orderId) == 0)) {
      throw TableApiException(TableErrorCode.orderChanged);
    }
    for (final payment in held) {
      await _settle(actor, payment, invoiceId);
    }
  }

  // ── الحراس ────────────────────────────────────────────────────────────────

  /// حارسا `reservePayments` نفساهما، يُسألان هنا أوّلاً ليأخذا كودَيهما على
  /// السلك. الطلبُ المغلقُ يبقى رفضُه لها (رسالتُها تذكر حالتَه).
  Future<void> _requireRoom(
      TableOrder order, List<TablePaymentPart> parts) async {
    if (!kLiveTableOrderStatuses.contains(order.status)) return;
    final held = (await _session.pendingReservations(order.id)).firstOrNull;
    if (held != null) throw await _db.tablePaymentInProgress(held);
    final asked = parts.fold<int>(0, (sum, p) => sum + _units(p.amount));
    if (asked > _units(await _session.amountDue(order.id))) {
      throw TableApiException(TableErrorCode.paymentExceedsDue);
    }
  }

  /// المعرّفاتُ موجودة: إعادةُ الأمر نفسِه، أو معرّفٌ مستعمَلٌ لغيره.
  static void _requireSameHold(TableOrder order, List<TablePaymentPart> parts,
      List<TableOrderPayment> held) {
    final byGid = {for (final p in held) p.globalId: p};
    final same = parts.every((part) {
      final row = byGid[part.paymentGid];
      return row != null &&
          row.tableOrderId == order.id &&
          _units(row.amount) == _units(part.amount);
    });
    if (!same) throw TableApiException(TableErrorCode.paymentMismatch);
  }

  /// فاتورةُ الاستئناف تغطّي طلباً واحداً، ولا تُربط بها دفعاتٌ فوق إجماليها.
  Future<void> _requireUncovered(
      SalesInvoiceData invoice, TableOrderPayment held) async {
    final linked = await (_db.select(_db.tableOrderPayments)
          ..where((p) => p.invoiceId.equals(invoice.id)))
        .get();
    if (linked.any((p) => p.tableOrderId != held.tableOrderId) ||
        _sum([...linked, held]) > _units(invoice.total)) {
      throw TableApiException(TableErrorCode.paymentMismatch);
    }
  }

  static bool _isSettled(TableOrderPayment p) =>
      p.status == TablePaymentStatus.settled.wire;

  // ── القراءةُ والقفل ───────────────────────────────────────────────────────

  Future<TableOrder> _lockOrder(String gid) async {
    final order = await (_db.select(_db.tableOrders)
          ..where((o) => o.globalId.equals(gid)))
        .getSingleOrNull();
    if (order == null) throw TableApiException(TableErrorCode.notFound);
    return _db.lockTableOrder(order.id);
  }

  /// الدفعةُ كما صارت بعد قفل طلبها، أو `null` إن لم تكن على الرئيسي.
  Future<TableOrderPayment?> _lockPayment(String gid) async {
    final row = (await _payments([gid])).firstOrNull;
    if (row == null) return null;
    await _db.lockTableOrder(row.tableOrderId);
    return (await _payments([gid])).firstOrNull;
  }

  Future<List<TableOrderPayment>> _payments(List<String> gids) =>
      (_db.select(_db.tableOrderPayments)
            ..where((p) => p.globalId.isIn(gids))
            ..orderBy([(p) => OrderingTerm.asc(p.id)]))
          .get();

  /// القفلُ يُسلسل استئنافَين من طلبين على فاتورةٍ واحدة.
  Future<SalesInvoiceData> _lockTableInvoice(String globalId) async {
    if (_db.isPostgres) {
      await _db.customSelect(
        'SELECT id FROM sales_invoices WHERE global_id = ? FOR UPDATE',
        variables: [Variable.withString(globalId)],
      ).get();
    }
    final invoice = await (_db.select(_db.salesInvoices)
          ..where((i) => i.globalId.equals(globalId)))
        .getSingleOrNull();
    if (invoice == null) throw TableApiException(TableErrorCode.notFound);
    if (invoice.saleType != kTableSaleType ||
        const {'voided', 'cancelled'}.contains(invoice.status)) {
      throw TableApiException(TableErrorCode.paymentMismatch);
    }
    return invoice;
  }

  // ── الكتابةُ والنتيجة ─────────────────────────────────────────────────────

  Future<void> _settle(
          TableActor actor, TableOrderPayment payment, int invoiceId) =>
      _session.confirmPayment(
        reservationId: payment.id,
        invoiceId: invoiceId,
        userId: actor.userId,
        userName: actor.userName,
      );

  Future<TablePaymentResult> _run(TableCommand command,
          Future<TablePaymentResult> Function() body) async =>
      TablePaymentResult.fromJson(
          await _runner.run(command, () async => (await body()).toJson()));

  /// حالةُ [gids] بترتيبها، ومعها الطلب.
  Future<TablePaymentResult> _result(int orderId, List<String> gids) async {
    final order = (await _views.orders([orderId])).single;
    final byGid = {for (final p in order.payments) p.paymentGid: p};
    return TablePaymentResult(
      payments: [for (final gid in gids) byGid[gid] ?? _absent(gid)],
      order: order,
    );
  }

  static TablePaymentState _absent(String gid) => TablePaymentState(
      paymentGid: gid, status: TablePaymentStatus.notFound);
}
