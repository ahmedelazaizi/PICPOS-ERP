// ═══════════════════════════════════════════════════════════════════════════
// ح-5 الدفعة ب-2 — انحدار ومدخلات عدائية للعيوب 212/214/215/219/220.
// ═══════════════════════════════════════════════════════════════════════════
//
// لكل مسار: (١) «الناتج العادي لم يتغيّر» بمقارنة بنموذج الصيغة القديمة
// المنسوخ هنا؛ (٢) مدخلات عدائية: الموازنة بالبناء (بلا سطر فروق تقريب) والمجموع
// المحفوظ = الأصل بالضبط. المرجع: .agents/qa/rounding_fix_b2_report.md.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/domain/models/expense_allocation.dart';

import '../helpers/rounding_inventory_probe.dart';
import '../scenarios/scenario_world.dart';

// ── نماذج الصيغ القديمة (قبل ب-2) ───────────────────────────────────────────
List<double> _oldLanded(double total, List<double> bases) {
  final totalBase = bases.fold<double>(0, (s, b) => s + b);
  final a = bases
      .map((b) => (total * (b / totalBase) * 100).roundToDouble() / 100)
      .toList();
  var big = 0;
  for (var i = 1; i < a.length; i++) {
    if (a[i] > a[big]) big = i;
  }
  final sum = a.fold<double>(0, (s, v) => s + v);
  final drift = ((total - sum) * 100).roundToDouble() / 100;
  a[big] = ((a[big] + drift) * 100).roundToDouble() / 100;
  return a;
}

List<double> _oldExpense(double amount, List<double> qty) {
  double r2(double v) => (v * 100).roundToDouble() / 100;
  final totalQty = qty.fold<double>(0, (s, q) => s + q);
  final a = [for (final q in qty) r2(amount * q / totalQty)];
  final drift = r2(amount - a.fold<double>(0, (s, v) => s + v));
  if (drift != 0) {
    var big = 0;
    for (var i = 1; i < a.length; i++) {
      if (a[i] > a[big]) big = i;
    }
    a[big] = r2(a[big] + drift);
  }
  return a;
}

/// القسط القديم (خام، مقصوص عند المتبقي) — بلا تقريب.
double _oldMonthly(double price, double salvage, double acc, double months,
    bool declining) {
  final remaining = (price - salvage) - acc;
  var m = declining
      ? (price - acc) * (2 / months)
      : (price - salvage) / months;
  if (m > remaining) m = remaining;
  return m;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ═══ DEFECT-212: الإهلاك ═══════════════════════════════════════════════
  group('212 nextDepreciationMinor (نقي)', () {
    List<int> schedule(double price, double salvage, double years, bool dd,
        {int maxMonths = 400}) {
      final out = <int>[];
      var acc = 0;
      for (var i = 0; i < maxMonths; i++) {
        final m = FinancialUtils.nextDepreciationMinor(
          price: price,
          salvage: salvage,
          accumulated: FinancialUtils.fromMinorUnits(acc),
          lifeMonths: years * 12,
          declining: dd,
        );
        if (m <= 0) break;
        out.add(m);
        acc += m;
      }
      return out;
    }

    test('انحدار: قسط ثابت بمبالغ دقيقة ⇒ نفس الأقساط والعدد كالصيغة القديمة', () {
      for (final c in [
        (1200.0, 0.0, 5.0),
        (3600.0, 0.0, 3.0),
        (10000.0, 1000.0, 3.0),
        (2400.0, 0.0, 2.0),
      ]) {
        final months = c.$3 * 12;
        final got = schedule(c.$1, c.$2, c.$3, false);
        final expected = <int>[];
        var acc = 0.0;
        while (true) {
          final m = _oldMonthly(c.$1, c.$2, acc, months, false);
          if (m <= 0.000001) break;
          expected.add(FinancialUtils.toMinorUnits(m));
          acc += m;
        }
        expect(got, expected, reason: '$c');
        expect(got.fold<int>(0, (s, v) => s + v),
            FinancialUtils.toMinorUnits(c.$1 - c.$2));
      }
    });

    test('عدائي: قسط ثابت غير منتهٍ ⇒ العدد = عدد الأشهر والمجموع = القيمة '
        'القابلة للإهلاك بالضبط', () {
      for (final c in [
        (1000.0, 0.0, 3.0),
        (100.001, 0.0, 1.0),
        (10.0, 0.0, 1.0),
        (5000.5, 500.25, 2.0),
        (1234.567, 100.0, 3.0),
        (0.05, 0.0, 1.0),
        (99999.999, 1.001, 5.0),
      ]) {
        final got = schedule(c.$1, c.$2, c.$3, false);
        expect(got, hasLength((c.$3 * 12).round()), reason: '$c');
        expect(got.fold<int>(0, (s, v) => s + v),
            FinancialUtils.writerMinorUnits(c.$1 - c.$2),
            reason: '$c');
        expect(got.every((m) => m > 0), isTrue, reason: '$c');
      }
    });

    test('رصيد متناقص: يقف عند التخريدية بالضبط، وكل قسط قريب من الخام (±1)', () {
      for (final c in [(1000.0, 100.0, 3.0), (5000.0, 0.0, 2.0)]) {
        final got = schedule(c.$1, c.$2, c.$3, true);
        var acc = 0.0;
        for (var i = 0; i < got.length && i < 12; i++) {
          final raw = FinancialUtils.toMinorUnits(
              _oldMonthly(c.$1, c.$2, acc, c.$3 * 12, true));
          expect((got[i] - raw).abs() <= 1, isTrue, reason: '$c #$i');
          acc += got[i] / 1000;
        }
        if (c.$2 > 0) {
          expect(got.fold<int>(0, (s, v) => s + v),
              FinancialUtils.toMinorUnits(c.$1 - c.$2),
              reason: '$c');
        }
      }
    });

    test('أصل مهلَك بالكامل ⇒ ≤ 0 (لا قسط)', () {
      expect(
          FinancialUtils.nextDepreciationMinor(
              price: 1000,
              salvage: 100,
              accumulated: 900,
              lifeMonths: 36,
              declining: false),
          0);
    });
  });

  group('212 الإهلاك على قاعدة بيانات: السجل = الأستاذ كل شهر', () {
    late AppDatabase db;
    late RoundingProbe probe;
    setUp(() async {
      db = AppDatabase.forTesting();
      await db.syncDefaultAccounts();
      probe = RoundingProbe(db);
    });
    tearDown(() => db.close());

    Future<void> scenario(double price, double salvage, double years, String method,
        int rowsExpected) async {
      final asset = (await db.getAccountByCode('1213'))!;
      final acc = (await db.getAccountByCode('1219'))!;
      final cat = await db.createAssetCategory(
        name: 'فئة ب2',
        defaultUsefulLife: years,
        defaultDepreciationMethod: method,
        accountId: asset.id,
        depreciationAccountId: acc.id,
      );
      final id = await db.createFixedAsset(
        code: 'B2-${price.toString()}',
        name: 'أصل ب2',
        categoryId: cat,
        purchasePrice: price,
        salvageValue: salvage,
        purchaseDate: DateTime(2026, 1, 1),
        usefulLifeYears: years,
        depreciationMethod: method,
      );
      Future<int> ledger() async => FinancialUtils.toMinorUnits(((await db
              .customSelect(
                  "SELECT COALESCE(SUM(l.credit),0) c FROM journal_entry_lines l "
                  "JOIN journal_entries e ON e.id=l.entry_id WHERE l.account_id=? "
                  "AND e.reference_type='asset_depreciation'",
                  variables: [Variable.withInt(acc.id)])
              .getSingle())
          .data['c'] as num)
          .toDouble());
      final p = await probe.run(() async {
        for (var m = 0; m < 12; m++) {
          await db.runMonthlyDepreciation(DateTime(2026, 1 + m, 28));
          final a = (await db.getFixedAssetById(id))!;
          expect(FinancialUtils.toMinorUnits(a.accumulatedDepreciation),
              await ledger(),
              reason: 'سجل=أستاذ بعد الشهر ${m + 1}');
        }
      });
      expect(p.roundingLines, 0, reason: p.describe('212'));
      expect(p.entries.every((e) => e.debitMinor == e.creditMinor), isTrue);
      final a = (await db.getFixedAssetById(id))!;
      expect(FinancialUtils.toMinorUnits(a.accumulatedDepreciation),
          FinancialUtils.writerMinorUnits(price - salvage),
          reason: 'المجمّع النهائي = القابل للإهلاك بالضبط');
      final rows = await (db.select(db.assetDepreciations)
            ..where((d) => d.assetId.equals(id)))
          .get();
      expect(rows, hasLength(rowsExpected), reason: 'عدد الأقساط');
      expect(
          rows.fold<int>(
              0, (s, r) => s + FinancialUtils.toMinorUnits(r.depreciationAmount)),
          await ledger(),
          reason: 'Σ صفوف الإهلاك = الأستاذ');
    }

    test('1000 / سنة: 12 قسطاً والمجمّع 1000.000 والقسط الأخير بالطرح', () async {
      await scenario(1000, 0, 1, 'straight_line', 12);
    });
    test('1000 / نصف سنة: 6 أقساط ولا قسط سابع', () async {
      await scenario(1000, 0, 0.5, 'straight_line', 6);
    });
    test('100.001 / سنة', () async {
      await scenario(100.001, 0, 1, 'straight_line', 12);
    });
    test('10 / سنة: فُتات التقريب يُضمّ إلى القسط الأخير (12 قسطاً لا 13)', () async {
      await scenario(10, 0, 1, 'straight_line', 12);
    });
    test('5000.5 مع تخريدية 500.25 / سنة', () async {
      await scenario(5000.5, 500.25, 1, 'straight_line', 12);
    });
    test('رصيد متناقص 1000 مع تخريدية 500 / سنة: يقف عند التخريدية', () async {
      await scenario(1000, 500, 1, 'declining_balance', 4);
    });
  });
  // ═══ DEFECT-214: التكلفة المحمَّلة ═══════════════════════════════════════
  group('214 التكلفة المحمَّلة', () {
    late ScenarioWorld world;
    late AppDatabase db;
    late RoundingProbe probe;
    setUp(() async {
      world = await ScenarioWorld.create();
      db = world.db;
      probe = RoundingProbe(db);
    });
    tearDown(() async => world.dispose());

    Future<({List<double> allocs, PathProbe p})> run(
        String method, double total, List<(double, double)> items) async {
      final s = await world.addSupplier('مورد ب2');
      final pids = <int>[];
      for (var i = 0; i < items.length; i++) {
        pids.add(await db.insertProduct(ProductsCompanion.insert(
            code: 'B2-$i',
            name: 'صنف ب2 $i',
            salePrice: const Value(10),
            costPrice: const Value(0),
            trackInventory: const Value(true))));
      }
      final inv = await db.createPurchaseInvoice(
        supplierId: s,
        warehouseId: world.warehouseId,
        userId: world.userId,
        paid: 0,
        paymentMethod: 'credit',
        items: [
          for (var i = 0; i < items.length; i++)
            PurchaseInvoiceItemsCompanion.insert(
                invoiceId: 0,
                productId: pids[i],
                quantity: items[i].$1,
                unitCost: items[i].$2,
                total: FinancialUtils.round(items[i].$1 * items[i].$2)),
        ],
      );
      final sheet = await db.createLandedCostSheet(
          purchaseInvoiceId: inv, sheetNumber: 'LC-B2', allocationMethod: method);
      await db.addLandedCostItem(
          sheetId: sheet,
          costType: 'freight',
          description: 'شحن',
          amount: total,
          supplierPartyId: s);
      final allocs = await db.calculateAllocations(sheet);
      final p = await probe.run(() => db.applyLandedCost(sheet));
      return (allocs: allocs.map((a) => a.allocatedAmount).toList(), p: p);
    }

    int minor(List<double> v) =>
        v.fold<int>(0, (s, a) => s + FinancialUtils.toMinorUnits(a));

    test('انحدار: مبالغ تُقسَم تماماً بخانتين ⇒ نفس ناتج الصيغة القديمة', () async {
      final r1 = await run('by_value', 100, [(1, 10), (2, 10), (3, 10), (4, 10)]);
      expect(r1.allocs, _oldLanded(100, [10, 20, 30, 40]));
      expect(r1.p.zeroResidual, isTrue, reason: r1.p.describe('214 reg'));
    });
    test('انحدار: بالكمية 55.5 على 1/2/3', () async {
      final r = await run('by_quantity', 55.5, [(1, 7), (2, 7), (3, 7)]);
      expect(r.allocs, _oldLanded(55.5, [1, 2, 3]));
    });
    test('انحدار: بالتساوي 90 على 3', () async {
      final r = await run('equal', 90, [(1, 5), (2, 5), (3, 5)]);
      expect(r.allocs, _oldLanded(90, [1, 1, 1]));
    });

    for (final c in [
      ('by_value', 0.001, [(1.0, 3.333), (2.0, 4.333), (3.0, 5.333)]),
      ('by_value', 0.002, [(1.0, 3.0), (1.0, 3.0), (1.0, 3.0)]),
      ('equal', 100.001, [(1.0, 3.0), (2.0, 3.0), (3.0, 3.0)]),
      ('equal', 0.01, [(1.0, 1.0), (1.0, 1.0), (1.0, 1.0)]),
      ('by_quantity', 1000.007, [(1.0, 9.0), (1.0, 9.0), (1.0, 9.0), (4.0, 9.0)]),
      ('by_value', 7777.777, [(3.0, 1.111), (7.0, 2.222), (11.0, 3.333)]),
    ]) {
      test('عدائي ${c.$1} ${c.$2}: Σ التوزيع = الإجمالي بالضبط وقيد التطبيق '
          'بلا فرق تقريب', () async {
        final r = await run(c.$1, c.$2, c.$3);
        expect(minor(r.allocs), FinancialUtils.writerMinorUnits(c.$2));
        expect(r.p.roundingLines, 0, reason: r.p.describe('214'));
        expect(r.p.zeroResidual, isTrue, reason: r.p.describe('214'));
      });
    }
  });

  // ═══ DEFECT-215: توزيع المصروف ═══════════════════════════════════════════
  group('215 allocateExpense', () {
    int sumMinor(AllocationPlan p) => FinancialUtils.toMinorUnits(p.allocated);

    test('انحدار: ناتج الصيغة القديمة حين تُقسَم القيم بخانتين', () {
      for (final c in [
        (1000.0, <double>[1, 1, 2]),
        (90.0, <double>[1, 1, 1]),
        (55.5, <double>[1, 2, 3]),
        (100.0, <double>[5, 15]),
      ]) {
        final plan = allocateExpense(
          expenseAmount: c.$1,
          quantities: {for (var i = 0; i < c.$2.length; i++) i: c.$2[i]},
          basis: AllocationBasis.fullAmount,
        );
        expect(plan.lines.map((l) => l.amount).toList(),
            _oldExpense(c.$1, c.$2),
            reason: '$c');
      }
    });

    test('عدائي: Σ التوزيع = المصروف بدقة العملة لعدة قيم', () {
      for (final c in [
        (1000.001, <double>[1, 1, 1]),
        (0.001, <double>[1, 1, 1]),
        (0.002, <double>[1, 1, 1]),
        (100.001, <double>[1, 2, 3]),
        (9999.999, <double>[1, 1, 1, 1, 1, 1, 1]),
        (1.0, <double>[3, 3, 3]),
        (5.0, <double>[0, 2, 3]),
      ]) {
        final plan = allocateExpense(
          expenseAmount: c.$1,
          quantities: {for (var i = 0; i < c.$2.length; i++) i: c.$2[i]},
          basis: AllocationBasis.fullAmount,
        );
        expect(sumMinor(plan), FinancialUtils.writerMinorUnits(c.$1),
            reason: '$c');
      }
    });

    test('الأمر بكمية صفرية يأخذ صفراً', () {
      final plan = allocateExpense(
        expenseAmount: 5,
        quantities: {1: 0, 2: 2, 3: 3},
        basis: AllocationBasis.fullAmount,
      );
      expect(plan.lines.first.amount, 0);
    });
  });

  // ═══ DEFECT-219: إعادة تقييم العملة ═══════════════════════════════════════
  group('219 إعادة التقييم', () {
    Future<PathProbe> scene(double usdRate, double eurRate) async {
      final db = AppDatabase.forTesting();
      addTearDown(db.close);
      await db.syncDefaultAccounts();
      final probe = RoundingProbe(db);
      final userId = (await (db.select(db.users)..limit(1)).getSingle()).id;
      final warehouseId = (await db.getDefaultWarehouse())!.id;
      Future<int> cur(String code) async => (await db
              .into(db.currencies)
              .insertReturning(CurrenciesCompanion.insert(
                code: code,
                name: code,
                symbol: code,
                exchangeRate: const Value(50),
                globalId: Value('b2-$code'),
              )))
          .id;
      final usd = await cur('USD');
      final eur = await cur('EUR');
      final detail = await (db.select(db.accounts)
            ..where((a) => a.accountNature.equals('detail'))
            ..limit(1))
          .getSingle();
      final supplierId = await db.into(db.parties).insert(PartiesCompanion.insert(
            name: 'مورد FX ب2',
            isCustomer: const Value(false),
            isSupplier: const Value(true),
            balance: const Value(1000),
            accountId: Value(detail.id),
            currencyId: Value(usd),
            globalId: const Value('b2-fx-supplier'),
          ));
      for (final cid in [usd, eur]) {
        await db.into(db.purchaseInvoices).insert(PurchaseInvoicesCompanion.insert(
              invoiceNumber: 'FX-$cid',
              supplierId: supplierId,
              warehouseId: warehouseId,
              invoiceDate: DateTime(2026, 1, 31),
              subtotal: const Value(50),
              total: const Value(50),
              paid: const Value(0),
              status: const Value('pending'),
              currencyId: Value(cid),
              exchangeRate: const Value(50),
            ));
      }
      return probe.run(() async {
        await db.revalueOpenForeignBalances(
          asOf: DateTime(2026, 1, 31),
          rates: {usd: usdRate, eur: eurRate},
          userId: userId,
        );
      });
    }

    test('انحدار: فرقان عاديان (+0.5 و−0.75) ⇒ قيد وعكسه متوازنان بالأرقام نفسها',
        () async {
      final p = await scene(50.5, 49.25);
      expect(p.zeroResidual, isTrue, reason: p.describe('219 reg'));
      expect(p.roundingLines, 0);
      // طرف المورد: −0.5 + 0.75 = +0.25 مدين؛ فروق الصرف: مدين 0.5 ودائن 0.75.
      expect(p.entries.first.debitMinor, 250 + 500);
      expect(p.entries.first.creditMinor, 750);
    });

    for (final c in [
      (50.012, 49.989),
      (50.013, 49.987),
      (50.011, 49.99),
      (50.019, 49.981),
      (50.01, 49.989),
      (50.02, 49.97),
    ]) {
      test('عدائي دولار ${c.$1} / يورو ${c.$2}: القيد وعكسه بلا فرق تقريب', () async {
        final p = await scene(c.$1, c.$2);
        expect(p.posted, isTrue, reason: p.describe('219'));
        expect(p.roundingLines, 0, reason: p.describe('219'));
        expect(p.zeroResidual, isTrue, reason: p.describe('219'));
        for (final e in p.entries) {
          expect(e.debitMinor, e.creditMinor, reason: p.describe('219'));
        }
      });
    }
  });

  // ═══ DEFECT-220: إقفال السنة ═══════════════════════════════════════════
  group('220 إقفال السنة', () {
    late AppDatabase db;
    late RoundingProbe probe;
    setUp(() async {
      db = AppDatabase.forTesting();
      await db.syncDefaultAccounts();
      probe = RoundingProbe(db);
    });
    tearDown(() => db.close());

    Future<void> post(String dr, String cr, double amount) async {
      final d = await db.getAccountByCode(dr);
      final c = await db.getAccountByCode(cr);
      await db.createJournalEntry(
        description: 'قيد ب2',
        date: DateTime(2026, 3, 5),
        lines: [
          JournalLine(accountId: d!.id, debit: amount),
          JournalLine(accountId: c!.id, credit: amount),
        ],
      );
    }

    Future<(PathProbe, Map<String, double>)> close(
        Future<void> Function() setUpEntries) async {
      final fy = await db.into(db.fiscalYears).insert(FiscalYearsCompanion(
            name: const Value('2026'),
            startDate: Value(DateTime(2026, 1, 1)),
            endDate: Value(DateTime(2026, 12, 31)),
            isCurrent: const Value(true),
            isClosed: const Value(false),
          ));
      await setUpEntries();
      await db.generatePeriodsForYear(
          fy, DateTime(2026, 1, 1), DateTime(2026, 12, 31));
      await db.customStatement(
          'UPDATE accounting_periods SET is_closed = 1 WHERE year = 2026');
      final p = await probe.run(() => db.closeFiscalYear(fy, 1));
      final rows = await db.customSelect(
        'SELECT a.code code, l.debit d, l.credit c FROM journal_entry_lines l '
        'JOIN journal_entries e ON e.id=l.entry_id '
        "JOIN accounts a ON a.id=l.account_id WHERE e.reference_type='fiscal_close'",
      ).get();
      // موقَّع: مدين − دائن لكل حساب في قيد الإقفال.
      final net = <String, double>{};
      for (final r in rows) {
        net[r.data['code'] as String] =
            (net[r.data['code'] as String] ?? 0) +
                (r.data['d'] as num).toDouble() -
                (r.data['c'] as num).toDouble();
      }
      return (p, net);
    }

    Future<String> reCode() async =>
        (await db.accountingDao.getAccountByPurpose('retained_earnings'))!.code;

    test('انحدار: حسابات متعددة (إيراد 100.5 + 20.25 ومصروف 60) ⇒ الأسطر نفسها '
        'والأرباح المحتجزة 60.75 دائن', () async {
      final (p, net) = await close(() async {
        await post('1111', '4121', 100.5);
        await post('1111', '4111', 20.25);
        await post('6214', '1111', 60);
      });
      final re = await reCode();
      expect(p.zeroResidual, isTrue, reason: p.describe('220 reg'));
      expect(p.roundingLines, 0);
      expect(net['4121'], 100.5);
      expect(net['4111'], 20.25);
      expect(net['6214'], -60);
      expect(net[re], -60.75);
    });

    test('انحدار: خسارة (إيراد 10 ومصروف 25.5) ⇒ الأرباح المحتجزة 15.5 مدين',
        () async {
      final (p, net) = await close(() async {
        await post('1111', '4121', 10);
        await post('6214', '1111', 25.5);
      });
      expect(p.zeroResidual, isTrue, reason: p.describe('220 loss'));
      expect(net[await reCode()], 15.5);
    });

    test('انحدار: سنة بلا حركة ⇒ لا قيد إقفال', () async {
      final (p, net) = await close(() async {});
      expect(p.entries, isEmpty);
      expect(net, isEmpty);
    });

    test('عدائي: ثلاثة حسابات صافي كلٍّ منها 0.001 ⇒ الأرباح المحتجزة 0.003 '
        'بلا فرق تقريب', () async {
      final (p, net) = await close(() async {
        await post('1111', '4121', 0.001);
        await post('1111', '4111', 0.001);
        await post('1111', '4112', 0.001);
      });
      expect(p.zeroResidual, isTrue, reason: p.describe('220 tiny'));
      expect(p.roundingLines, 0);
      expect(net[await reCode()], -0.003);
    });

    test('عدائي: إيراد 0.001 ومصروف 0.001 ⇒ صافٍ صفر: كل أسطر الإقفال تُقفَل '
        'والأرباح المحتجزة بلا سطر', () async {
      final (p, net) = await close(() async {
        await post('1111', '4121', 0.001);
        await post('6214', '1111', 0.001);
      });
      expect(p.zeroResidual, isTrue, reason: p.describe('220 zero-net'));
      expect(net[await reCode()], isNull);
      expect(net['4121'], 0.001);
      expect(net['6214'], -0.001);
    });
  });
}
