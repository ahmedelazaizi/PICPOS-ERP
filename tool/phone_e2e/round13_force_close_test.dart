// Opt-in desktop-side action for the DEFECT-086 retest (round 13), NOT a
// regression test. Does what the desktop manager does after a phone re-pair:
// force-closes the cashier's still-open shift via the production DAO
// (`forceCloseShift`: pos_shift_force_close permission, count + reason, audit,
// revokes the old device row, releases the M1 claim).
//   $env:PHONE13_FORCE_CLOSE='1'; $env:PHONE13_FORCE_CASH='0'
//   $env:PG_TEST_DSN='postgres://picpos_test:picpos_test_only@127.0.0.1:55432/picpos_qa_phone13'
//   flutter test tool/phone_e2e/round13_force_close_test.dart --no-pub
import 'dart:io';
import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import '../../test/pg_e2e/pg_world.dart';

void main() {
  test(
    'force-close the cashier open shift as manager (DEFECT-086 retest)',
    () async {
      expect(safePgConfig().database, 'picpos_qa_phone13');
      final db = extraPg();
      addTearDown(db.close);
      final users = {
        for (final u in await db.select(db.users).get()) u.username: u.id,
      };
      final cash =
          double.tryParse(Platform.environment['PHONE13_FORCE_CASH'] ?? '0') ??
          0;
      final open = await db
          .customSelect(
            "SELECT id, status FROM shifts WHERE user_id = ? "
            "AND status <> 'closed' ORDER BY id",
            variables: [Variable<int>(users['cashier']!)],
          )
          .get();
      // ignore: avoid_print
      print('ROUND13_OPEN_SHIFTS ${open.map((r) => r.data).toList()}');
      expect(open, hasLength(1), reason: 'expected exactly one open cashier shift');
      await db.forceCloseShift(
        open.single.data['id'] as int,
        users['manager']!,
        cash,
        'PHONE13 re-paired phone, drawer counted',
      );
      final after = await db
          .customSelect(
            'SELECT id, status, closing_method, variance FROM shifts WHERE id = ?',
            variables: [Variable<int>(open.single.data['id'] as int)],
          )
          .getSingle();
      // ignore: avoid_print
      print('ROUND13_FORCE_CLOSED ${after.data}');
      expect(after.data['status'], 'closed');
    },
    timeout: Timeout.none,
    skip: Platform.environment['PHONE13_FORCE_CLOSE'] != '1'
        ? 'PHONE13_FORCE_CLOSE!=1'
        : false,
  );
}
