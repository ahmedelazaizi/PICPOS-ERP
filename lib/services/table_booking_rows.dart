// قراءةُ حجوز الطاولات وختمُ حضورها داخل معاملة المستدعي. تشترك فيها خدمةُ الحجز
// وخدمةُ الجلسة: فتحُ طاولةٍ أثناء حجزها هو حضورُ ضيوفه.
import 'package:drift/drift.dart';

import '../core/utils/uuid_v7.dart';
import '../data/database/database.dart';
import '../domain/models/table_booking_rules.dart';

extension BookingWindowOf on TableBookingData {
  TableBookingWindow get window => TableBookingWindow(startsAt, durationMin);

  bool heldAt(DateTime now) =>
      status == TableBookingStatus.booked && window.covers(now);
}

extension TableBookingRows on AppDatabase {
  /// الحجوزُ المنتظرة، الأقربُ أوّلاً. [tableId] يقصرها على طاولة.
  Future<List<TableBookingData>> waitingBookings({int? tableId}) {
    final query = select(tableBookings)
      ..where((b) =>
          b.status.equals(TableBookingStatus.booked) & b.deletedAt.isNull())
      ..orderBy([
        (b) => OrderingTerm.asc(b.startsAt),
        (b) => OrderingTerm.asc(b.id),
      ]);
    if (tableId != null) query.where((b) => b.tableId.equals(tableId));
    return query.get();
  }

  /// الحجزُ القائمُ على [tableId] في [now]، أو `null`.
  Future<TableBookingData?> currentBookingOf(int tableId, DateTime now) async =>
      (await waitingBookings(tableId: tableId))
          .where((b) => b.heldAt(now))
          .firstOrNull;

  /// الطاولاتُ المحجوزةُ في [now].
  Future<Set<int>> tablesBookedAt(DateTime now) async => {
        for (final b in await waitingBookings())
          if (b.heldAt(now)) b.tableId,
      };

  /// يربط [booking] بالجلسة [orderId] التي فتحها حضورُ ضيوفه، ويكتب على الطلب
  /// عميلَه: المسجَّلَ إن كان مسجَّلاً، وإلا اسمَه نصّاً بلا طرفٍ جديد.
  Future<void> seatBooking(
    TableBookingData booking,
    int orderId, {
    required String tableName,
    required int? userId,
    required String userName,
  }) async {
    await writeBooking(
        booking,
        TableBookingsCompanion(
          status: const Value(TableBookingStatus.seated),
          tableOrderId: Value(orderId),
        ));
    await (update(tableOrders)..where((o) => o.id.equals(orderId)))
        .write(TableOrdersCompanion(
      customerId: Value(booking.partyId),
      customerName: Value(booking.partyId == null ? booking.guestName : null),
    ));
    await logActivity(
      userId: userId,
      userName: userName,
      action: 'table_booking_seat',
      entityType: 'table',
      entityId: booking.tableId,
      description: 'حضور حجز ${booking.guestName} على $tableName — '
          'الطلب #$orderId',
    );
  }

  Future<void> writeBooking(
          TableBookingData booking, TableBookingsCompanion change) =>
      (update(tableBookings)..where((b) => b.id.equals(booking.id)))
          .write(change.copyWith(
              globalId: Value(booking.globalId ?? UuidV7.generate())));
}
