// FYA-D / d7: the "pending activation" mark of an automatically created fiscal
// year and its grace period (owner decision 14-12-2026).
//
// A year the program opens by itself (start-up self-heal, the year that closing
// a year opens) is created WITHOUT a code, so selling never stops. When it is
// not the installation's first year it is marked
// `fy_activation.pending.<globalId>` = the creation instant (UTC, ISO-8601) in
// the existing `settings` table. After [kFyPendingGraceDays] days only the pure
// manual journal entry and the closing of an accounting period are refused on
// that year, until an Avalon activation code removes the mark. Nothing else is
// refused: sales, purchases, vouchers, returns and every automatic posting.
//
// Pure Dart (no database, no Flutter). The database side is
// lib/data/database/fiscal_year_pending.dart.

import 'fy_activation_markers.dart';

/// Grace period, in days, from the creation of an automatic year to the first
/// refusal. One constant: the owner may change it by decision.
const int kFyPendingGraceDays = 30;

/// `fy_activation.pending.<globalId>`. Written by the host only (the whole
/// `fy_activation.` prefix is host owned), never from a client device and never
/// through `POST /api/settings`.
const String kFyPendingPrefix = 'fy_activation.pending.';

/// Activity-log action written when an automatic year is marked.
const String kFyPendingLogAction = 'fiscal_year_auto_created_pending';

/// What is refused after the grace period.
const String kFyPendingBlockedMessage =
    'سنة مالية أُنشئت تلقائياً وتنتظر رمز تفعيل من Avalon. '
    'فعّلها لمتابعة القيود اليدوية وإقفال الفترات.';

/// Key of the mark of a year: its global id, or `id<rowId>` when it has none.
String fyPendingKey({String? globalId, required int yearId}) =>
    '$kFyPendingPrefix${(globalId == null || globalId.isEmpty) ? 'id$yearId' : globalId}';

/// Every key under which the mark of a year may be stored.
List<String> fyPendingKeysOf({String? globalId, required int yearId}) => [
      if (globalId != null && globalId.isNotEmpty)
        fyPendingKey(globalId: globalId, yearId: yearId),
      fyPendingKey(yearId: yearId),
    ];

/// The creation instant stored in a mark, or null when it is unreadable.
DateTime? parseFyPendingCreated(String? text) =>
    text == null ? null : DateTime.tryParse(text.trim())?.toUtc();

/// Last instant of the grace period.
DateTime fyPendingDeadline(DateTime createdUtc) =>
    createdUtc.toUtc().add(const Duration(days: kFyPendingGraceDays));

/// The clock used for the decision: the device clock, but never earlier than
/// the trusted floor (the largest `issuedAt` ever accepted on this database).
/// Turning the device clock back below the floor therefore gives no extra days.
DateTime fyPendingEffectiveNow(DateTime nowUtc, DateTime? trustedFloor) =>
    maxFloor(nowUtc.toUtc(), trustedFloor)!;

/// True when the grace period of a year created at [createdUtc] is over.
/// The deadline itself still belongs to the grace period.
bool fyPendingPastGrace({
  required DateTime createdUtc,
  required DateTime nowUtc,
  DateTime? trustedFloor,
}) =>
    fyPendingEffectiveNow(nowUtc, trustedFloor)
        .isAfter(fyPendingDeadline(createdUtc));

/// Whole days left before the first refusal (0 on the last day, negative after).
int fyPendingDaysLeft({
  required DateTime createdUtc,
  required DateTime nowUtc,
  DateTime? trustedFloor,
}) {
  final left = fyPendingDeadline(createdUtc)
      .difference(fyPendingEffectiveNow(nowUtc, trustedFloor));
  return left.isNegative ? -((-left).inDays + 1) : left.inDays;
}

/// A year marked pending, as the screens and the guard see it.
class FyPendingYear {
  const FyPendingYear({
    required this.yearId,
    required this.name,
    required this.startDate,
    required this.createdUtc,
  });

  final int yearId;
  final String name;
  final DateTime startDate;
  final DateTime createdUtc;
}

/// What the start-up notice says about one pending year.
class FyPendingNotice {
  const FyPendingNotice(this.year, this.daysLeft, this.blocked);

  final FyPendingYear year;

  /// Days left before the first refusal (negative once it started).
  final int daysLeft;

  /// True once the grace period is over: manual entries and period closes are
  /// refused on this year.
  final bool blocked;

  /// The Arabic text of the notice.
  String get message => blocked
      ? kFyPendingBlockedMessage
      : 'السنة المالية «${year.name}» أُنشئت تلقائياً وتنتظر رمز تفعيل من Avalon. '
          'متبقٍ $daysLeft يوماً قبل أن تُمنع القيود اليدوية وإقفال الفترات '
          '(البيع والشراء والسندات والمرتجعات لا تتأثر).';
}

/// The refusal raised after the grace period. The text is the Arabic message,
/// so a screen can show the exception as it is.
class FiscalYearActivationPendingException implements Exception {
  const FiscalYearActivationPendingException(
      [this.message = kFyPendingBlockedMessage]);

  final String message;

  @override
  String toString() => message;
}
