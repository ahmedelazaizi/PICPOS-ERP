/// Cash tender arithmetic for the payment dialog (display only).
///
/// The SERVER owns the real change and validation (`POST /api/m1/pos/sales`,
/// see `.agents/qa/cash_tendered_change.md`); this mirrors its rule so the
/// cashier sees the same figure before confirming. Amounts are JOD, three places.
class PosCashTender {
  PosCashTender._();

  static const _scale = 1000;

  /// Same tolerance as the server: tendered below the due by more than half a
  /// fils is refused.
  static bool isBelowDue(double tendered, double due) =>
      tendered + 0.0005 < due;

  /// `tendered − due`, rounded to three places and never negative.
  static double change(double tendered, double due) {
    if (!tendered.isFinite || !due.isFinite || isBelowDue(tendered, due)) {
      return 0;
    }
    final fils = (tendered * _scale).round() - (due * _scale).round();
    return fils <= 0 ? 0 : fils / _scale;
  }

  /// How much is still missing (zero when covered).
  static double shortBy(double tendered, double due) =>
      isBelowDue(tendered, due) ? ((due - tendered) * _scale).round() / _scale : 0;
}
