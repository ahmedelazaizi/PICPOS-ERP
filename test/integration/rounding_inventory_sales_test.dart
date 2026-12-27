// ═══════════════════════════════════════════════════════════════════════════
// جرد التقريب (ح-5 الخطوة أ) — مسارات المبيعات: «الباقي صفر قبل الكاتب».
// ═══════════════════════════════════════════════════════════════════════════
//
// المرجع: .agents/qa/rounding_inventory_report.md (الجدول والنتائج).
// كل اختبار يستدعي المولِّد/الـDAO الحقيقي على SQLite في الذاكرة بقيم عدائية
// تولّد باقياً، ثم يقيس من القيد المحفوظ (انظر test/helpers/rounding_inventory_probe.dart):
//   (أ) هل وصلت الأطراف موازَنةً للكاتب (لا سطر rounding_difference)؟
//   (ب) هل نتج سطر على حساب الغرض rounding_difference؟
//   (ج) قيمة الباقي بالوحدات الصغرى.
// المسار الذي ينجح اليوم ⇒ اختبار ملزِم يحرسه؛ والذي يفشل ⇒ اختبار مواصفة
// بالتأكيد الصحيح (باقٍ صفر وبلا سطر) ومعلَّق بـ`skip: 'DEFECT-NNN: …'`.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/purchases_repository_impl.dart';
import 'package:picpos_erp/data/repositories/returns_repository_impl.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';

import '../helpers/grant_sales_flow_permissions.dart';
import '../helpers/rounding_inventory_probe.dart';
import '../helpers/rounding_inventory_stubs.dart';
import '../helpers/shift_drawer_fixture.dart';

/// سطر فاتورة عدائي: (كمية، سعر، ضريبة %، تكلفة وحدة).
typedef L = ({double qty, double price, double tax, double cost});

const _lines3 = <L>[
  (qty: 1.0, price: 1.111, tax: 16.0, cost: 0.7777),
  (qty: 1.0, price: 2.222, tax: 16.0, cost: 1.3333),
  (qty: 0.333, price: 3.001, tax: 16.0, cost: 1.0337),
];

void main() {
  late AppDatabase db;
  late RoundingProbe probe;
  late int warehouseId;
  late int userId;
  final productIds = <int>[];
  var seq = 0;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    probe = RoundingProbe(db);
    final roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'كاشير تقريب', isSystemRole: const Value(false)));
    userId = await db.createUser(
        username: 'rnd_inv', password: 'test123', displayName: 'R', roleId: roleId);
    await grantSalesFlowPermissions(db, roleId);
    await giveTill(db, userId);
    await db.openShift(userId, 0);
    warehouseId = (await db.getDefaultWarehouse())!.id;
    productIds.clear();
    for (var i = 0; i < 3; i++) {
      final id = await db.insertProduct(ProductsCompanion.insert(
        code: 'RND-$i',
        name: 'صنف تقريب $i',
        salePrice: const Value(10),
        costPrice: Value(_lines3[i].cost),
        trackInventory: const Value(true),
        // ثلاثة أنواع ⇒ ثلاث سواقٍ مخزونية منفصلة (1131/1134/1136) تُقرَّب كلٌّ على حدة.
        productType: Value(const ['raw_material', 'finished_goods', 'general'][i]),
      ));
      await db.adjustStock(
          productId: id,
          warehouseId: warehouseId,
          quantity: 500,
          type: 'adjustment',
          unitCost: _lines3[i].cost);
      productIds.add(id);
    }
  });

  tearDown(() => db.close());

  /// يبني فاتورة بأرقام المحرك الفعلي (calculateInvoiceTotals) كما يفعل الكاشير.
  Future<int> createSale(
    List<L> ls, {
    double discountPct = 0,
    double paidFraction = 1,
    double roundingAdjustment = 0,
    bool deferAutoPost = false,
    int? customerId,
  }) async {
    final gross = ls.fold<double>(0, (s, l) => s + FinancialUtils.round(l.qty * l.price));
    final t = FinancialUtils.calculateInvoiceTotals(
      items: [for (final l in ls) (quantity: l.qty, unitPrice: l.price, taxRatePercent: l.tax)],
      globalDiscountAmount: FinancialUtils.round(gross * discountPct / 100),
    );
    final total = t.grandTotal;
    final paid = FinancialUtils.round(total * paidFraction) - roundingAdjustment;
    return db.createSalesInvoice(
      invoiceNumber: 'RND-${++seq}',
      customerId: customerId,
      warehouseId: warehouseId,
      userId: userId,
      subtotal: t.subtotal,
      discount: t.totalDiscount,
      tax: t.totalTax,
      total: total,
      paid: paid,
      roundingAdjustment: roundingAdjustment,
      paymentMethod: paidFraction == 0 ? 'credit' : 'cash',
      deferAutoPost: deferAutoPost,
      items: [
        for (var i = 0; i < ls.length; i++)
          SalesInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: productIds[i],
            quantity: ls[i].qty,
            unitPrice: ls[i].price,
            total: t.lineNets[i],
            costPrice: Value(ls[i].cost),
            taxRate: Value(ls[i].tax),
            taxAmount: Value(t.lineTaxes[i]),
          ),
      ],
    );
  }

  Future<int> customer() => db.insertParty(PartiesCompanion.insert(
      name: 'عميل تقريب ${++seq}', isCustomer: const Value(true), isSupplier: const Value(false)));

  void expectZero(PathProbe p, String label) {
    // ignore: avoid_print
    print(p.describe(label));
    expect(p.zeroResidual, isTrue, reason: p.describe(label));
  }

  const jod = <L>[
    (qty: 1.0, price: 0.333, tax: 16.0, cost: 0.1117),
    (qty: 3.0, price: 0.667, tax: 16.0, cost: 0.2223),
    (qty: 0.5, price: 1.001, tax: 16.0, cost: 0.3337),
  ];

  group('S1 بيع نقدي — DAO autoPostCashSale (createSalesInvoice)', () {
    test('ثلاثة أسطر 1.111/2.222/0.333×3.001 + ضريبة 16% + خصم 7%', () async {
      final p = await probe.run(() => createSale(_lines3, discountPct: 7));
      expectZero(p, 'S1 cash sale 3 lines vat16 disc7');
    });
    test('مبالغ JOD ثلاث خانات 0.333/0.667/1.001 + ضريبة 16% + خصم 7%', () async {
      final p = await probe.run(() => createSale(jod, discountPct: 7));
      expectZero(p, 'S1b cash sale JOD vat16 disc7');
    });
  });

  group('S2 بيع آجل وجزئي — autoPostCreditSale', () {
    test('آجل كامل لعميل (paid=0)', () async {
      final c = await customer();
      final p = await probe.run(
          () => createSale(_lines3, discountPct: 7, paidFraction: 0, customerId: c));
      expectZero(p, 'S2 credit sale');
    });
    test('دفعة جزئية 37% لعميل', () async {
      final c = await customer();
      final p = await probe.run(() =>
          createSale(_lines3, discountPct: 7, paidFraction: 0.37, customerId: c));
      expectZero(p, 'S2b partial payment 37%');
    });
  });

  group('S3 سياسة تقريب النقد (autoPostCashSale يكتب سطراً صريحاً مقصوداً)', () {
    // الفرق الموجب = قُرِّب هبوطاً (مدين). الباقي المُقاس = سطر الحساب + المقدار المقصود.
    for (final step in [0.05, 0.25, 1.0]) {
      test('خطوة $step: المبلغ المقبوض مقرَّب والقيد لا يزيد باقياً', () async {
        final gross = _lines3.fold<double>(
            0, (s, l) => s + FinancialUtils.round(l.qty * l.price));
        final t = FinancialUtils.calculateInvoiceTotals(
          items: [for (final l in _lines3) (quantity: l.qty, unitPrice: l.price, taxRatePercent: l.tax)],
          globalDiscountAmount: FinancialUtils.round(gross * 0.07),
        );
        final rounded = FinancialUtils.round((t.grandTotal / step).round() * step);
        final adj = FinancialUtils.round(t.grandTotal - rounded);
        final p = await probe.run(
            () => createSale(_lines3, discountPct: 7, roundingAdjustment: adj),
            policyAdjMinor: FinancialUtils.toMinorUnits(adj));
        expectZero(p, 'S3 cash policy step=$step adj=$adj');
      });
    }
  });

  /// فرق التقريب المقصود (إجمالي − مقبوض مقرَّب) لخطوة سياسة النقد على `_lines3`+خصم 7%.
  double cashAdjFor(double step) {
    final gross = _lines3.fold<double>(
        0, (s, l) => s + FinancialUtils.round(l.qty * l.price));
    final t = FinancialUtils.calculateInvoiceTotals(
      items: [for (final l in _lines3) (quantity: l.qty, unitPrice: l.price, taxRatePercent: l.tax)],
      globalDiscountAmount: FinancialUtils.round(gross * 0.07),
    );
    final rounded = FinancialUtils.round((t.grandTotal / step).round() * step);
    return FinancialUtils.round(t.grandTotal - rounded);
  }

  group('S3b سياسة تقريب النقد على غرض مستقل cash_rounding (DEFECT-217)', () {
    for (final step in [0.05, 0.25, 1.0]) {
      test('مواصفة DEFECT-217 خطوة $step (DAO): سطر واحد على cash_rounding '
          'وصفر على rounding_difference', () async {
        final adj = cashAdjFor(step);
        expect(adj, isNot(0), reason: 'شرط الاختبار: الخطوة تولّد فرقاً');
        final p = await probe.run(
            () => createSale(_lines3, discountPct: 7, roundingAdjustment: adj),
            policyAdjMinor: FinancialUtils.toMinorUnits(adj));
        // ignore: avoid_print
        print(p.describe('S3b policy line step=$step adj=$adj'));
        expect(p.roundingLines, 0, reason: p.describe('S3b'));
        expect(p.cashRoundingLines, 1, reason: p.describe('S3b'));
        // موجب = قُرِّب هبوطاً ⇒ مدين (صافي الدائن سالب).
        expect(p.cashRoundingNetCreditMinor, -FinancialUtils.toMinorUnits(adj),
            reason: p.describe('S3b'));
        expectZero(p, 'S3b step=$step');
      });
    }

    test('بيع نقدي بفرق 0.024 (خطوة 0.05): السطر على cash_rounding لا rounding_difference',
        () async {
      final p = await probe.run(
          () => createSale(_lines3, discountPct: 7, roundingAdjustment: 0.024),
          policyAdjMinor: 24);
      // ignore: avoid_print
      print(p.describe('S3b policy line'));
      expect(p.roundingLines, 0, reason: p.describe('S3b'));
      expect(p.cashRoundingLines, 1, reason: p.describe('S3b'));
    });

    test('غياب حساب cash_rounding المربوط: لا عودة صامتة إلى rounding_difference',
        () async {
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await (db.delete(db.accountMappings)
            ..where((m) => m.purpose.equals('cash_rounding')))
          .go();
      await (db.delete(db.accounts)..where((a) => a.code.equals('4320'))).go();
      await db.customStatement('PRAGMA foreign_keys = ON');
      expect(await db.getLeafAccountByPurpose('cash_rounding'), isNull,
          reason: 'شرط الاختبار: الحساب غير متاح');
      final p = await probe.run(
          () => createSale(_lines3, discountPct: 7, roundingAdjustment: 0.024),
          policyAdjMinor: 24);
      // ignore: avoid_print
      print(p.describe('S3b missing cash_rounding'));
      expect(p.roundingLines, 0,
          reason: 'لا يُكتب سطر السياسة على rounding_difference بصمت: '
              '${p.describe('S3b missing')}');
      expect(p.cashRoundingLines, 0);
    });

    test('سياسة «بلا تقريب» (فرق 0): لا سطر على أي من الحسابين (DAO)', () async {
      final p = await probe.run(() => createSale(_lines3, discountPct: 7));
      expect(p.roundingLines, 0, reason: p.describe('S3b none'));
      expect(p.cashRoundingLines, 0, reason: p.describe('S3b none'));
      expectZero(p, 'S3b no policy');
    });

    test('انحدار «الناتج العادي»: بيع بسياسة لا تنتج فرقاً = القيد كما قبل '
        '(Dr=Cr=7432)، وبفرق 0.024 المجموع نفسه وسطر واحد زائد', () async {
      final none = await probe.run(() => createSale(_lines3, discountPct: 7));
      final withAdj = await probe.run(
          () => createSale(_lines3, discountPct: 7, roundingAdjustment: 0.024),
          policyAdjMinor: 24);
      // 7432 مقيس على الكود قبل الإصلاح (الفرق وحده في حساب سطر التقريب).
      expect(none.entries.single.debitMinor, 7432, reason: none.describe('none'));
      expect(none.entries.single.creditMinor, 7432, reason: none.describe('none'));
      expect(withAdj.entries.single.debitMinor, 7432,
          reason: withAdj.describe('adj'));
      expect(withAdj.entries.single.creditMinor, 7432,
          reason: withAdj.describe('adj'));
      Future<int> lineCount(PathProbe p) async => (await (db.select(db.journalEntryLines)
                ..where((l) => l.entryId.equals(p.entries.single.id)))
              .get())
          .length;
      expect(await lineCount(withAdj), await lineCount(none) + 1);
    });
  });

  group('S4 مصنع القيود (مسار الكاشير الفعلي) generateSalesAccountingEntry', () {
    Future<PathProbe> factorySale(List<L> ls,
        {double discountPct = 0,
        double roundingAdjustment = 0,
        double paidFraction = 1,
        List<CogsLine>? cogsBreakdown}) async {
      final c = await customer();
      final id = await createSale(ls,
          discountPct: discountPct,
          paidFraction: paidFraction,
          roundingAdjustment: roundingAdjustment,
          customerId: c,
          deferAutoPost: true);
      final inv = await (db.select(db.salesInvoices)..where((s) => s.id.equals(id))).getSingle();
      final items = await db.getSalesInvoiceItems(id);
      final svc = buildRoundingAccountingService(db);
      // كما يمرّرها المنسّق حرفياً (sales_transaction_orchestrator.dart:475): بلا تقريب.
      final remaining = inv.total - inv.paid - roundingAdjustment;
      return probe.run(
        () => svc.journalFactory.generateSalesAccountingEntry(
          invoiceId: id,
          invNumber: inv.invoiceNumber,
          tax: inv.tax,
          paid: inv.paid,
          remaining: remaining,
          invoiceTotal: inv.total,
          salesDiscount: inv.discount,
          roundingAdjustment: roundingAdjustment,
          paymentMethod: paidFraction == 0 ? 'credit' : 'cash',
          deliveryFee: 0,
          items: items,
          customerId: c,
          cogsBreakdown: cogsBreakdown,
        ),
        policyAdjMinor: FinancialUtils.toMinorUnits(roundingAdjustment),
      );
    }

    test('ثلاثة أسطر كسرية + ضريبة 16% + خصم 7% (نقدي)', () async {
      expectZero(await factorySale(_lines3, discountPct: 7), 'S4 factory cash');
    });
    test('JOD ثلاث خانات + ضريبة 16% + خصم 7% (نقدي): بعد إصلاح DEFECT-209 باقٍ '
        'صفر وبلا سطر فرق تقريب والمدين = الدائن', () async {
      final p = await factorySale(jod, discountPct: 7);
      // ignore: avoid_print
      print(p.describe('S4b factory JOD (fixed)'));
      expect(p.posted, isTrue, reason: p.describe('S4b'));
      expect(p.residualMinor, 0, reason: p.describe('S4b'));
      expect(p.roundingLines, 0, reason: p.describe('S4b'));
      expect(p.entries.single.debitMinor, p.entries.single.creditMinor,
          reason: p.describe('S4b'));
    });
    test('JOD ثلاث خانات + ضريبة 16% + خصم 7% (نقدي): الباقي صفر قبل الكاتب',
        () async {
      expectZero(await factorySale(jod, discountPct: 7), 'S4b factory JOD');
    });
    test('آجل بدفعة جزئية 37%', () async {
      expectZero(await factorySale(_lines3, discountPct: 7, paidFraction: 0.37),
          'S4c factory partial');
    });
    test('سياسة تقريب 0.05 مع فرق −0.018: السطر على cash_rounding (دائن 18) '
        'وصفر على rounding_difference', () async {
      final p = await factorySale(_lines3, discountPct: 7, roundingAdjustment: -0.018);
      expectZero(p, 'S4d factory cash policy 0.05');
      expect(p.roundingLines, 0, reason: p.describe('S4d'));
      expect(p.cashRoundingLines, 1, reason: p.describe('S4d'));
      expect(p.cashRoundingNetCreditMinor, 18, reason: p.describe('S4d'));
    });
    for (final step in [0.05, 0.25, 1.0]) {
      test('مواصفة DEFECT-217 خطوة $step (المصنع): سطر واحد على cash_rounding '
          'وصفر على rounding_difference', () async {
        final adj = cashAdjFor(step);
        final p = await factorySale(_lines3, discountPct: 7, roundingAdjustment: adj);
        expectZero(p, 'S4e factory step=$step');
        expect(p.roundingLines, 0, reason: p.describe('S4e'));
        expect(p.cashRoundingLines, 1, reason: p.describe('S4e'));
        expect(p.cashRoundingNetCreditMinor, -FinancialUtils.toMinorUnits(adj),
            reason: p.describe('S4e'));
      });
    }
    test('سياسة «بلا تقريب» (فرق 0) في المصنع: لا سطر على أي من الحسابين', () async {
      final p = await factorySale(_lines3, discountPct: 7);
      expect(p.roundingLines, 0, reason: p.describe('S4f'));
      expect(p.cashRoundingLines, 0, reason: p.describe('S4f'));
      expectZero(p, 'S4f factory no policy');
    });

    // ── ب-1 / DEFECT-209: مدين التكلفة = Σ دوائن المخزون المقرَّبة بالبناء ──
    Future<({int cogsDr, int invCr})> cogsVsInventory(PathProbe p) async {
      final rows = await (db.select(db.journalEntryLines)
            ..where((l) => l.entryId.equals(p.entries.single.id)))
          .get();
      final cogs = (await db.getLeafAccountByPurpose('cogs'))!.id;
      final inv = <int>{
        for (final c in ['1131', '1134', '1136']) (await db.getAccountByCode(c))!.id,
        (await db.getLeafAccountByPurpose('inventory'))!.id,
      };
      var d = 0, c = 0;
      for (final l in rows) {
        if (l.accountId == cogs) d += FinancialUtils.toMinorUnits(l.debit);
        if (inv.contains(l.accountId)) c += FinancialUtils.toMinorUnits(l.credit);
      }
      return (cogsDr: d, invCr: c);
    }

    const hostile = <String, List<L>>{
      'نوع صنف واحد': [(qty: 3.0, price: 0.667, tax: 16.0, cost: 0.3337)],
      'نوعان': [
        (qty: 1.0, price: 1.111, tax: 16.0, cost: 0.1004),
        (qty: 2.0, price: 2.222, tax: 16.0, cost: 0.1002),
      ],
      'ثلاثة أنواع': [
        (qty: 1.5, price: 2.001, tax: 16.0, cost: 0.3336),
        (qty: 0.333, price: 1.001, tax: 16.0, cost: 0.2223),
        (qty: 7.0, price: 0.999, tax: 5.0, cost: 0.0143),
      ],
    };
    for (final e in hostile.entries) {
      test('ب-1 ${e.key}: تكاليف بأكثر من ثلاث خانات ⇒ الأطراف متساوية بالبناء '
          'وبلا rounding_difference', () async {
        final p = await factorySale(e.value, discountPct: 5);
        expectZero(p, 'B1 ${e.key}');
        expect(p.roundingLines, 0, reason: p.describe(e.key));
        expect(p.entries.single.debitMinor, p.entries.single.creditMinor,
            reason: p.describe(e.key));
        final t = await cogsVsInventory(p);
        expect(t.cogsDr, t.invCr, reason: '${e.key} $t');
        expect(t.cogsDr, greaterThan(0));
      });
    }
    test('ب-1 مختلط: ساقا مخزون حسب النوع + تفصيل تصنيع (cogsBreakdown) بكسور عدائية',
        () async {
      final a1131 = (await db.getAccountByCode('1131'))!.id;
      final a1134 = (await db.getAccountByCode('1134'))!.id;
      final p = await factorySale(
        hostile['نوعان']!,
        discountPct: 5,
        cogsBreakdown: [
          CogsLine(rawMaterialId: productIds[0], inventoryAccountId: a1131, totalCost: 0.2004),
          CogsLine(rawMaterialId: productIds[1], inventoryAccountId: a1134, totalCost: 0.3004),
          CogsLine(rawMaterialId: productIds[2], inventoryAccountId: a1131, totalCost: 0.0004),
        ],
      );
      expectZero(p, 'B1 mixed breakdown');
      expect(p.roundingLines, 0, reason: p.describe('mixed'));
      final t = await cogsVsInventory(p);
      expect(t.cogsDr, t.invCr, reason: 'mixed $t');
    });
    test('ب-1 انحدار: تكاليف ≤3 خانات (لا باقٍ) ⇒ القيد كما كان قبل الإصلاح: مدين '
        'التكلفة = تقريب المجموع الخام ودائن كل نوع = تقريب مجموعه الخام', () async {
      const samples = <List<L>>[
        [
          (qty: 4.0, price: 2.5, tax: 16.0, cost: 1.125),
          (qty: 3.0, price: 1.0, tax: 0.0, cost: 0.333),
        ],
        [
          (qty: 10.0, price: 1.999, tax: 16.0, cost: 0.875),
          (qty: 2.0, price: 3.5, tax: 5.0, cost: 2.125),
          (qty: 7.0, price: 0.5, tax: 0.0, cost: 0.141),
        ],
        [
          (qty: 0.5, price: 9.999, tax: 16.0, cost: 3.002),
          (qty: 12.0, price: 0.25, tax: 16.0, cost: 0.007),
        ],
      ];
      for (final s in samples) {
        final p = await factorySale(s, discountPct: 7);
        expectZero(p, 'B1 regression');
        // نموذج ما كان يفعله الكود القديم: مجموع خام واحد للمدين ومجموع خام لكل نوع.
        final raw = [for (final l in s) l.cost * l.qty];
        final oldCogs = FinancialUtils.writerMinorUnits(raw.fold(0.0, (a, b) => a + b));
        const codes = ['1131', '1134', '1136'];
        final rows = await (db.select(db.journalEntryLines)
              ..where((l) => l.entryId.equals(p.entries.single.id)))
            .get();
        final cogs = (await db.getLeafAccountByPurpose('cogs'))!.id;
        expect(
            rows
                .where((l) => l.accountId == cogs)
                .fold<int>(0, (a, l) => a + FinancialUtils.toMinorUnits(l.debit)),
            oldCogs);
        for (var i = 0; i < s.length; i++) {
          final id = (await db.getAccountByCode(codes[i]))!.id;
          expect(
              rows
                  .where((l) => l.accountId == id)
                  .fold<int>(0, (a, l) => a + FinancialUtils.toMinorUnits(l.credit)),
              FinancialUtils.writerMinorUnits(raw[i]),
              reason: 'نوع ${codes[i]}');
        }
      }
    });
  });

  group('S5 المشتريات — createPurchaseInvoice', () {
    Future<PathProbe> purchase({double discount = 0, double paid = 0, int? taxless}) async {
      final s = await db.insertParty(PartiesCompanion.insert(
          name: 'مورد تقريب ${++seq}',
          isCustomer: const Value(false),
          isSupplier: const Value(true)));
      const ls = _lines3;
      return probe.run(() => db.createPurchaseInvoice(
            supplierId: s,
            warehouseId: warehouseId,
            userId: userId,
            paid: paid,
            paymentMethod: paid == 0 ? 'credit' : 'cash',
            discount: discount,
            items: [
              for (var i = 0; i < ls.length; i++)
                PurchaseInvoiceItemsCompanion.insert(
                  invoiceId: 0,
                  productId: productIds[i],
                  quantity: ls[i].qty,
                  unitCost: ls[i].price,
                  total: FinancialUtils.round(ls[i].qty * ls[i].price),
                  taxRate: Value(ls[i].tax),
                  taxAmount: Value(FinancialUtils.calculateTaxAmount(
                      FinancialUtils.round(ls[i].qty * ls[i].price), ls[i].tax)),
                ),
            ],
          ));
    }

    test('آجل: ثلاثة أسطر كسرية + ضريبة 16% + خصم مستند 0.333', () async {
      expectZero(await purchase(discount: 0.333), 'S5 purchase credit disc0.333');
    });
    test('نقدي كامل بلا خصم', () async {
      expectZero(await purchase(paid: 4.0), 'S5b purchase cash');
    });
  });

  group('S7 مرتجع المشتريات — PurchasesRepositoryImpl.processPurchaseReturn', () {
    test('مرتجع كميات كسرية 0.333/0.111 من فاتورة آجلة بضريبة 16%', () async {
      final s = await db.insertParty(PartiesCompanion.insert(
          name: 'مورد S7', isCustomer: const Value(false), isSupplier: const Value(true)));
      final invId = await db.createPurchaseInvoice(
        supplierId: s,
        warehouseId: warehouseId,
        userId: userId,
        paid: 0,
        paymentMethod: 'credit',
        items: [
          for (var i = 0; i < 3; i++)
            PurchaseInvoiceItemsCompanion.insert(
              invoiceId: 0,
              productId: productIds[i],
              quantity: 10,
              unitCost: _lines3[i].price,
              total: FinancialUtils.round(10 * _lines3[i].price),
              taxRate: Value(_lines3[i].tax),
              taxAmount: Value(FinancialUtils.calculateTaxAmount(
                  FinancialUtils.round(10 * _lines3[i].price), _lines3[i].tax)),
            ),
        ],
      );
      final inv = (await db.getPurchaseInvoiceById(invId))!;
      final items = await db.getPurchaseInvoiceItemsWithProduct(invId);
      final repo = PurchasesRepositoryImpl(db, buildRoundingAccountingService(db));
      final p = await probe.run(() async {
        await repo.processPurchaseReturn(
          invoice: inv,
          reason: 'جرد',
          returnItems: [
            for (final it in items)
              PurchaseReturnItem(
                itemId: it.item.id,
                productId: it.item.productId,
                returnQuantity: const [0.333, 0.111, 0.777][productIds.indexOf(it.item.productId)],
                unitCost: it.item.unitCost,
                taxAmount: it.item.taxAmount,
                originalQuantity: it.item.quantity,
                quantityInBase: it.item.quantityInBase,
              ),
          ],
        );
      });
      final ret = p.entries.where((e) => e.referenceType == 'purchase_return');
      expect(ret, isNotEmpty, reason: p.describe('S7'));
      expectZero(p, 'S7 purchase return fractional qty vat16');
    });
  });

  group('S8 مرتجع مبيعات كامل لفاتورة بفرق تقريب نقدي', () {
    test('فاتورة بفرق −0.018 ثم مرتجع كامل: سطر العكس على الحساب نفسه مقصود', () async {
      final id = await createSale(_lines3, discountPct: 7, roundingAdjustment: -0.018);
      final inv = await (db.select(db.salesInvoices)..where((s) => s.id.equals(id))).getSingle();
      final items = await db.getSalesInvoiceItems(id);
      final cache = <int, ProductEntity>{};
      for (final pid in productIds) {
        final r = (await db.getProductById(pid))!;
        cache[pid] = ProductEntity(
            id: r.id, name: r.name, code: r.code, salePrice: r.salePrice,
            costPrice: r.costPrice, currentStock: r.currentStock,
            minStock: r.minStock, trackInventory: r.trackInventory);
      }
      final repo = ReturnsRepositoryImpl(db, buildRoundingAccountingService(db));
      final p = await probe.run(() async {
        await repo.processSalesReturn(
          invoice: inv,
          returnQuantities: {for (final it in items) it.id: it.quantity},
          productCache: cache,
          reason: 'جرد',
          userId: userId,
          userName: 'R',
          isFullReturn: true,
        );
      }, policyAdjMinor: 18);
      // ignore: avoid_print
      print(p.describe('S8 full return'));
      expect(p.entries.where((e) => e.referenceType == 'sales_return'), isNotEmpty,
          reason: p.describe('S8'));
      // سطر العكس مقصود (سياسة تقريب النقد): مدين 0.018 على cash_rounding
      // (نفس غرض سطر البيع، DEFECT-217) وصفر على rounding_difference.
      expectZero(p, 'S8 full return of cash-rounded sale');
      expect(p.cashRoundingLines, 1, reason: p.describe('S8'));
      expect(p.cashRoundingNetCreditMinor, -18, reason: p.describe('S8'));
      expect(p.roundingLines, 0, reason: p.describe('S8'));
    });

    test('DEFECT-217: البيع ومرتجعه الكامل يكتبان على cash_rounding وحده '
        'ويلغي أحدهما الآخر (صافٍ صفر، وصفر على rounding_difference)', () async {
      final cache = <int, ProductEntity>{};
      for (final pid in productIds) {
        final r = (await db.getProductById(pid))!;
        cache[pid] = ProductEntity(
            id: r.id, name: r.name, code: r.code, salePrice: r.salePrice,
            costPrice: r.costPrice, currentStock: r.currentStock,
            minStock: r.minStock, trackInventory: r.trackInventory);
      }
      final repo = ReturnsRepositoryImpl(db, buildRoundingAccountingService(db));
      final p = await probe.run(() async {
        final id = await createSale(_lines3, discountPct: 7, roundingAdjustment: 0.024);
        final inv = await (db.select(db.salesInvoices)..where((s) => s.id.equals(id))).getSingle();
        final items = await db.getSalesInvoiceItems(id);
        await repo.processSalesReturn(
          invoice: inv,
          returnQuantities: {for (final it in items) it.id: it.quantity},
          productCache: cache,
          reason: 'جرد',
          userId: userId,
          userName: 'R',
          isFullReturn: true,
        );
      });
      // ignore: avoid_print
      print(p.describe('S8b sale + full return'));
      expect(p.entries.map((e) => e.referenceType), containsAll(['sale', 'sales_return']),
          reason: p.describe('S8b'));
      expect(p.cashRoundingLines, 2, reason: p.describe('S8b'));
      expect(p.cashRoundingNetCreditMinor, 0, reason: p.describe('S8b'));
      expect(p.roundingLines, 0, reason: p.describe('S8b'));
      // قيدان كلٌّ بسطر تقريب مقصود (صافيهما صفر) ⇒ لا باقي؛ ولا يصلح
      // expectZero هنا لأنه يعدّ سطر القيد الواحد باقياً حين policyAdjMinor=0.
      expect(p.posted, isTrue, reason: p.describe('S8b'));
      expect(p.residualMinor, 0, reason: p.describe('S8b'));
    });

    test('DEFECT-217: مرتجع كامل لبيع بلا فرق تقريب لا يكتب أي سطر تقريب', () async {
      final id = await createSale(_lines3, discountPct: 7);
      final inv = await (db.select(db.salesInvoices)..where((s) => s.id.equals(id))).getSingle();
      final items = await db.getSalesInvoiceItems(id);
      final cache = <int, ProductEntity>{};
      for (final pid in productIds) {
        final r = (await db.getProductById(pid))!;
        cache[pid] = ProductEntity(
            id: r.id, name: r.name, code: r.code, salePrice: r.salePrice,
            costPrice: r.costPrice, currentStock: r.currentStock,
            minStock: r.minStock, trackInventory: r.trackInventory);
      }
      final repo = ReturnsRepositoryImpl(db, buildRoundingAccountingService(db));
      final p = await probe.run(() async {
        await repo.processSalesReturn(
          invoice: inv,
          returnQuantities: {for (final it in items) it.id: it.quantity},
          productCache: cache,
          reason: 'جرد',
          userId: userId,
          userName: 'R',
          isFullReturn: true,
        );
      });
      expect(p.entries.where((e) => e.referenceType == 'sales_return'), isNotEmpty,
          reason: p.describe('S8c'));
      expect(p.cashRoundingLines, 0, reason: p.describe('S8c'));
      expect(p.roundingLines, 0, reason: p.describe('S8c'));
    });
  });

  group('S6 مرتجع المبيعات — ReturnsRepositoryImpl.processSalesReturn', () {
    test('مرتجع سطر كسري (0.333×3.001+16%) من فاتورة بخصم 7%', () async {
      final uid = userId;
      final id = await createSale(_lines3, discountPct: 7);
      final inv = await (db.select(db.salesInvoices)..where((s) => s.id.equals(id))).getSingle();
      final items = await db.getSalesInvoiceItems(id);
      final cache = <int, ProductEntity>{};
      for (final pid in productIds) {
        final r = (await db.getProductById(pid))!;
        cache[pid] = ProductEntity(
            id: r.id, name: r.name, code: r.code, salePrice: r.salePrice,
            costPrice: r.costPrice, currentStock: r.currentStock,
            minStock: r.minStock, trackInventory: r.trackInventory);
      }
      final repo = ReturnsRepositoryImpl(db, buildRoundingAccountingService(db));
      final p = await probe.run(() async {
        await repo.processSalesReturn(
          invoice: inv,
          returnQuantities: {items[2].id: 0.111},
          productCache: cache,
          reason: 'جرد',
          userId: uid,
          userName: 'R',
        );
      });
      final ret = p.entries.where((e) => e.referenceType == 'sales_return').toList();
      // ignore: avoid_print
      print(p.describe('S6 sales return partial'));
      expect(ret, isNotEmpty, reason: p.describe('S6'));
      expectZero(p, 'S6 sales return partial');
    });
  });
}
