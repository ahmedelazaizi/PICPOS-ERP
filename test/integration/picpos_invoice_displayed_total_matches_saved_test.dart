// إجمالي فاتورة PicPos A4 **المعروض** = إجمالي المحرّك **المحفوظ** — شبكة حالات.
//
// ═══ العيب الذي يحرسه ═══
//
// شاشة الفاتورة ومعاينة A4 كانتا تحسبان الصافي `subtotal + tax − discount`
// (الخصمُ بعد الضريبة)، بينما مسارُ حفظ المبيعات يمرّ بالمحرّك المشترك
// (`FinancialUtils.calculateInvoiceTotals` عبر `completeSalesTransaction`) الذي
// يطبّق الخصمَ **قبل** الضريبة فتنقص الضريبةُ معه: ‏(100−10)×1.14 = 102.600 محفوظاً
// مقابل 104.000 معروضاً (تقرير التحقق ب‑1، DEFECT-097).
//
// ═══ كيف يقيس ═══
//
// لا نسخةَ مكرَّرة من المحرّك هنا: كلُّ حالةٍ **تحفظ فعلاً** على قاعدة اختبار
// (`completeSalesTransaction` للمبيعات و`createPurchaseInvoice` للمشتريات — عينُ
// ما يناديه مسارُ الحفظ في الشاشة) ثمّ تقارن الصفَّ المحفوظ بما تعرضه
// `PicPosInvoiceTotals`. وتحويلُ الشاشة إلى طلب البيع (خصمٌ مبلغاً ← نسبة
// بلا تقريب، `taxEnabled: tax > 0`) منسوخٌ من
// `sales_invoice_save_edit.dart:240-265` و`sales_invoice_dialogs.dart:761`.
//
// ═══ قراراتُ المالك 2026-11-20 (مطبَّقة، وهذا الملفُّ يحرسها) ═══
//
//  (أ) المشتريات: خصمُ المستند **قبل** الضريبة كالمبيعات (100 بخصم 10 وضريبة 16%
//      ⇒ 104.400 لا 106). فتوقّعاتُ المشتريات هنا عُدّلت **عن قصد** إلى القاعدة
//      الجديدة، وبجوار كلٍّ منها رقمٌ مكتوبٌ باليد (wantNet/wantTax) لا يُشتقّ من
//      الكود، فلا يتّفق المعروضُ والمحفوظُ على رقمٍ خاطئٍ معاً.
//  (ب) فاتورةُ A4 للمبيعات تتبع «الأسعار شاملة الضريبة»: كلُّ حالةِ مبيعاتٍ تُشغَّل
//      بالوضعَين، ويُمرَّر الإعدادُ إلى الشاشة والطلب معاً.
//  (ج) سطرٌ خاضعٌ أُطفئت حبّةُ ضريبته بجوار سطرٍ مفعَّل: يُحفَظ معفىً (166 لا 174).
//      وتحويلُ الشاشة إلى الطلب يستعمل دوالَّ الإنتاج نفسَها (picPosSaleDiscountPercent,
//      	oSaveMap) لا نسخةً منها.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/domain/repositories/audit_repository_interface.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import '../helpers/grant_sales_flow_permissions.dart';
import '../helpers/shift_drawer_fixture.dart';

/// سطرٌ كما يصنعه النموذج: [taxRate] > 0 ⇒ صنفٌ خاضعٌ، وصفرٌ ⇒ صنفٌ **معفىً**
/// (`effectiveItemTaxRate` تعطي صفراً للمعفى فقط؛ ما عداه يأخذ نسبةَ الشركة).
class _L {
  const _L(this.qty, this.price,
      {this.taxRate = 0, this.discount = 0, this.taxOff = false});
  final double qty;
  final double price;
  final double taxRate;
  final double discount;

  /// صنفٌ **خاضعٌ** أُطفئت حبّةُ ضريبته على السطر (غيرُ المعفى).
  final bool taxOff;
  bool get exempt => taxRate <= 0;
}

class _Case {
  const _Case(this.name, this.lines,
      {this.header = 0,
      this.headerPct,
      this.purchaseOnly = false,
      this.wantNet,
      this.wantTax});
  final String name;
  final List<_L> lines;
  final double header;

  /// خصمُ مستندٍ **نسبةً** من الإجماليّ الخام (كما يُدخله المستخدم)؛ يُحوَّل إلى
  /// مبلغٍ بتقريب العملة قبل الشاشة.
  final double? headerPct;

  /// الإجماليُّ والضريبةُ المتوقَّعان **مكتوبَين باليد** (غير شاملة الضريبة).
  final double? wantNet;
  final double? wantTax;

  /// خصمُ السطر صريحٌ في المشتريات وحدَها (`supportsLineDiscount`).
  final bool purchaseOnly;
}

const _salesCases = <_Case>[
  _Case('بلا خصم ولا ضريبة', [_L(2, 50)]),
  _Case('بلا خصم، ضريبة 16%', [_L(2, 50, taxRate: 16)]),
  _Case('خصم فاتورة (قيمة) فقط، بلا ضريبة', [_L(2, 50)], header: 10),
  _Case('خصم فاتورة نسبةً فقط (10% ← 10.000)، بلا ضريبة', [_L(2, 50)],
      headerPct: 10),
  _Case('خصم فاتورة قيمةً + ضريبة 16% (104.4)', [_L(1, 100, taxRate: 16)],
      header: 10, wantNet: 104.4, wantTax: 14.4),
  _Case('خصم فاتورة نسبةً 10% + ضريبة 16% (104.4)', [_L(1, 100, taxRate: 16)],
      headerPct: 10, wantNet: 104.4, wantTax: 14.4),
  _Case('خصم فاتورة + ضريبة 14% (مثال التقرير 102.6)', [_L(2, 50, taxRate: 14)],
      header: 10, wantNet: 102.6, wantTax: 12.6),
  _Case('خصم فاتورة + ضريبة 0% (معفى)', [_L(2, 50)], header: 10),
  _Case('ضريبة على بعض الأسطر (سطر خاضع وسطر معفى) + خصم',
      [_L(1, 100, taxRate: 16), _L(1, 50)], header: 15),
  _Case('سطر خاضع وسطر معفى + خصم نسبةً 15%',
      [_L(1, 100, taxRate: 16), _L(1, 50)], headerPct: 15),
  _Case('ثلاثة أسطر بنسبتين + خصم يترك باقي توزيع',
      [_L(3, 3.333, taxRate: 16), _L(1, 7.777, taxRate: 16), _L(2, 1.111)],
      header: 1.111),
  _Case('تقريب JOD ثلاث خانات: خصم 0.001 وضريبة 16%', [_L(3, 3.333, taxRate: 16)],
      header: 0.001),
  _Case('كمّيةٌ كسريّة 2.5 × 7.777 + خصم + ضريبة 16%', [_L(2.5, 7.777, taxRate: 16)],
      header: 0.5),
  _Case('كمّيةٌ كسريّة 0.125 × 99.999 + ضريبة 14%', [_L(0.125, 99.999, taxRate: 14)],
      header: 1),
  _Case('خصمٌ يفوق المجموع يُقصّ عنده', [_L(1, 10, taxRate: 16)], header: 100),
  // (ج) سطرٌ خاضعٌ مُطفأُ الحبّة بجوار سطرٍ مفعَّل: الشاشةُ 166 والمحفوظُ 166
  // (كان 174 لأنّ الحفظ يضرّب نسبةَ السطر المُطفأ).
  _Case('سطرٌ خاضعٌ مُطفأُ الحبّة بجوار سطرٍ مفعَّل (بلا خصم)',
      [_L(1, 100, taxRate: 16), _L(1, 50, taxRate: 16, taxOff: true)],
      wantNet: 166, wantTax: 16),
  _Case('سطرٌ مُطفأُ الحبّة بجوار سطرٍ مفعَّل + خصم 15',
      [_L(1, 100, taxRate: 16), _L(1, 50, taxRate: 16, taxOff: true)],
      header: 15),
];

// المشتريات — أرقامُ `wantNet` للقاعدة الجديدة (الخصمُ قبل الضريبة).
const _purchaseCases = <_Case>[
  _Case('بلا خصم ولا ضريبة', [_L(2, 50)]),
  _Case('بلا خصم، ضريبة 16%', [_L(2, 50, taxRate: 16)]),
  _Case('خصم فاتورة فقط، بلا ضريبة', [_L(2, 50)], header: 10),
  // قرارُ المالك 2026-11-20: كان المحفوظ 106 (ضريبةٌ 16 على الإجماليّ).
  _Case('خصم فاتورة + ضريبة 16% (104.4 لا 106)', [_L(1, 100, taxRate: 16)],
      header: 10, wantNet: 104.4, wantTax: 14.4),
  _Case('خصم فاتورة نسبةً 10% + ضريبة 16%', [_L(1, 100, taxRate: 16)],
      headerPct: 10, wantNet: 104.4, wantTax: 14.4),
  _Case('خصم فاتورة + ضريبة 14% (102.6)', [_L(2, 50, taxRate: 14)],
      header: 10, wantNet: 102.6, wantTax: 12.6),
  _Case('خصم فاتورة + ضريبة 0% (معفى)', [_L(2, 50)], header: 10),
  _Case('سطر خاضع وسطر معفى + خصم 15',
      [_L(1, 100, taxRate: 16), _L(1, 50)], header: 15,
      wantNet: 149.4, wantTax: 14.4),
  _Case('خصم سطر فقط + ضريبة 16%', [_L(10, 10, taxRate: 16, discount: 50)],
      purchaseOnly: true, wantNet: 58, wantTax: 8),
  _Case('خصم سطر + خصم فاتورة + ضريبة على بعض الأسطر',
      [_L(10, 10, taxRate: 16, discount: 50), _L(10, 90)],
      header: 20, purchaseOnly: true, wantNet: 937.832, wantTax: 7.832),
  _Case('سطرٌ خاضعٌ مُطفأُ الحبّة بجوار سطرٍ مفعَّل + خصم 15',
      [_L(1, 100, taxRate: 16), _L(1, 50, taxRate: 16, taxOff: true)],
      header: 15, wantNet: 149.4, wantTax: 14.4),
  _Case('تقريب JOD: كمّيةٌ كسريّة وخصمُ سطرٍ وفاتورة',
      [_L(2.5, 7.777, taxRate: 16, discount: 0.333), _L(3, 3.333, taxRate: 16)],
      header: 0.7, purchaseOnly: true),
  _Case('تقريب JOD: خصم 0.001 وضريبة 16%', [_L(3, 3.333, taxRate: 16)],
      header: 0.001),
];
void main() {
  late AppDatabase db;
  late SalesTransactionOrchestrator orch;
  late int userId;
  late int warehouseId;
  late int customerId;
  late int supplierId;

  setUp(() async {
    SyncInterceptor.instance = null;
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    final svc = AccountingService(
      DriftAccountingRepository(db),
      _StubParties(),
      _StubTreasury(),
      _StubProducts(),
      _StubInventory(),
      _StubSettings(),
      _StubAudit(),
    );
    orch = SalesTransactionOrchestrator(db, svc);
    final roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'كاشير', isSystemRole: const Value(false)));
    await grantSalesFlowPermissions(db, roleId);
    userId = await db.createUser(
      username: 'disp_total',
      password: 'pw123456',
      displayName: 'كاشير',
      roleId: roleId,
    );
    warehouseId = (await db.getDefaultWarehouse())!.id;
    customerId = await db.into(db.parties).insert(PartiesCompanion.insert(
        name: 'عميل الإجمالي', isCustomer: const Value(true)));
    supplierId = await db.into(db.parties).insert(PartiesCompanion.insert(
        name: 'مورد الإجمالي', isSupplier: const Value(true)));
    await giveTill(db, userId);
    await db.openShift(userId, 0);
  });

  tearDown(() async {
    SyncInterceptor.instance = null;
    await db.close();
  });

  var seq = 0;
  Future<int> product(_L l) async {
    final id = await db.insertProduct(ProductsCompanion.insert(
      code: 'DT-${seq++}',
      name: 'صنف $seq',
      salePrice: Value(l.price),
      costPrice: const Value(1),
      currentStock: const Value(1000),
      trackInventory: const Value(true),
      taxRate: Value(l.taxRate),
    ));
    if (l.exempt) await db.setProductTaxExempt(id, true);
    await db.adjustStock(
      productId: id,
      warehouseId: warehouseId,
      quantity: 1000,
      type: 'purchase',
      unitCost: 1,
      notes: 'رصيد',
    );
    return id;
  }

  Future<List<PicPosInvoiceLine>> uiLines(_Case c) async => [
        for (final l in c.lines)
          PicPosInvoiceLine(
            productId: await product(l),
            productName: 'صنف',
            quantity: l.qty,
            unitPrice: l.price,
            // نفسُ افتراض النموذج: الضريبةُ مفعَّلةٌ متى وُجدت نسبة.
            taxRate: l.taxRate,
            taxEnabled: l.taxRate > 0 && !l.taxOff,
            discount: l.discount,
          ),
      ];

  /// الخصمُ بالمبلغ: إمّا مباشرةً، وإمّا نسبةً تُحوَّل إلى مبلغٍ كما تفعل الشاشة.
  double headerOf(_Case c) {
    final pct = c.headerPct;
    if (pct == null) return c.header;
    final gross = picPosGrossSubtotal([
      for (final l in c.lines) (quantity: l.qty, unitPrice: l.price),
    ]);
    return FinancialUtils.calculateDiscountFromPercent(gross, pct);
  }

  // (ب) كلُّ حالةٍ بوضعَي الإعداد: الأسعارُ غيرُ شاملةٍ، ثمّ شاملةٌ الضريبة.
  for (final inclusive in const [false, true]) {
    group(
        'مبيعات — المعروضُ = ما يحفظه المحرّك '
        '(${inclusive ? 'الأسعار شاملة الضريبة' : 'غير شاملة'})', () {
      for (final c in _salesCases) {
        test(c.name, () async {
          final lines = await uiLines(c);
          final header = headerOf(c);
          final t = PicPosInvoiceTotals.from(lines,
              headerDiscount: header,
              kind: PicPosInvoiceKind.sales,
              pricesIncludeTax: inclusive);

          // ── تحويلُ الشاشة إلى طلب البيع: دوالُّ الإنتاج نفسُها ──
          final items =
              lines.map((l) => l.toSaveMap(PicPosInvoiceKind.sales)).toList();
          final discount = t.discountTotal;
          final percent = picPosSaleDiscountPercentOf(items, discount);
          final result = await orch.completeSalesTransaction(SaleRequest(
            customerId: customerId,
            userId: userId,
            warehouseId: warehouseId,
            paidAmount: 0,
            paymentMethod: 'credit',
            items: [
              for (final m in items)
                CartItemEntity(
                  productId: m['productId'] as int,
                  productName: 'صنف',
                  productCode: 'x',
                  quantity: m['quantity'] as double,
                  unitPrice: m['unitPrice'] as double,
                  taxRate: m['taxRate'] as double,
                  taxAmount: m['taxAmount'] as double,
                  // حرفاً من `_saveInvoice`: حبّةٌ مُطفأةٌ ⇒ معفىً.
                  taxExempt: m['taxEnabled'] == false,
                ),
            ],
            taxEnabled: t.tax > 0,
            taxPercent: 16,
            pricesIncludeTax: inclusive,
            discountPercent: percent,
          ));
          expect(result.isSuccess, isTrue, reason: result.errorMessage);

          final inv = await (db.select(db.salesInvoices)
                ..where((s) => s.id.equals(result.invoiceId!)))
              .getSingle();
          expect(t.net, closeTo(inv.total, 0.0005),
              reason: 'الإجماليُّ المعروض ${t.net} ≠ المحفوظ ${inv.total}');
          expect(t.tax, closeTo(inv.tax, 0.0005),
              reason: 'الضريبةُ المعروضة ${t.tax} ≠ المحفوظة ${inv.tax}');
          expect(discount, closeTo(inv.discount, 0.0005),
              reason: 'الخصمُ المعروض ≠ المحفوظ');
          expect(t.subtotal, closeTo(inv.subtotal, 0.0005));
          // الرقمُ المكتوبُ باليد — غيرُ الشامل وحدَه (الشاملُ يغيّر الأرقام).
          if (!inclusive && c.wantNet != null) {
            expect(inv.total, closeTo(c.wantNet!, 0.0005),
                reason: 'المحفوظ ${inv.total} ≠ المتوقَّع باليد ${c.wantNet}');
            expect(inv.tax, closeTo(c.wantTax!, 0.0005));
          }
        });
      }
    });
  }

  group('مشتريات — المعروضُ = ما يحفظه المحرّك (الخصمُ قبل الضريبة)', () {
    for (final c in _purchaseCases) {
      test(c.name, () async {
        final lines = await uiLines(c);
        final t = PicPosInvoiceTotals.from(lines,
            headerDiscount: headerOf(c), kind: PicPosInvoiceKind.purchase);

        final invoiceId = await db.createPurchaseInvoice(
          supplierId: supplierId,
          warehouseId: warehouseId,
          paid: 0.0,
          discount: t.discountTotal,
          items: [
            for (final l in lines)
              PurchaseInvoiceItemsCompanion.insert(
                invoiceId: 0,
                productId: l.productId,
                quantity: l.quantity,
                unitCost: l.unitPrice,
                taxRate: Value(l.taxRate),
                taxAmount: Value(l.taxAmount),
                discount: Value(l.appliedDiscount),
                total: l.lineSubtotal,
              ),
          ],
        );
        final inv = await (db.select(db.purchaseInvoices)
              ..where((p) => p.id.equals(invoiceId)))
            .getSingle();
        expect(t.net, closeTo(inv.total, 0.0005),
            reason: 'الإجماليُّ المعروض ${t.net} ≠ المحفوظ ${inv.total}');
        expect(t.tax, closeTo(inv.tax, 0.0005));
        expect(t.discountTotal, closeTo(inv.discount, 0.0005));
        expect(t.subtotal - t.discountTotal, closeTo(inv.subtotal, 0.0005));
        if (c.wantNet != null) {
          expect(inv.total, closeTo(c.wantNet!, 0.0005),
              reason: 'المحفوظ ${inv.total} ≠ المتوقَّع باليد ${c.wantNet}');
          expect(inv.tax, closeTo(c.wantTax!, 0.0005));
        }

        // أثرُ القيد: متّزنٌ، ودائنُ الذمّة = المجموع، ورصيدُ المورّد = المجموع.
        final je = await (db.select(db.journalEntries)
              ..where((e) =>
                  e.referenceType.equals('purchase_invoice') &
                  e.referenceId.equals(invoiceId)))
            .getSingle();
        final jl = await (db.select(db.journalEntryLines)
              ..where((l) => l.entryId.equals(je.id)))
            .get();
        final debit = jl.fold<double>(0, (s, l) => s + l.debit);
        final credit = jl.fold<double>(0, (s, l) => s + l.credit);
        expect(debit, closeTo(credit, 0.0005), reason: 'قيدُ الشراء غيرُ متّزن');
        expect(credit, closeTo(inv.total, 0.0005));
        final supplier = await (db.select(db.parties)
              ..where((p) => p.id.equals(supplierId)))
            .getSingle();
        expect(supplier.balance, closeTo(inv.total, 0.0005),
            reason: 'رصيدُ المورّد ≠ المجموع');
      });
    }
  });
}

class _StubParties implements IPartiesRepository {
  @override
  dynamic noSuchMethod(Invocation inv) {
    if (inv.memberName == #getPartyById) return Future<Null>.value(null);
    throw UnsupportedError('parties repo not used here');
  }
}

class _StubTreasury implements ITreasuryRepository {
  @override
  Future<List<Map<String, dynamic>>> getSafeAccountsForReference(
          String referenceType, int referenceId) async =>
      [];

  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('treasury repo: ${inv.memberName}');
}

class _StubProducts implements IProductRepository {
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('product repo not used here');
}

class _StubInventory implements InventoryRepository {
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('inventory repo not used here');
}

class _StubSettings implements ISettingsRepository {
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('settings repo not used here');
}

class _StubAudit implements IAuditRepository {
  @override
  dynamic noSuchMethod(Invocation inv) =>
      throw UnsupportedError('audit repo not used here');
}
