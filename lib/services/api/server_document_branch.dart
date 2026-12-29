// Which branch a device may write a sale or a return on: its own (from its
// pairing), or one its signed-in user is assigned to. A manager of two branches
// still sells for the other one; a cashier's request that names it does not.
import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../data/database/database.dart';
import 'api_user_context.dart';

const String kBranchNotAllowedCode = 'branch_not_allowed';

/// 403 when neither the device nor its user belongs to the branch of the
/// document: the one it names, and the one of its warehouse. `null` to proceed.
///
/// A device with no paired branch whose user has no assignment is not judged:
/// a single-branch shop assigns nobody.
Future<Response?> documentBranchDenial(
  Request request,
  AppDatabase db, {
  required int? branchId,
  required int? warehouseId,
}) async {
  final warehouse =
      warehouseId == null ? null : await db.getWarehouseById(warehouseId);
  final device = request.context['lanDeviceBranchId'] as int?;
  final wanted = {?branchId, ?warehouse?.branchId}..remove(device);
  final userId = ApiUserCtx.userIdOf(request);
  if (wanted.isEmpty || userId == null) return null;
  if (await db.isFullBranchAccessUser(userId)) return null;
  final assigned = await db.getUserAccessibleBranchIds(userId);
  if (assigned.isEmpty ? device == null : assigned.toSet().containsAll(wanted)) {
    return null;
  }
  return Response(
    403,
    body: jsonEncode({
      'success': false,
      'error': kBranchNotAllowedCode,
      'code': kBranchNotAllowedCode,
      'message': 'لا يكتب هذا الجهاز ولا مستخدمُه على فرعٍ غير فرعه.',
    }),
    headers: {'content-type': 'application/json'},
  );
}
