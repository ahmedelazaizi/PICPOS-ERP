// ن4: what the books refuse is an answer, not a fault. A device takes any 5xx for
// the main's own trouble and sends the row again for ever; the 422 made of these
// shows the reason and stops.
import '../../core/utils/accounting_post_failure.dart';
import '../credit_limit_guard.dart';

const String kCreditLimitExceededCode = 'credit_limit_exceeded';
const String kPeriodClosedCode = 'period_closed';
const String kFiscalYearMissingCode = 'fiscal_year_missing';

/// `validateFinancialPeriod` and the stock layer throw a plain [Exception] with
/// these words (the same ones `wh_error_classifier.dart` reads).
const _closed = ['فترة محاسبية مغلقة', 'سنة مالية مغلقة'];
const _missing = 'لا توجد سنة مالية';

/// The refusal [error] is, or `null` when nothing was decided about the
/// document: an entry that a busy or lost database stopped is worth sending
/// again ([isInternal]), one the chart of accounts refuses is not.
({String code, String message})? businessRefusalOf(
  Object error, {
  required bool Function(Object error) isInternal,
}) {
  if (error is CreditLimitExceededException) {
    return (code: kCreditLimitExceededCode, message: '$error');
  }
  if (error is AccountingPostFailedException) {
    return isInternal(error.cause)
        ? null
        : (
            code: kAccountingPostFailedCode,
            message: error.message.replaceAll('Exception: ', '')
          );
  }
  if (isInternal(error)) return null;
  final text = '$error'.replaceFirst('Exception: ', '');
  if (text.contains(_missing)) {
    return (code: kFiscalYearMissingCode, message: text);
  }
  return _closed.any(text.contains)
      ? (code: kPeriodClosedCode, message: text)
      : null;
}
