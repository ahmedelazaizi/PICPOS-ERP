// Sale-line tax guard for the LAN host (POST /api/sales, the M1 POS sale that
// delegates to it, and the replacement-sale leg of an exchange).
//
// The host recomputes totals from the line `taxRate` the client states, so a
// zeroed rate with a consistent `taxAmount`/`total` is never a `totals_mismatch`.
// The permission that lets a cashier change the tax (`pos_tax_toggle`) used to
// be a UI-only check. Owner decision (a)+(c):
//   (a) a line rate that differs from the expected one needs `pos_tax_toggle`
//       granted UNCONDITIONALLY (a `cond:` grant is `approval_required`);
//   (c) a differing rate must be on the allowed ladder (`TaxRatePolicy`), even
//       for the holder of the permission.
// The expected rate is the ONE effective rate (`effectiveItemTaxRate`), never
// the raw product rate: a taxable item whose own rate is 0 must carry the
// company default. A line whose rate equals it is accepted as is (an exempt
// item stays at 0 without any permission). A signed approval proof stands in
// for a CONDITIONAL grant only, never for «no grant». Returns are not judged
// against today's rate here (they carry the ORIGINAL invoice's rate): see
// server_return_tax_guard.dart, which reuses [denyDifferingLineTax].
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shelf/shelf.dart';

import '../../core/permissions/permission_codes.dart';
import '../../core/tax/effective_item_tax_rate.dart';
import '../../core/tax/tax_rate_policy.dart';
import '../../data/database/database.dart';
import '../../data/database/permission_grant_mode.dart';
import '../audit_log.dart';
import 'api_request_branch.dart';
import 'api_user_context.dart';
import 'approval_proof.dart';
import 'server_totals_guard.dart';

/// Rate comparison tolerance (the same one the host's quotation and purchase
/// rate checks use).
const double kSaleTaxRateTolerance = 0.0001;

/// 403: the rate differs from the expected one and the user lacks the grant.
const String kTaxOverrideNotAllowedCode = 'tax_override_not_allowed';

/// 422: the rate is not on the allowed ladder.
const String kTaxRateNotAllowedCode = 'tax_rate_not_allowed';

/// Audit reason of a rejected zero rate on a taxable (non-exempt) item.
const String kTaxReasonZeroOnTaxable = 'zero_rate_on_taxable_item';

/// Audit reason of any other differing rate.
const String kTaxReasonRateDiffers = 'rate_differs_from_effective';

/// A return line whose rate matches no single original line (S-TAX-2).
const String kTaxReasonAmbiguousOriginal = 'ambiguous_original_line_rate';

/// A return line whose tax amount is not proportional to the original's.
const String kTaxReasonAmountDiffers = 'amount_differs_from_original';

/// The ONLY rate a sale line of this product may carry without any permission:
/// the desktop rule — `effectiveItemTaxRate` (exempt → 0, else the product
/// rate when > 0, else the company default `pos_default_tax_rate`).
///
/// The phone cashier no longer states the raw product rate: the host sends it
/// this very value in the catalog (`/api/m1/pos/bootstrap`), so a non-exempt
/// item whose own rate is 0 can no longer be sold at 0 without the grant.
double expectedSaleLineRate({
  required double productRate,
  required bool exempt,
  required double companyDefault,
}) => effectiveItemTaxRate(
  rate: productRate,
  exempt: exempt,
  companyDefault: companyDefault,
);

bool _matches(double sent, double expected) =>
    (sent - expected).abs() <= kSaleTaxRateTolerance;

Response _reject(
  int status,
  String code,
  String message,
  List<Map<String, dynamic>> lines,
) => Response(
  status,
  body: jsonEncode({
    'success': false,
    'error': message,
    'code': code,
    'message': message,
    'lines': lines,
  }),
  headers: const {'content-type': 'application/json'},
);

/// `null` to proceed, else the 403/422 answer. [items] are the parsed sale
/// lines (`taxRate` exactly as the client stated it; absent = 0, which is what
/// the totals math reads).
Future<Response?> enforceSaleTaxPolicy(
  Request request,
  AppDatabase db,
  Map<String, dynamic> data,
  List<SalesInvoiceItemsCompanion> items,
) async {
  if (data['saleType'] == 'return') return null;
  final userId = ApiUserCtx.userIdOf(request);
  if (userId == null) return null; // requirePermission already refused.

  final ids = {for (final l in items) l.productId.value};
  final products = await db.getProductsByIds(ids.toList());
  final exempt = await db.getTaxExemptProductIds(ids);
  final companyDefault = await serverDefaultTaxPercent(db);

  final differing = <Map<String, dynamic>>[];
  for (var i = 0; i < items.length; i++) {
    final pid = items[i].productId.value;
    final rawRate = items[i].taxRate.present ? items[i].taxRate.value : 0.0;
    final sent = rawRate.isFinite ? rawRate : 0.0;
    final expected = expectedSaleLineRate(
      productRate: products[pid]?.taxRate ?? 0.0,
      exempt: exempt.contains(pid),
      companyDefault: companyDefault,
    );
    if (_matches(sent, expected)) continue;
    differing.add({
      'line': i + 1,
      'productId': pid,
      'sentRate': sent,
      'expectedRates': [expected],
      'reason': taxDifferenceReason(sent, expected),
    });
  }
  if (differing.isEmpty) return null;
  return denyDifferingLineTax(request, db, userId, data, differing);
}

/// Audit reason of a line whose [sent] rate differs from the [expected] one.
String taxDifferenceReason(double sent, double expected) =>
    sent <= kSaleTaxRateTolerance && expected > 0
    ? kTaxReasonZeroOnTaxable
    : kTaxReasonRateDiffers;

/// The verdict on [differing] lines (each `{line, productId, sentRate,
/// expectedRates, reason}`): `null` when the user may state them
/// (`pos_tax_toggle` unconditional, or a signed proof for a CONDITIONAL
/// grant, and the rate on the allowed ladder), else the 403/422 answer that
/// carries the lines so a client can reprice. Shared by the sale, the return
/// and the quotation guards.
Future<Response?> denyDifferingLineTax(
  Request request,
  AppDatabase db,
  int userId,
  Map<String, dynamic> data,
  List<Map<String, dynamic>> differing, {
  String subject = 'بند البيع',
}) async {
  final branchId = (await ApiRequestBranch.resolve(request, db, userId)).branchId;
  final mode = await db.userGrantMode(
    userId,
    PermissionCodes.posTaxToggle,
    branchId: branchId,
  );
  var permitted = mode == PermissionCodes.grantAllow;
  if (!permitted && mode == PermissionCodes.grantConditional) {
    // A signed four-eyes proof for exactly this permission stands in for a
    // CONDITIONAL grant only. «الموافقة لا تتجاوز عدم المنح»: a user with no
    // grant at all (`grantNone`) is refused even with a valid proof, and the
    // proof is not consumed. A proof for another code is not consumed here.
    final claims = ApprovalProof.parse(request.headers[ApprovalGate.headerName]);
    if (claims != null && claims.permission == PermissionCodes.posTaxToggle) {
      final decision = await ApprovalGate.authorise(
        request,
        db,
        userId,
        PermissionCodes.posTaxToggle,
      );
      if (decision != null && !decision.isGranted) return decision.toResponse();
      permitted = decision != null;
    }
  }
  if (!permitted) {
    final conditional = mode == PermissionCodes.grantConditional;
    await _audit(db, userId, data, 'sale_tax_override_rejected', differing);
    return _reject(
      403,
      conditional ? 'approval_required' : kTaxOverrideNotAllowedCode,
      conditional
          ? 'تغيير نسبة الضريبة على $subject يتطلب موافقة المدير.'
          : 'ليست لديك صلاحية تغيير الضريبة: نسبة الضريبة على $subject '
                'تخالف النسبة المعتمدة.',
      differing,
    );
  }

  final outside = [
    for (final d in differing)
      if (d['reason'] != kTaxReasonAmountDiffers &&
          !TaxRatePolicy.isAllowed(d['sentRate'] as double))
        d,
  ];
  if (outside.isNotEmpty) {
    await _audit(db, userId, data, 'sale_tax_rate_not_allowed', outside);
    final ladder = TaxRatePolicy.activeRates.map((r) => '$r').join('، ');
    return _reject(
      422,
      kTaxRateNotAllowedCode,
      'نسبة الضريبة غير مسموح بها. النسب المتاحة: $ladder.',
      outside,
    );
  }
  return null;
}

Future<void> _audit(
  AppDatabase db,
  int userId,
  Map<String, dynamic> data,
  String action,
  List<Map<String, dynamic>> lines,
) async {
  try {
    final user = await (db.select(db.users)..where((u) => u.id.equals(userId)))
        .getSingleOrNull();
    await AuditLog.record(
      action,
      level: AuditLevel.critical,
      userId: userId,
      userName: user?.username ?? '#$userId',
      entityType: 'sales_invoice',
      payload: {
        'invoice': data['invoiceNumber'],
        'reason': lines.any((l) => l['reason'] == kTaxReasonZeroOnTaxable)
            ? kTaxReasonZeroOnTaxable
            : kTaxReasonRateDiffers,
        'lines': lines,
      },
    );
  } catch (e) {
    debugPrint('[API] sale tax guard audit failed: $e');
  }
}
