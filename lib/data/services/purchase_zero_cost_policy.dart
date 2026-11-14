import '../database/database.dart';
import 'purchase_cost_policy.dart' show PurchaseCostEditForbidden;

/// Setting key: may a purchase line carry a unit cost of 0 (bonus / free goods)?
/// Default TRUE (accountant decision 22 — «ضمن حرية الزبون»). Stored as the
/// strings 'true' / 'false' in the existing `settings` table (no schema change).
const String kPurchaseAllowZeroCostSettingKey = 'purchase_allow_zero_cost_lines';

/// Thrown when a zero-cost purchase line is refused (setting off) or a unit
/// cost is negative (always refused).
///
/// Extends [PurchaseCostEditForbidden] on purpose: every purchase endpoint
/// already maps that type to HTTP 422, so the API follows the same setting
/// without new handler code (it reads [errorCode] / the Arabic message).
class PurchaseZeroCostRejected extends PurchaseCostEditForbidden {
  const PurchaseZeroCostRejected(this.message);
  static const zeroCostCode = 'purchase_zero_cost_not_allowed';
  final String message;
  @override
  String get errorCode => zeroCostCode;
  @override
  String toString() => message;
}

/// Decision 22: zero-cost (bonus) lines are accepted by default and lower the
/// weighted average (Σ value / Σ quantity). Negative cost is never valid.
Future<void> assertPurchaseCostsAllowed(
  AppDatabase db,
  Iterable<double> unitCosts,
) async {
  final costs = unitCosts.toList();
  if (costs.any((c) => c < 0)) {
    throw const PurchaseZeroCostRejected(
      'تكلفة الوحدة في فاتورة الشراء لا يمكن أن تكون سالبة',
    );
  }
  if (!costs.any((c) => c == 0)) return;
  final raw = (await db.getSettingValue(kPurchaseAllowZeroCostSettingKey))
      ?.trim()
      .toLowerCase();
  if (raw == 'false' || raw == '0') {
    throw const PurchaseZeroCostRejected(
      'لا يُسمح بسطر شراء بتكلفة وحدة صفر (بونص) — الإعداد '
      '«السماح بسطور بتكلفة صفر في المشتريات» مُعطَّل.',
    );
  }
}

/// A purchase whose every line is worth nothing — «بونص عيني لاحق — إشعار»:
/// stock in, weighted average down, no payable, no journal entry.
bool isBonusOnlyPurchase({required double total, required double taxTotal}) =>
    total.abs() < 0.0000001 && taxTotal.abs() < 0.0000001;
