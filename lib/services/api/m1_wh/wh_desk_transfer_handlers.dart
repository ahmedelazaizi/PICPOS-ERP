// DESKTOP routes of the transfer approval flow (Q10), next to the phone's but
// under `/api/m1/wh/desk/*` (WH-002 precedent: a signed-in desktop session, never
// a paired phone; a mirror console is served as the signed-in mirror user).
//
//   GET  /api/m1/wh/desk/transfers[?state=a,b&warehouseId=&from=&to=]
//   POST /api/m1/wh/desk/transfers                       request
//   POST /api/m1/wh/desk/transfers/<gid>/<action>        approve|reject|dispatch|
//                                                        receive|cancel|close|resolve
//
// Writes need `X-Idempotency-Key`. Permissions are enforced inside
// [WhDeskTransfers] (the same code path the standalone desktop calls locally).
import 'package:shelf/shelf.dart';

import '../../../core/permissions/permission_codes.dart';
import '../../../data/database/database.dart';
import 'wh_desk_transfers.dart';
import 'wh_http.dart';

class WhDeskTransferApi {
  WhDeskTransferApi(this.db)
      : _http = WhHttp(db),
        _flow = WhDeskTransfers(db);
  final AppDatabase db;
  final WhHttp _http;
  final WhDeskTransfers _flow;

  String _key(Request r) {
    final k = (r.headers['x-idempotency-key'] ?? '').trim();
    if (k.length < 8) throw WhError('idempotency_key_required', 400);
    return k;
  }

  Future<Response> list(Request request) => _http.runDesk(request, PermissionCodes.inventoryTransfer, (userId, _, _) async {
        final q = request.requestedUri.queryParameters;
        final state = q['state'];
        final docs = await _flow.list(
          userId,
          states: state == null || state.isEmpty ? null : state.split(','),
          warehouseId: int.tryParse(q['warehouseId'] ?? ''),
          from: DateTime.tryParse(q['from'] ?? ''),
          to: DateTime.tryParse(q['to'] ?? ''),
        );
        return WhHttp.json({'docs': docs});
      });

  Future<Response> create(Request request) =>
      _http.runDesk(request, PermissionCodes.inventoryTransfer, (userId, deviceId, _) async {
        final body = await WhHttp.body(request);
        return WhHttp.json(await _flow.create(userId, deviceId, _key(request), body));
      });

  Future<Response> act(Request request, String gid, String action) =>
      _http.runDesk(request, PermissionCodes.inventoryTransfer, (userId, deviceId, _) async {
        final body = await WhHttp.body(request);
        return WhHttp.json(await _flow.act(userId, deviceId, _key(request), gid, action, body));
      });
}
