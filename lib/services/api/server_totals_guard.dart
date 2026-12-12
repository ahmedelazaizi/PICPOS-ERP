// ═══════════════════════════════════════════════════════════════════════════
// SERVER TOTALS GUARD — المصدرُ الواحدُ لحارس «الخادمُ يشتقّ والعميلُ يُدخِل»
// ═══════════════════════════════════════════════════════════════════════════
//
// DEFECT-063: the server must never be the place where a phone/thin client's
// derived money (line totals, tax, invoice totals, landed-cost allocation)
// becomes truth. The sales path already recomputes everything and answers a
// wrong figure with 422 `totals_mismatch`; every other writer shares THIS
// tolerance, response and company-tax lookup so the contract has one source.

import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../data/database/database.dart';
import '../../domain/models/default_tax_rate.dart';

/// Currency-rounding tolerance for comparing a client figure with the server's.
const double kServerTotalsTolerance = 0.005;

/// The stable machine code of the rejection (sales, purchases, quotations…).
const String kTotalsMismatchCode = 'totals_mismatch';

/// A finite number from a loosely-typed JSON value, else `null`.
double? finiteAmount(Object? value) {
  final parsed = double.tryParse('$value');
  return parsed != null && parsed.isFinite ? parsed : null;
}

/// `true` when [supplied] is not a finite number within the tolerance of
/// [expected] (a non-numeric figure is a mismatch, never a silent zero).
bool suppliedAmountDiffers(Object? supplied, double expected) {
  final parsed = finiteAmount(supplied);
  return parsed == null || (parsed - expected).abs() > kServerTotalsTolerance;
}

/// 422 `totals_mismatch` naming the offending [fields].
Response totalsMismatchResponse(List<String> fields) => Response(
  422,
  body: json.encode({
    'success': false,
    'error': kTotalsMismatchCode,
    'code': kTotalsMismatchCode,
    'message': 'تغيرت أسعار أو ضرائب السلة. أعد المعاينة ثم أعد المحاولة.',
    'fields': fields,
  }),
  headers: {'Content-Type': 'application/json'},
);

/// The company default VAT as a PERCENT (16, not 0.16) — the same
/// single source `readDefaultTaxPercent` (`pos_default_tax_rate`, else 16).
Future<double> serverDefaultTaxPercent(AppDatabase db) =>
    readDefaultTaxPercent(db.getSettingValue);
