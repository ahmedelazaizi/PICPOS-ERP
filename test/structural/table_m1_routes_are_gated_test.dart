// `/api/m1/tables/**` is a waiter's surface: the phone ops only, past the phone
// device scope, and no way to collect.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

import '../helpers/api_handler_source.dart';

const _routes = 'lib/services/api/routes/api_routes_m1_tables.dart';

void main() {
  test('the phone ops never include a payment or a supervisor action', () {
    expect({
      for (final op in TableOp.values)
        if (op.phone) op,
    }, {
      TableOp.live,
      TableOp.open,
      TableOp.openOnPaid,
      TableOp.cart,
      TableOp.discardEmptyOrder,
      TableOp.itemNotes,
      TableOp.billRequest,
      TableOp.reprint,
    });
  });

  test('the only registration is the loop over the phone ops', () {
    final source = readApiHandlerSource();
    expect(source, contains('_registerM1TableRoutes(router);'));
    expect(
        RegExp(r'''router\.\w+\(\s*['"]/api/m1/tables''').hasMatch(source),
        isFalse);
    final routes = File(_routes).readAsStringSync();
    expect(routes, contains('if (!op.phone) continue;'));
    expect('router.'.allMatches(routes), hasLength(1));
  });

  test('the device scope precedes the shared gate', () {
    final routes = File(_routes).readAsStringSync();
    final scope = routes.indexOf('await _m1PosDeviceScope(request)');
    expect(scope, greaterThan(0));
    expect(routes.indexOf('return _tableRequest('), greaterThan(scope));
  });

  test('the phone sale route refuses a table invoice', () {
    final source =
        File('lib/services/api/routes/api_routes_m1_pos.dart')
            .readAsStringSync();
    expect(source, contains('_m1TableSaleRefusal(body)'));
  });
}
