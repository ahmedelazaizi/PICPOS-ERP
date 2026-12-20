import '../../../domain/repositories/treasury_repository.dart';
import '../../../services/client_write_interceptor.dart';

Future<ShiftCloseResult?> closeShiftOnHost(
    int userId, double actualCash, double actualCard) async {
  ShiftCloseResult? notice;
  await ClientWriteInterceptor.closeShift(
    userId: userId,
    actualCash: actualCash,
    actualCard: actualCard,
    onCashNotDelivered: (amount, reason) {
      if (amount != null) {
        notice = ShiftCloseResult(
          cashNotDeliveredAmount: amount,
          cashNotDeliveredReason: reason,
        );
      }
    },
  );
  return notice;
}
