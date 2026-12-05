// ═══════════════════════════════════════════════════════════════════════════
// جرد التقريب (ح-5 الخطوة أ) — السندات والمصروفات والإهلاك والتكلفة المحمَّلة
// والجدولة المؤجلة وتوزيع المصروف: «الباقي صفر قبل الكاتب».
// ═══════════════════════════════════════════════════════════════════════════
//
// المرجع: .agents/qa/rounding_inventory_report.md. انظر ترويسة
// rounding_inventory_sales_test.dart لطريقة القياس. المدخلات هنا تمرّر للكاتب
// مبالغ بكسور أبعد من ثلاث خانات (كما تفعل المولِّدات التي تضرب بنسبة أو تقسم).
// لكل مسار فاشل اختباران: «الوضع الحالي» ملزِم يثبّت القياس، و«المواصفة»
// متخطّاة بسبب DEFECT-NNN وتؤكد الصحيح (الباقي صفر).
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/domain/models/expense_allocation.dart';

import '../helpers/rounding_inventory_probe.dart';
import '../scenarios/scenario_world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ScenarioWorld world;
  late AppDatabase db;
  late RoundingProbe probe;

  setUp(() async {
    world = await ScenarioWorld.create();
    db = world.db;
    probe = RoundingProbe(db);
  });
  tearDown(() async => world.dispose());

  void expectZero(PathProbe p, String label) {
    // ignore: avoid_print
    print(p.describe(label));
    expect(p.zeroResidual, isTrue, reason: p.describe(label));
  }

  // ── مشاهد قابلة لإعادة الاستخدام (الحالي + المواصفة يشغّلان المشهد نفسه) ──
  Future<PathProbe> receipt(double amount, double discount) async {
    final c = await world.addCustomer('عميل ${DateTime.now().microsecondsSinceEpoch}');
    return probe.run(() => db.createReceiptVoucher(
          amount: amount,
          discount: discount,
          category: 'customers',
          partyId: c,
          safeId: world.cashSafeId,
          userId: world.userId,
        ));
  }

  Future<PathProbe> payment(double amount, double discount) async {
    final s = await world.addSupplier('مورد ${DateTime.now().microsecondsSinceEpoch}');
    return probe.run(() => db.createPaymentVoucher(
          amount: amount,
          discount: discount,
          category: 'suppliers',
          partyId: s,
          safeId: world.cashSafeId,
          userId: world.userId,
        ));
  }

  Future<PathProbe> transferVoucher(double amount, double discount) async {
    final cash = (await db.getAccountByCode('1111'))!;
    final exp = (await db.getAccountByCode('6214'))!;
    return probe.run(() => db.createAccountTransferVoucher(
          isReceipt: false,
          amount: amount,
          discount: discount,
          treasuryAccountId: cash.id,
          beneficiaryAccountId: exp.id,
          category: 'expense',
          userId: world.userId,
        ));
  }

  group('V1 سندات القبض والصرف (treasury_voucher_dao): مبلغ + خصم + إجمالي خام', () {
    test('مراجع سليمة: قبض 333.333 + خصم 11.111 وصرف 100.0004 + 7% خام', () async {
      expectZero(await receipt(333.333, 11.111), 'V1 receipt clean 3dp');
      expectZero(await payment(100.0004, 100.0004 * 0.07), 'V1 payment 7% raw');
    });
    test('بعد إصلاح DEFECT-210: قبض 0.3334 + خصم 0.3334 ⇒ باقٍ صفر وبلا سطر فرق '
        'تقريب والإجمالي 0.666', () async {
      final p = await receipt(0.3334, 0.3334);
      // ignore: avoid_print
      print(p.describe('V1 receipt fixed'));
      expect(p.posted, isTrue);
      expect(p.residualMinor, 0, reason: p.describe('V1'));
      expect(p.roundingLines, 0, reason: p.describe('V1'));
      expect(p.entries.single.debitMinor, 666, reason: p.describe('V1'));
      expect(p.entries.single.creditMinor, 666, reason: p.describe('V1'));
    });
    test('بعد إصلاح DEFECT-210: صرف 0.3334 + خصم 0.3334 ⇒ باقٍ صفر وبلا سطر فرق '
        'تقريب والإجمالي 0.666', () async {
      final p = await payment(0.3334, 0.3334);
      // ignore: avoid_print
      print(p.describe('V1 payment fixed'));
      expect(p.posted, isTrue);
      expect(p.residualMinor, 0, reason: p.describe('V1e'));
      expect(p.roundingLines, 0, reason: p.describe('V1e'));
      expect(p.entries.single.debitMinor, 666, reason: p.describe('V1e'));
      expect(p.entries.single.creditMinor, 666, reason: p.describe('V1e'));
    });
    test('المواصفة: قبض 0.3334 + خصم 0.3334 ⇒ الباقي صفر قبل الكاتب', () async {
      expectZero(await receipt(0.3334, 0.3334), 'V1 receipt spec');
    });
    test('بعد إصلاح DEFECT-211: سند تحويل بين حسابين 0.3334 + 0.3334 ⇒ باقٍ صفر '
        'وبلا سطر فرق تقريب والإجمالي 0.666', () async {
      final p = await transferVoucher(0.3334, 0.3334);
      // ignore: avoid_print
      print(p.describe('V1d transfer fixed'));
      expect(p.posted, isTrue);
      expect(p.residualMinor, 0, reason: p.describe('V1d'));
      expect(p.roundingLines, 0, reason: p.describe('V1d'));
      expect(p.entries.single.debitMinor, 666, reason: p.describe('V1d'));
      expect(p.entries.single.creditMinor, 666, reason: p.describe('V1d'));
    });
    test('المواصفة: سند تحويل بين حسابين ⇒ الباقي صفر قبل الكاتب', () async {
      expectZero(await transferVoucher(0.3334, 0.3334), 'V1d transfer spec');
    });
  });

  group('V2 المصروف التشغيلي (recordAndPostOperationalExpense)', () {
    test('مبلغ خام 1.0003 نقدي: طرفان من مبلغ واحد ⇒ متوازن بالبناء', () async {
      final cat = await db.createExpenseCategory(name: 'فئة V2');
      final p = await probe.run(() => db.recordAndPostOperationalExpense(
            categoryId: cat,
            amount: 1.0003,
            expenseDate: DateTime.now(),
            description: 'مصروف V2',
            expenseAccountCode: '6214',
            userId: world.userId,
          ));
      expectZero(p, 'V2 op expense raw 1.0003');
    });
  });

  group('V3 الإهلاك الشهري (runMonthlyDepreciation): 1000 على 36 شهراً', () {
    Future<({PathProbe p, int registerMinor, int ledgerMinor})> run12() async {
      final asset = (await db.getAccountByCode('1213'))!;
      final acc = (await db.getAccountByCode('1219'))!;
      final cat = await db.createAssetCategory(
        name: 'فئة V3',
        defaultUsefulLife: 3,
        defaultDepreciationMethod: 'straight_line',
        accountId: asset.id,
        depreciationAccountId: acc.id,
      );
      final id = await db.createFixedAsset(
        code: 'V3-A',
        name: 'أصل V3',
        categoryId: cat,
        purchasePrice: 1000,
        purchaseDate: DateTime(2026, 1, 1),
        usefulLifeYears: 3,
      );
      final p = await probe.run(() async {
        for (var m = 1; m <= 12; m++) {
          await db.runMonthlyDepreciation(DateTime(2026, m, 28));
        }
      });
      final a = (await db.getFixedAssetById(id))!;
      final ledger = await db.customSelect(
        'SELECT COALESCE(SUM(l.credit),0) c FROM journal_entry_lines l '
        "JOIN journal_entries e ON e.id=l.entry_id WHERE l.account_id=? "
        "AND e.reference_type='asset_depreciation'",
        variables: [Variable.withInt(acc.id)],
      ).getSingle();
      return (
        p: p,
        registerMinor: FinancialUtils.toMinorUnits(a.accumulatedDepreciation),
        ledgerMinor:
            FinancialUtils.toMinorUnits((ledger.data['c'] as num).toDouble()),
      );
    }

    test('قيود الإهلاك الاثنا عشر متوازنة بلا باقٍ (طرفان من مبلغ واحد)', () async {
      final r = await run12();
      expectZero(r.p, 'V3 depreciation 1000/36 × 12');
      expect(r.p.entries, hasLength(12));
    });
    test('الوضع الحالي: سجل الأصل 333.333 مقابل الأستاذ 333.336 (فجوة 3 وحدات)',
        () async {
      final r = await run12();
      // ignore: avoid_print
      print('[ROUNDING-INV] V3 registerMinor=${r.registerMinor} '
          'ledgerMinor=${r.ledgerMinor}');
      expect(r.ledgerMinor - r.registerMinor, 3,
          reason: 'الأستاذ يقيّد 27.778 والسجل يخزّن 27.7777… خاماً');
    });
    test('المواصفة: مجمّع إهلاك السجل = مجموع ما قُيّد في الأستاذ بالضبط',
        () async {
      final r = await run12();
      expect(r.registerMinor, r.ledgerMinor);
    },
        skip: 'DEFECT-212: الإهلاك (fixed_assets_dao_ext.dart:471-533): فجوة 3 '
            'وحدات صغرى بعد 12 شهراً بين سجل الأصل (27.7777… خاماً) والأستاذ '
            '(27.778 مقرَّباً) مع أصل 1000 على 3 سنوات');
  });

  group('V4 الجدولة المؤجلة (processDueRecognitions): 100 على 3 فترات', () {
    Future<({PathProbe p, int postedFlags, int distinctJe})> run() async {
      final src = (await db.getAccountByCode('1213'))!;
      final dst = (await db.getAccountByCode('1219'))!;
      await db.createDeferredSchedule(
        type: 'prepaid_expense',
        description: 'جدولة V4',
        totalAmount: 100,
        sourceAccountId: src.id,
        targetAccountId: dst.id,
        startDate: DateTime.now().subtract(const Duration(days: 90)),
        endDate: DateTime.now(),
        totalPeriods: 3,
      );
      final p = await probe.run(() async {
        await db.processDueRecognitions(
            asOfDate: DateTime.now().add(const Duration(days: 400)));
      });
      final rows = await db
          .customSelect('SELECT is_posted, journal_entry_id FROM deferred_entries')
          .get();
      return (
        p: p,
        postedFlags: rows.where((r) => (r.data['is_posted'] as int) == 1).length,
        distinctJe: rows.map((r) => r.data['journal_entry_id']).toSet().length,
      );
    }

    test('كل قيد متوازن بلا باقٍ (طرفان من مبلغ واحد)', () async {
      final r = await run();
      expect(r.p.error, isNull);
      expect(r.p.roundingLines, 0);
    });
    test('الوضع الحالي: 3 فترات «مرحَّلة» لكن قيداً واحداً 33.333 في الأستاذ',
        () async {
      final r = await run();
      final glMinor = r.p.entries.fold<int>(0, (s, e) => s + e.debitMinor);
      // ignore: avoid_print
      print('[ROUNDING-INV] V4 posted=${r.postedFlags} distinctJe=${r.distinctJe} '
          'entries=${r.p.entries.length} glMinor=$glMinor ${r.p.describe("V4")}');
      expect(r.postedFlags, 3);
      expect(r.p.entries, hasLength(1),
          reason: 'حارس منع التكرار يعيد القيد الأول للفترتين 2 و3');
      expect(glMinor, 33333);
    });
    test('المواصفة: مجموع المعترَف به في الأستاذ = 100.000 بالضبط', () async {
      final r = await run();
      final glMinor = r.p.entries.fold<int>(0, (s, e) => s + e.debitMinor);
      expect(glMinor, 100000);
    },
        skip: 'DEFECT-213: الجدولة المؤجلة (deferred_schedule_dao.dart:43,104-133): '
            'المعترَف به في الأستاذ 33.333 (33333 وحدة صغرى) من 100.000 مع '
            '100 على 3 فترات: الفترتان 2 و3 تُوسمان «مرحَّلتين» بلا قيد '
            '(حارس التكرار) والمتبقي 0.001 لا يُرحَّل');
  });

  group('V6 التكلفة المحمَّلة (landed_cost_dao): توزيع 100.001 على ثلاثة بنود', () {
    Future<({PathProbe p, int allocMinor})> run() async {
      final s = await world.addSupplier('مورد V6');
      final pids = <int>[];
      for (var i = 0; i < 3; i++) {
        pids.add(await db.insertProduct(ProductsCompanion.insert(
            code: 'V6-$i',
            name: 'صنف V6 $i',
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
          for (var i = 0; i < 3; i++)
            PurchaseInvoiceItemsCompanion.insert(
                invoiceId: 0,
                productId: pids[i],
                quantity: 1.0 + i,
                unitCost: 3.333 + i,
                total: FinancialUtils.round((1.0 + i) * (3.333 + i))),
        ],
      );
      final sheet = await db.createLandedCostSheet(
          purchaseInvoiceId: inv, sheetNumber: 'LC-V6');
      await db.addLandedCostItem(
          sheetId: sheet,
          costType: 'freight',
          description: 'شحن',
          amount: 100.001,
          supplierPartyId: s);
      final allocs = await db.calculateAllocations(sheet);
      final p = await probe.run(() => db.applyLandedCost(sheet));
      return (
        p: p,
        allocMinor: allocs.fold<int>(
            0, (t, a) => t + FinancialUtils.toMinorUnits(a.allocatedAmount)),
      );
    }

    test('قيد التطبيق متوازن بلا باقٍ (مدين وسواقٍ دائنة من مجموع واحد)', () async {
      final r = await run();
      expectZero(r.p, 'V6 landed apply');
    });
    test('الوضع الحالي: Σ التوزيع 100.000 من 100.001 (وحدة صغرى مفقودة)', () async {
      final r = await run();
      // ignore: avoid_print
      print('[ROUNDING-INV] V6 allocations sumMinor=${r.allocMinor} of 100001');
      expect(r.allocMinor, 100000);
    });
    test('المواصفة: Σ التوزيع = إجمالي الورقة 100.001 بالضبط', () async {
      final r = await run();
      expect(r.allocMinor, 100001);
    },
        skip: 'DEFECT-214: التكلفة المحمَّلة (landed_cost_dao.dart:207-218): '
            'Σ التوزيع 100000 من 100001 وحدة صغرى (وحدة صغرى واحدة) مع 100.001 '
            'على ثلاثة بنود: التوزيع بخانتين ثابتتين لا بدقة العملة');
  });

  group('V5 توزيع المصروف على الأصناف (allocateExpense)', () {
    int sumMinor() {
      final r = allocateExpense(
        expenseAmount: 1000.001,
        quantities: {1: 1, 2: 1, 3: 1},
        basis: AllocationBasis.fullAmount,
      );
      return FinancialUtils.toMinorUnits(r.allocated);
    }

    test('الوضع الحالي: Σ التوزيع 1000.000 من 1000.001', () {
      // ignore: avoid_print
      print('[ROUNDING-INV] V5 allocateExpense sumMinor=${sumMinor()} of 1000001');
      expect(sumMinor(), 1000000);
    });
    test('المواصفة: Σ التوزيع = المصروف بدقة العملة', () {
      expect(sumMinor(), 1000001);
    },
        skip: 'DEFECT-215: توزيع المصروف (expense_allocation.dart:81,114-130): '
            'Σ التوزيع 1000000 من 1000001 وحدة صغرى (وحدة صغرى واحدة) مع '
            '1000.001 على ثلاثة أصناف بكميات 1/1/1: التقريب بخانتين');
  });
}
