// ApiDataHandler - the quick-sale payment to a customer (`POST /api/expenses`).
part of '../api_data_handler.dart';

/// The constrained `posPayment` branch of [ApiDataExpensesRoutes.postExpense].
extension ApiDataPosPaymentRoutes on ApiDataHandler {
  /// The request when it pays a customer back, else `null` (an expense).
  ///
  /// The category alone is enough: `pos_expense` must never reach it, with the
  /// flag or without.
  Map<String, dynamic>? _posPaymentOf(String body) {
    try {
      final data = json.decode(body);
      return data is Map<String, dynamic> &&
              (data['posPayment'] == true ||
                  data['category'] == kCustomerRefundCategory)
          ? data
          : null;
    } on FormatException {
      return null;
    }
  }

  /// Pays from the signed-in cashier's own open shift. The user, branch and
  /// cost center come from the session and the shift, never from the request.
  Future<Response> _postPosPayment(
      Request request, Map<String, dynamic> data) async {
    try {
      final userId = ApiUserCtx.userIdOf(request);
      final open = userId == null
          ? null
          : await PosCustomerPaymentRules.openDrawer(db, userId);
      final perm = await ApiUserCtx.requirePermission(
          request, db, PermissionCodes.customerRefund,
          documentBranchId: open?.branchId);
      if (perm != null) return perm;
      return await ApiHandlerBase.withBroadcast<Response>(
        endpointLabel: 'postPosPayment',
        tables: const {
          'safe_transactions', 'safes', 'parties', 'accounting',
          'journal_entries',
        },
        body: () async {
          try {
            final paid = await PosCustomerPaymentRules.pay(db, (
              userId: userId,
              partyId: await _payeeOf(data),
              safeId: await _paySafeOf(data),
              amount: parseDouble(data['amount']),
              reason: '${data['reason'] ?? ''}',
              description: '${data['description'] ?? data['reason'] ?? ''}',
              globalId: '${data['globalId'] ?? ''}'.trim(),
            ),
                approverUserId: ApprovalGate.approverOf(
                    request, userId, PermissionCodes.customerRefund));
            return jsonResponse({
              'success': true,
              'serverId': paid.id,
              'voucherNumber': paid.voucherNumber,
              if (paid.duplicate) 'duplicate': true,
            });
          } on PosPaymentRejected catch (e) {
            return refuseVoucher(e.message, e.code);
          } on CustomerRefundException catch (e) {
            return refuseVoucher(e.message, e.code);
          } on PermissionDeniedException catch (e) {
            return jsonResponse(
                {'success': false, 'error': e.message, 'code': e.code},
                statusCode: 403);
          }
        },
      );
    } catch (e) {
      debugPrint('[API] postPosPayment error: $e');
      return ApiErrors.fail(e, 'Failed to record customer payment');
    }
  }

  /// An existing party only: `resolvePartyId` would create a placeholder, and
  /// a refused payment must leave no row behind.
  Future<int?> _payeeOf(Map<String, dynamic> data) async {
    final gid = (data['partyGlobalId'] as String?)?.trim() ?? '';
    if (gid.isEmpty) return parseIntNullable(data['partyId']);
    return (await (db.select(db.parties)
              ..where((p) => p.globalId.equals(gid))
              ..limit(1))
            .getSingleOrNull())
        ?.id;
  }

  Future<int?> _paySafeOf(Map<String, dynamic> data) async {
    final gid = (data['safeGlobalId'] as String?)?.trim() ?? '';
    if (gid.isEmpty) return parseIntNullable(data['safeId']);
    return (await (db.select(db.safes)
              ..where((s) => s.globalId.equals(gid))
              ..limit(1))
            .getSingleOrNull())
        ?.id;
  }
}
