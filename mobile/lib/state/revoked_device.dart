part of 'app_controller.dart';

/// P-1/3 (قرار الإدارة rd 8): الجهاز المُلغى ربطُه وفيه مستندات لم تُرسل.
extension RevokedDevice on AppController {
  /// `401 device_revoked`: wipe only when nothing unsent remains; otherwise keep
  /// the outbox, block new documents and let [syncNow] push what is there.
  Future<void> _onDeviceRevoked() async {
    if ((await store.outbox()).every((e) => e.status == OutboxStatus.accepted)) {
      await wipe();
      return;
    }
    revoked = true;
    await store.setKv('revoked', '1');
    lastSyncError = 'deviceRevoked'; // listeners are notified by syncNow/login
  }

  /// Revoked device: push the outbox only (no pull / rotation), then wipe once
  /// every document is accepted by the office.
  Future<bool> _syncRevoked(DeviceCredentials c, String s) async {
    try {
      await _pushPending(c, s);
    } on CloudApiException catch (e) {
      lastSyncError = e.code == 'device_revoked' ? 'deviceRevoked' : e.code;
      return false;
    } catch (e) {
      lastSyncError = '$e';
      return false;
    }
    if ((await store.outbox()).every((e) => e.status == OutboxStatus.accepted)) {
      await wipe();
      return true;
    }
    lastSyncError = 'deviceRevoked';
    return false;
  }

  /// Pushes every pending document in batches.
  Future<void> _pushPending(DeviceCredentials cc, String s) async {
    final pending = await pendingDocs();
    // ≤ 50 documents and ≈ 3 MB per request (K-1 receipt photos ride along).
    var batch = <OutboxEntry>[];
    var wire = <Map<String, Object?>>[];
    var bytes = 0;
    Future<void> flush() async {
      if (batch.isEmpty) return;
      await applyPushResults(batch, await api.push(cc, s, wire));
      batch = [];
      wire = [];
      bytes = 0;
    }

    for (final e in pending) {
      final w = await _wireDocument(e);
      final size = jsonEncode(w).length;
      if (batch.length == 50 || (batch.isNotEmpty && bytes + size > AppController.kMaxPushBytes)) await flush();
      batch.add(e);
      wire.add(w);
      bytes += size;
    }
    await flush();
  }
}
