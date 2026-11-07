import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_pos/store/pos_holds_store.dart';

class _SaleTransport implements ApiTransport {
  @override
  TransportKind get kind => TransportKind.lan;
  @override
  Uri get baseUri => Uri.parse('https://desktop.test');

  bool reject = false;
  bool failNetwork = false;
  int creates = 0;
  final keys = <String>[];

  @override
  Future<ApiResponse> send(ApiRequest request) async {
    if (request.body is Map && (request.body as Map)['dryRun'] == true) {
      throw StateError('replay must use create, not preview');
    }
    creates++;
    keys.add(request.headers['x-idempotency-key']!);
    if (failNetwork) throw ApiError.network(StateError('offline'));
    if (reject) {
      throw ApiError.fromResponse(
        422,
        jsonEncode({
          'error': 'totals_mismatch',
          'message': 'Server totals differ',
        }),
      );
    }
    return ApiResponse(
      200,
      jsonEncode({
        'invoiceNumber': 'INV-77',
        'receipt': {'invoiceNumber': 'INV-77', 'total': 12.5},
      }),
    );
  }
}

M1PosApiClient _api(_SaleTransport transport) => M1PosApiClient(
  transport: transport,
  headers: const ApiHeaderBuilder(appVersion: 'test'),
  credentials: const ApiCredentials(
    deviceId: 'device-a',
    deviceToken: 'token',
    sessionToken: 'session',
  ),
);

M1PosBootstrap _bootstrap() => M1PosBootstrap.fromJson({
  'branch': {'id': 3},
  'warehouse': {'id': 4},
  'user': {'id': 5},
  'paymentMethods': ['cash'],
  'policy': {'pricesIncludeTax': true, 'decimals': 3},
  'safes': [
    {'id': 9, 'safeType': 'cash'},
  ],
  'catalog': [
    {
      'id': 11,
      'globalId': 'global-11',
      'code': 'SKU-11',
      'name': 'Tea',
      'barcode': '0123',
      'unitId': 2,
      'salePrice': 2.5,
      'taxRate': 16,
      'taxCategory': 'standard',
      'taxExempt': false,
    },
  ],
});

void main() {
  test(
    'bootstrap snapshot survives store recreation and is owner/device scoped',
    () async {
      final secrets = MemorySecretStore();
      final keyBeforeRestart = await DatabaseKey(
        secrets,
        storageKey: PosHoldsStore.dbKeyName,
      ).obtain();
      final backing = MemoryLocalStore();
      final first = PosHoldsStore(backing);
      final savedAt = DateTime.utc(2026, 2, 3, 4, 5);
      await first.saveBootstrap(
        deviceId: 'device-a',
        ownerUserId: 5,
        branchId: 3,
        bootstrap: _bootstrap(),
        cachedAt: savedAt,
      );

      final keyAfterRestart = await DatabaseKey(
        secrets,
        storageKey: PosHoldsStore.dbKeyName,
      ).obtain();
      expect(keyAfterRestart, keyBeforeRestart);
      final reopened = PosHoldsStore(backing);
      final cached = await reopened.loadBootstrap(
        deviceId: 'device-a',
        ownerUserId: 5,
        branchId: 3,
      );

      expect(cached, isNotNull);
      expect(cached!.cachedAt, savedAt);
      expect(cached.bootstrap.catalog.items.single['globalId'], 'global-11');
      expect(cached.bootstrap.catalog.items.single['unitId'], 2);
      expect(cached.bootstrap.policy['pricesIncludeTax'], isTrue);
      expect(
        await reopened.loadBootstrap(
          deviceId: 'device-a',
          ownerUserId: 6,
          branchId: 3,
        ),
        isNull,
      );
    },
  );

  test('sale replay is ordered, idempotent, and acknowledged once', () async {
    final backing = MemoryLocalStore();
    final store = PosHoldsStore(backing);
    final createdAt = DateTime.utc(2026, 2, 3);
    for (var index = 0; index < 2; index++) {
      await store.queueSale(
        globalId: 'sale-$index',
        idempotencyKey: 'key-$index',
        deviceId: 'device-a',
        ownerUserId: 5,
        branchId: 3,
        sale: {'globalId': 'sale-$index', 'total': 12.5},
        createdAt: createdAt.add(Duration(seconds: index)),
      );
    }
    final transport = _SaleTransport();
    final api = _api(transport);

    final result = await PosHoldsStore(
      backing,
    ).replaySales(api, deviceId: 'device-a', ownerUserId: 5, branchId: 3);
    expect(result.sent, 2);
    expect(transport.creates, 2);
    expect(transport.keys, ['key-0', 'key-1']);

    final restart = PosHoldsStore(backing);
    await restart.replaySales(
      api,
      deviceId: 'device-a',
      ownerUserId: 5,
      branchId: 3,
    );
    expect(transport.creates, 2);
    final rows = await restart.salesFor(
      deviceId: 'device-a',
      ownerUserId: 5,
      branchId: 3,
    );
    expect(rows.every((row) => row.status == OutboxStatus.accepted), isTrue);
    expect((rows.first.payload['receipt'] as Map)['invoiceNumber'], 'INV-77');
  });

  test(
    'network failure retains the sale as pending for a later retry',
    () async {
      final store = PosHoldsStore(MemoryLocalStore());
      await store.queueSale(
        globalId: 'sale-network',
        idempotencyKey: 'key-network',
        deviceId: 'device-a',
        ownerUserId: 5,
        branchId: 3,
        sale: {'globalId': 'sale-network', 'total': 12.5},
        createdAt: DateTime.utc(2026),
      );
      final transport = _SaleTransport()..failNetwork = true;
      final api = _api(transport);

      await store.replaySales(
        api,
        deviceId: 'device-a',
        ownerUserId: 5,
        branchId: 3,
      );

      final row = (await store.salesFor(
        deviceId: 'device-a',
        ownerUserId: 5,
        branchId: 3,
      )).single;
      expect(row.status, OutboxStatus.pending);
      expect(row.attempts, 0);
      expect(row.payload['idempotencyKey'], 'key-network');
    },
  );

  test(
    'definitive rejection stays rejected and is not replayed again',
    () async {
      final store = PosHoldsStore(MemoryLocalStore());
      await store.queueSale(
        globalId: 'sale-rejected',
        idempotencyKey: 'key-rejected',
        deviceId: 'device-a',
        ownerUserId: 5,
        branchId: 3,
        sale: {'globalId': 'sale-rejected', 'total': 12.5},
        createdAt: DateTime.utc(2026),
      );
      final transport = _SaleTransport()..reject = true;
      final api = _api(transport);

      final rejected = await store.replaySales(
        api,
        deviceId: 'device-a',
        ownerUserId: 5,
        branchId: 3,
      );
      final again = await store.replaySales(
        api,
        deviceId: 'device-a',
        ownerUserId: 5,
        branchId: 3,
      );

      expect(rejected.rejected, 1);
      expect(again.rejected, 0);
      expect(transport.creates, 1);
      final row = (await store.salesFor(
        deviceId: 'device-a',
        ownerUserId: 5,
        branchId: 3,
      )).single;
      expect(row.status, OutboxStatus.rejected);
      expect(row.error, 'Server totals differ');
    },
  );
}
