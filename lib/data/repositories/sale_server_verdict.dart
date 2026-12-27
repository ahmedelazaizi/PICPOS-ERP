// DEFECT-030 — the client-mode sale submit that WAITS for HQ's verdict.
//
// The POS writes its local invoice only after this returns, so a definitive
// rejection (403 `permission_denied:<code>`, 422, 409…) that arrives within the
// verdict window leaves nothing behind (no local invoice, no outbox row) and
// the cashier gets the real reason. The returned message starts with
// `permission_denied:<code>` for a permission denial, which is the shape
// `retrySaleWithManagerApproval` / the POS approval flow already parse.
import 'dart:async';

import '../../core/logging/diagnostic_logger.dart';
import '../../domain/repositories/sales_repository.dart';
import '../../services/client_write_interceptor.dart';
import '../../services/tables_net/table_wire.dart';

/// Sends a device's sale by the path its kind needs. A table sale and a loyalty
/// redeem exist only on the main, so they are never queued offline.
Future<String?> submitClientSale(
    SaleRequest request, Map<String, dynamic> payload) {
  final isTable = request.saleType == kTableSaleType;
  final redeems = request.loyaltyRedeemValue > 0;
  if (request.tablePaymentGids.isNotEmpty) {
    payload[kSaleTablePaymentGidsField] = request.tablePaymentGids;
  }
  return submitSaleAwaitingVerdict(
    () => isTable
        ? ClientWriteInterceptor.submitTableSale(payload)
        : redeems
            ? ClientWriteInterceptor.submitSaleOnlineOnly(payload)
            : ClientWriteInterceptor.submitSale(payload),
    invoice: payload['invoiceNumber'] as String?,
    onlineOnly: isTable || redeems,
  );
}

/// `null` ⇒ accepted or queued offline (carry on and save locally); otherwise
/// the rejection message to show the cashier.
Future<String?> submitSaleAwaitingVerdict(
  Future<int?> Function() submit, {
  required String? invoice,
  bool onlineOnly = false,
}) async {
  try {
    if (onlineOnly) {
      // DEFECT-056 — an online-only sale (loyalty redeem, table) has NO offline path:
      // the 3-second window of dispatchWrite would let a slow dead-link
      // verdict fall through to local acceptance with nothing queued. Await
      // the verdict itself; submitSaleOnlineOnly throws a
      // ServerRejectedException (Arabic message) on any failure.
      await submit();
      return null;
    }
    await ClientWriteInterceptor.dispatchWrite(
      () => submit().then((serverId) {
        unawaited(DiagnosticLogger.log(
            'SALE-SYNC',
            serverId != null
                ? '✓ accepted invoice=$invoice → serverId=$serverId'
                : '⏳ queued offline invoice=$invoice '
                    '(server unreachable, will retry from sync_outbox)'));
        return serverId;
      }),
      tag: 'SALE-SYNC',
      surfaceRejection: true,
    );
    return null;
  } on ServerRejectedException catch (rejected) {
    unawaited(DiagnosticLogger.log(
        'SALE-SYNC',
        '⛔ rejected by server invoice=$invoice '
            '(${rejected.statusCode} ${rejected.code}): ${rejected.message}'));
    return rejected.message;
  }
}
