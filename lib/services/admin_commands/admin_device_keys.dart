import 'package:drift/drift.dart' show Variable;
import 'package:picpos_api_client/picpos_api_client.dart';

import '../../data/database/database.dart';
import 'admin_pair_bind_store.dart';

/// How a device key earned the desktop's trust.
enum AdminKeySource { qr, manual }

/// Security alert codes written to the audit log (§4.4 mitigation 1).
abstract final class AdminDeviceAlertCodes {
  /// The cloud listed a `bindProof` that no pending `bind` verifies.
  static const bindProofInvalid = 'bind_proof_invalid';

  /// A different key for an already trusted device, offered without proof.
  static const keyReplacementRejected = 'key_replacement_rejected';

  /// A valid proof, but the cloud binds the device to another user.
  static const bindUserMismatch = 'bind_user_mismatch';
}

class AdminDeviceAlert {
  const AdminDeviceAlert({required this.code, required this.deviceId, this.keyFingerprint = ''});

  final String code;
  final String deviceId;

  /// Fingerprint of the key the cloud offered (empty when unreadable).
  final String keyFingerprint;
}

/// Outcome of [AdminDeviceKeys.reconcile].
class AdminReconcileResult {
  const AdminReconcileResult({required this.verified, required this.alerts});

  /// Ids of devices newly trusted by this pass.
  final List<String> verified;
  final List<AdminDeviceAlert> alerts;
}

/// What the linked-devices screen shows for one cloud-listed phone.
enum AdminKeyStatus { verified, unverified, noKey, revoked, keyMismatch }

/// One row of the desktop's registry of pinned device keys.
class AdminDeviceKey {
  const AdminDeviceKey({
    required this.deviceId,
    required this.userGlobalId,
    required this.publicKey,
    required this.fingerprint,
    required this.verifiedAt,
    required this.revokedAt,
    required this.source,
  });

  final String deviceId;
  final String userGlobalId;
  final String publicKey;
  final String fingerprint;

  /// Epoch ms; null for a tombstone (a revocation of a device never verified).
  final int? verifiedAt;
  final int? revokedAt;
  final AdminKeySource? source;

  bool get isVerified => verifiedAt != null && revokedAt == null && publicKey.isNotEmpty;
}

/// The desktop's registry of phone signing keys (admin_security_plan §5.1.4),
/// in a raw-SQL table so no Drift schema changes. The desktop alone decides
/// who is trusted: a key becomes trusted only through a valid `bindProof`
/// (secret that never crossed the cloud) or an explicit fingerprint
/// confirmation, and a local revocation can never be undone by the cloud.
class AdminDeviceKeys {
  AdminDeviceKeys(this.db, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final AppDatabase db;
  final DateTime Function() _now;
  bool _ready = false;

  int get _nowMs => _now().millisecondsSinceEpoch;

  Future<void> ensureSchema() async {
    if (_ready) return;
    await db.customStatement('''CREATE TABLE IF NOT EXISTS admin_device_keys (
      device_id TEXT PRIMARY KEY,
      user_global_id TEXT NOT NULL,
      public_key TEXT NOT NULL,
      fingerprint TEXT NOT NULL,
      verified_at BIGINT,
      revoked_at BIGINT,
      source TEXT
    )''');
    _ready = true;
  }

  Future<AdminDeviceKey?> get(String deviceId) async {
    await ensureSchema();
    final row = await db.customSelect(
      'SELECT * FROM admin_device_keys WHERE device_id = ?',
      variables: [Variable<String>(deviceId)],
    ).getSingleOrNull();
    return row == null ? null : _fromRow(row.data);
  }

  Future<List<AdminDeviceKey>> all() async {
    await ensureSchema();
    final rows = await db.customSelect('SELECT * FROM admin_device_keys ORDER BY device_id').get();
    return [for (final r in rows) _fromRow(r.data)];
  }

  /// Trusted, non-revoked devices (the content of the `admin.devices` snapshot).
  Future<List<AdminDeviceKey>> verifiedDevices() async => [
    for (final k in await all())
      if (k.isVerified) k,
  ];

  /// The pinned public key to verify [deviceId]'s command signatures with, or
  /// null when the device is unknown, unconfirmed or revoked.
  Future<String?> verifiedPublicKey(String deviceId) async {
    final row = await get(deviceId);
    return row != null && row.isVerified ? row.publicKey : null;
  }

  /// Judges the cloud's device list. Never trusts the cloud's word: new trust
  /// needs a `bindProof` that one of the pending `bind` secrets verifies; a
  /// trusted key is never replaced by a cloud claim; a revocation (local or
  /// reported) is never undone by a list that says "active".
  Future<AdminReconcileResult> reconcile(
    List<Map<String, dynamic>> cloudDevices,
    AdminPairBindStore binds,
  ) async {
    await ensureSchema();
    final verified = <String>[];
    final alerts = <AdminDeviceAlert>[];
    for (final d in cloudDevices) {
      final id = d['deviceId'];
      if (id is! String || id.isEmpty) continue;
      final existing = await get(id);
      if (d['revoked'] == true) {
        if (existing != null && existing.revokedAt == null) await _markRevoked(id);
        continue;
      }
      final pub = d['devicePublicKey'];
      if (pub is! String || pub.isEmpty) continue;
      final String fingerprint;
      try {
        fingerprint = await signingKeyFingerprint(pub);
      } on FormatException {
        continue; // not an Ed25519 key: nothing to judge or trust
      }
      if (existing != null) {
        if (existing.revokedAt != null) {
          // Only a genuine re-pair after the revocation (a new key set later)
          // may earn trust again; the same key never does.
          final setAt = d['deviceKeySetAt'];
          final repaired = setAt is int && setAt > existing.revokedAt! && pub != existing.publicKey;
          if (!repaired) continue;
        } else if (existing.isVerified && existing.publicKey == pub) {
          continue;
        }
      }
      final proof = d['deviceKeyProof'];
      if (proof is! String || proof.isEmpty) {
        if (existing != null && existing.isVerified) {
          alerts.add(AdminDeviceAlert(
            code: AdminDeviceAlertCodes.keyReplacementRejected,
            deviceId: id,
            keyFingerprint: fingerprint,
          ));
        }
        continue; // manual pairing: waits for an explicit fingerprint confirmation
      }
      PendingBind? match;
      for (final pending in await binds.pending()) {
        if (verifyBindProof(
          proof: proof,
          bind: pending.bind,
          deviceId: id,
          devicePublicKey: pub,
          cloudCode: pending.code,
        )) {
          match = pending;
          break;
        }
      }
      if (match == null) {
        alerts.add(AdminDeviceAlert(
          code: AdminDeviceAlertCodes.bindProofInvalid,
          deviceId: id,
          keyFingerprint: fingerprint,
        ));
        continue;
      }
      if (d['userGlobalId'] != match.userGlobalId) {
        alerts.add(AdminDeviceAlert(
          code: AdminDeviceAlertCodes.bindUserMismatch,
          deviceId: id,
          keyFingerprint: fingerprint,
        ));
        continue;
      }
      await _upsert(
        deviceId: id,
        userGlobalId: match.userGlobalId, // from the bind record, never the cloud
        publicKey: pub,
        fingerprint: fingerprint,
        source: AdminKeySource.qr,
      );
      await binds.consume(match.code);
      verified.add(id);
    }
    return AdminReconcileResult(verified: verified, alerts: alerts);
  }

  /// Trusts a manually paired phone after the user compared [shownFingerprint]
  /// with the one on the phone. [publicKey] must be the exact key whose
  /// fingerprint was shown. Throws [FormatException] for a bad key or a
  /// fingerprint that is not that key's, [StateError] for a key already
  /// revoked locally (re-pairing creates a new key).
  ///
  /// [binds] (review I2): the cloud's list names the phone's user, but the
  /// cloud is not an authority for that. With [binds] given, the confirmation
  /// is accepted only when this desktop itself issued an unexpired pairing
  /// code for [userGlobalId] (a [StateError] `no_local_pairing_for_user`
  /// otherwise), so a cloud cannot bind a manually paired phone to a user
  /// nobody paired it for.
  Future<AdminDeviceKey> confirmManually({
    required String deviceId,
    required String userGlobalId,
    required String publicKey,
    required String shownFingerprint,
    AdminPairBindStore? binds,
  }) async {
    await ensureSchema();
    if (binds != null &&
        !(await binds.pending()).any((p) => p.userGlobalId == userGlobalId)) {
      throw StateError('no_local_pairing_for_user');
    }
    final fingerprint = await signingKeyFingerprint(publicKey); // throws on a bad key
    if (fingerprint != shownFingerprint.trim().toUpperCase().replaceAll(RegExp(r'\s+'), ' ')) {
      throw const FormatException('fingerprint_mismatch');
    }
    final existing = await get(deviceId);
    if (existing != null && existing.revokedAt != null && existing.publicKey == publicKey) {
      throw StateError('device_revoked');
    }
    await _upsert(
      deviceId: deviceId,
      userGlobalId: userGlobalId,
      publicKey: publicKey,
      fingerprint: fingerprint,
      source: AdminKeySource.manual,
    );
    return (await get(deviceId))!;
  }

  /// Revokes on the desktop itself, without asking the cloud: effective at
  /// once even if the cloud is compromised or unreachable. An unknown device
  /// gets a tombstone so a later cloud list cannot register it.
  Future<void> revokeLocally(String deviceId) async {
    await ensureSchema();
    final existing = await get(deviceId);
    if (existing == null) {
      await db.customStatement(
        'INSERT INTO admin_device_keys(device_id,user_global_id,public_key,fingerprint,verified_at,revoked_at,source) '
        "VALUES(?,?,?,?,NULL,?,NULL)",
        [deviceId, '', '', '', _nowMs],
      );
    } else if (existing.revokedAt == null) {
      await _markRevoked(deviceId);
    }
  }

  /// Desktop signing-key rotation (SEC-017): every device is gone, the
  /// registry starts empty.
  Future<void> clearAll() async {
    await ensureSchema();
    await db.customStatement('DELETE FROM admin_device_keys');
  }

  /// Writes the alerts to the activity log (once per distinct alert).
  Future<void> logAlerts(List<AdminDeviceAlert> alerts) async {
    for (final a in alerts) {
      final description =
          'تنبيه أمني: ${a.code} — الجهاز ${a.deviceId}'
          '${a.keyFingerprint.isEmpty ? '' : ' — بصمة المفتاح ${a.keyFingerprint}'}';
      final seen = await db.customSelect(
        'SELECT 1 AS x FROM activity_logs WHERE action = ? AND description = ?',
        variables: [const Variable<String>('admin_device_key_alert'), Variable<String>(description)],
      ).get();
      if (seen.isNotEmpty) continue;
      await db.customStatement(
        'INSERT INTO activity_logs(user_id,user_name,action,entity_type,entity_id,description) '
        'VALUES(?,?,?,?,?,?)',
        [null, 'system', 'admin_device_key_alert', 'admin_device', null, description],
      );
    }
  }

  /// Display status of a cloud-listed phone given its registry [row].
  static AdminKeyStatus statusOf(AdminDeviceKey? row, Map<String, dynamic> cloudDevice) {
    final pub = cloudDevice['devicePublicKey'];
    final hasKey = pub is String && pub.isNotEmpty;
    if (cloudDevice['revoked'] == true) return AdminKeyStatus.revoked;
    if (row != null && row.revokedAt != null && (!hasKey || pub == row.publicKey)) {
      return AdminKeyStatus.revoked;
    }
    if (!hasKey) return AdminKeyStatus.noKey;
    if (row != null && row.isVerified) {
      return row.publicKey == pub ? AdminKeyStatus.verified : AdminKeyStatus.keyMismatch;
    }
    return AdminKeyStatus.unverified;
  }

  Future<void> _markRevoked(String deviceId) => db.customStatement(
    'UPDATE admin_device_keys SET revoked_at = ? WHERE device_id = ? AND revoked_at IS NULL',
    [_nowMs, deviceId],
  );

  Future<void> _upsert({
    required String deviceId,
    required String userGlobalId,
    required String publicKey,
    required String fingerprint,
    required AdminKeySource source,
  }) => db.customStatement(
    'INSERT INTO admin_device_keys(device_id,user_global_id,public_key,fingerprint,verified_at,revoked_at,source) '
    'VALUES(?,?,?,?,?,NULL,?) ON CONFLICT(device_id) DO UPDATE SET user_global_id=excluded.user_global_id, '
    'public_key=excluded.public_key, fingerprint=excluded.fingerprint, verified_at=excluded.verified_at, '
    'revoked_at=NULL, source=excluded.source',
    [deviceId, userGlobalId, publicKey, fingerprint, _nowMs, source.name],
  );

  static AdminDeviceKey _fromRow(Map<String, Object?> r) => AdminDeviceKey(
    deviceId: r['device_id'] as String,
    userGlobalId: r['user_global_id'] as String,
    publicKey: r['public_key'] as String,
    fingerprint: r['fingerprint'] as String,
    verifiedAt: (r['verified_at'] as num?)?.toInt(),
    revokedAt: (r['revoked_at'] as num?)?.toInt(),
    source: switch (r['source']) {
      'qr' => AdminKeySource.qr,
      'manual' => AdminKeySource.manual,
      _ => null,
    },
  );
}
