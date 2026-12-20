import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_data_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart';

import '../scenarios/scenario_world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ScenarioWorld world;
  setUp(() async {
    world = await ScenarioWorld.create(openShift: false);
    await world.grant(PermissionCodes.posShiftClose);
  });
  tearDown(() => world.dispose());

  Future<Map<String, dynamic>> closeWithCash({required bool missingSafe}) async {
    final start = DateTime.now().subtract(const Duration(hours: 1));
    final shiftId = await world.db.into(world.db.shifts).insert(
          ShiftsCompanion.insert(userId: world.userId, startTime: start,
              status: 'open', openingBalance: const Value(0)),
        );
    await world.db.into(world.db.safeTransactions).insert(
          SafeTransactionsCompanion.insert(
            voucherNumber: 'ALERT-371', safeId: world.cashSafeId,
            transactionType: 'receipt', category: 'sale', amount: 22.75,
            balanceAfter: 22.75, userId: Value(world.userId),
            createdAt: Value(start.add(const Duration(minutes: 5))),
          ),
        );
    await world.db.adjustSafeBalance(world.cashSafeId, 22.75);
    if (missingSafe) {
      await (world.db.delete(world.db.safes)
            ..where((s) => s.name.equals(kCentralSafeName))).go();
      await world.db.setSetting('network_mode', 'client');
    }
    final response = await ApiDataHandler(world.db, {}).postCloseShift(Request(
      'POST', Uri.parse('http://localhost/api/shifts/close'),
      body: jsonEncode({'shiftId': shiftId, 'userId': world.userId, 'actualCash': 22.75}),
      headers: {'content-type': 'application/json'},
      context: {ApiUserCtx.userIdKey: world.userId},
    ));
    expect(response.statusCode, 200);
    return jsonDecode(await response.readAsString()) as Map<String, dynamic>;
  }

  test('ALERT-371 missing central safe is reported in close response', () async {
    final response = await closeWithCash(missingSafe: true);
    expect(response['cashNotDeliveredAmount'], closeTo(22.75, 0.001));
    expect(response['cashNotDeliveredReason'], isNotEmpty);
    expect((await world.db.getSafeById(world.cashSafeId))!.balance, closeTo(22.75, 0.001));
  });

  test('successful delivery leaves the legacy response unchanged', () async {
    final response = await closeWithCash(missingSafe: false);
    expect(response.containsKey('cashNotDeliveredAmount'), isFalse);
    expect(response.containsKey('cashNotDeliveredReason'), isFalse);
  });
}
