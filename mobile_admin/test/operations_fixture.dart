import 'dart:convert';

import 'package:picpos_admin/admin_session.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_device/picpos_device.dart';

/// One row of `GET /manage/commands` as the cloud writes it.
Map<String, Object?> cmdRow(
  String id, {
  String type = 'approve.sales_return_draft',
  String status = 'queued',
  DateTime? at,
  String? reason,
  Map<String, Object?> params = const {'draftId': 12, 'branchId': 2},
  DateTime? deliveredAt,
}) => {
  'id': id,
  'type': type,
  'params': params,
  'status': status,
  'created_at': (at ?? DateTime.now()).millisecondsSinceEpoch,
  'delivered_at': deliveredAt?.millisecondsSinceEpoch,
  'reason': reason,
  'result': null,
};

ApiResponse commandsReply(List<Map<String, Object?>> rows, {bool hasMore = false}) =>
    ApiResponse(
      200,
      jsonEncode({
        'commands': rows,
        'hasMore': hasMore,
        'serverTime': DateTime.now().millisecondsSinceEpoch,
      }),
    );

/// A signed-in phone whose cloud is [handler]; [transport] records requests.
({AdminSession session, FakeTransport transport}) commandsPhone(
  FakeHandler handler, {
  MemorySecretStore? secrets,
}) {
  final transport = FakeTransport(TransportKind.cloud, handler: handler);
  final session = AdminSession(secrets ?? MemorySecretStore())
    ..client = CloudManageClient(
      transport: transport,
      headers: const ApiHeaderBuilder(appVersion: 'widget-test'),
      credentials: const ApiCredentials(
        deviceId: 'device',
        deviceToken: 'token',
        sessionToken: 'session',
      ),
    )
    ..userGlobalId = 'u1';
  return (session: session, transport: transport);
}

/// A signed command still on the phone (not yet seen in the cloud's log).
SignedCommand localCommand(String id, {int draft = 7}) => SignedCommand(
  envelope: {
    'id': id,
    'uid': 'u1',
    'type': 'reject.purchase_return_draft',
    'params': {'draftId': draft, 'branchId': 1},
    'iat': DateTime.now().millisecondsSinceEpoch,
    'exp': DateTime.now().add(const Duration(days: 7)).millisecondsSinceEpoch,
  },
  signature: 'ed25519:fixture',
);
