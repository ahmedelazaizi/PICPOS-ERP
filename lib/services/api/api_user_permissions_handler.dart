// مسارات إدارة الصلاحيات الفردية لكل مستخدم ولكل فرع (schema 201، §3، أ-12).
// الكتابة على المضيف فقط (العميل يستدعي المضيف مباشرة): لا صف في الصندوق
// الصادر. كلها بكود `user_permissions_manage`. القواعد في
// `UserBranchPermissionsService` (مصدر واحد مع المستودع المحلي).
//
//  GET  /api/user-branch-permissions?userId=            منح المستخدم + مجموعاته
//  PUT  /api/user-branch-permissions                    منح/منع/إلغاء
//  PUT  /api/user-branch-access/<user>/<branch>/role    مجموعة المستخدم في فرع
//  GET  /api/user-effective-permissions?userId=&branchId=  الصلاحية الفعلية

import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../core/permissions/permission_codes.dart';
import '../user_branch_permissions_service.dart';
import 'api_errors.dart';
import 'api_handler_base.dart';
import 'api_user_context.dart';

class ApiUserPermissionsHandler extends ApiHandlerBase {
  ApiUserPermissionsHandler(super.db, super.wsClients)
      : _service = UserBranchPermissionsService(db);

  final UserBranchPermissionsService _service;

  Response _fail(int status, String code, String message) => Response(
        status,
        body: json.encode({'error': message, 'code': code}),
        headers: const {'content-type': 'application/json'},
      );

  /// البوابة + تحميل الفاعل ثم تنفيذ [run]؛ رفض الخدمة يصير استجابة HTTP.
  Future<Response> _guarded(
    Request request,
    String failLabel,
    Future<Response> Function(UserPermActor actor) run,
  ) async {
    try {
      final denied = await ApiUserCtx.requirePermission(
          request, db, PermissionCodes.userPermissionsManage);
      if (denied != null) return denied;
      final actor = await _service.actorFor(ApiUserCtx.userIdOf(request)!);
      return await run(actor);
    } on UserPermException catch (e) {
      return _fail(e.status, e.code, e.message);
    } on FormatException {
      return _fail(400, 'invalid_body', 'جسم الطلب غير صالح');
    } catch (e, st) {
      return ApiErrors.fail(e, failLabel, st: st);
    }
  }

  Future<Map<String, dynamic>> _body(Request request) async {
    final Object? decoded = json.decode(await request.readAsString());
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('body');
    }
    return decoded;
  }

  Future<Response> getGrants(Request request) => _guarded(
        request,
        'Failed to read user branch permissions',
        (actor) async => jsonResponse(await _service.readGrants(
            actor, int.tryParse(request.url.queryParameters['userId'] ?? '') ?? 0)),
      );

  Future<Response> putGrant(Request request) => _guarded(
        request,
        'Failed to write user branch permission',
        (actor) async {
          final d = await _body(request);
          final result = await _service.writeGrant(
            actor,
            userId: parseIntNullable(d['userId']),
            branchId: parseIntNullable(d['branchId']),
            code: '${d['permissionCode'] ?? ''}',
            effect: '${d['effect'] ?? ''}',
            reason: '${d['reason'] ?? ''}',
            revoke: d['revoke'] == true,
          );
          return ApiHandlerBase.withBroadcast<Response>(
            endpointLabel: 'putUserBranchPermission',
            tables: const {'user_branch_permissions'},
            body: () async => jsonResponse(result),
          );
        },
      );

  Future<Response> putAccessRole(Request request, String user, String branch) =>
      _guarded(
        request,
        'Failed to set branch role',
        (actor) async {
          final d = await _body(request);
          final result = await _service.setBranchRole(
            actor,
            userId: int.tryParse(user),
            branchId: int.tryParse(branch),
            roleId: parseIntNullable(d['roleId']),
            reason: '${d['reason'] ?? ''}',
          );
          return ApiHandlerBase.withBroadcast<Response>(
            endpointLabel: 'putUserBranchAccessRole',
            tables: const {'user_branch_access'},
            body: () async => jsonResponse(result),
          );
        },
      );

  Future<Response> getEffective(Request request) => _guarded(
        request,
        'Failed to build effective permissions',
        (actor) async {
          final q = request.url.queryParameters;
          return jsonResponse(await _service.effective(
            actor,
            int.tryParse(q['userId'] ?? '') ?? 0,
            int.tryParse(q['branchId'] ?? '0') ?? -1,
          ));
        },
      );
}
