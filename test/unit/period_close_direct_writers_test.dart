// قرار المحاسب 2026-11-28 م5: «يمنع إضافة أو تعديل أو حذف أي حركة مالية أو مخزنية
// في الفترة المقفلة، حتى للمدير؛ التسوية في فترة مفتوحة مع ربط الأصل».
// كتّابٌ مباشرون كانوا يكتبون حركةً (خزنة/مخزون/ترحيل قيد) بلا بوابة فترة أو ببوابة
// شرطية؛ كل اختبار هنا: يُقفل شهر اليوم (أو سنته) ثم يحاول الكتابة، ويتوقع الرفض
// برسالة عربية «…مغلق…» **بلا أي صف ولا تغيير رصيد**. وكل مجموعة لها ضابط «فترة
// مفتوحة ⇒ يعمل كما كان» كي لا يمرّ الاختبار على إصلاح يوقف الفعل دائماً.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
  });
  tearDown(() => db.close());

  Future<void> closeMonthOf(DateTime d) async {
    await (db.update(db.accountingPeriods)
          ..where((p) => p.month.equals(d.month) & p.year.equals(d.year)))
        .write(const AccountingPeriodsCompanion(isClosed: Value(true)));
  }

  Future<void> closeThisYear() async {
    final fy = (await db.getFiscalYearByDate(DateTime.now()))!;
    await (db.update(db.fiscalYears)..where((f) => f.id.equals(fy.id)))
        .write(const FiscalYearsCompanion(isClosed: Value(true)));
  }

  // الحالة الشائعة في الميدان: خزنتان بلا حساب مرتبط تقعان على حساب النقدية نفسه ⇒
  // القيد يُلغي نفسه فلا يُرحَّل (لا `createJournalEntry` ⇒ لا بوابة) وتبقى الخزنة وحدها.
  Future<void> sameGlAccount(List<int> safeIds) async {
    for (final id in safeIds) {
      await db.customStatement('UPDATE safes SET linked_account_id = NULL WHERE id = $id');
    }
  }

  Future<int> count(String sql) async =>
      ((await db.customSelect(sql).getSingle()).data['c'] as num).toInt();

  Matcher closedMessage() => throwsA(predicate<Object>(
      (e) => e.toString().contains('مغلق'), 'رسالة عربية «…مغلقة»'));

  // ───────────────────────── #4 closeSafe (إقفال الصندوق) ─────────────────────
  group('closeSafe — إقفال الصندوق اليومي', () {
    late int cashId;
    late int centralId;
    setUp(() async {
      cashId = (await db.getDefaultSafeByType('cash'))!.id;
      centralId = (await db.getCentralSafe())!.id;
      await db.adjustSafeBalance(cashId, 200);
      await sameGlAccount([cashId, centralId]);
    });

    Future<void> expectUntouched() async {
      expect((await db.getSafeById(cashId))!.balance, closeTo(200, 0.005));
      expect((await db.getSafeById(centralId))!.balance, closeTo(0, 0.005));
      expect(
          await count(
              "select count(*) c from safe_transactions where category='closing'"),
          0);
    }

    test('001 فترة مفتوحة ⇒ ينقل الرصيد للرئيسي (ضابط)', () async {
      await db.closeSafe(cashId);
      expect((await db.getSafeById(cashId))!.balance, closeTo(0, 0.005));
      expect((await db.getSafeById(centralId))!.balance, closeTo(200, 0.005));
    });

    test('002 شهر اليوم مقفل ⇒ يُرفض بلا صف ولا تغيير رصيد', () async {
      await closeMonthOf(DateTime.now());
      await expectLater(db.closeSafe(cashId), closedMessage());
      await expectUntouched();
    });

    test('003 سنة اليوم مقفلة ⇒ يُرفض بلا صف ولا تغيير رصيد', () async {
      await closeThisYear();
      await expectLater(db.closeSafe(cashId), closedMessage());
      await expectUntouched();
    });
  });

  // ───────────────────────── #3 إقفال الوردية (_closeShiftSafes) ───────────────
  group('closeShiftWithAudit — تحويل حصة الوردية للإدارة', () {
    late int userId;
    late int drawerId;
    late int centralId;
    late int shiftId;

    setUp(() async {
      final branchId = await db.into(db.branches).insert(BranchesCompanion.insert(
          name: 'BR-PERIOD', globalId: const Value('gid-br-period')));
      final roleId = await db.into(db.roles).insert(
          RolesCompanion.insert(name: 'cashier-period', isSystemRole: const Value(false)));
      userId = await db.createUser(
          username: 'cashier_period', password: 'pw', displayName: 'CP', roleId: roleId);
      drawerId = await db.into(db.safes).insert(SafesCompanion.insert(
            name: 'درج الفترة',
            branchId: Value(branchId),
            safeType: const Value('cash'),
            balance: const Value(0),
            globalId: const Value('gid-safe-drawer-period'),
          ));
      centralId = (await db.getCentralSafe())!.id;
      await sameGlAccount([drawerId, centralId]);
      final at = DateTime.now().subtract(const Duration(hours: 3));
      shiftId = await db.into(db.shifts).insert(ShiftsCompanion.insert(
            userId: userId,
            startTime: at,
            status: 'open',
            globalId: Value('gid-shift-period-${at.microsecondsSinceEpoch}'),
          ));
      final bal = (await db.getSafeById(drawerId))!.balance;
      await db.into(db.safeTransactions).insert(SafeTransactionsCompanion.insert(
            voucherNumber: 'RCT-PERIOD-1',
            safeId: drawerId,
            transactionType: 'receipt',
            category: 'sale',
            amount: 100,
            balanceAfter: bal + 100,
            userId: Value(userId),
            createdAt: Value(at.add(const Duration(hours: 1))),
          ));
      await db.adjustSafeBalance(drawerId, 100);
    });

    Future<void> expectUntouched() async {
      expect((await db.getSafeById(drawerId))!.balance, closeTo(100, 0.005));
      expect((await db.getSafeById(centralId))!.balance, closeTo(0, 0.005));
      expect(
          await count(
              "select count(*) c from safe_transactions where category='shift_closing'"),
          0);
      final shift = await (db.select(db.shifts)..where((s) => s.id.equals(shiftId))).getSingle();
      expect(shift.status, 'open');
    }

    test('001 فترة مفتوحة ⇒ يُحوَّل 100 للرئيسي ويُغلق (ضابط)', () async {
      await db.closeShiftWithAudit(shiftId, 100);
      expect((await db.getSafeById(drawerId))!.balance, closeTo(0, 0.005));
      expect((await db.getSafeById(centralId))!.balance, closeTo(100, 0.005));
    });

    test('002 شهر اليوم مقفل ⇒ يُرفض الإقفال كاملاً (الوردية تبقى مفتوحة)', () async {
      await closeMonthOf(DateTime.now());
      await expectLater(db.closeShiftWithAudit(shiftId, 100), closedMessage());
      await expectUntouched();
    });

    test('003 سنة اليوم مقفلة ⇒ يُرفض الإقفال كاملاً', () async {
      await closeThisYear();
      await expectLater(db.closeShiftWithAudit(shiftId, 100), closedMessage());
      await expectUntouched();
    });
  });

  // ───────────────────────── #9 نقل المخزون بين المواقع ────────────────────────
  group('moveStockBetweenBins — حركتا bin_move', () {
    late int warehouseId;
    late int productId;
    late int fromBin;
    late int toBin;

    setUp(() async {
      warehouseId = (await db.getDefaultWarehouse())!.id;
      productId = await db.insertProduct(ProductsCompanion.insert(
          code: 'PCW-BIN', name: 'صنف مواقع', trackInventory: const Value(true)));
      await db.adjustStock(
          productId: productId, warehouseId: warehouseId, quantity: 8, type: 'purchase');
      fromBin = ((await db.warehouseLocations(warehouseId))
              .singleWhere((l) => l['is_default'] == 1)['id'] as num)
          .toInt();
      toBin = await db.saveWarehouseLocation(
          warehouseId: warehouseId, binCode: 'P-1', aisle: 'P');
      await db.enableWarehouseBins();
    });

    Future<void> move() => db.moveStockBetweenBins(
        fromLocationId: fromBin, toLocationId: toBin, productId: productId, quantity: 3);

    test('001 فترة مفتوحة ⇒ حركتان bin_move (ضابط)', () async {
      await move();
      expect(await count("select count(*) c from stock_movements where movement_type='bin_move'"), 2);
    });

    test('002 شهر اليوم مقفل ⇒ يُرفض بلا حركة ولا تغيير مواقع', () async {
      await closeMonthOf(DateTime.now());
      await expectLater(move(), closedMessage());
      expect(await count("select count(*) c from stock_movements where movement_type='bin_move'"), 0);
      expect(await count('select count(*) c from location_stock where location_id = $toBin'), 0);
    });

    test('003 سنة اليوم مقفلة ⇒ يُرفض بلا حركة', () async {
      await closeThisYear();
      await expectLater(move(), closedMessage());
      expect(await count("select count(*) c from stock_movements where movement_type='bin_move'"), 0);
    });
  });

  // ───────────────────────── #10 backfillMissingInventoryBalances ──────────────
  group('backfillMissingInventoryBalances — opening_stock', () {
    late int warehouseId;
    setUp(() async {
      warehouseId = (await db.getDefaultWarehouse())!.id;
      await db.into(db.products).insert(ProductsCompanion.insert(
            code: 'PCW-BF',
            name: 'صنف بلا رصيد',
            trackInventory: const Value(true),
            currentStock: const Value(10),
            costPrice: const Value(5),
            warehouseId: Value(warehouseId),
          ));
    });

    test('001 فترة مفتوحة ⇒ يُنشأ الرصيد وحركة opening_stock (ضابط)', () async {
      expect(await db.backfillMissingInventoryBalances(), 1);
      expect(await count("select count(*) c from stock_movements where movement_type='opening_stock'"), 1);
    });

    test('002 شهر اليوم مقفل ⇒ لا رصيد ولا حركة (تُؤجَّل)', () async {
      await closeMonthOf(DateTime.now());
      expect(await db.backfillMissingInventoryBalances(), 0);
      expect(await count("select count(*) c from stock_movements where movement_type='opening_stock'"), 0);
      expect(await count('select count(*) c from inventory_balances'), 0);
    });

    test('003 سنة اليوم مقفلة ⇒ لا رصيد ولا حركة', () async {
      await closeThisYear();
      expect(await db.backfillMissingInventoryBalances(), 0);
      expect(await count("select count(*) c from stock_movements where movement_type='opening_stock'"), 0);
    });
  });

  // ───────────────────────── #7 رفض المسودة / #5 fixUnposted / #13 العكس ───────
  group('قيود اليومية', () {
    late int a;
    late int b;
    // شهر مختلف عن شهر اليوم داخل نفس السنة المالية (يناير، أو فبراير إن كان اليوم يناير).
    final now = DateTime.now();
    final oldDay = DateTime(now.year, now.month == 1 ? 2 : 1, 15);

    setUp(() async {
      final accs = await (db.select(db.accounts)
            ..where((x) => x.accountNature.equals('detail')))
          .get();
      a = accs[0].id;
      b = accs[1].id;
    });

    Future<int> draft({String? refType, int? refId}) => db.createDraftJournalEntry(
          description: 'مسودة فترة',
          date: oldDay,
          lines: [JournalLine(accountId: a, debit: 50), JournalLine(accountId: b, credit: 50)],
          referenceType: refType,
          referenceId: refId,
        );

    Future<String> status(int id) async => (await db
            .customSelect('select status s from journal_entries where id = $id')
            .getSingle())
        .data['s'] as String;

    test('#7-001 رفض مسودة في فترة مفتوحة يعمل (ضابط)', () async {
      final id = await draft();
      await db.rejectJournalEntry(id, 1, reason: 'خطأ');
      expect(await status(id), 'rejected');
    });

    test('#7-002 رفض مسودة تاريخها في شهر مقفل ⇒ يُرفض والحالة تبقى draft', () async {
      final id = await draft();
      await closeMonthOf(oldDay);
      await expectLater(db.rejectJournalEntry(id, 1, reason: 'خطأ'), closedMessage());
      expect(await status(id), 'draft');
    });

    test('#5-001 fixUnpostedAutoEntries يُرحّل قيداً معلّقاً في فترة مفتوحة (ضابط)', () async {
      final id = await draft(refType: 'sales_invoice', refId: 9001);
      await db.fixUnpostedAutoEntries();
      final posted = await db
          .customSelect('select is_posted p from journal_entries where id = $id')
          .getSingle();
      expect(posted.data['p'], anyOf(1, true));
    });

    test('#5-002 قيد معلّق تاريخه في شهر مقفل لا يُرحَّل بالإقلاع', () async {
      final id = await draft(refType: 'sales_invoice', refId: 9002);
      await closeMonthOf(oldDay);
      await db.fixUnpostedAutoEntries();
      final posted = await db
          .customSelect('select is_posted p from journal_entries where id = $id')
          .getSingle();
      expect(posted.data['p'], anyOf(0, false));
    });

    test('#13 عكس قيد في فترة مقفلة يُرحَّل بتاريخ اليوم ومربوطٌ بالأصل', () async {
      final orig = await db.createJournalEntry(
        description: 'قيد أصل',
        date: oldDay,
        lines: [JournalLine(accountId: a, debit: 70), JournalLine(accountId: b, credit: 70)],
        referenceType: 'manual',
      );
      await closeMonthOf(oldDay);
      final revId = await db.reverseJournalEntryById(entryId: orig);
      expect(revId, greaterThan(0));
      final rev = await (db.select(db.journalEntries)..where((e) => e.id.equals(revId))).getSingle();
      final today = DateTime(now.year, now.month, now.day);
      expect(DateTime(rev.entryDate.year, rev.entryDate.month, rev.entryDate.day), today);
      expect(rev.referenceType, 'reversal');
      expect(rev.referenceId, orig);
      expect(rev.isPosted, isTrue);
      final origRow = await (db.select(db.journalEntries)..where((e) => e.id.equals(orig))).getSingle();
      expect(rev.globalId, '${origRow.globalId}-rev');
    });
  });
}
