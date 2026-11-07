import 'dart:math';

import 'api_error.dart';
import 'contracts.dart';
import 'headers.dart';
import 'transport.dart';

class M1PosCatalogPage {
  const M1PosCatalogPage({
    required this.items,
    required this.page,
    required this.pageSize,
    required this.hasMore,
  });
  final List<Map<String, Object?>> items;
  final int page;
  final int pageSize;
  final bool hasMore;
}

class M1PosBootstrap {
  const M1PosBootstrap({
    required this.branch,
    required this.warehouse,
    required this.user,
    required this.paymentMethods,
    required this.safes,
    required this.policy,
    required this.catalog,
  });
  final Map<String, Object?> branch, warehouse, user, policy;
  final List<String> paymentMethods;
  final List<Map<String, Object?>> safes;
  final M1PosCatalogPage catalog;

  factory M1PosBootstrap.fromJson(Map<String, Object?> json) => M1PosBootstrap(
    branch: _map(json['branch']),
    warehouse: _map(json['warehouse']),
    user: _map(json['user']),
    paymentMethods: (json['paymentMethods'] as List? ?? const [])
        .map((e) => '$e')
        .toList(),
    safes: (json['safes'] as List? ?? const []).map((e) => _map(e)).toList(),
    // The desktop sends the tax policy at the top level of the bootstrap; fold
    // it into `policy` so the sale page forwards it to preview/create.
    policy: {
      ..._map(json['policy']),
      if (json['pricesIncludeTax'] is bool)
        'pricesIncludeTax': json['pricesIncludeTax'],
    },
    catalog: M1PosCatalogPage(
      items: (json['catalog'] as List? ?? const [])
          .map((e) => _map(e))
          .toList(),
      page: (json['page'] as num?)?.toInt() ?? 0,
      pageSize: (json['pageSize'] as num?)?.toInt() ?? 0,
      hasMore: json['hasMore'] == true,
    ),
  );
}

class M1PosPreview {
  const M1PosPreview(this.fields);
  final Map<String, Object?> fields;
}

class M1PosSaleResult {
  const M1PosSaleResult({
    required this.invoiceNumber,
    required this.idempotencyKey,
    required this.duplicate,
    required this.fields,
  });
  final String invoiceNumber, idempotencyKey;
  final bool duplicate;
  final Map<String, Object?> fields;
}

class M1PosApiError implements Exception {
  const M1PosApiError(this.error);
  final ApiError error;
  ApiErrorKind get kind => error.kind;
  String get code => error.code;
  bool get duplicate => code == 'duplicate';
  bool get retryable => error.retryable;
  @override
  String toString() => error.toString();
}

/// Typed client for the paired cashier device's M1 sale contract.
class M1PosApiClient {
  M1PosApiClient({
    required this.transport,
    required this.headers,
    required this.credentials,
  });
  final ApiTransport transport;
  final ApiHeaderBuilder headers;
  final ApiCredentials credentials;

  Map<String, Object?> _object(ApiResponse response) {
    final json = response.json;
    if (json is! Map)
      throw const FormatException('M1 POS response is not an object');
    return json.cast<String, Object?>();
  }

  Future<M1PosBootstrap> bootstrap({int page = 0, int pageSize = 100}) async =>
      _guard(() async {
        final res = await transport.send(
          ApiRequest(
            'GET',
            M1Routes.posBootstrap,
            query: {'page': '$page', 'pageSize': '$pageSize'},
            headers: headers.build(credentials),
          ),
        );
        return M1PosBootstrap.fromJson(_object(res));
      });

  /// Preview endpoint shares the sales contract and never writes when `dryRun` is true.
  Future<M1PosPreview> preview(Map<String, Object?> sale) async =>
      _guard(() async {
        final res = await transport.send(
          ApiRequest(
            'POST',
            M1Routes.sales,
            headers: headers.build(credentials),
            body: {...sale, 'dryRun': true},
          ),
        );
        return M1PosPreview(_object(res));
      });

  String newIdempotencyKey() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<M1PosSaleResult> createSale(
    Map<String, Object?> sale, {
    required String idempotencyKey,
  }) async => _guard(() async {
    final res = await transport.send(
      ApiRequest(
        'POST',
        M1Routes.sales,
        headers: {
          ...headers.build(credentials),
          'x-idempotency-key': idempotencyKey,
        },
        body: sale,
      ),
    );
    final m = _object(res);
    final key = m['idempotencyKey'] as String? ?? idempotencyKey;
    return M1PosSaleResult(
      invoiceNumber: m['invoiceNumber'] as String? ?? '',
      idempotencyKey: key,
      duplicate: m['duplicate'] == true,
      fields: m,
    );
  });

  Future<List<Map<String, Object?>>> listHolds() async => _guard(() async {
    final res = await transport.send(
      ApiRequest('GET', M1Routes.holds, headers: headers.build(credentials)),
    );
    return ((_object(res)['holds'] as List? ?? const []))
        .map((e) => _map(e))
        .toList();
  });

  Future<Map<String, Object?>> createHold(Map<String, Object?> hold) async =>
      _guard(() async {
        final res = await transport.send(
          ApiRequest(
            'POST',
            M1Routes.holds,
            headers: headers.build(credentials),
            body: hold,
          ),
        );
        return _object(res);
      });

  Future<Map<String, Object?>> lockHold(String globalId) async =>
      _guard(() async {
        final res = await transport.send(
          ApiRequest(
            'POST',
            M1Routes.holdLock(globalId),
            headers: headers.build(credentials),
            body: const {},
          ),
        );
        return _object(res);
      });

  Future<Map<String, Object?>> previewHoldUpdate(
    String globalId,
    Map<String, Object?> update,
  ) async => _guard(() async {
    final res = await transport.send(
      ApiRequest(
        'PUT',
        M1Routes.hold(globalId),
        headers: headers.build(credentials),
        body: {...update, 'preview': true},
      ),
    );
    return _object(res);
  });

  Future<Map<String, Object?>> updateHold(
    String globalId,
    Map<String, Object?> update,
  ) async => _guard(() async {
    final res = await transport.send(
      ApiRequest(
        'PUT',
        M1Routes.hold(globalId),
        headers: headers.build(credentials),
        body: update,
      ),
    );
    return _object(res);
  });

  Future<Map<String, Object?>> cancelHold(
    String globalId, {
    required int version,
    required String reason,
  }) async => _guard(() async {
    final res = await transport.send(
      ApiRequest(
        'POST',
        M1Routes.holdCancel(globalId),
        headers: headers.build(credentials),
        body: {'version': version, 'reason': reason},
      ),
    );
    return _object(res);
  });

  Future<Map<String, Object?>> previewHoldRestore(
    String globalId,
    String newGlobalId, {
    bool keepOldPrice = false,
    String? priceReason,
  }) async => _guard(() async {
    final res = await transport.send(
      ApiRequest(
        'POST',
        M1Routes.holdRestore(globalId),
        headers: headers.build(credentials),
        body: {
          'globalId': newGlobalId,
          'preview': true,
          if (keepOldPrice) 'keepOldPrice': true,
          if (priceReason != null) 'priceReason': priceReason,
        },
      ),
    );
    return _object(res);
  });

  Future<Map<String, Object?>> restoreHold(
    String globalId,
    Map<String, Object?> restore,
  ) async => _guard(() async {
    final res = await transport.send(
      ApiRequest(
        'POST',
        M1Routes.holdRestore(globalId),
        headers: headers.build(credentials),
        body: restore,
      ),
    );
    return _object(res);
  });

  Future<Map<String, Object?>> lookup({String? globalId, int? id}) async =>
      _guard(() async {
        if ((globalId == null || globalId.isEmpty) && id == null)
          throw ArgumentError('globalId or id is required');
        final res = await transport.send(
          ApiRequest(
            'GET',
            M1Routes.invoiceLookup,
            query: {
              if (globalId != null) 'globalId': globalId,
              if (id != null) 'id': '$id',
            },
            headers: headers.build(credentials),
          ),
        );
        return _object(res);
      });

  Future<T> _guard<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on ApiError catch (e) {
      throw M1PosApiError(e);
    }
  }
}

Map<String, Object?> _map(Object? value) =>
    value is Map ? value.cast<String, Object?>() : <String, Object?>{};
