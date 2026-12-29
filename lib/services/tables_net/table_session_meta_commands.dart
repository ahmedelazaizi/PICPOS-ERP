// أوامرُ رأس الطلب على الرئيسي: عددُ الضيوف والعميل. القواعدُ والسجلُّ في
// `TableSessionMetaService`؛ وهنا القفلُ ومفتاحُ التكرار واللقطة.
part of 'table_command_service.dart';

extension TableSessionMetaCommands on TableCommandService {
  Future<TableCommandResult> setGuestCount(
          TableActor actor, SetGuestCountCommand command) =>
      _onLiveOrder(
          command,
          (order) => TableSessionMetaService(_db).setGuestCount(
                orderId: order.id,
                guestCount: command.guestCount,
                userId: actor.userId,
                userName: actor.userName,
              ));

  Future<TableCommandResult> setCustomer(
          TableActor actor, SetOrderCustomerCommand command) =>
      _onLiveOrder(command, (order) async {
        await TableSessionMetaService(_db).setCustomer(
          orderId: order.id,
          customerId: await _partyId(command.customerGid),
          customerName: command.customerName,
          userId: actor.userId,
          userName: actor.userName,
        );
      });

  Future<int?> _partyId(String? gid) async {
    if (gid == null) return null;
    final party = await (_db.select(_db.parties)
          ..where((p) => p.globalId.equals(gid) & p.deletedAt.isNull()))
        .getSingleOrNull();
    if (party == null) throw TableApiException(TableErrorCode.notFound);
    return party.id;
  }
}
