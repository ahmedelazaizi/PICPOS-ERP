// رأسُ الطلب وحجزُ الطاولة على كلّ جهاز: الفرعي يرسل الأمرَ إلى الرئيسي ثم يحدّث
// نسختَه، والرئيسي والمستقلّ يعملان على قاعدتهما (`super`).
import '../../core/i18n/tr.dart';
import '../../data/database/database.dart';
import '../table_booking_service.dart';
import '../table_session_meta_service.dart';
import '../table_session_service.dart' show TableTransitionException;
import 'branch_table_gateway.dart';
import 'remote_table_apis.dart';
import 'table_wire.dart';

class RemoteTableSessionMetaService extends TableSessionMetaService {
  // ignore: use_super_parameters
  RemoteTableSessionMetaService(AppDatabase db)
      : _gateway = BranchTableGateway(db),
        super(db);

  final BranchTableGateway _gateway;

  @override
  Future<void> setGuestCount({
    required int orderId,
    required int guestCount,
    required int? userId,
    required String userName,
  }) async {
    if (!BranchTableGateway.isBranch) {
      return super.setGuestCount(
          orderId: orderId,
          guestCount: guestCount,
          userId: userId,
          userName: userName);
    }
    final command = SetGuestCountCommand(
      idempotencyKey: newTableCommandKey(),
      orderGid: await _gateway.orderGid(orderId),
      guestCount: guestCount,
    );
    await _gateway.command(() => sendTableCommand(command));
  }

  @override
  Future<void> setCustomer({
    required int orderId,
    int? customerId,
    String? customerName,
    required int? userId,
    required String userName,
  }) async {
    if (!BranchTableGateway.isBranch) {
      return super.setCustomer(
          orderId: orderId,
          customerId: customerId,
          customerName: customerName,
          userId: userId,
          userName: userName);
    }
    final command = SetOrderCustomerCommand(
      idempotencyKey: newTableCommandKey(),
      orderGid: await _gateway.orderGid(orderId),
      customerGid:
          customerId == null ? null : await _gateway.partyGid(customerId),
      customerName: customerId == null ? customerName : null,
    );
    await _gateway.command(() => sendTableCommand(command));
  }
}

class RemoteTableBookingService extends TableBookingService {
  // ignore: use_super_parameters
  RemoteTableBookingService(AppDatabase db, {super.now})
      : _db = db,
        _gateway = BranchTableGateway(db),
        super(db);

  final AppDatabase _db;
  final BranchTableGateway _gateway;

  @override
  Future<void> book(
    TableBookingDraft draft, {
    required int? userId,
    required String userName,
  }) async {
    if (!BranchTableGateway.isBranch) {
      return super.book(draft, userId: userId, userName: userName);
    }
    final party = draft.partyId;
    final command = BookTableCommand(
      idempotencyKey: newTableCommandKey(),
      tableGid: await _gateway.tableGid(draft.tableId),
      guestName: draft.guestName,
      guestCount: draft.guestCount,
      startsAt: draft.startsAt,
      durationMin: draft.durationMin,
      customerGid: party == null ? null : await _gateway.partyGid(party),
      phone: draft.phone,
      notes: draft.notes,
    );
    await _gateway.command(() => sendTableCommand(command));
  }

  @override
  Future<void> cancelBooking({
    required int bookingId,
    required String reason,
    required int? userId,
    required String userName,
  }) async {
    if (!BranchTableGateway.isBranch) {
      return super.cancelBooking(
          bookingId: bookingId,
          reason: reason,
          userId: userId,
          userName: userName);
    }
    final command = CancelBookingCommand(
      idempotencyKey: newTableCommandKey(),
      bookingGid: await _gateway.bookingGid(bookingId),
      reason: reason,
    );
    await _gateway.command(() => sendTableCommand(command));
  }

  @override
  Future<void> markNoShow({
    required int bookingId,
    required int? userId,
    required String userName,
  }) async {
    if (!BranchTableGateway.isBranch) {
      return super.markNoShow(
          bookingId: bookingId, userId: userId, userName: userName);
    }
    final command = NoShowBookingCommand(
      idempotencyKey: newTableCommandKey(),
      bookingGid: await _gateway.bookingGid(bookingId),
    );
    await _gateway.command(() => sendTableCommand(command));
  }

  /// يعيد المعرّفَ **المحلّيَّ** للطلب كما وصل بالسحب.
  @override
  Future<int> seat({
    required int bookingId,
    required int? userId,
    required String userName,
    double taxRate = 0,
  }) async {
    if (!BranchTableGateway.isBranch) {
      return super.seat(
          bookingId: bookingId,
          userId: userId,
          userName: userName,
          taxRate: taxRate);
    }
    final command = SeatBookingCommand(
      idempotencyKey: newTableCommandKey(),
      bookingGid: await _gateway.bookingGid(bookingId),
    );
    final result = await _gateway.command(() => sendTableCommand(command));
    final order = await (_db.select(_db.tableOrders)
          ..where((o) => o.globalId.equals(result.orderGid ?? '')))
        .getSingleOrNull();
    if (order == null) {
      throw TableTransitionException(tr(
          'نُفّذت العملية على الجهاز الرئيسي ولم تصل نسختها إلى هذا الجهاز بعد. انتظر لحظة ثم أعد فتح الطاولة.'));
    }
    return order.id;
  }
}
