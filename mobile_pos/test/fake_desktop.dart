import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

/// A configurable stand-in for the office desktop's `/api/m1/pos/*` routes.
class FakeDesktop implements ApiTransport {
  @override
  TransportKind get kind => TransportKind.lan;
  @override
  Uri get baseUri => Uri.parse('https://fake.desktop');

  /// Products served by the bootstrap.
  List<Map<String, Object?>> catalog = [
    _product(11, 'Tea', '111', 100),
    _product(12, 'Coffee', '222', 50),
    _product(13, 'Milk', '333', 20),
  ];

  /// Errors thrown by the next bootstrap calls, one per call, then success.
  final List<Object> bootstrapFailures = [];

  /// When set, bootstrap waits for it (a slow desktop).
  Completer<void>? bootstrapGate;
  Object? shiftError;
  bool hasOpenShift = true;
  bool noCashSafe = false;

  /// A held order the desktop lists (null = none), plus what was done to it.
  Map<String, Object?>? hold;
  final cancelledHolds = <Map<String, Object?>>[];

  /// Thrown by the next `createSale` calls (one per call), then success.
  final List<Object> saleFailures = [];
  int bootstrapCalls = 0;

  /// `GET /api/m1/printers` answer, thrown error, and the print route's calls.
  Map<String, Object?> printersBody = {
    'terminal': {'id': 4, 'name': 'Counter A'},
    'defaultPrinterId': 2,
    'defaultSource': 'terminal',
    'printers': [
      {
        'id': 2,
        'name': 'Counter A thermal',
        'role': 'receipt',
        'connectionType': 'usb',
        'paperWidthMm': 80,
        'terminalId': 4,
        'terminalName': 'Counter A',
        'isTerminalDefault': true,
      },
      {
        'id': 3,
        'name': 'Laser A4',
        'role': 'a4',
        'connectionType': 'network',
        'paperWidthMm': 210,
        'terminalId': null,
        'terminalName': null,
        'isTerminalDefault': false,
      },
    ],
  };
  Object? printersFailure;
  Object? printFailure;
  final printCalls = <Map<String, Object?>>[];
  final keys = <String>[];

  /// Extra bootstrap `policy` keys (e.g. `canEditPrice`) and the create bodies.
  Map<String, Object?> policyExtra = {};
  final saleBodies = <Map<String, Object?>>[];
  final requests = <ApiRequest>[];

  /// Restaurant tables: whether `/api/health` announces them, errors thrown by
  /// the next writes (one per call), and the writes' idempotency keys.
  bool hostHasTables = true;

  /// `GET /api/settings`: what says the business is a restaurant.
  Map<String, String> hostSettings = {'industry_mode': 'restaurant'};
  final List<Object> tableFailures = [];
  final tableKeys = <String>[];
  static const tableOrder = <String, Object?>{
    'gid': 'o1',
    'tableGid': 't1',
    'status': 'open',
    'guestCount': 2,
    'total': 100,
    'items': [
      {'gid': 'i1', 'productId': 11, 'productName': 'Tea', 'quantity': 1},
    ],
  };

  static Map<String, Object?> product(int id, String name, String barcode, num price) =>
      _product(id, name, barcode, price);

  static Map<String, Object?> _product(int id, String name, String barcode, num price) => {
    'id': id,
    'code': 'SKU$id',
    'name': name,
    'barcode': barcode,
    'salePrice': price,
    'taxRate': 0,
    'taxExempt': false,
    'units': [],
  };

  @override
  Future<ApiResponse> send(ApiRequest request) async {
    requests.add(request);
    switch (request.path) {
      case '/api/settings':
        return ApiResponse(200, jsonEncode({'settings': hostSettings}));
      case '/api/m1/info':
        return const ApiResponse(200, '{"serverId":"s","apiLevel":1,"tls":true}');
      case '/api/pair':
        return const ApiResponse(
          200,
          '{"token":"DEVTOKEN","deviceId":"x","branchId":3,"branchCode":"B3","terminalCode":"B3-T01"}',
        );
      case '/api/auth/session':
        return const ApiResponse(200, '{"token":"SESS","userId":5,"expiresInMs":1000}');
      case '/api/health':
        return ApiResponse(
          200,
          jsonEncode({
            'status': 'ok',
            'hostFeatures': [if (hostHasTables) M1TableRoutes.hostFeature],
          }),
        );
    }
    if (request.path.startsWith('${M1TableRoutes.root}/')) return _tables(request);
    if (request.method == 'GET' && request.path == M1Routes.printers) {
      if (printersFailure != null) throw printersFailure!;
      return ApiResponse(200, jsonEncode(printersBody));
    }
    if (request.method == 'POST' && request.path == M1Routes.printReceipt) {
      printCalls.add((request.body as Map).cast<String, Object?>());
      if (printFailure != null) throw printFailure!;
      final printerId = (request.body as Map)['printerId'] ?? printersBody['defaultPrinterId'];
      return ApiResponse(
        200,
        jsonEncode({
          'status': 'accepted',
          'duplicate': false,
          'invoiceNumber': (request.body as Map)['invoiceNumber'],
          'printer': {'id': printerId, 'name': 'Printer $printerId'},
        }),
      );
    }
    if (request.method == 'GET' && request.path == M1Routes.shiftCurrent) {
      if (shiftError != null) throw shiftError!;
      return ApiResponse(
        200,
        jsonEncode({
          'shift': hasOpenShift
              ? {
                  'globalId': 'shift-1',
                  'status': 'open',
                  'startTime': '2026-01-01T08:00:00Z',
                  'openingBalance': 0,
                  'branchId': 3,
                }
              : null,
        }),
      );
    }
    if (request.method == 'GET' && request.path == M1Routes.holds) {
      return ApiResponse(200, jsonEncode({'holds': hold == null ? [] : [hold]}));
    }
    if (request.method == 'GET') {
      bootstrapCalls++;
      if (bootstrapFailures.isNotEmpty) throw bootstrapFailures.removeAt(0);
      if (bootstrapGate != null) await bootstrapGate!.future;
      return ApiResponse(
        200,
        jsonEncode({
          'branch': {'id': 3, 'name': 'Main', 'code': 'B3'},
          'warehouse': {'id': 4},
          'user': {'id': 5, 'name': 'Sara'},
          'paymentMethods': ['cash'],
          'policy': {
            'pricesIncludeTax': false,
            'decimals': 2,
            'terminalId': 7,
            ...policyExtra,
          },
          'safes': noCashSafe
              ? []
              : [
                  {'id': 9, 'name': 'Cash', 'safeType': 'cash'},
                ],
          'catalog': catalog,
        }),
      );
    }
    final holdId = '${hold?['global_id']}';
    if (hold != null && request.path == M1Routes.holdLock(holdId)) {
      return const ApiResponse(200, '{"lockToken":"LOCK","version":1}');
    }
    if (hold != null && request.path == M1Routes.holdCancel(holdId)) {
      cancelledHolds.add((request.body as Map).cast<String, Object?>());
      return const ApiResponse(200, '{}');
    }
    final body = (request.body as Map).cast<String, Object?>();
    if (body['dryRun'] == true) {
      final items = (body['items'] as List).cast<Map<String, Object?>>();
      num subtotal = 0;
      final lines = <Map<String, Object?>>[];
      for (final item in items) {
        final total = (item['quantity'] as num) * (item['unitPrice'] as num);
        subtotal += total;
        lines.add({...item, 'total': total});
      }
      return ApiResponse(
        200,
        jsonEncode({
          'subtotal': subtotal,
          'discount': 0,
          'tax': 0,
          'total': subtotal,
          'items': lines,
        }),
      );
    }
    keys.add(request.headers['x-idempotency-key']!);
    saleBodies.add(body);
    if (saleFailures.isNotEmpty) throw saleFailures.removeAt(0);
    final tendered = body['tendered'];
    return ApiResponse(
      200,
      jsonEncode({
        'invoiceNumber': 'INV-77',
        'receipt': {
          'invoiceNumber': 'INV-77',
          'date': '2026-11-08T14:03:00',
          'subtotal': body['subtotal'],
          'discount': 0,
          'tax': body['tax'],
          'total': body['total'],
          'paid': body['total'],
          // Like the real server: tender/change only when a tender was sent,
          // with the change computed here (never echoed from the client).
          if (tendered is num) 'tendered': tendered,
          if (tendered is num) 'change': tendered - (body['total'] as num),
          'paymentMethod': 'cash',
          'items': body['items'],
        },
      }),
    );
  }

  ApiResponse _tables(ApiRequest request) {
    if (request.method == 'GET') {
      return ApiResponse(
        200,
        jsonEncode({
          'serverTime': '2026-11-08T14:00:00',
          'sections': [{'gid': 's1', 'id': 1, 'name': 'Hall'}],
          'tables': [{'gid': 't1', 'id': 1, 'sectionGid': 's1', 'name': 'T1', 'capacity': 4, 'status': 'occupied'}],
          'orders': [tableOrder],
        }),
      );
    }
    tableKeys.add(request.headers['x-idempotency-key']!);
    if (tableFailures.isNotEmpty) throw tableFailures.removeAt(0);
    final Map<String, Object?> answer;
    if (request.path.endsWith('/cart')) {
      answer = {
        'order': tableOrder,
        'tickets': [
          {'workOrderGid': 'w1', 'orderNumber': 'WO-1', 'station': 'bar', 'printed': false},
        ],
      };
    } else {
      answer = {'orders': [tableOrder], 'orderGid': 'o1'};
    }
    return ApiResponse(200, jsonEncode(answer));
  }

  M1PosApiClient api() => M1PosApiClient(
    transport: this,
    headers: const ApiHeaderBuilder(appVersion: 'test'),
    credentials: const ApiCredentials(
      deviceId: 'fake-device',
      deviceToken: 'fake-token',
      sessionToken: 'fake-session',
    ),
  );
}

ApiError rejection(int status, String code) =>
    ApiError.fromResponse(status, jsonEncode({'error': code, 'message': 'server says $code'}));

Future<void> pumpSale(
  WidgetTester tester,
  Widget Function() sale, {
  Locale locale = const Locale('en'),
}) async {
  await tester.pumpWidget(
    PicPosMaterialApp(
      settings: PicPosAppSettings(locale: locale),
      title: (_) => 'Test',
      home: Scaffold(body: sale()),
    ),
  );
}
