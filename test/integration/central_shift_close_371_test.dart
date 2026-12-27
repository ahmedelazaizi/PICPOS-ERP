import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/shift_drawer_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late int userId;
  late int drawerId;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    final roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'central-close-cashier'));
    userId = await db.createUser(
      username: 'central_close_cashier',
      password: 'pw',
      displayName: 'Cashier',
      roleId: roleId,
    );
    drawerId = await db.into(db.safes).insert(SafesCompanion.insert(
      name: 'Drawer 371',
      safeType: const Value('cash'),
    ));
  });
  tearDown(() => db.close());

  Future<int> shiftWithReceipt() async {
    await giveTill(db, userId, safeId: drawerId);
    final shiftId = await db.openShift(userId, 0);
    final at = DateTime.now().subtract(const Duration(minutes: 1));
    await (db.update(db.shifts)..where((s) => s.id.equals(shiftId)))
        .write(ShiftsCompanion(startTime: Value(at)));
    await db.into(db.safeTransactions).insert(SafeTransactionsCompanion.insert(
      voucherNumber: 'RC-371',
      safeId: drawerId,
      transactionType: 'receipt',
      category: 'sale',
      amount: 22.75,
      balanceAfter: 22.75,
      userId: Value(userId),
      createdAt: Value(DateTime.now()),
    ));
    await db.adjustSafeBalance(drawerId, 22.75);
    await (db.delete(db.safes)..where((s) => s.name.equals(kCentralSafeName))).go();
    return shiftId;
  }

  test('DEFECT-371 close repairs missing central and delivers shift cash', () async {
    final shiftId = await shiftWithReceipt();
    await db.closeShiftWithAudit(shiftId, 22.75);
    expect((await db.getSafeById(drawerId))!.balance, closeTo(0, 0.001));
    expect((await db.getCentralSafe())!.balance, closeTo(22.75, 0.001));
  });

  test('missing central on client leaves cash and reports failure', () async {
    final shiftId = await shiftWithReceipt();
    await db.setSetting('network_mode', 'client');
    final close = await db.closeShiftWithAudit(shiftId, 22.75);
    expect(close.cashNotDeliveredAmount, closeTo(22.75, 0.001));
    expect(close.cashNotDeliveredReason, isNotEmpty);
    expect((await db.getSafeById(drawerId))!.balance, closeTo(22.75, 0.001));
  });
}
