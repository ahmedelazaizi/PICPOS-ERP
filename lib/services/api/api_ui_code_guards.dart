// Server-side twins of permission codes that the UI used to gate alone
// (owner decision «نعم أضيف الحارس», see .agents/permission_audit/report.md §iii).
//
// Every helper resolves the acting user from the signed session exactly like
// [ApiUserCtx.requirePermission] (401 without a session, 403 `User #n lacks
// permission: <code>` otherwise, admin/approval-proof semantics unchanged) and
// returns `null` when the call may proceed.

import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../core/permissions/permission_codes.dart';
import '../../data/database/database.dart';
import '../../data/database/permission_grant_mode.dart';
import 'api_user_context.dart';
import 'lan_device_route_policy.dart';

/// Permission helpers shared by write handlers whose UI gate has a server twin.
class ApiUiCodeGuards {
  ApiUiCodeGuards._();

  /// Widens a primary gate: [denied] is the result of
  /// `ApiUserCtx.requirePermission(request, db, primary)` (kept inline in the
  /// handler so the per-user-gate grep guard still sees it). When it is a plain
  /// 403 and the user holds ANY of [alsoCodes], the call may proceed (`null`);
  /// otherwise the 403 body lists every accepted code (`a | b | c`).
  static Future<Response?> orAlsoAny(
    Request request,
    AppDatabase db,
    Response? denied,
    String primary,
    List<String> alsoCodes,
  ) async {
    if (denied == null || denied.statusCode != 403) return denied;
    final body = await denied.readAsString();
    if (!body.contains('lacks permission:')) {
      return Response(403, body: body, headers: denied.headers);
    }
    final userId = ApiUserCtx.userIdOf(request);
    if (userId != null) {
      for (final c in alsoCodes) {
        // ص-0: كودٌ بديلٌ ممنوحٌ بشرطٍ لا يفتح الإجراءَ بلا موافقة.
        if (await db.userHasUnconditionalPermission(userId, c)) return null;
      }
    }
    return Response(
      403,
      body: jsonEncode({
        'error':
            'User #$userId lacks permission: ${[primary, ...alsoCodes].join(' | ')}',
      }),
      headers: const {'content-type': 'application/json'},
    );
  }

  /// `users_manage_cross_branch` — the desktop UI demands it on a PAIRED client
  /// (`NetworkService.isClient`) before creating/renaming a user, because that
  /// write lands on the server's authoritative `users` table. A paired desktop
  /// client reaches the API as a `pos` LAN device, so the same rule applies
  /// there; mirror consoles, web sessions and the host itself are unchanged.
  static Future<Response?> requireCrossBranchUserWrite(
    Request request,
    AppDatabase db,
  ) async {
    if (request.context['lanDeviceKind'] != LanDeviceRoutePolicy.posKind) {
      return null;
    }
    return ApiUserCtx.requirePermission(
        request, db, PermissionCodes.usersManageCrossBranch);
  }
}
