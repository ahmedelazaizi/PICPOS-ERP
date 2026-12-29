// أوامرُ `tables_host_v2`: رأسُ الطلب (الضيوف والعميل) وحجزُ الطاولة.
part of 'table_wire_commands.dart';

/// نصٌّ اختياريّ: الفارغُ كالغائب، وغيرُ النصّ `validation_failed`.
String? _optString(Map<String, dynamic> m, String key) {
  final v = m[key];
  if (v != null && v is! String) {
    throw TableApiException(TableErrorCode.validationFailed);
  }
  final text = (v as String?)?.trim() ?? '';
  return text.isEmpty ? null : text;
}

TableCommand _parseMetaCommand(
  TableOp op, {
  required String Function(String name) param,
  required Map<String, dynamic> body,
  required String idempotencyKey,
  required String? approvalProof,
}) {
  String required(String key) =>
      _optString(body, key) ??
      (throw TableApiException(TableErrorCode.validationFailed));
  int count(String key) {
    final value = _reqNum(body, key).toInt();
    if (value < 1) throw TableApiException(TableErrorCode.validationFailed);
    return value;
  }

  final k = idempotencyKey;
  final a = approvalProof;
  switch (op) {
    case TableOp.guests:
      return SetGuestCountCommand(
          idempotencyKey: k,
          approvalProof: a,
          orderGid: param('orderGid'),
          guestCount: count('guestCount'));
    case TableOp.customer:
      return SetOrderCustomerCommand(
          idempotencyKey: k,
          approvalProof: a,
          orderGid: param('orderGid'),
          customerGid: _optString(body, 'customerGid'),
          customerName: _optString(body, 'customerName'));
    case TableOp.book:
      final startsAt = DateTime.tryParse(required('startsAt'));
      if (startsAt == null) {
        throw TableApiException(TableErrorCode.validationFailed);
      }
      return BookTableCommand(
          idempotencyKey: k,
          approvalProof: a,
          tableGid: param('tableGid'),
          guestName: required('guestName'),
          guestCount: count('guestCount'),
          startsAt: startsAt,
          durationMin: count('durationMin'),
          customerGid: _optString(body, 'customerGid'),
          phone: _optString(body, 'phone'),
          notes: _optString(body, 'notes'));
    case TableOp.cancelBooking:
      return CancelBookingCommand(
          idempotencyKey: k,
          approvalProof: a,
          bookingGid: param('bookingGid'),
          reason: required('reason'));
    case TableOp.seatBooking:
      return SeatBookingCommand(
          idempotencyKey: k,
          approvalProof: a,
          bookingGid: param('bookingGid'));
    case TableOp.noShowBooking:
      return NoShowBookingCommand(
          idempotencyKey: k,
          approvalProof: a,
          bookingGid: param('bookingGid'));
    default:
      throw ArgumentError.value(op);
  }
}

/// عددُ ضيوف الجلسة. تجاوزُ السعة وافق عليه المستخدمُ على شاشته.
final class SetGuestCountCommand extends TableOrderCommand {
  SetGuestCountCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.orderGid,
    required this.guestCount,
  });
  final int guestCount;
  @override
  TableOp get op => TableOp.guests;
  @override
  Map<String, dynamic> toBody() => {'guestCount': guestCount};
}

/// عميلُ الطلب: مسجَّلٌ بمعرّفه العامّ، أو اسمٌ نصّيٌّ لا يُنشئ طرفاً، أو بلا
/// الاثنين «عميل نقدي».
final class SetOrderCustomerCommand extends TableOrderCommand {
  SetOrderCustomerCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.orderGid,
    this.customerGid,
    this.customerName,
  });
  final String? customerGid;
  final String? customerName;
  @override
  TableOp get op => TableOp.customer;
  @override
  Map<String, dynamic> toBody() =>
      {'customerGid': ?customerGid, 'customerName': ?customerName};
}

final class BookTableCommand extends TableTargetCommand {
  BookTableCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.tableGid,
    required this.guestName,
    required this.guestCount,
    required this.startsAt,
    required this.durationMin,
    this.customerGid,
    this.phone,
    this.notes,
  });
  final String guestName;
  final int guestCount;
  final DateTime startsAt;
  final int durationMin;
  final String? customerGid;
  final String? phone;
  final String? notes;
  @override
  TableOp get op => TableOp.book;
  @override
  Map<String, dynamic> toBody() => {
        'guestName': guestName,
        'guestCount': guestCount,
        'startsAt': startsAt.toUtc().toIso8601String(),
        'durationMin': durationMin,
        'customerGid': ?customerGid,
        'phone': ?phone,
        'notes': ?notes,
      };
}

/// أمرٌ على حجزٍ قائم.
sealed class TableBookingCommand extends TableCommand {
  TableBookingCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required this.bookingGid,
  });
  final String bookingGid;
  @override
  Map<String, String> get pathParams => {'bookingGid': bookingGid};
  @override
  Map<String, dynamic> toBody() => const {};
}

final class CancelBookingCommand extends TableBookingCommand {
  CancelBookingCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.bookingGid,
    required this.reason,
  });
  final String reason;
  @override
  TableOp get op => TableOp.cancelBooking;
  @override
  Map<String, dynamic> toBody() => {'reason': reason};
}

/// حضر الضيوف: تُفتح الجلسة، ورقمُها في `TableCommandResult.orderGid`.
final class SeatBookingCommand extends TableBookingCommand {
  SeatBookingCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.bookingGid,
  });
  @override
  TableOp get op => TableOp.seatBooking;
}

final class NoShowBookingCommand extends TableBookingCommand {
  NoShowBookingCommand({
    required super.idempotencyKey,
    super.approvalProof,
    required super.bookingGid,
  });
  @override
  TableOp get op => TableOp.noShowBooking;
}
