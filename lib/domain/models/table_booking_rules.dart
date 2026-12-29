// قواعدُ حجز الطاولة: متى تكون الطاولةُ محجوزة، ومتى يتداخل حجزان. دوالُّ خالصةٌ
// يستعملها الرئيسي عند الكتابة والشاشاتُ عند العرض.
import 'table_status.dart';

/// `table_bookings.status`.
abstract final class TableBookingStatus {
  static const booked = 'booked';
  static const seated = 'seated';
  static const cancelled = 'cancelled';
  static const noShow = 'no_show';

  /// مضت مدّتُه ولم يحضر أحد. يكتبها الرئيسي عند الحجز التالي؛ وقبلها يقولها
  /// [TableBookingWindow.stateAt].
  static const expired = 'expired';
}

/// أطولُ حجز: يومٌ كامل.
const int kMaxBookingMinutes = 24 * 60;

/// زمنُ حجز: من [start] إلى [end]، ونهايتُه ليست منه (حجزٌ يبدأ لحظةَ انتهاء
/// الذي قبله لا يتداخل معه).
class TableBookingWindow {
  TableBookingWindow(this.start, int minutes)
      : end = start.add(Duration(minutes: minutes));

  final DateTime start;
  final DateTime end;

  bool covers(DateTime at) => !at.isBefore(start) && at.isBefore(end);

  bool overlaps(TableBookingWindow other) =>
      start.isBefore(other.end) && other.start.isBefore(end);

  bool endedBy(DateTime at) => !at.isBefore(end);

  /// الحالةُ كما تُعرَض: المحفوظةُ، إلا حجزاً مضت مدّتُه ولم يُكتب ذلك بعد.
  String stateAt(DateTime now, String stored) =>
      stored == TableBookingStatus.booked && endedBy(now)
          ? TableBookingStatus.expired
          : stored;
}

/// حالةُ الطاولة كما تُعرَض: المتاحةُ أثناء حجزها محجوزة. الحجزُ يُشتقّ ولا يُكتب
/// على الطاولة، فلا تعلق طاولةٌ «محجوزة» بعد مدّته.
String shownTableStatus(String stored, {required bool bookedNow}) =>
    stored == TableStatus.available && bookedNow
        ? TableStatus.reserved
        : stored;
