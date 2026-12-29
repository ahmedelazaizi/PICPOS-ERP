// أوامرُ الحجز على الرئيسي. القواعدُ في `TableBookingService`؛ والحجزُ يصل الفرعيَّ
// بسحب `table_bookings`، فلا يعود في النتيجة (اسمُ الضيف وهاتفُه).
part of 'table_command_service.dart';

extension TableBookingCommands on TableCommandService {
  Future<TableCommandResult> book(TableActor actor, BookTableCommand command) =>
      _run(command, () async {
        await TableBookingService(_db).book(
          TableBookingDraft(
            tableId: (await _table(command.tableGid)).id,
            guestName: command.guestName,
            guestCount: command.guestCount,
            startsAt: command.startsAt,
            durationMin: command.durationMin,
            partyId: await _partyId(command.customerGid),
            phone: command.phone,
            notes: command.notes,
          ),
          userId: actor.userId,
          userName: actor.userName,
        );
        return const _Touched({});
      }, tableGid: command.tableGid);

  Future<TableCommandResult> cancelBooking(
          TableActor actor, CancelBookingCommand command) =>
      _onBooking(
          command,
          (booking) => TableBookingService(_db).cancelBooking(
                bookingId: booking.id,
                reason: command.reason,
                userId: actor.userId,
                userName: actor.userName,
              ));

  Future<TableCommandResult> noShowBooking(
          TableActor actor, NoShowBookingCommand command) =>
      _onBooking(
          command,
          (booking) => TableBookingService(_db).markNoShow(
                bookingId: booking.id,
                userId: actor.userId,
                userName: actor.userName,
              ));

  Future<TableCommandResult> seatBooking(
          TableActor actor, SeatBookingCommand command) =>
      _run(command, () async {
        final opened = await TableBookingService(_db).seat(
          bookingId: (await _booking(command.bookingGid)).id,
          userId: actor.userId,
          userName: actor.userName,
          taxRate: await readDefaultTaxFraction(_db.getSettingValue),
        );
        return _Touched({opened}, subject: opened);
      });

  Future<TableCommandResult> _onBooking(TableBookingCommand command,
          Future<void> Function(TableBookingData booking) body) =>
      _run(command, () async {
        final booking = await _booking(command.bookingGid);
        await body(booking);
        return _Touched(const {}, tables: {booking.tableId});
      });

  Future<TableBookingData> _booking(String gid) async =>
      await (_db.select(_db.tableBookings)
            ..where((b) => b.globalId.equals(gid) & b.deletedAt.isNull()))
          .getSingleOrNull() ??
      (throw TableApiException(TableErrorCode.notFound));
}
