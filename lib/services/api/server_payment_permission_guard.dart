// DEFECT-026 (SEC-004) — the payment-method permissions on the server.
//
// `pos_payment_credit / card / transfer / multiple` were checked only by the
// POS payment sheet (`payment_sheet.dart`, `cart_payment_selector.dart`,
// `picpos_payment_methods.dart`). Any client that skips those screens — the
// phone cashier, a script, the sales-invoice screen in client mode — posted a
// credit / card / mixed sale to `POST /api/sales` with `sales_create` alone.
//
// This guard uses the SAME code per method as the UI and sits in the one place
// every API client reaches (`ApiSalesHandler.postSale`, the exchange sale leg,
// and through `postSale` the phone route `/api/m1/pos/sales`). Cash needs no
// code here: `pos_payment_cash` stays UI-only (no independent money effect).
//
// A holder passes; a signed manager `X-Approval-Proof` for exactly that code
// stands in for a CONDITIONAL grant only (never for «no grant»: SEC-1); the
// system admin passes like in every sibling check. Otherwise 403
// `permission_denied:<code>` and NOTHING is written (the check runs first).
import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../core/permissions/permission_codes.dart';
import '../../data/database/database.dart';
import 'api_user_context.dart';
import 'server_delivery_guard.dart';

const double _kUnpaidTolerance = 0.01;

/// `paymentMethod` → the permission the POS UI demands for it.
const Map<String, String> kSalePaymentMethodPermission = {
  'credit': PermissionCodes.posPaymentCredit,
  'card': PermissionCodes.posPaymentCard,
  'bank': PermissionCodes.posPaymentCard,
  'click': PermissionCodes.posPaymentTransfer,
  'transfer': PermissionCodes.posPaymentTransfer,
  'mixed': PermissionCodes.posPaymentMultiple,
  'multiple': PermissionCodes.posPaymentMultiple,
};

double _n(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

/// The payment permissions a sale payload needs (empty for plain cash).
///
/// Besides the declared method, an UNPAID remainder on a cash/card/transfer
/// payload is a receivable in everything but name (`sale_settlement_kind`
/// treats `paid == 0` as credit), so it needs `pos_payment_credit` too —
/// otherwise `paymentMethod: cash, paid: 0` would bypass the credit code.
List<String> salePaymentPermissionsNeeded(Map<String, dynamic> data) {
  final method = '${data['paymentMethod'] ?? 'cash'}'.trim().toLowerCase();
  final needed = <String>[];
  final byMethod = kSalePaymentMethodPermission[method];
  if (byMethod != null) needed.add(byMethod);
  final isSplit = method == 'mixed' || method == 'multiple';
  if (!isSplit && method != 'credit') {
    final unpaid = _n(data['total']) - _n(data['paid']) - _n(data['roundingAdjustment']);
    if (unpaid > _kUnpaidTolerance) needed.add(PermissionCodes.posPaymentCredit);
  }
  return needed;
}

/// Null when the sale may proceed; otherwise the 403 [Response]. Returns are
/// not sales (refund legs): they are gated by `pos_return`/`sales_return_*`.
Future<Response?> enforceSalePaymentPermissions(
  Request request,
  AppDatabase db,
  Map<String, dynamic> data,
) async {
  if (data['saleType'] == 'return') return null;
  for (final code in salePaymentPermissionsNeeded(data)) {
    final denied = await requireApiPermissionCode(request, db, code);
    if (denied != null) return denied;
  }
  // SEC-3: وسمُ البيع طلبَ توصيل (`pos_delivery`) من نقطة الفحص نفسها.
  return enforceSaleDeliveryPermission(request, db, data);
}

/// [ApiUserCtx.requirePermission] with the unified `permission_denied:<code>`
/// body on a 403 (401 passes through unchanged). Honours `X-Approval-Proof`.
Future<Response?> requireApiPermissionCode(
  Request request,
  AppDatabase db,
  String code,
) async {
  final denied = await ApiUserCtx.requirePermission(request, db, code);
  if (denied == null || denied.statusCode != 403) return denied;
  return Response(
    403,
    body: jsonEncode({
      'error': 'permission_denied:$code',
      'code': 'permission_denied',
      'permission': code,
    }),
    headers: const {'content-type': 'application/json'},
  );
}
