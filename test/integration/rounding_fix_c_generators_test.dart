// ═══════════════════════════════════════════════════════════════════════════
// ح-5 الخطوة (ج): مولِّدات لم يغطّها اختبار بمبالغ عدائية قبل قلب الحد.
// ═══════════════════════════════════════════════════════════════════════════
//
// المرجع: .agents/qa/rounding_fix_c_report.md §«جدول المولِّدات». لكل مولِّد ≥3
// قيم عدائية؛ المعيار: القيد يُرحَّل (لا رفض)، متوازن بالوحدات الصغرى، وبلا
// سطر على `rounding_difference` (الكاتب لم يعد يحجزه أصلاً: أي باقٍ يرفضه).
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/extensions/hr_extensions.dart';

import '../helpers/grant_sales_flow_permissions.dart';
import '../helpers/rounding_inventory_probe.dart';
import '../helpers/shift_drawer_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late RoundingProbe probe;
  late int cashSafeId;
  late int bankSafeId;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    probe = RoundingProbe(db);
    cashSafeId = (await db.getDefaultSafeByType('cash'))!.id;
    bankSafeId = (await db.getDefaultSafeByType('bank'))!.id;
    await db.updateSafeBalance(cashSafeId, 0.0);
    await db.updateSafeBalance(bankSafeId, 0.0);
  });
  tearDown(() => db.close());

  void expectBalancedPosted(PathProbe p, String label) {
    // ignore: avoid_print
    print(p.describe(label));
    expect(p.error, isNull, reason: p.describe(label));
    expect(p.entries, isNotEmpty, reason: p.describe(label));
    for (final e in p.entries) {
      expect(e.debitMinor, e.creditMinor, reason: p.describe(label));
    }
    expect(p.roundingLines, 0, reason: p.describe(label));
  }

  group('G1 الإقفال اليومي closeSafe: تقسيم نقد/بنك لا يطابق الرصيد', () {
    // (الرصيد، النقد، البنك): فروق 0.001 و0.0005 و0.002 بين مجموع التقسيم
    // والرصيد — كان الحارس `abs() > 0.001` (عائم) يفوّت وحدة صغرى واحدة.
    for (final c in <({double bal, double cash, double bank})>[
      (bal: 100.001, cash: 60.0, bank: 40.0),
      (bal: 250.003, cash: 100.0, bank: 150.0),
      (bal: 77.777, cash: 0.0, bank: 77.776),
      (bal: 1000.0, cash: 333.3334, bank: 666.6666),
    ]) {
      test('رصيد ${c.bal} نقد ${c.cash} بنك ${c.bank}', () async {
        await db.updateSafeBalance(bankSafeId, c.bal);
        final p = await probe.run(() => db.closeSafe(bankSafeId,
            userId: 1, cashAmount: c.cash, bankAmount: c.bank));
        expectBalancedPosted(p, 'G1 ${c.bal}/${c.cash}/${c.bank}');
        final n = FinancialUtils.writerMinorUnits(c.bal);
        expect(p.entries.single.creditMinor, n);
      });
    }

    test('مسح: فرق وحدة صغرى بين مجموع التقسيم والرصيد لأرصدة متعددة', () async {
      final failures = <String>[];
      for (var i = 0; i < 40; i++) {
        final whole = 1 + i * 37.0;
        final balMinor = (whole * 1000).round() + 1; // وحدة صغرى فوق الكامل
        final bal = FinancialUtils.fromMinorUnits(balMinor);
        await db.updateSafeBalance(bankSafeId, bal);
        final p = await probe.run(() => db.closeSafe(bankSafeId,
            userId: 1, cashAmount: whole * 0.4, bankAmount: whole * 0.6));
        final ok = p.error == null &&
            p.entries.isNotEmpty &&
            p.entries.every((e) => e.debitMinor == e.creditMinor) &&
            p.roundingLines == 0;
        if (!ok) failures.add('$bal: ${p.describe("G1sweep")}');
        // حرّر الرصيد للجولة التالية (الإقفال يصفّر الصندوق)
        await db.updateSafeBalance(bankSafeId, 0.0);
      }
      expect(failures, isEmpty, reason: failures.take(3).join('\n'));
    });
  });

  group('G2 صرف الراتب recordSalaryPayment: ثلاثة تقريبات مستقلة', () {
    late int employeeId;
    setUp(() async {
      employeeId = await db.into(db.employees).insert(
          EmployeesCompanion.insert(name: 'موظف G2', salary: const Value(1000)));
      await db.updateSafeBalance(cashSafeId, 50000);
    });

    var seq = 0;
    Future<PathProbe> pay(double amount, double payable, double advances) =>
        probe.run(() async {
          await db.recordSalaryPayment(
            employeeId: employeeId,
            amount: amount,
            period: '2026-${(++seq).toString().padLeft(2, '0')}',
            payableAmount: payable,
            advancesSettled: advances,
          );
        });

    test('بلا سلف: 333.3334 / 999.9996 / 0.3334 تُرحَّل متوازنة', () async {
      for (final v in [333.3334, 999.9996, 0.3334]) {
        expectBalancedPosted(await pay(v, v, 0), 'G2 plain $v');
      }
    });

    test('مع سلف متسقة بالتقريب: 100 + 0.0004', () async {
      expectBalancedPosted(await pay(100.0, 100.0004, 0.0004), 'G2 adv small');
    });

    // DEFECT-241 (مُصلَح في ح-5 (ج)): كان المستحق والنقد والسلف تُقرَّب كلٌّ
    // منفرداً فيفتح 50.0004+50.0004 مقابل 100.0008 باقياً −1. الآن السلفة تُقرَّب
    // مرة واحدة والنقد يُشتقّ بالطرح من المستحق المقرَّب.
    for (final c in <({double amount, double payable, double adv})>[
      (amount: 50.0004, payable: 100.0008, adv: 50.0004),
      (amount: 100.0004, payable: 200.0008, adv: 100.0004),
      (amount: 0.3334, payable: 0.6668, adv: 0.3334),
      (amount: 999.9996, payable: 1000.4992, adv: 0.4996),
    ]) {
      test('سلف تتجاوز تقريب المستحق: ${c.amount} + ${c.adv} = ${c.payable}',
          () async {
        final p = await pay(c.amount, c.payable, c.adv);
        expectBalancedPosted(p, 'G2 adv ${c.payable}');
        final lines = await (db.select(db.journalEntryLines)
              ..where((l) => l.entryId.equals(p.entries.single.id)))
            .get();
        final debit = lines.fold<int>(
            0, (s, l) => s + FinancialUtils.toMinorUnits(l.debit));
        final advCredit = FinancialUtils.writerMinorUnits(c.adv);
        expect(debit, FinancialUtils.writerMinorUnits(c.payable),
            reason: 'المصروف = المستحق مقرَّباً مرة واحدة');
        final credits = lines
            .where((l) => l.credit > 0)
            .map((l) => FinancialUtils.toMinorUnits(l.credit))
            .toList()
          ..sort();
        expect(credits.contains(advCredit), isTrue,
            reason: 'سطر السلف = السلفة مقرَّبة');
      });
    }

    test('انحدار: المبالغ المعتادة 2800 = 1800 + 1000 تُنتج الأسطر نفسها', () async {
      final p = await pay(1800, 2800, 1000);
      expectBalancedPosted(p, 'G2 regression');
      final lines = await (db.select(db.journalEntryLines)
            ..where((l) => l.entryId.equals(p.entries.single.id)))
          .get();
      expect(lines.length, 3);
      expect(lines.fold<double>(0, (s, l) => s + l.debit), 2800);
      expect(lines.map((l) => l.credit).where((v) => v > 0).toList()..sort(),
          [1000.0, 1800.0]);
    });
  });
  group('G3 بيع بدفعة أقل من الإجمالي بغبار ≤ 0.010 (عتبة 0.01 للذمم)', () {
    late int userId;
    late int warehouseId;
    late int productId;
    var seq = 0;

    setUp(() async {
      final roleId = await db.into(db.roles).insert(
          RolesCompanion.insert(name: 'كاشير G3', isSystemRole: const Value(false)));
      userId = await db.createUser(
          username: 'g3_user', password: 'test123', displayName: 'G3', roleId: roleId);
      await grantSalesFlowPermissions(db, roleId);
      await giveTill(db, userId);
      await db.openShift(userId, 0);
      warehouseId = (await db.getDefaultWarehouse())!.id;
      productId = await db.insertProduct(ProductsCompanion.insert(
        code: 'G3-P',
        name: 'صنف G3',
        salePrice: const Value(100),
        costPrice: const Value(40.0004),
        trackInventory: const Value(true),
      ));
      await db.adjustStock(
          productId: productId,
          warehouseId: warehouseId,
          quantity: 500,
          type: 'adjustment',
          unitCost: 40.0004);
    });

    Future<int> sale(double paid,
        {String delivery = 'delivered', int? customerId}) {
      return db.createSalesInvoice(
        invoiceNumber: 'G3-${++seq}',
        customerId: customerId,
        warehouseId: warehouseId,
        userId: userId,
        subtotal: 100,
        discount: 0,
        tax: 0,
        total: 100,
        paid: paid,
        paymentMethod: 'cash',
        deliveryStatus: delivery,
        items: [
          SalesInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: productId,
            quantity: 1,
            unitPrice: 100,
            total: 100,
            costPrice: const Value(40.0004),
          ),
        ],
      );
    }

    Future<int> customer() => db.insertParty(PartiesCompanion.insert(
        name: 'عميل G3 ${++seq}',
        isCustomer: const Value(true),
        isSupplier: const Value(false)));

    for (final paid in [99.995, 99.996, 99.99, 99.999]) {
      test('بيع مسلَّم: المدفوع $paid من 100.000', () async {
        final c = await customer();
        final p = await probe.run(() => sale(paid, customerId: c));
        expectBalancedPosted(p, 'G3 delivered $paid');
      });
      test('بيع مؤجَّل التسليم ثم تأكيد التسليم: المدفوع $paid', () async {
        final c = await customer();
        late int id;
        final p = await probe.run(() async {
          id = await sale(paid, delivery: 'pending', customerId: c);
          await db.autoPostDeliveryConfirmed(id);
        });
        expectBalancedPosted(p, 'G3 deferred $paid');
      });
    }
  });

  group('G4 أوراق تجارية: مبلغ خام على الطرفين', () {
    late int customerId;
    var seq = 0;
    setUp(() async {
      final actor = await (db.select(db.users)..where((u) => u.id.equals(1)))
          .getSingleOrNull();
      if (actor == null) {
        await db.into(db.users).insert(UsersCompanion.insert(
            id: const Value(1),
            username: 'usr1',
            passwordHash: 'x',
            displayName: 'U1'));
      }
      customerId = await db.insertParty(PartiesCompanion.insert(
          name: 'عميل G4', isCustomer: const Value(true)));
    });

    for (final amount in [100.0004, 0.3334, 999.9996, 1234.5675]) {
      test('شيك مستلَم $amount: استلام ثم تحصيل', () async {
        late int id;
        final p = await probe.run(() async {
          id = await db.createCommercialPaper(
            paperNumber: 'G4-${++seq}',
            type: 'cheque',
            direction: 'received',
            partyId: customerId,
            amount: amount,
            issueDate: DateTime(2026, 11, 1),
            dueDate: DateTime(2026, 12, 1),
          );
          await db.changePaperStatus(
              paperId: id, newStatus: 'cashed', changedBy: 1);
        });
        expectBalancedPosted(p, 'G4 $amount');
      });
    }
  });

  group('G5 الرصيد الافتتاحي للطرف (party_opening_balance)', () {
    var seq = 0;
    for (final bal in [100.0004, 333.3334, 999.9996, -77.7777]) {
      test('رصيد افتتاحي $bal', () async {
        final p = await probe.run(() async {
          await db.insertParty(PartiesCompanion.insert(
              name: 'طرف G5 ${++seq}',
              isCustomer: const Value(true),
              balance: Value(bal)));
        });
        // قد لا يُنشأ قيد لقيمة ≤ 0.001؛ هنا كلها فوقها.
        expectBalancedPosted(p, 'G5 $bal');
      });
    }
  });

  group('G7 شراء أصل ثابت وG8 استحقاق الرواتب وG9 سلفة موظف', () {
    var seq = 0;
    for (final price in [1000.0004, 333.3334, 0.3334, 99999.9996]) {
      test('G7 شراء أصل بسعر $price', () async {
        final asset = (await db.getAccountByCode('1213'))!;
        final acc = (await db.getAccountByCode('1219'))!;
        final cat = await db.createAssetCategory(
          name: 'فئة G7 ${++seq}',
          defaultUsefulLife: 3,
          defaultDepreciationMethod: 'straight_line',
          accountId: asset.id,
          depreciationAccountId: acc.id,
        );
        final p = await probe.run(() async {
          await db.createFixedAsset(
            code: 'G7-$seq',
            name: 'أصل G7 $seq',
            categoryId: cat,
            purchasePrice: price,
            purchaseDate: DateTime(2026, 1, 1),
            usefulLifeYears: 3,
          );
        });
        expectBalancedPosted(p, 'G7 $price');
      });
    }

    for (final salaries in <List<double>>[
      [1234.5675, 999.9996, 0.3334],
      [333.3334, 333.3334, 333.3334],
      [2500.0004],
      [0.0004, 0.0004, 1.0005],
    ]) {
      test('G8 استحقاق رواتب شهر $salaries', () async {
        for (final s in salaries) {
          await db.into(db.employees).insert(EmployeesCompanion.insert(
              name: 'موظف G8 ${++seq}', salary: Value(s)));
        }
        final p = await probe.run(() async {
          await db.accruePayrollForMonth(2026, 2, 1);
        });
        expectBalancedPosted(p, 'G8 $salaries');
      });
    }

    for (final amount in [100.0004, 0.3334, 999.9996, 12.3456]) {
      test('G9 سلفة موظف $amount', () async {
        final emp = await db.into(db.employees).insert(
            EmployeesCompanion.insert(name: 'موظف G9 ${++seq}', salary: const Value(500)));
        await db.updateSafeBalance(cashSafeId, 50000);
        final p = await probe.run(() async {
          await db.recordEmployeeAdvance(
              employeeId: emp, amount: amount, affectsTreasury: true);
        });
        expectBalancedPosted(p, 'G9 $amount');
      });
    }
  });

  group('G6 تسوية كشف البنك completeReconciliation: فرق خام', () {
    var seq = 0;
    for (final diff in [40.0004, 0.3334, 999.9996, -12.3456]) {
      test('فرق $diff', () async {
        final bank = await db.createAccount(
            code: 'G6-B${++seq}', name: 'بنك G6 $seq', accountType: 'asset');
        final adj = await db.createAccount(
            code: 'G6-A$seq', name: 'تسوية G6 $seq', accountType: 'expense');
        final rid = await db.createReconciliation(
          bankAccountId: bank,
          periodStart: DateTime(2026, 2, 1),
          periodEnd: DateTime(2026, 2, 28),
          statementBalance: diff,
        );
        final p = await probe.run(() =>
            db.completeReconciliation(rid, adjustmentAccountId: adj));
        expectBalancedPosted(p, 'G6 $diff');
      });
    }
  });
}
