/// The signed `admin.devices` snapshot (admin_security_plan §5.1.5): the list
/// of phones the DESKTOP has verified, plus its capabilities. The desktop
/// builds and signs it; the phone verifies it with the key pinned at pairing,
/// so the cloud cannot make a phone believe it is trusted.
library;

import 'contracts.dart';
import 'edition_info.dart';
import 'manage_client.dart';
import 'signature.dart';

/// One verified device: [fingerprint] is [signingKeyFingerprint] of the
/// device's public key (as pinned by the desktop), [verifiedAt] epoch ms.
class AdminDeviceEntry {
  const AdminDeviceEntry({required this.deviceId, required this.fingerprint, required this.verifiedAt});

  final String deviceId;
  final String fingerprint;
  final int verifiedAt;

  Map<String, Object?> toJson() => {'deviceId': deviceId, 'fingerprint': fingerprint, 'verifiedAt': verifiedAt};
}

/// Parsed `admin.devices` payload.
class AdminDevicesSnapshot {
  const AdminDevicesSnapshot({
    required this.devices,
    required this.capabilities,
    this.edition = EditionInfo.full,
  });

  final List<AdminDeviceEntry> devices;
  final Set<String> capabilities;

  /// The host's edition. The host adds the optional `edition` field in a later
  /// batch: absent or unreadable = [EditionInfo.full] (nothing is hidden).
  final EditionInfo edition;

  /// Whether the desktop accepts signed command envelopes.
  bool get commandsV2 => capabilities.contains(AdminCapabilities.commandsV2);

  /// True only for this exact device id AND key fingerprint.
  bool isVerified(String deviceId, String fingerprint) =>
      devices.any((d) => d.deviceId == deviceId && d.fingerprint == fingerprint);

  /// Builds one signed snapshot item (kind `admin.devices`, scope `all`).
  static Future<Map<String, Object?>> build(
    PayloadSigner desktopSigner, {
    required DateTime asOf,
    required List<AdminDeviceEntry> devices,
    List<String> capabilities = const [AdminCapabilities.commandsV2],
    EditionInfo? edition,
  }) => buildSignedSnapshot(
    desktopSigner,
    kind: SnapshotKinds.adminDevices,
    scope: 'all',
    asOf: asOf,
    data: {
      'devices': [for (final d in devices) d.toJson()],
      'capabilities': capabilities,
      if (edition != null) 'edition': edition.toJson(),
    },
  );

  /// Strict parser of an already signature-verified payload. Throws
  /// [FormatException] on anything that is not the documented shape.
  factory AdminDevicesSnapshot.fromPayload(Object? payload) {
    if (payload is! Map) throw const FormatException('admin.devices payload is not an object');
    final devices = payload['devices'];
    final capabilities = payload['capabilities'];
    if (devices is! List) throw const FormatException('devices is not a list');
    if (capabilities is! List || capabilities.any((c) => c is! String)) {
      throw const FormatException('capabilities is not a list of strings');
    }
    final entries = <AdminDeviceEntry>[];
    for (final d in devices) {
      if (d is! Map) throw const FormatException('device is not an object');
      final id = d['deviceId'];
      final fp = d['fingerprint'];
      final at = d['verifiedAt'];
      if (id is! String || id.isEmpty || fp is! String || fp.isEmpty || at is! int) {
        throw const FormatException('malformed device entry');
      }
      entries.add(AdminDeviceEntry(deviceId: id, fingerprint: fp, verifiedAt: at));
    }
    return AdminDevicesSnapshot(
      devices: List.unmodifiable(entries),
      capabilities: {...capabilities.cast<String>()},
      edition: EditionInfo.fromJson(payload['edition']),
    );
  }
}
