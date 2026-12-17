import 'package:picpos_admin/admin_session.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';

/// One `ops.recent` row as the office signs it.
Map<String, Object?> opRow(
  String key,
  String type,
  DateTime at, {
  String? ref,
  String? amount,
  String status = 'completed',
  String? note,
  String user = 'Ahmed',
  int? branch = 1,
}) => {
  'key': key,
  'type': type,
  'at': at.toUtc().millisecondsSinceEpoch,
  'branchId': branch,
  'user': user,
  'ref': ref,
  'amount': amount,
  'status': status,
  'note': note,
};

/// A phone whose office key is [signer]'s: items it signs verify, anything
/// else (or a tampered copy) must not be drawn.
class OfficePhone {
  OfficePhone._(this.session, this.signer);
  final AdminSession session;
  final PayloadSigner signer;

  static Future<OfficePhone> create() async {
    final signer = await PayloadSigner.fromSeed(List<int>.filled(32, 11));
    final session = AdminSession(MemorySecretStore())
      ..verifier = PayloadVerifier.fromBase64(await signer.publicKeyBase64());
    return OfficePhone._(session, signer);
  }

  /// A signed `ops.recent` item, parsed the way the client parses the cloud's.
  Future<SignedPayload> signed(
    String scope,
    List<Object?> rows, {
    DateTime? asOf,
    String kind = SnapshotKinds.opsRecent,
  }) async => SignedPayload.fromJson(
    (await buildSignedSnapshot(
      signer,
      kind: kind,
      scope: scope,
      asOf: asOf ?? DateTime.now().toUtc(),
      data: {'limit': 50, 'rows': rows},
    )).cast(),
  );

  void hold(List<SignedPayload> items, {int rejected = 0}) =>
      session.snapshots = VerifiedSnapshots(items: items, rejected: rejected);
}

/// [item] with its first row's amount changed after signing.
SignedPayload tampered(SignedPayload item) {
  final p = Map<String, Object?>.from(item.payload as Map);
  final rows = [for (final r in p['rows'] as List) Map<String, Object?>.from(r as Map)];
  rows.first['amount'] = '999999.000';
  return SignedPayload(
    kind: item.kind,
    scope: item.scope,
    asOf: item.asOf,
    payload: {...p, 'rows': rows},
    signature: item.signature,
  );
}
