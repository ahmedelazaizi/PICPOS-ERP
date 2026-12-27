// ═══════════════════════════════════════════════════════════════════════════
// «اكتمال الضريبة — الجزء 1»: نسبةُ الضريبة على مستوى سطر الفاتورة.
// ═══════════════════════════════════════════════════════════════════════════
//
// مسارات حقيقيّة على SQLite في الذاكرة:
//   • مبيعات: الخريطةُ نفسُها التي يكتبها `PicPosInvoiceLine.toSaveMap` تُحوَّل
//     كما تحوّلها `_saveInvoice` إلى `CartItemEntity` ثمّ `completeSalesTransaction`.
//   • مشتريات: الخريطةُ نفسُها تُحوَّل كما يحوّلها `_handleSavePurchaseSimple`
//     إلى بنود `createPurchaseInvoice` ثمّ التعديل.
//
// المقيس: النسبةُ المحفوظةُ على السطر لا نسبةُ الصنف؛ إجماليُّ الشاشة = المحفوظ؛
// القيدُ متوازنٌ بالبناء (بلا باقٍ ولا سطرِ rounding_difference) لمزيج 0/4/16؛
// المرتجعُ يحمل نسبةَ السطر؛ والتدقيقُ يكتب المخالفةَ ولا يكتب نسبةَ صنفٍ جديد.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/tax/line_tax_rate_override.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/repositories/activity_log_repository_impl.dart';
import 'package:picpos_erp/data/repositories/drift_product_repository.dart';
import 'package:picpos_erp/data/repositories/returns_repository_impl.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/services/line_tax_rate_audit.dart';

import '../helpers/grant_sales_flow_permissions.dart';
import '../helpers/rounding_inventory_probe.dart';
import '../helpers/rounding_inventory_stubs.dart';
import '../helpers/shift_drawer_fixture.dart';

const _companyRate = 16.0;

void main() {
  late AppDatabase db;
  late SalesTransactionOrchestrator orch;
  late ReturnsRepositoryImpl returns;
  late RoundingProbe probe;
  late int userId;
  late int warehouseId;
  late int customerId;
  late int supplierId;
  final pid = <String, int>{};

  Future<int> product(String code, double rate) async {
    final id = await db.insertProduct(ProductsCompanion.insert(
      code: code,
      name: 'صنف $code',
      salePrice: const Value(10),
      costPrice: const Value(6),
      taxRate: Value(rate),
      trackInventory: const Value(true),
    ));
    await db.adjustStock(
      productId: id,
      warehouseId: warehouseId,
      quantity: 1000,
      type: 'adjustment',
      unitCost: 6,
    );
    return id;
  }

  setUp(() async {
    SyncInterceptor.instance = null;
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    final svc = buildRoundingAccountingService(db);
    orch = SalesTransactionOrchestrator(db, svc);
    returns = ReturnsRepositoryImpl(db, svc);
    probe = RoundingProbe(db);
    final roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'cashier', isSystemRole: const Value(false)));
    await grantSalesFlowPermissions(db, roleId);
    userId = await db.createUser(
        username: 'ltr', password: 'pw123456', displayName: 'LTR', roleId: roleId);
    warehouseId = (await db.getDefaultWarehouse())!.id;
    customerId = await db.into(db.parties).insert(PartiesCompanion.insert(
        name: 'عميل', isCustomer: const Value(true)));
    supplierId = await db.into(db.parties).insert(PartiesCompanion.insert(
        name: 'مورد', isSupplier: const Value(true)));
    await giveTill(db, userId);
    await db.openShift(userId, 0);
    for (final c in ['A', 'B', 'C']) {
      pid[c] = await product('LTR-$c', 16); // كلُّها 16% على الصنف
    }
  });

  tearDown(() async {
    SyncInterceptor.instance = null;
    await db.close();
  });

  // مزيجُ نسبٍ في فاتورةٍ واحدة: A = 0 (حبّةٌ مُطفأة) · B = 4 · C = 16 (الافتراضيّ)،
  // بكسورٍ عدائيّةٍ تولّد باقياً لو حُسبت الضريبةُ مجموعاً خاماً.
  List<PicPosInvoiceLine> mixedLines() => [
        PicPosInvoiceLine(
            productId: pid['A']!,
            productName: 'صنف LTR-A',
            quantity: 3,
            unitPrice: 0.667,
            taxRate: 0,
            taxEnabled: false),
        PicPosInvoiceLine(
            productId: pid['B']!,
            productName: 'صنف LTR-B',
            quantity: 0.5,
            unitPrice: 1.001,
            taxRate: 4,
            taxEnabled: true),
        PicPosInvoiceLine(
            productId: pid['C']!,
            productName: 'صنف LTR-C',
            quantity: 1,
            unitPrice: 0.333,
            taxRate: 16,
            taxEnabled: true),
      ];

  Future<SaleResult> saveSales(List<PicPosInvoiceLine> lines,
      PicPosInvoiceTotals t) {
    final maps = [for (final l in lines) l.toSaveMap(PicPosInvoiceKind.sales)];
    return orch.completeSalesTransaction(SaleRequest(
      items: [
        for (final m in maps)
          CartItemEntity(
            productId: m['productId'] as int,
            productName: m['productName'] as String,
            productCode: 'c',
            quantity: m['quantity'] as double,
            unitPrice: m['unitPrice'] as double,
            taxRate: m['taxRate'] as double,
            taxAmount: m['taxAmount'] as double,
            taxExempt: m['taxEnabled'] == false, // كما في `_saveInvoice`
          ),
      ],
      customerId: customerId,
      warehouseId: warehouseId,
      userId: userId,
      paymentMethod: 'credit',
      paidAmount: 0,
      taxEnabled: t.tax > 0,
      taxPercent: _companyRate,
    ));
  }

  PicPosInvoiceTotals totalsOf(List<PicPosInvoiceLine> l, PicPosInvoiceKind k) =>
      PicPosInvoiceTotals.from(l, kind: k);

  test('مبيعات: النسبةُ المحفوظةُ نسبةُ السطر لا الصنف، والإجماليُّ = المعروض، '
      'والقيدُ متوازنٌ بلا باقٍ', () async {
    final lines = mixedLines();
    final t = totalsOf(lines, PicPosInvoiceKind.sales);
    late SaleResult r;
    final p = await probe.run(() async => r = await saveSales(lines, t));
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    expect(p.zeroResidual, isTrue, reason: p.describe('sales mix 0/4/16'));
    expect(p.roundingLines, 0, reason: p.describe('sales mix'));
    for (final e in p.entries) {
      expect(e.debitMinor, e.creditMinor, reason: p.describe('sales mix'));
    }

    final inv = await (db.select(db.salesInvoices)
          ..where((s) => s.id.equals(r.invoiceId!)))
        .getSingle();
    expect(inv.tax, closeTo(t.tax, 0.0005));
    expect(inv.total, closeTo(t.net, 0.0005));

    final saved = {
      for (final i in await db.getSalesInvoiceItems(inv.id)) i.productId: i
    };
    expect(saved[pid['A']]!.taxRate, 0, reason: 'سطرٌ مُطفأ = معفىً لا 16');
    expect(saved[pid['A']]!.taxAmount, 0);
    expect(saved[pid['B']]!.taxRate, 4, reason: 'نسبةُ السطر لا نسبةُ الصنف 16');
    expect(saved[pid['C']]!.taxRate, 16);
    // والصنفُ نفسُه لم يُمَسّ: التعديلُ استثناءٌ على السطر وحده.
    expect((await db.getProductById(pid['B']!))!.taxRate, 16);

    // «إعادةُ الفتح»: ما يقرؤه مسارُ التعديل هو نسبةُ السطر المخزَّنة.
    final reopened = await db.getSalesInvoiceItems(inv.id);
    expect(reopened.firstWhere((i) => i.productId == pid['B']).taxRate, 4);
  });

  test('مرتجع المبيعات يحمل نسبةَ السطر: ضريبةُ المخرجات تنعكس كاملةً '
      'والقيدُ متوازن', () async {
    final lines = mixedLines();
    final t = totalsOf(lines, PicPosInvoiceKind.sales);
    final r = await saveSales(lines, t);
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    final inv = await (db.select(db.salesInvoices)
          ..where((s) => s.id.equals(r.invoiceId!)))
        .getSingle();
    final items = await db.getSalesInvoiceItems(inv.id);

    final p = await probe.run(() async {
      final ok = await returns.processSalesReturn(
        invoice: inv,
        returnQuantities: {for (final i in items) i.id: i.quantity},
        productCache: {
          for (final p in await DriftProductRepository(db)
              .getProductsByIds(pid.values.toList()))
            p.id: p,
        },
        userId: userId,
        userName: 'LTR',
        isFullReturn: true,
      );
      expect(ok, isTrue);
    });
    expect(p.posted, isTrue, reason: p.describe('sales return'));
    for (final e in p.entries) {
      expect(e.debitMinor, e.creditMinor, reason: p.describe('sales return'));
    }
    expect(p.roundingLines, 0, reason: p.describe('sales return'));

    final vat = await db.getAccountByCode('2121');
    var net = 0.0;
    for (final e in p.entries) {
      for (final l in await (db.select(db.journalEntryLines)
            ..where((x) => x.entryId.equals(e.id)))
          .get()) {
        if (l.accountId == vat!.id) net += l.debit - l.credit;
      }
    }
    expect(net, closeTo(t.tax, 0.002),
        reason: 'المرتجعُ يعكس ضريبةَ السطر (0 و4 و16) لا ضريبةَ الصنف');
  });

  Future<int> savePurchase(List<PicPosInvoiceLine> lines) async {
    final maps = [for (final l in lines) l.toSaveMap(PicPosInvoiceKind.purchase)];
    return db.createPurchaseInvoice(
      supplierId: supplierId,
      warehouseId: warehouseId,
      paid: 0,
      paymentMethod: 'credit',
      items: [
        for (final m in maps)
          PurchaseInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: m['productId'] as int,
            quantity: m['quantity'] as double,
            unitCost: m['unitCost'] as double,
            taxRate: Value((m['taxRate'] as num).toDouble()),
            taxAmount: Value((m['taxAmount'] as num).toDouble()),
            discount: Value((m['discount'] as num?)?.toDouble() ?? 0),
            total: (m['quantity'] as double) * (m['unitCost'] as double),
          ),
      ],
    );
  }

  test('مشتريات: مزيجُ 0/4/16 يُحفَظ بنسب الأسطر والقيدُ متوازنٌ بلا باقٍ',
      () async {
    final lines = mixedLines();
    final t = totalsOf(lines, PicPosInvoiceKind.purchase);
    late int id;
    final p = await probe.run(() async => id = await savePurchase(lines));
    expect(p.zeroResidual, isTrue, reason: p.describe('purchase mix 0/4/16'));
    expect(p.roundingLines, 0, reason: p.describe('purchase mix'));
    for (final e in p.entries) {
      expect(e.debitMinor, e.creditMinor, reason: p.describe('purchase mix'));
    }

    final h = (await db.getPurchaseInvoiceById(id))!;
    expect(h.tax, closeTo(t.tax, 0.0005));
    expect(h.total, closeTo(t.net, 0.0005));
    final stored = {
      for (final i in await (db.select(db.purchaseInvoiceItems)
            ..where((x) => x.invoiceId.equals(id)))
          .get())
        i.productId: i
    };
    expect(stored[pid['A']]!.taxRate, 0);
    expect(stored[pid['A']]!.taxAmount, 0);
    expect(stored[pid['B']]!.taxRate, 4);
    expect(stored[pid['C']]!.taxRate, 16);
    expect((await db.getProductById(pid['B']!))!.taxRate, 16);

    // إعادةُ الفتح كما يبنيها `_initialFromInvoice` (نسبةُ السطر + الحبّةُ بالمبلغ)
    // ثمّ حفظٌ بلا لمسٍ ⇒ الأرقامُ نفسُها والنسبُ نفسُها.
    final reopened = [
      for (final i in stored.values)
        PicPosInvoiceLine(
          productId: i.productId,
          productName: 'x',
          quantity: i.quantity,
          unitPrice: i.unitCost,
          taxRate: i.taxRate,
          taxEnabled: i.taxAmount > 0,
        )
    ];
    final tt = totalsOf(reopened, PicPosInvoiceKind.purchase);
    // فرقُ ملّيمٍ واحدٍ مقبول: المخزَّنُ موازَنٌ بالبناء (الباقي على سطرٍ واحد)
    // بينما إعادةُ الفتح تحسب ضريبةَ كلّ سطرٍ من نسبته (DEFECT-TL-8، قائمٌ قبل هذا العمل).
    expect(tt.tax, closeTo(h.tax, 0.0015));
    expect(tt.net, closeTo(h.total, 0.0015));
    await db.updatePurchaseInvoice(
      invoiceId: id,
      supplierId: supplierId,
      warehouseId: warehouseId,
      paid: 0,
      paymentMethod: 'credit',
      userId: (await db
              .customSelect("SELECT id FROM users WHERE username = 'admin' LIMIT 1")
              .getSingle())
          .read<int>('id'),
      items: [
        for (final l in reopened)
          () {
            final m = l.toSaveMap(PicPosInvoiceKind.purchase);
            return PurchaseInvoiceItemsCompanion.insert(
              invoiceId: 0,
              productId: l.productId,
              quantity: l.quantity,
              unitCost: l.unitPrice,
              taxRate: Value((m['taxRate'] as num).toDouble()),
              taxAmount: Value((m['taxAmount'] as num).toDouble()),
              total: l.quantity * l.unitPrice,
            );
          }(),
      ],
    );
    final h2 = (await db.getPurchaseInvoiceById(id))!;
    expect(h2.tax, closeTo(h.tax, 0.0015));
    expect(h2.total, closeTo(h.total, 0.0015));
    final again = {
      for (final i in await (db.select(db.purchaseInvoiceItems)
            ..where((x) => x.invoiceId.equals(id)))
          .get())
        i.productId: i.taxRate
    };
    expect(again[pid['B']], 4, reason: 'التعديلُ يحفظ نسبةَ السطر لا نسبةَ الصنف');
    expect(again[pid['A']], 0);
  });

  test('انحدار: فاتورةٌ بنسب الأصناف الافتراضيّة تعطي الناتجَ نفسَه تماماً '
      '(الحقلُ الجديدُ لا يغيّر شيئاً)', () {
    for (final kind in PicPosInvoiceKind.values) {
      const base = [
        PicPosInvoiceLine(
            productId: 1,
            productName: 'a',
            quantity: 3,
            unitPrice: 0.667,
            taxRate: 16,
            taxEnabled: true),
        PicPosInvoiceLine(
            productId: 2,
            productName: 'b',
            quantity: 0.5,
            unitPrice: 1.001,
            taxRate: 4,
            taxEnabled: true),
      ];
      // copyWith بلا taxRate = لا تغيير، وبالنسبة نفسِها = لا تغيير.
      final same = [
        for (final l in base) l.copyWith(quantity: l.quantity),
        ...const <PicPosInvoiceLine>[],
      ];
      final same2 = [for (final l in base) l.copyWith(taxRate: l.taxRate)];
      final a = PicPosInvoiceTotals.from(base, kind: kind);
      for (final other in [same, same2]) {
        final b = PicPosInvoiceTotals.from(other, kind: kind);
        expect(b.tax, a.tax);
        expect(b.net, a.net);
        expect(b.subtotal, a.subtotal);
      }
      // ومفاتيحُ الحفظ لا تتغيّر: لا مفتاحَ نسبةِ صنفٍ على سطرٍ افتراضيّ.
      for (final l in base) {
        expect(l.toSaveMap(kind).containsKey(kProductTaxRateKey), isFalse);
      }
    }
  });

  test('الدقّةُ: تغييرُ نسبة السطر يغيّر ضريبةَ السطر والإجماليَّ بثلاث خانات',
      () {
    const l16 = PicPosInvoiceLine(
        productId: 1,
        productName: 'a',
        quantity: 3,
        unitPrice: 0.667,
        taxRate: 16,
        taxEnabled: true);
    final l4 = l16.copyWith(taxRate: 4);
    expect(l16.taxAmount, FinancialUtils.calculateTaxAmount(2.001, 16));
    expect(l4.taxAmount, FinancialUtils.calculateTaxAmount(2.001, 4));
    expect(l4.taxAmount, lessThan(l16.taxAmount));
    expect(l4.lineTotalWithTax, FinancialUtils.round(2.001 + l4.taxAmount));
  });

  test('التدقيق: المخالفةُ تُسجَّل في activity_logs (مستخدم، فاتورة/سطر، صنف، '
      'قديمة/جديدة)، ونسبةُ صنفٍ جديدٍ من الفاتورة لا تُسجَّل', () async {
    final repo = ActivityLogRepositoryImpl(db);
    final lines = mixedLines();
    // ما يضيفه النموذجُ: نسبةُ الصنف (16) على الأسطر المخالِفة فقط.
    final items = [
      for (final l in lines)
        {
          ...l.toSaveMap(PicPosInvoiceKind.sales),
          if (l.productId != pid['C']) kProductTaxRateKey: 16.0,
        },
      // صنفٌ جديدٌ أُنشئ من الفاتورة بنسبة 10: بلا مفتاحٍ ⇒ لا مخالفة.
      {
        'productId': 999,
        'productName': 'جديد',
        'taxRate': 10.0,
        'taxEnabled': true,
        'taxAmount': 1.0,
      },
    ];
    final n = await logLineTaxRateOverrides(
      repo: repo,
      userId: userId,
      userName: 'LTR',
      entityType: 'sales_invoice',
      entityId: 77,
      invoiceRef: 'INV-77',
      items: items,
    );
    expect(n, 2);
    final rows = await (db.select(db.activityLogs)
          ..where((a) => a.action.equals(kLineTaxRateOverrideAction)))
        .get();
    expect(rows, hasLength(2));
    final byOld = {for (final r in rows) r.newValue: r};
    expect(byOld.keys.toSet(), {'0', '4'});
    final b = byOld['4']!;
    expect(b.userId, userId);
    expect(b.userName, 'LTR');
    expect(b.entityType, 'sales_invoice');
    expect(b.entityId, 77);
    expect(b.oldValue, '16');
    expect(b.description, contains('INV-77'));
    expect(b.description, contains('السطر 2'));
    expect(b.description, contains('صنف LTR-B'));
    expect(b.createdAt, isNotNull);
  });
}
