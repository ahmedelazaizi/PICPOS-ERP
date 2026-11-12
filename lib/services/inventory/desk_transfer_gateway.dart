// One door for the desktop transfer screens (Q10). Standalone / server machines
// call [WhDeskTransfers] on the local database; a CLIENT (or mirror) machine
// sends the same commands to the main through `/api/m1/wh/desk/transfers*`
// (the phone documents live on the main). Reads of locations / availability /
// the approval setting are local on both (same as the rest of the inventory UI).
import '../../core/utils/uuid_v7.dart';
import '../../data/database/database.dart';
import '../api/m1_wh/wh_desk_transfers.dart';
import '../api/m1_wh/wh_http.dart';
import '../server_proxy.dart';

/// One selectable storage location of a warehouse (the DEFAULT bin is the
/// «بدون موقع» choice = null, so it is not listed).
class TransferLocationOption {
  const TransferLocationOption(this.id, this.label, this.depth);
  final int id;
  final String label;
  final int depth;
}

abstract class DeskTransferGateway {
  Future<bool> approvalEnabled();
  Future<void> setApprovalEnabled(bool on);
  Future<List<TransferLocationOption>> locations(int warehouseId);
  Future<double> available(int productId, int warehouseId, int? locationId);

  /// A WhError with a stable code on refusal.
  Future<Map<String, Object?>> create(Map<String, Object?> body);
  Future<Map<String, Object?>> act(String gid, String action, [Map<String, Object?> body = const {}]);
  Future<List<Map<String, Object?>>> list({List<String>? states, int? warehouseId, DateTime? from, DateTime? to});
}

abstract class _BaseGateway implements DeskTransferGateway {
  _BaseGateway(this.db);
  final AppDatabase db;

  @override
  Future<bool> approvalEnabled() => WhDeskTransfers(db).approvalEnabled();

  @override
  Future<void> setApprovalEnabled(bool on) => WhDeskTransfers(db).setApprovalEnabled(on);

  @override
  Future<double> available(int productId, int warehouseId, int? locationId) =>
      WhDeskTransfers(db).available(productId, warehouseId, locationId);

  @override
  Future<List<TransferLocationOption>> locations(int warehouseId) async {
    final out = <TransferLocationOption>[];
    void walk(List<WarehouseLocationNode> nodes) {
      for (final n in nodes) {
        if (!n.isDefault) {
          final name = (n.row['name'] as String?)?.trim();
          out.add(TransferLocationOption(n.id, name == null || name.isEmpty ? n.code : '${n.code} — $name', n.depth));
        }
        walk(n.children);
      }
    }

    walk(await db.locationTree(warehouseId, activeOnly: true));
    return out;
  }
}

class LocalDeskTransferGateway extends _BaseGateway {
  LocalDeskTransferGateway(super.db, this._userId, {String deviceId = 'desktop'})
      : _deviceId = deviceId,
        _flow = WhDeskTransfers(db);
  final int Function() _userId;
  final String _deviceId;
  final WhDeskTransfers _flow;

  @override
  Future<Map<String, Object?>> create(Map<String, Object?> body) async =>
      ((await _flow.create(_userId(), _deviceId, UuidV7.generate(), body))['doc'] as Map).cast<String, Object?>();

  @override
  Future<Map<String, Object?>> act(String gid, String action, [Map<String, Object?> body = const {}]) async =>
      ((await _flow.act(_userId(), _deviceId, UuidV7.generate(), gid, action, body))['doc'] as Map).cast<String, Object?>();

  @override
  Future<List<Map<String, Object?>>> list({List<String>? states, int? warehouseId, DateTime? from, DateTime? to}) =>
      _flow.list(_userId(), states: states, warehouseId: warehouseId, from: from, to: to);
}

class RemoteDeskTransferGateway extends _BaseGateway {
  RemoteDeskTransferGateway(super.db, [ServerProxy? proxy]) : _proxy = proxy ?? ServerProxy.instance;
  final ServerProxy _proxy;

  Future<Map<String, dynamic>> _call(String method, String path, {Map<String, Object?>? body}) async {
    final (int, Map<String, dynamic>) r;
    try {
      r = await _proxy.whDeskCall(method, path, body: body, idempotencyKey: method == 'GET' ? null : UuidV7.generate());
    } catch (_) {
      throw WhError('host_unreachable', 503);
    }
    final (status, json) = r;
    if (status != 200) {
      final err = '${json['code'] ?? json['error'] ?? 'internal'}';
      throw WhError(status == 403 && err.contains('permission') ? 'permission_denied' : err, status);
    }
    return json;
  }

  @override
  Future<Map<String, Object?>> create(Map<String, Object?> body) async =>
      Map<String, Object?>.from((await _call('POST', '/api/m1/wh/desk/transfers', body: body))['doc'] as Map);

  @override
  Future<Map<String, Object?>> act(String gid, String action, [Map<String, Object?> body = const {}]) async =>
      Map<String, Object?>.from((await _call('POST', '/api/m1/wh/desk/transfers/$gid/$action', body: body))['doc'] as Map);

  @override
  Future<List<Map<String, Object?>>> list({List<String>? states, int? warehouseId, DateTime? from, DateTime? to}) async {
    final q = <String, String>{
      if (states != null && states.isNotEmpty) 'state': states.join(','),
      if (warehouseId != null) 'warehouseId': '$warehouseId',
      if (from != null) 'from': from.toIso8601String(),
      if (to != null) 'to': to.toIso8601String(),
    };
    final path = Uri(path: '/api/m1/wh/desk/transfers', queryParameters: q.isEmpty ? null : q).toString();
    final r = await _call('GET', path);
    return [for (final d in (r['docs'] as List? ?? const [])) Map<String, Object?>.from(d as Map)];
  }
}
