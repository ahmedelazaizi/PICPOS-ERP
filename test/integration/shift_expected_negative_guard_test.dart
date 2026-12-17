// العيب 376 (قرار المالك 17-12-2026): الإغلاق العادي لوردية متوقعها النقدي سالب
// يُرفض في أدنى طبقة (DAO) وفي مسار المكتب `/api/shifts/close`؛ والمتوقع الصفر
// والموجب يمرّان؛ والإغلاق القسري (مدير + سبب) يبقى الطريق الوحيد ويعمل كما كان.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_data_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';

import '../scenarios/scenario_world.dart';

const _message =
    'المتوقع في هذه الوردية سالب (مرتجعات نقدية فاقت المقبوض). '
    'لا تُغلق من هنا: يغلقها المدير بالإغلاق القسري مع سبب';

void main() {
  late ScenarioWorld w;
  const adminId = 1;

  setUp(() async {
    w = await ScenarioWorld.create(openShift: false);
    await w.grant(PermissionCodes.posShiftClose);
  });
  tearDown(() async => w.dispose());

  /// وردية بدأت قبل ساعة برصيد افتتاحي [opening] وعليها مدفوعات نقدية [paid]
  /// ومقبوضات [received] على الدرج الافتراضي.
  Future<int> shiftWith({
    double opening = 0,
    double paid = 0,
    double received = 0,
  }) async {
    final start = DateTime.now().subtract(const Duration(hours: 1));
    final id = await w.db.into(w.db.shifts).insert(
          ShiftsCompanion.insert(
            userId: w.userId,
            startTime: start,
            status: 'open',
            openingBalance: Value(opening),
          ),
        );
    var n = 0;
    Future<void> tx(String type, String category, double amount) =>
        w.db.into(w.db.safeTransactions).insert(
              SafeTransactionsCompanion.insert(
                voucherNumber: 'T-$id-${n++}',
                safeId: w.cashSafeId,
                transactionType: type,
                category: category,
                amount: amount,
                balanceAfter: 0,
                userId: Value(w.userId),
                createdAt: Value(start.add(Duration(minutes: 5 + n))),
              ),
            );
    if (paid > 0) await tx('payment', 'sales_return', paid);
    if (received > 0) await tx('receipt', 'sale', received);
    return id;
  }

  Future<Shift> shiftRow(int id) =>
      (w.db.select(w.db.shifts)..where((s) => s.id.equals(id))).getSingle();

  Future<int> txCount() async =>
      (await w.db.select(w.db.safeTransactions).get()).length;

  group('DAO: ordinary close', () {
    test('expected -10 is refused with the code; shift stays open, nothing written',
        () async {
      final id = await shiftWith(paid: 10);
      final balanceBefore = await w.safeBalance();
      final txBefore = await txCount();

      await expectLater(
        w.db.closeShiftWithAudit(id, 0),
        throwsA(
          isA<ShiftExpectedNegativeException>()
              .having((e) => e.expectedCash, 'expectedCash', -10.0)
              .having((e) => e.toString(), 'message', _message),
        ),
      );

      final s = await shiftRow(id);
      expect(s.status, 'open');
      expect(s.endTime, isNull);
      expect(s.expectedCash, isNull);
      expect(await w.safeBalance(), balanceBefore);
      expect(await txCount(), txBefore, reason: 'no variance row, no closing row');
    });

    test('a caller-supplied closingMethod can never lift the guard', () async {
      final id = await shiftWith(paid: 10);
      await expectLater(
        w.db.closeShiftWithAudit(id, 0, closingMethod: 'force_close'),
        throwsA(isA<ShiftExpectedNegativeException>()),
      );
      expect((await shiftRow(id)).status, 'open');
    });

    test('expected exactly 0 closes (opening 10, paid 10)', () async {
      final id = await shiftWith(opening: 10, paid: 10);
      await w.db.closeShiftWithAudit(id, 0);
      final s = await shiftRow(id);
      expect(s.status, 'closed');
      expect(s.expectedCash, 0);
    });

    test('expected 0 with no movement closes', () async {
      final id = await shiftWith();
      await w.db.closeShiftWithAudit(id, 0);
      expect((await shiftRow(id)).status, 'closed');
    });

    test('positive expected closes (opening 100, received 20, paid 5 => 115)',
        () async {
      final id = await shiftWith(opening: 100, received: 20, paid: 5);
      await w.db.closeShiftWithAudit(id, 115);
      final s = await shiftRow(id);
      expect(s.status, 'closed');
      expect(s.expectedCash, 115);
    });
  });

  group('force close stays the only way out', () {
    test('expected -10 with a valid reason closes and is recorded as before',
        () async {
      final id = await shiftWith(paid: 10);
      await w.db.forceCloseShift(id, adminId, 0, 'عدّ المدير');
      final s = await shiftRow(id);
      expect(s.status, 'closed');
      expect(s.closingMethod, 'force_close');
      expect(s.expectedCash, -10);
      expect(s.variance, 10);
      expect(s.notes, 'عدّ المدير');
      final logged = await w.db.customSelect(
        "SELECT COUNT(*) AS n FROM activity_logs WHERE action='shift_force_close' AND entity_id=?",
        variables: [Variable<int>(id)],
      ).getSingle();
      expect(logged.data['n'], 1);
    });

    test('the reason rule is unchanged (3 characters)', () async {
      final id = await shiftWith(paid: 10);
      await expectLater(
        w.db.forceCloseShift(id, adminId, 0, 'ab'),
        throwsArgumentError,
      );
      expect((await shiftRow(id)).status, 'open');
    });
  });

  group('office route /api/shifts/close', () {
    Future<Response> close(int shiftId, double actual) =>
        ApiDataHandler(w.db, {}).postCloseShift(Request(
          'POST',
          Uri.parse('http://localhost/api/shifts/close'),
          body: jsonEncode(
              {'shiftId': shiftId, 'userId': w.userId, 'actualCash': actual}),
          headers: {'content-type': 'application/json'},
          context: {ApiUserCtx.userIdKey: w.userId},
        ));

    test('expected -10 => 409 shift_expected_negative, shift stays open', () async {
      final id = await shiftWith(paid: 10);
      final r = await close(id, 0);
      expect(r.statusCode, 409);
      final body = jsonDecode(await r.readAsString()) as Map<String, dynamic>;
      expect(body['code'], 'shift_expected_negative');
      expect(body['message'], _message);
      expect(body['expectedCash'], -10);
      expect((await shiftRow(id)).status, 'open');
    });

    test('expected 0 and positive close', () async {
      final zero = await shiftWith();
      expect((await close(zero, 0)).statusCode, 200);
      final positive = await shiftWith(opening: 50);
      expect((await close(positive, 50)).statusCode, 200);
      expect((await shiftRow(positive)).status, 'closed');
    });
  });
}
