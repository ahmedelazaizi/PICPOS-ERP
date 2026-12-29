// أ4 — تحويلٌ بين خزنتين: ما يُرفض قبل أيّ حركة.
import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../core/i18n/tr.dart';
import '../../data/database/database.dart';
import 'api_user_context.dart';
import 'client_voucher_safe.dart';

/// A negative amount reverses the direction past the «own drawer» check, and
/// a safe cannot pay itself.
Response? refusedTransferShape(int fromSafeId, int toSafeId, double amount) {
  if (amount <= 0) {
    return refuseVoucher(
        tr('المبلغ يجب أن يكون أكبر من صفر.'), 'amount_not_positive');
  }
  if (fromSafeId == toSafeId) {
    return refuseVoucher(
        tr('لا يمكن التحويل إلى الخزنة نفسها.'), 'transfer_same_safe');
  }
  return null;
}

/// Both ends must be in the user's branches (a user with no branch rows keeps
/// the previous behaviour, as `ApiRequestBranch` does).
Future<Response?> refusedTransferBranch(
    Request request, AppDatabase db, List<Safe> ends) async {
  final actor = ApiUserCtx.userIdOf(request);
  if (actor == null) return null;
  final mine = await db.getUserAccessibleBranchIds(actor);
  if (mine.isEmpty ||
      ends.every((s) => s.branchId == null || mine.contains(s.branchId))) {
    return null;
  }
  return Response(403,
      body: json.encode({'error': tr('الحساب المختار يتبع فرعاً آخر')}),
      headers: const {'content-type': 'application/json'});
}
