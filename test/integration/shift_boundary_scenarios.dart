// D2 — «النقدية المتوقعة» لوردية تُفتح في الثانية نفسها التي أُغلقت فيها السابقة.
//
// طابع SQLite بدقة الثانية والنافذة شاملة الطرفين، فصفوف تصريف الإقفال السابق
// (`category = 'shift_closing'`) تقع في نافذة الوردية الجديدة؛ وصفُّ استلام
// الخزنة الرئيسية يُدخلها في «درج» المستخدم فتُحسب إيصالاتُها كلُّها، بما فيها
// تصريفُ كاشير الفرع الآخر ⇒ توقّعٌ متضخّم وعجزٌ وهميّ بقيد «عجز نقدية».
//
// الإغلاق يقرأ `DateTime.now()`، فالثانيةُ المشتركة تُبنى بإدراج وردية بدايتُها
// = `end_time` المخزَّن لإغلاق الوردية السابقة.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

/// تُشغَّل على SQLite (shift_boundary_same_second_test.dart) وعلى PostgreSQL المؤقت.
void defineShiftBoundaryScenarios(Future<AppDatabase> Function() open) {
  late AppDatabase db;
  late int branch1;
  late int branch2;
  late int cashierA;
  late int cashierB;
  late int drawer1;
  late int drawer2;
  late int seq;

  setUp(() async {
    seq = 0;
    db = await open();
    await db.syncDefaultAccounts();
    branch1 = await db.into(db.branches).insert(BranchesCompanion.insert(
        name: 'BR-1', globalId: const Value('gid-br-1')));
    branch2 = await db.into(db.branches).insert(BranchesCompanion.insert(
        name: 'BR-2', globalId: const Value('gid-br-2')));
    final role = await db.into(db.roles).insert(RolesCompanion.insert(
        name: 'cashier-d2', isSystemRole: const Value(false)));
    cashierA = await db.createUser(
        username: 'cash_a', password: 'pw-a-7391', displayName: 'A', roleId: role);
    cashierB = await db.createUser(
        username: 'cash_b', password: 'pw-b-4826', displayName: 'B', roleId: role);
    Future<int> drawer(String name, int branch) =>
        db.into(db.safes).insert(SafesCompanion.insert(
              name: name,
              branchId: Value(branch),
              safeType: const Value('cash'),
              balance: const Value(0),
              globalId: Value('gid-$name'),
            ));
    // الخزنة الرئيسية تُزرع في قاعدة SQLite الجديدة؛ على PG فارغة نُنشئها.
    if (await db.getCentralSafe() == null) {
      await db.into(db.safes).insert(SafesCompanion.insert(
            name: kCentralSafeName,
            safeType: const Value('cash'),
            balance: const Value(0),
          ));
    }
    drawer1 = await drawer('درج-1', branch1);
    drawer2 = await drawer('درج-2', branch2);
  });

  tearDown(() => db.close());

  Future<int> openAt(int user, int branch, DateTime at, {double opening = 0}) =>
      db.into(db.shifts).insert(ShiftsCompanion.insert(
            userId: user,
            startTime: at,
            status: 'open',
            openingBalance: Value(opening),
            branchId: Value(branch),
            globalId: Value('gid-shift-${++seq}'),
          ));

  Future<int> sale(int safe, int user, double amount, DateTime at) async {
    final cur = await db.getSafeById(safe);
    final id = await db.into(db.safeTransactions).insert(
          SafeTransactionsCompanion.insert(
            voucherNumber: 'RCT-${++seq}',
            safeId: safe,
            transactionType: 'receipt',
            category: 'sale',
            amount: amount,
            balanceAfter: (cur?.balance ?? 0) + amount,
            userId: Value(user),
            createdAt: Value(at),
          ),
        );
    await db.adjustSafeBalance(safe, amount);
    return id;
  }

  Future<Shift> shiftRow(int id) =>
      (db.select(db.shifts)..where((s) => s.id.equals(id))).getSingle();

  /// كاشيران في فرعين يبيعان ثم يُغلقان فيُصرَّف درجُ كلٍّ إلى الخزنة الرئيسية.
  Future<Shift> closeBothCashiers() async {
    final t0 = DateTime.now().subtract(const Duration(hours: 3));
    final a = await openAt(cashierA, branch1, t0);
    final b = await openAt(cashierB, branch2, t0);
    await sale(drawer1, cashierA, 500, t0.add(const Duration(hours: 1)));
    await sale(drawer2, cashierB, 300, t0.add(const Duration(hours: 1)));
    await db.closeShiftWithAudit(a, 500);
    await db.closeShiftWithAudit(b, 300);
    final closedA = await shiftRow(a);
    expect(closedA.status, 'closed');
    expect((await db.getCentralSafe())!.balance, 800,
        reason: 'التصريفان وصلا الخزنة الرئيسية');
    return closedA;
  }

  test('وردية تُفتح في ثانية إغلاق السابقة: التوقّع = افتتاحي + مبيعات فقط',
      () async {
    final closedA = await closeBothCashiers();
    final a2 = await openAt(cashierA, branch1, closedA.endTime!, opening: 100);
    await sale(drawer1, cashierA, 200, DateTime.now());

    final scope = await db.computeShiftDrawerScope(
        await shiftRow(a2), DateTime.now());
    expect(scope.expectedCash, 300,
        reason: '100 افتتاحي + 200 مبيعات؛ لا تصريفَ ورديات أخرى');
    expect(scope.drawerSafeIds, {drawer1},
        reason: 'الخزنة الرئيسية لا تدخل الدرج بسبب صفّ تصريف سابق');

    // الكاشير يعدّ درجه الحقيقي (300) ⇒ لا عجز وهميّ ولا قيد «عجز نقدية».
    await db.closeShiftWithAudit(a2, 300);
    final done = await shiftRow(a2);
    expect(done.expectedCash, 300);
    expect(done.variance, closeTo(0, 0.001));
    final variance = await (db.select(db.safeTransactions)
          ..where((t) => t.category.equals('shift_variance')))
        .get();
    expect(variance, isEmpty);
    final entries = await (db.select(db.journalEntries)
          ..where((j) =>
              j.referenceType.equals('shift_close') &
              j.referenceId.equals(a2)))
        .get();
    expect(entries, isEmpty, reason: 'لا قيدَ فرق لوردية مطابقة');
  });

  test('صفوف التصريف لا تدخل التصريف التالي: صافي A2 المُصرَّف = مبيعاته',
      () async {
    final closedA = await closeBothCashiers();
    final a2 = await openAt(cashierA, branch1, closedA.endTime!);
    await sale(drawer1, cashierA, 200, DateTime.now());
    await db.closeShiftWithAudit(a2, 200);
    // 500 + 300 + 200: لا يُسحب من الدرج إلا ما حرّكته الوردية نفسها.
    expect((await db.getCentralSafe())!.balance, 1000);
    expect((await db.getSafeById(drawer1))!.balance, 0);
  });

  test('بيعة ثانية الحدّ تُحسب في وردية واحدة فقط (D2-ج)', () async {
    final t0 = DateTime.now().subtract(const Duration(hours: 3));
    final a = await openAt(cashierA, branch1, t0);
    await sale(drawer1, cashierA, 500, t0.add(const Duration(hours: 1)));
    final before = await sale(
        drawer1, cashierA, 40, t0.add(const Duration(hours: 2)));
    await db.closeShiftWithAudit(a, 540);
    final closedA = await shiftRow(a);
    final end = closedA.endTime!;
    // before: سبق صفَّ التصريف في ثانية الحدّ. after: جاء بعده في الثانية نفسها.
    await (db.update(db.safeTransactions)..where((t) => t.id.equals(before)))
        .write(SafeTransactionsCompanion(createdAt: Value(end)));
    await sale(drawer1, cashierA, 70, end);
    final a2 = await openAt(cashierA, branch1, end);

    final scopeA = await db.computeShiftDrawerScope(closedA, end);
    final scopeA2 =
        await db.computeShiftDrawerScope(await shiftRow(a2), DateTime.now());
    expect(scopeA.expectedCash, 540, reason: '500 + 40 فقط؛ بيعة 70 تلت الإقفال');
    expect(scopeA2.expectedCash, 70, reason: 'بيعة 70 فقط؛ 40 سبقت الإقفال');
  });

  test('درجٌ يمسّ الخزنة الرئيسية: تصريفُ كاشير آخر لا يدخل توقّعه (D2-3)',
      () async {
    final central = (await db.getCentralSafe())!.id;
    final t0 = DateTime.now().subtract(const Duration(hours: 3));
    final a = await openAt(cashierA, branch1, t0, opening: 100);
    final b = await openAt(cashierB, branch2, t0);
    await sale(drawer1, cashierA, 200, t0.add(const Duration(hours: 1)));
    await sale(central, cashierA, 50, t0.add(const Duration(hours: 1)));
    await sale(drawer2, cashierB, 300, t0.add(const Duration(hours: 1)));
    // كاشير آخر يُغلق ويُصرَّف درجُه إلى الخزنة الرئيسية داخل نافذة A.
    await db.closeShiftWithAudit(b, 300);
    final scope = await db.computeShiftDrawerScope(
        await shiftRow(a), DateTime.now());
    expect(scope.drawerSafeIds, containsAll({drawer1, central}));
    expect(scope.expectedCash, 350,
        reason: '100 + 200 + 50؛ تصريف B (300) ليس نقداً في درج A');
  });

  test('لا تغيير عن التعريف السابق بلا ثانية حدّ (D2-د)', () async {
    final t0 = DateTime.now().subtract(const Duration(hours: 3));
    final a = await openAt(cashierA, branch1, t0, opening: 50);
    await sale(drawer1, cashierA, 500, t0.add(const Duration(hours: 1)));
    final scope =
        await db.computeShiftDrawerScope(await shiftRow(a), DateTime.now());
    expect(scope.expectedCash, 550);
    await db.closeShiftWithAudit(a, 550);
    expect((await shiftRow(a)).expectedCash, 550);
  });
}
