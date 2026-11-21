// DEFECT-096 — مساراتُ أداة إعادة تصنيف أرصدة المخزون (معاينة ثم تأكيد).
// كلاهما POST ومحروسٌ بصلاحية `inventory_reclassify` (مدير النظام والمدير
// المالي افتراضياً). المعاينة لا تكتب؛ التأكيد يقبل «رمز المعاينة» فقط.
part of '../api_data_handler.dart';

extension ApiDataInventoryReclass on ApiDataHandler {
  Map<String, dynamic> _reclassPreviewJson(InventoryReclassPreview p) => {
        'date': p.date.toIso8601String(),
        'token': p.token,
        'hasWork': p.hasWork,
        'periodClosed': p.periodClosed,
        'residualDrift': p.residualDrift,
        'rows': [
          for (final r in p.rows)
            {
              'accountId': r.accountId,
              'code': r.code,
              'name': r.name,
              'purposes': r.purposes,
              'glBalance': r.glBalance,
              'expectedValue': r.expectedValue,
              'movement': r.movement,
              'balanceAfter': r.balanceAfter,
              'remainingGap': r.remainingGap,
              'isGeneral': r.isGeneral,
            },
        ],
      };

  /// POST /api/accounting/inventory-reclassification/preview
  Future<Response> postInventoryReclassPreview(Request request) async {
    try {
      final perm = await ApiUserCtx.requirePermission(
          request, db, PermissionCodes.inventoryReclassify);
      if (perm != null) return perm;
      final preview = await db.previewInventoryReclassification();
      return jsonResponse(_reclassPreviewJson(preview));
    } on InventoryReclassException catch (e) {
      return errorResponse(e.message, statusCode: 422);
    } catch (e) {
      return ApiErrors.fail(e, 'Failed to preview inventory reclassification');
    }
  }

  /// POST /api/accounting/inventory-reclassification/confirm
  /// body: `{ "confirm": true, "previewToken": "<token from preview>" }`
  Future<Response> postInventoryReclassConfirm(Request request) async {
    try {
      final perm = await ApiUserCtx.requirePermission(
          request, db, PermissionCodes.inventoryReclassify);
      if (perm != null) return perm;
      final userId = ApiUserCtx.userIdOf(request);
      if (userId == null) {
        return errorResponse('Missing or invalid X-Session-Token',
            statusCode: 401);
      }
      final data = request.headers['content-type'] == null
          ? <String, dynamic>{}
          : json.decode(await request.readAsString()) as Map<String, dynamic>;
      final user = await db.getUserByIdRaw(userId);
      final jeId = await db.postInventoryReclassification(
        userId: userId,
        userName: user?.displayName ?? user?.username ?? '#$userId',
        confirmed: data['confirm'] == true,
        previewToken: '${data['previewToken'] ?? ''}',
        reason: data['reason'] == null ? null : '${data['reason']}',
      );
      return jsonResponse({'success': true, 'journalEntryId': jeId});
    } on InventoryReclassException catch (e) {
      final status = switch (e.kind) {
        InventoryReclassFailure.permissionDenied => 403,
        InventoryReclassFailure.notConfirmed => 400,
        _ => 409,
      };
      return jsonResponse({'error': e.kind.name, 'message': e.message},
          statusCode: status);
    } catch (e) {
      return ApiErrors.fail(e, 'Failed to post inventory reclassification');
    }
  }
}
