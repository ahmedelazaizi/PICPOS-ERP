import 'dart:convert';
import 'dart:math';

import 'api_error.dart';
import 'product_barcode_index.dart';
import 'contracts.dart';
import 'headers.dart';
import 'transport.dart';
import 'package:picpos_permissions/picpos_permissions.dart';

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

  /// Exact scanned-barcode lookup over the primary barcode, alternate
  /// `barcodes` and unit/package barcodes. Input and stored values are both
  /// normalized, so a CR/LF suffix, Arabic-Indic digits or a stored space
  /// cannot cause a miss. Returns null when the barcode is unknown.
  static final _indexes = Expando<ProductBarcodeIndex<Map<String, Object?>>>();

  Map<String, Object?>? findByBarcode(String raw) {
    if (_indexes[this] == null) refreshBarcodeIndex();
    return _indexes[this]!.lookup(raw);
  }

  /// Call after an in-place catalog edit. A new page has its own snapshot.
  void refreshBarcodeIndex() {
    final index = ProductBarcodeIndex<Map<String, Object?>>();
    index.refresh(items, (product) sync* {
      if (product['barcode'] != null) yield '${product['barcode']}';
      for (final barcode in product['barcodes'] as List? ?? const []) {
        if (barcode != null) yield '$barcode';
      }
      for (final unit in product['productUnits'] as List? ?? const []) {
        if (unit is Map && unit['barcode'] != null) yield '${unit['barcode']}';
      }
    });
    _indexes[this] = index;
  }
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

class M1PosShift {
  const M1PosShift({
    required this.globalId,
    required this.status,
    required this.startTime,
    required this.openingBalance,
    required this.branchId,
    this.endTime,
    this.expectedCash,
    this.actualCash,
    this.variance,
    this.salesCount,
    this.totalSales,
    this.shiftNumber,
    this.closingSnapshot,
    this.fields = const {},
  });

  final String globalId;
  final String status;
  final DateTime? startTime;
  final DateTime? endTime;
  final double? openingBalance;
  final int? branchId;
  final double? expectedCash;
  final double? actualCash;
  final double? variance;
  final int? salesCount;
  final double? totalSales;
  final int? shiftNumber;
  final Map<String, Object?>? closingSnapshot;
  final Map<String, Object?> fields;

  factory M1PosShift.fromJson(Map<String, Object?> json) => M1PosShift(
    globalId: '${json['globalId'] ?? json['global_id'] ?? ''}',
    status: '${json['status'] ?? ''}',
    startTime: _dateTime(json['startTime'] ?? json['start_time']),
    endTime: _dateTime(json['endTime'] ?? json['end_time']),
    openingBalance: _double(json['openingBalance'] ?? json['opening_balance']),
    branchId:
        (json['branchId'] as num?)?.toInt() ??
        (json['branch_id'] as num?)?.toInt(),
    expectedCash: _double(json['expectedCash'] ?? json['expected_cash']),
    actualCash: _double(json['actualCash'] ?? json['actual_cash']),
    variance: _double(json['variance']),
    salesCount:
        (json['salesCount'] as num?)?.toInt() ??
        (json['invoiceCount'] as num?)?.toInt(),
    totalSales: _double(json['totalSales'] ?? json['total_sales']),
    shiftNumber:
        (json['shiftNumber'] as num?)?.toInt() ??
        (json['shift_number'] as num?)?.toInt(),
    closingSnapshot: _snapshotMap(
      json['closingSnapshot'] ?? json['closing_snapshot'],
    ),
    fields: Map<String, Object?>.from(json),
  );
}

class M1PosShiftCurrent {
  const M1PosShiftCurrent({required this.shift, this.serverTime});
  final M1PosShift? shift;
  final DateTime? serverTime;

  factory M1PosShiftCurrent.fromJson(Map<String, Object?> json) =>
      M1PosShiftCurrent(
        shift: json['shift'] is Map
            ? M1PosShift.fromJson(_map(json['shift']))
            : null,
        serverTime: DateTime.tryParse('${json['serverTime'] ?? ''}'),
      );
}

class M1PosShiftLookup {
  const M1PosShiftLookup({
    required this.shift,
    required this.fields,
    this.operation,
    this.serverTime,
  });
  final M1PosShift shift;
  final Map<String, Object?>? operation;
  final DateTime? serverTime;
  final Map<String, Object?> fields;

  factory M1PosShiftLookup.fromJson(Map<String, Object?> json) {
    final raw = json['shift'];
    if (raw is! Map) {
      throw const FormatException('M1 POS shift lookup has no shift object');
    }
    return M1PosShiftLookup(
      shift: M1PosShift.fromJson(_map(raw)),
      operation: _mapOrNull(json['operation']),
      serverTime: DateTime.tryParse('${json['serverTime'] ?? ''}'),
      fields: Map<String, Object?>.from(json),
    );
  }
}

class M1PosShiftResult {
  const M1PosShiftResult({required this.shift, required this.fields});
  final M1PosShift shift;
  final Map<String, Object?> fields;
}

double? _double(Object? value) =>
    value is num ? value.toDouble() : double.tryParse('$value');
DateTime? _dateTime(Object? value) {
  if (value is num) {
    return DateTime.fromMillisecondsSinceEpoch(value.toInt(), isUtc: true);
  }
  final text = '$value';
  return DateTime.tryParse(text);
}

Map<String, Object?>? _snapshotMap(Object? value) {
  if (value is Map) return _map(value);
  if (value is String) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is Map) return _map(decoded);
    } catch (_) {
      return null;
    }
  }
  return null;
}

Map<String, Object?>? _mapOrNull(Object? value) =>
    value is Map ? _map(value) : null;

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

/// One printer defined on the desktop (`GET /api/m1/printers`).
class M1DesktopPrinter {
  const M1DesktopPrinter({
    required this.id,
    required this.name,
    required this.role,
    required this.connectionType,
    this.paperWidthMm,
    this.terminalId,
    this.terminalName,
    this.isTerminalDefault = false,
  });

  final int id;
  final String name;

  /// `receipt` | `kitchen` | `label` | `a4` | the raw desktop purpose.
  final String role;

  /// `usb` | `com` | `network` | the raw desktop printer type.
  final String connectionType;
  final double? paperWidthMm;

  /// The POS terminal this printer is assigned to, if any.
  final int? terminalId;
  final String? terminalName;

  /// The printer used when no printer is chosen for this device.
  final bool isTerminalDefault;

  factory M1DesktopPrinter.fromJson(Map<String, Object?> json) =>
      M1DesktopPrinter(
        id: (json['id'] as num).toInt(),
        name: '${json['name'] ?? ''}',
        role: '${json['role'] ?? ''}',
        connectionType: '${json['connectionType'] ?? ''}',
        paperWidthMm: (json['paperWidthMm'] as num?)?.toDouble(),
        terminalId: (json['terminalId'] as num?)?.toInt(),
        terminalName: json['terminalName'] as String?,
        isTerminalDefault: json['isTerminalDefault'] == true,
      );
}

class M1PrintersResult {
  const M1PrintersResult({
    required this.printers,
    this.terminalId,
    this.terminalName,
    this.defaultPrinterId,
    this.defaultSource,
  });

  final List<M1DesktopPrinter> printers;

  /// The point of sale this phone is bound to (null = none chosen).
  final int? terminalId;
  final String? terminalName;
  final int? defaultPrinterId;

  /// `terminal` (the terminal's printer) | `branch` (branch default) | null.
  final String? defaultSource;

  M1DesktopPrinter? get defaultPrinter {
    for (final p in printers) {
      if (p.id == defaultPrinterId) return p;
    }
    return null;
  }

  factory M1PrintersResult.fromJson(Map<String, Object?> json) {
    final terminal = json['terminal'];
    return M1PrintersResult(
      printers: [
        for (final p in json['printers'] as List? ?? const [])
          if (p is Map) M1DesktopPrinter.fromJson(_map(p)),
      ],
      terminalId: terminal is Map ? (terminal['id'] as num?)?.toInt() : null,
      terminalName: terminal is Map ? terminal['name'] as String? : null,
      defaultPrinterId: (json['defaultPrinterId'] as num?)?.toInt(),
      defaultSource: json['defaultSource'] as String?,
    );
  }
}

/// `POST /api/m1/print/receipt` accepted by the desktop.
class M1PrintResult {
  const M1PrintResult({
    required this.invoiceNumber,
    required this.printerId,
    required this.printerName,
    required this.duplicate,
  });

  final String invoiceNumber;
  final int printerId;
  final String printerName;

  /// The desktop had already printed this request (a retry): nothing new came out.
  final bool duplicate;

  factory M1PrintResult.fromJson(Map<String, Object?> json) {
    final printer = _map(json['printer']);
    if (json['status'] != 'accepted') {
      throw const FormatException('print response is not accepted');
    }
    return M1PrintResult(
      invoiceNumber: '${json['invoiceNumber'] ?? ''}',
      printerId: (printer['id'] as num?)?.toInt() ?? 0,
      printerName: '${printer['name'] ?? ''}',
      duplicate: json['duplicate'] == true,
    );
  }
}
class M1PosApiError implements Exception {
  const M1PosApiError(this.error);
  final ApiError error;
  ApiErrorKind get kind => error.kind;
  String get code => error.code;
  bool get duplicate => code == 'duplicate';
  bool get retryable => error.retryable;

  /// Seconds left of a 429 lockout (`retryAfterSeconds` or `Retry-After`), else null.
  int? get retryAfterSeconds => error.retryAfter?.inSeconds;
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

  /// Loads the WHOLE catalog by following `hasMore` page after page. A single
  /// [bootstrap] call returns only one page (default 100), so a barcode past
  /// that page would never be found in the phone's local list or offline cache.
  Future<M1PosBootstrap> bootstrapAll({int pageSize = 250}) async {
    final first = await bootstrap(page: 0, pageSize: pageSize);
    final byId = <Object?, Map<String, Object?>>{};
    var unkeyed = 0;
    void add(List<Map<String, Object?>> rows) {
      for (final row in rows) {
        byId[row['id'] ?? 'row-${unkeyed++}'] = row;
      }
    }

    add(first.catalog.items);
    var last = first.catalog;
    var page = 0;
    // A page that adds no new product stops the loop, so a server that keeps
    // answering `hasMore` cannot spin it forever.
    var grew = true;
    while (last.hasMore && grew) {
      last = (await bootstrap(page: ++page, pageSize: pageSize)).catalog;
      final before = byId.length;
      add(last.items);
      grew = byId.length > before;
    }
    return M1PosBootstrap(
      branch: first.branch,
      warehouse: first.warehouse,
      user: first.user,
      paymentMethods: first.paymentMethods,
      safes: first.safes,
      policy: first.policy,
      catalog: M1PosCatalogPage(
        items: byId.values.toList(),
        page: 0,
        pageSize: byId.length,
        hasMore: false,
      ),
    );
  }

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

  String newIdempotencyKey() => newM1IdempotencyKey();

  Future<M1PosSaleResult> createSale(
    Map<String, Object?> sale, {
    required String idempotencyKey,
    String? approvalProof,
  }) async => _guard(() async {
    final res = await transport.send(
      ApiRequest(
        'POST',
        M1Routes.sales,
        headers: {
          ...headers.build(credentials),
          'x-idempotency-key': idempotencyKey,
          if (approvalProof != null) 'X-Approval-Proof': approvalProof,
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

  Future<String> grantApproval({required String permission,
    required String username, required String password}) async => _guard(() async {
    final response = await transport.send(ApiRequest('POST', '/api/approvals/grant',
      headers: headers.build(credentials), body: {
        'permission': permission, 'username': username, 'password': password,
      }));
    return _object(response)['proof'] as String;
  }, machineCode: true);

  Future<List<Map<String, Object?>>> returnInvoices() async => _guard(() async {
    final response = await transport.send(ApiRequest('GET', '/api/m1/pos/returns/invoices',
      headers: headers.build(credentials)));
    return (_object(response)['sales'] as List).map(_map).toList();
  });

  Future<Map<String, Object?>> createReturn(Map<String, Object?> refund,
    {String? approvalProof}) async => _guard(() async {
    final response = await transport.send(ApiRequest('POST', M1Routes.returns,
      headers: {...headers.build(credentials),
        if (approvalProof != null) 'X-Approval-Proof': approvalProof}, body: refund));
    return _object(response);
  });

  Future<M1PosShiftCurrent> currentShift() async => _guard(() async {
    final response = await transport.send(
      ApiRequest(
        'GET',
        M1Routes.shiftCurrent,
        headers: headers.build(credentials),
      ),
    );
    return M1PosShiftCurrent.fromJson(_object(response));
  });

  Future<M1PosShiftResult> openShift({
    required String globalId,
    required double openingBalance,
    required String idempotencyKey,
  }) async => _guard(() async {
    final response = await transport.send(
      ApiRequest(
        'POST',
        M1Routes.shiftOpen,
        headers: {
          ...headers.build(credentials),
          'x-idempotency-key': idempotencyKey,
        },
        body: {'globalId': globalId, 'openingBalance': openingBalance},
      ),
    );
    final fields = _object(response);
    final shiftValue = fields['shift'];
    final shift = shiftValue is Map
        ? M1PosShift.fromJson(_map(shiftValue))
        : M1PosShift.fromJson({
            ...fields,
            'globalId': fields['shiftGlobalId'] ?? globalId,
          });
    return M1PosShiftResult(shift: shift, fields: fields);
  });

  /// Credentials belong to another authorised user, not the signed-in cashier.
  Future<String> grantShiftVarianceApproval({
    String? username,
    String? password,
    String? cardCode,
  }) async => _guard(() async {
    final response = await transport.send(
      ApiRequest(
        'POST',
        '/api/approvals/grant',
        headers: headers.build(credentials),
        body: {
          'permission': Perm.approveHighValueReturn,
          'scope': 'shift_variance',
          if (username != null) 'username': username,
          if (password != null) 'password': password,
          if (cardCode != null) 'cardCode': cardCode,
        },
      ),
    );
    return _object(response)['proof'] as String;
  }, machineCode: true);

  /// A 422 variance_reason_required precedes variance_approval_required.
  /// Add reason/proof under a new key; ambiguous retries preserve key and proof.
  Future<M1PosShiftResult> closeShift({
    required String shiftGlobalId,
    required double actualCash,
    required String idempotencyKey,
    String? reason,
    String? notes,
    String? approvalProof,
  }) async => _guard(() async {
    final response = await transport.send(
      ApiRequest(
        'POST',
        M1Routes.shiftClose,
        headers: {
          ...headers.build(credentials),
          'x-idempotency-key': idempotencyKey,
        },
        body: {
          'shiftGlobalId': shiftGlobalId,
          'actualCash': actualCash,
          if (approvalProof != null) 'approvalProof': approvalProof,
          if (reason != null && reason.trim().isNotEmpty)
            'reason': reason.trim(),
          if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
          'closingMethod': 'normal',
        },
      ),
    );
    final fields = _object(response);
    final snapshot = fields['closingSnapshot'];
    final shift = M1PosShift.fromJson({
      ...fields,
      'globalId': fields['shiftGlobalId'] ?? shiftGlobalId,
      'closingSnapshot': snapshot,
    });
    return M1PosShiftResult(shift: shift, fields: fields);
  });

  Future<M1PosShiftLookup> lookupShift(String shiftGlobalId) async =>
      _guard(() async {
        final response = await transport.send(
          ApiRequest(
            'GET',
            M1Routes.shiftLookup,
            query: {'shiftGlobalId': shiftGlobalId},
            headers: headers.build(credentials),
          ),
        );
        return M1PosShiftLookup.fromJson(_object(response));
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

  /// The desktop printers this device may choose, and its terminal's default.
  Future<M1PrintersResult> listPrinters() async => _guard(() async {
    final res = await transport.send(
      ApiRequest('GET', M1Routes.printers, headers: headers.build(credentials)),
    );
    return M1PrintersResult.fromJson(_object(res));
  });

  /// Prints the saved sale [invoiceNumber] on a DESKTOP printer: [printerId],
  /// or (null) the printer of this device's POS terminal / the branch default.
  /// The same [requestId] never prints twice (retry after a lost answer).
  /// Throws [M1PosApiError] with the server's plain Arabic `message`.
  Future<M1PrintResult> printReceipt({
    required String invoiceNumber,
    int? printerId,
    String? requestId,
  }) async => _guard(() async {
    final res = await transport.send(
      ApiRequest(
        'POST',
        M1Routes.printReceipt,
        headers: headers.build(credentials),
        body: {
          'documentType': 'sales_receipt',
          'invoiceNumber': invoiceNumber,
          'printerId': ?printerId,
          'requestId': requestId ?? newIdempotencyKey(),
        },
      ),
    );
    return M1PrintResult.fromJson(_object(res));
  });

  /// [machineCode]: the desktop answers `{error:'text', code:'x'}`; surface
  /// `x` as [M1PosApiError.code] (the text stays in [ApiError.message]).
  Future<T> _guard<T>(Future<T> Function() operation, {bool machineCode = false}) async {
    try {
      return await operation();
    } on ApiError catch (e) {
      final c = e.bodyCode;
      if (machineCode && c != null && c != e.code) {
        throw M1PosApiError(ApiError(kind: e.kind, code: c, status: e.status,
            message: e.message ?? e.code, retryAfter: e.retryAfter,
            field: e.field, module: e.module, bodyCode: c));
      }
      throw M1PosApiError(e);
    }
  }
}

Map<String, Object?> _map(Object? value) =>
    value is Map ? value.cast<String, Object?>() : <String, Object?>{};

/// A random (UUID v4) `x-idempotency-key` for one user action.
String newM1IdempotencyKey() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
