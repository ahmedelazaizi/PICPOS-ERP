import 'dart:convert';

import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_api_client/picpos_api_client.dart';

/// Device-only encrypted persistence for holds, catalog snapshots, and sale drafts.
class PosHoldsStore {
  PosHoldsStore(this.store);
  final LocalStore store;
  static const dbKeyName = 'picpos_pos_holds.db_key.v1';
  static const dbFileName = 'picpos_pos_holds_enc.db';

  static Future<PosHoldsStore> open(SecretStore secrets) async {
    final key = await DatabaseKey(secrets, storageKey: dbKeyName).obtain();
    return PosHoldsStore(
      await SqlCipherLocalStore.open(fileName: dbFileName, password: key),
    );
  }

  factory PosHoldsStore.memory() => PosHoldsStore(MemoryLocalStore());

  Future<void> savePending(
    String globalId,
    Map<String, Object?> payload, {
    required int ownerUserId,
    required int branchId,
  }) async {
    await store.upsert('pos_holds', [
      {
        'globalId': globalId,
        'ownerUserId': ownerUserId,
        'branchId': branchId,
        'status': 'pending',
        'synced': false,
        'payload': jsonEncode(payload),
      },
    ]);
  }

  Future<void> acknowledge(
    String globalId,
    Map<String, Object?> server, {
    required int ownerUserId,
    required int branchId,
  }) async {
    await store.upsert('pos_holds', [
      {
        'globalId': globalId,
        'ownerUserId': ownerUserId,
        'branchId': branchId,
        'status': 'active',
        'synced': true,
        'payload': jsonEncode(server),
      },
    ]);
  }

  Future<int> syncPending(
    M1PosApiClient api, {
    required int ownerUserId,
    required int branchId,
  }) async {
    var accepted = 0;
    for (final row in await allFor(ownerUserId, branchId)) {
      if (row['synced'] == true) continue;
      final globalId = row['globalId'] as String;
      final payload = (jsonDecode(row['payload'] as String) as Map)
          .cast<String, Object?>();
      final server = await api.createHold(payload);
      await acknowledge(
        globalId,
        server,
        ownerUserId: ownerUserId,
        branchId: branchId,
      );
      accepted++;
    }
    return accepted;
  }

  String _bootstrapId(String deviceId, int ownerUserId, int branchId) =>
      '$deviceId:$ownerUserId:$branchId';

  Future<void> saveBootstrap({
    required String deviceId,
    required int ownerUserId,
    required int branchId,
    required M1PosBootstrap bootstrap,
    DateTime? cachedAt,
  }) async {
    await store.upsert('pos_bootstrap', [
      {
        'globalId': _bootstrapId(deviceId, ownerUserId, branchId),
        'deviceId': deviceId,
        'ownerUserId': ownerUserId,
        'branchId': branchId,
        'cachedAt': (cachedAt ?? DateTime.now()).toIso8601String(),
        'payload': jsonEncode(_bootstrapJson(bootstrap)),
      },
    ]);
  }

  Future<CachedPosBootstrap?> loadBootstrap({
    required String deviceId,
    required int ownerUserId,
    required int branchId,
  }) async {
    final row = await store.get(
      'pos_bootstrap',
      _bootstrapId(deviceId, ownerUserId, branchId),
    );
    if (row == null ||
        row['deviceId'] != deviceId ||
        row['ownerUserId'] != ownerUserId ||
        row['branchId'] != branchId) {
      return null;
    }
    final payload = (jsonDecode(row['payload'] as String) as Map)
        .cast<String, Object?>();
    return CachedPosBootstrap(
      M1PosBootstrap.fromJson(payload),
      DateTime.parse(row['cachedAt'] as String),
    );
  }

  Future<CachedPosBootstrap?> latestBootstrapForDevice({
    required String deviceId,
    int? branchId,
  }) async {
    final rows =
        (await store.all('pos_bootstrap'))
            .where(
              (row) =>
                  row['deviceId'] == deviceId &&
                  (branchId == null || row['branchId'] == branchId),
            )
            .toList()
          ..sort(
            (a, b) =>
                (b['cachedAt'] as String).compareTo(a['cachedAt'] as String),
          );
    if (rows.isEmpty) return null;
    final row = rows.first;
    final payload = (jsonDecode(row['payload'] as String) as Map)
        .cast<String, Object?>();
    return CachedPosBootstrap(
      M1PosBootstrap.fromJson(payload),
      DateTime.parse(row['cachedAt'] as String),
    );
  }

  Future<void> queueSale({
    required String globalId,
    required String idempotencyKey,
    required String deviceId,
    required int ownerUserId,
    required int branchId,
    required Map<String, Object?> sale,
    DateTime? createdAt,
  }) async {
    await store.addOutbox(
      OutboxEntry(
        globalId: globalId,
        kind: 'pos_sale',
        payload: {
          'deviceId': deviceId,
          'ownerUserId': ownerUserId,
          'branchId': branchId,
          'idempotencyKey': idempotencyKey,
          'sale': sale,
        },
        createdAt: createdAt ?? DateTime.now(),
      ),
    );
  }

  Future<List<OutboxEntry>> salesFor({
    required String deviceId,
    required int ownerUserId,
    required int branchId,
  }) async => (await store.outbox())
      .where(
        (row) =>
            row.kind == 'pos_sale' &&
            row.payload['deviceId'] == deviceId &&
            row.payload['ownerUserId'] == ownerUserId &&
            row.payload['branchId'] == branchId &&
            row.payload['discarded'] != true,
      )
      .toList();

  Future<void> discardSale(String globalId) async {
    final existing = await store.outboxEntry(globalId);
    if (existing == null || existing.kind != 'pos_sale') return;
    await store.updateOutbox(
      OutboxEntry(
        globalId: existing.globalId,
        kind: existing.kind,
        payload: {...existing.payload, 'discarded': true},
        createdAt: existing.createdAt,
        status: OutboxStatus.rejected,
        attempts: existing.attempts,
        error: 'discarded',
      ),
    );
    // The outbox contract intentionally has no delete operation. Marking the
    // rejected entry as discarded keeps the durable audit and avoids replay.
  }

  Future<PosSaleReplayResult> replaySales(
    M1PosApiClient api, {
    required String deviceId,
    required int ownerUserId,
    required int branchId,
  }) async {
    var sent = 0;
    var rejected = 0;
    var networkFailure = false;
    for (final entry in await salesFor(
      deviceId: deviceId,
      ownerUserId: ownerUserId,
      branchId: branchId,
    )) {
      if (entry.status != OutboxStatus.pending) continue;
      final sale = (entry.payload['sale'] as Map).cast<String, Object?>();
      final key = entry.payload['idempotencyKey'] as String;
      try {
        final result = await api.createSale(sale, idempotencyKey: key);
        final receipt = result.fields['receipt'] ?? result.fields;
        await store.updateOutbox(
          OutboxEntry(
            globalId: entry.globalId,
            kind: entry.kind,
            payload: {...entry.payload, 'receipt': receipt},
            createdAt: entry.createdAt,
            status: OutboxStatus.accepted,
            attempts: entry.attempts + 1,
          ),
        );
        sent++;
      } on M1PosApiError catch (error) {
        if (error.kind == ApiErrorKind.network) networkFailure = true;
        if (error.retryable) break;
        await store.updateOutbox(
          OutboxEntry(
            globalId: entry.globalId,
            kind: entry.kind,
            payload: entry.payload,
            createdAt: entry.createdAt,
            status: OutboxStatus.rejected,
            attempts: entry.attempts + 1,
            error: error.error.message ?? error.code,
          ),
        );
        rejected++;
      }
    }
    return PosSaleReplayResult(
      sent: sent,
      rejected: rejected,
      networkFailure: networkFailure,
    );
  }

  Future<List<Map<String, Object?>>> all() => store.all('pos_holds');

  Future<List<Map<String, Object?>>> allFor(
    int ownerUserId,
    int branchId,
  ) async => (await all())
      .where(
        (row) =>
            row['ownerUserId'] == ownerUserId && row['branchId'] == branchId,
      )
      .toList();
  Future<void> clear() => store.clear();
}

class CachedPosBootstrap {
  const CachedPosBootstrap(this.bootstrap, this.cachedAt);
  final M1PosBootstrap bootstrap;
  final DateTime cachedAt;
}

class PosSaleReplayResult {
  const PosSaleReplayResult({
    required this.sent,
    required this.rejected,
    this.networkFailure = false,
  });
  final int sent;
  final int rejected;
  final bool networkFailure;
}

Map<String, Object?> _bootstrapJson(M1PosBootstrap bootstrap) => {
  'branch': bootstrap.branch,
  'warehouse': bootstrap.warehouse,
  'user': bootstrap.user,
  'paymentMethods': bootstrap.paymentMethods,
  'safes': bootstrap.safes,
  'policy': bootstrap.policy,
  'catalog': bootstrap.catalog.items,
  'page': bootstrap.catalog.page,
  'pageSize': bootstrap.catalog.pageSize,
  'hasMore': bootstrap.catalog.hasMore,
};
