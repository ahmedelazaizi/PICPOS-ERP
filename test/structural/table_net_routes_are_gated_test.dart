// Every `/api/tables/**` and `/api/kitchen/**` route goes through ONE gate.
//
// A route registered beside the `TableOp` loop, or a dispatch that runs before
// the permission check, breaks no behavioural test: it only allows more.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/services/api/lan_device_route_policy.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

import '../helpers/api_handler_source.dart';

const _routes = 'lib/services/api/routes/api_routes_tables.dart';

void main() {
  test('the only registration is the loop over TableOp', () {
    final source = readApiHandlerSource();
    expect(source, contains('_registerTableRoutes(router);'));
    expect(source, contains('for (final op in TableOp.values)'));
    expect(
        RegExp(r'''router\.\w+\(\s*['"]/api/(tables|kitchen)''')
            .hasMatch(source),
        isFalse);
    expect('router.'.allMatches(File(_routes).readAsStringSync()), hasLength(1));
  });

  test('the permission check precedes every dispatch', () {
    final source = File(_routes).readAsStringSync();
    final gate = source.indexOf(RegExp(
        r'ApiUserCtx\.requirePermission\(\s*request,\s*_db,\s*op\.permission'));
    expect(gate, greaterThan(0), reason: 'the gate is gone or was reworded');
    for (final dispatch in [
      '_tableCommands.',
      '_tablePayments',
      '_tableKitchen',
    ]) {
      final first = source.indexOf(
          dispatch, source.indexOf('Future<Response> _tableRequest('));
      expect(first, anyOf(-1, greaterThan(gate)), reason: dispatch);
    }
  });

  test('every operation names a known permission', () {
    final codes = File('lib/core/permissions/permission_codes.dart')
        .readAsStringSync();
    for (final op in TableOp.values) {
      expect(codes, contains("'${op.permission}'"), reason: op.name);
    }
    expect(TableOp.setStatus.permission, PermissionCodes.tablesManage);
  });

  test('a mirror is refused on every table route, LAN and phone', () {
    for (final op in TableOp.values) {
      for (final forPhone in [false, if (op.phone) true]) {
        final path = op
            .routePattern(forPhone: forPhone)
            .replaceAll(RegExp(r'<\w+>'), 'x');
        expect(
            LanDeviceRoutePolicy.allows(LanDeviceRoutePolicy.mirrorKind, path,
                method: op.method),
            isFalse,
            reason: path);
      }
    }
  });
}
