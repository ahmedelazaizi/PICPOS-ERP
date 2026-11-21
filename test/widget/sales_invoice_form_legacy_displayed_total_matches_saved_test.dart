// نموذجُ فاتورة المبيعات **القديم** (`SalesInvoiceForm`: تحويلُ عرض سعر): الإجماليُّ
// المعروضُ = المحفوظُ — شبكةُ حالات × «الأسعار شاملة الضريبة» (شامل/غير شامل).
//
// ═══ العيبُ ═══
// النموذجُ القديم لا يمرّر `pricesIncludeTax` إلى المحرّك المشترك ولا يعيد حساب
// أرقام العرض المخزَّن عند التحويل: فمع الإعداد «شامل» يعرض رقماً ويحفظ المحرّكُ
// غيرَه (قرارُ المالك 2026-11-20 ب).
//
// ═══ كيف يقيس ═══
// تُفتح الشاشةُ بعرضِ سعرٍ **مخزَّنٍ بأرقامٍ قديمة** (غيرِ محسوبةٍ بقاعدة اليوم) في
// وضع التحويل، فيُقرأ «الإجمالي:» من الشاشة وما تسلّمه لـ`onSaveInvoice`؛ ثمّ يُنفَّذ
// الحفظُ الفعليُّ بـ`completeSalesTransaction` بطلبٍ يبنيه النموذجُ بنفس تحويل
// `_saveInvoice` (نسبةُ الخصم من الإجماليّ الخام عبر `picPosSaleDiscountPercentOf`،
// وإعدادُ الشمول) ويُقارَن الصفُّ المحفوظ بالمعروض وبرقمٍ مكتوبٍ باليد.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/database.dart' as db;
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/data/repositories/sales_transaction_orchestrator.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/entities/quotation_entity.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/domain/repositories/audit_repository_interface.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/presentation/screens/widgets/sales_invoices/sales_invoice_form.dart';
import 'package:picpos_erp/services/accounting_service.dart';

class _L {
  const _L(this.qty, this.price, {this.rate = 0});
  final double qty;
  final double price;

  /// 0 ⇒ صنفٌ **معفىً**.
  final double rate;
}

class _Case {
  const _Case(this.name, this.lines, {this.header = 0, this.headerPct, this.wantNet});
  final String name;
  final List<_L> lines;
  final double header;
  final double? headerPct;

  /// غيرُ الشامل فقط، مكتوبٌ باليد.
  final double? wantNet;
}

const _cases = <_Case>[
  _Case('بلا خصم ولا ضريبة', [_L(2, 50)], wantNet: 100),
  _Case('ضريبة 16% بلا خصم', [_L(2, 50, rate: 16)], wantNet: 116),
  _Case('خصم قيمة + ضريبة 16%', [_L(1, 100, rate: 16)], header: 10, wantNet: 104.4),
  _Case('خصم نسبة 10% + ضريبة 16%', [_L(1, 100, rate: 16)],
      headerPct: 10, wantNet: 104.4),
  _Case('خصم قيمة + ضريبة 14%', [_L(2, 50, rate: 14)], header: 10, wantNet: 102.6),
  _Case('خصم + معفى', [_L(2, 50)], header: 10, wantNet: 90),
  _Case('سطر خاضع وسطر معفى + خصم 15', [_L(1, 100, rate: 16), _L(1, 50)],
      header: 15, wantNet: 149.4),
  _Case('سطر خاضع وسطر معفى + خصم نسبة 15%', [_L(1, 100, rate: 16), _L(1, 50)],
      headerPct: 15),
  _Case('ثلاثة أسطر بنسبتين + باقي توزيع',
      [_L(3, 3.333, rate: 16), _L(1, 7.777, rate: 16), _L(2, 1.111)],
      header: 1.111),
  _Case('JOD ثلاث خانات: خصم 0.001', [_L(3, 3.333, rate: 16)], header: 0.001),
  _Case('كمّيةٌ كسريّة + ضريبة 14%', [_L(0.125, 99.999, rate: 14)], header: 1),
];

class _Got {
  late double total;
  late double discount;
  late double tax;
  late double subtotal;
}

/// ما حفظه المحرّكُ فعلاً لكلّ حالة (يُحسَب في `setUpAll` — `runAsync` مع قاعدةٍ
/// داخل `testWidgets` يعلّق على هذه الآلة).
class _Fixture {
  _Fixture(this.productIds, this.exempt, this.warehouseId, this.header,
      this.gross, this.inv);
  final List<int> productIds;
  final Set<int> exempt;
  final int warehouseId;
  final double header;
  final double gross;
  final db.SalesInvoiceData inv;
}

String _key(bool inclusive, _Case c) => '$inclusive|${c.name}';

void main() {
  final fixtures = <String, _Fixture>{};

  setUpAll(() async {
    SyncInterceptor.instance = null;
    final database = db.AppDatabase.forTesting();
    await database.syncDefaultAccounts();
    final orch = SalesTransactionOrchestrator(
      database,
      AccountingService(
        DriftAccountingRepository(database),
        _StubParties(),
        _StubTreasury(),
        _StubProducts(),
        _StubInventory(),
        _StubSettings(),
        _StubAudit(),
      ),
    );
    // المديرُ المزروع (تجاوزُ الصلاحيات).
    final userId = (await database
            .customSelect("SELECT id FROM users WHERE username = 'admin' LIMIT 1")
            .getSingle())
        .read<int>('id');
    final warehouseId = (await database.getDefaultWarehouse())!.id;
    final customer = await database.into(database.parties).insert(
        db.PartiesCompanion.insert(
            name: 'عميل', isCustomer: const Value(true)));
    var n = 0;
    for (final inclusive in const [false, true]) {
      for (final c in _cases) {
        final ids = <int>[];
        final exempt = <int>{};
        for (final l in c.lines) {
          final id = await database.insertProduct(db.ProductsCompanion.insert(
            code: 'LS-${n++}',
            name: 'صنف $n',
            salePrice: Value(l.price),
            costPrice: const Value(1),
            currentStock: const Value(100000),
            trackInventory: const Value(true),
            taxRate: Value(l.rate),
          ));
          if (l.rate <= 0) {
            await database.setProductTaxExempt(id, true);
            exempt.add(id);
          }
          await database.adjustStock(
              productId: id,
              warehouseId: warehouseId,
              quantity: 100000,
              type: 'purchase',
              unitCost: 1,
              notes: 'رصيد');
          ids.add(id);
        }
        final gross = picPosGrossSubtotal(
            [for (final l in c.lines) (quantity: l.qty, unitPrice: l.price)]);
        final header = c.headerPct == null
            ? c.header
            : FinancialUtils.calculateDiscountFromPercent(gross, c.headerPct!);
        // الطلبُ كما يبنيه `_saveInvoice` من وسائط النموذج (نسبةُ الخصم من الإجماليّ الخام).
        final items = [
          for (var i = 0; i < c.lines.length; i++)
            {
              'quantity': c.lines[i].qty,
              'unitPrice': c.lines[i].price,
            }
        ];
        final result = await orch.completeSalesTransaction(SaleRequest(
          customerId: customer,
          userId: userId,
          warehouseId: warehouseId,
          paidAmount: 0,
          paymentMethod: 'credit',
          items: [
            for (var i = 0; i < c.lines.length; i++)
              CartItemEntity(
                productId: ids[i],
                productName: 'صنف',
                productCode: 'x',
                quantity: c.lines[i].qty,
                unitPrice: c.lines[i].price,
                taxRate: c.lines[i].rate,
                taxAmount: 0,
              ),
          ],
          taxEnabled: true,
          taxPercent: 16,
          pricesIncludeTax: inclusive,
          discountPercent: picPosSaleDiscountPercentOf(items, header),
        ));
        expect(result.isSuccess, isTrue, reason: result.errorMessage);
        final inv = await (database.select(database.salesInvoices)
              ..where((s) => s.id.equals(result.invoiceId!)))
            .getSingle();
        fixtures[_key(inclusive, c)] =
            _Fixture(ids, exempt, warehouseId, header, gross, inv);
      }
    }
    await database.close();
  });

  for (final inclusive in const [false, true]) {
    for (final c in _cases) {
      testWidgets(
          'تحويل عرض سعر — ${inclusive ? 'شامل' : 'غير شامل'} — ${c.name}',
          (tester) async {
        final fx = fixtures[_key(inclusive, c)]!;

        // عرضُ سعرٍ مخزَّنٌ بأرقامٍ **قديمة** عمداً (ضريبةُ الإجماليّ، بلا شمول).
        final quotation = QuotationEntity(
          id: 1,
          quotationNumber: 'Q-1',
          warehouseId: fx.warehouseId,
          userId: 1,
          quotationDate: DateTime(2026, 5, 23),
          validityDate: DateTime(2026, 6, 23),
          subtotal: fx.gross,
          discount: fx.header,
          tax: c.lines.any((l) => l.rate > 0) ? 1 : 0,
          total: fx.gross + 7,
          status: 'draft',
          items: [
            for (var i = 0; i < c.lines.length; i++)
              QuotationItemEntity(
                id: i + 1,
                quotationId: 1,
                productId: fx.productIds[i],
                quantity: c.lines[i].qty,
                unitPrice: c.lines[i].price,
                discount: 0,
                total: c.lines[i].qty * c.lines[i].price,
                taxRate: c.lines[i].rate,
                taxAmount: 0,
                productName: 'صنف',
              ),
          ],
        );

        tester.view.physicalSize = const Size(2400, 1600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final got = _Got();
        var calls = 0;
        await tester.pumpWidget(ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SalesInvoiceForm(
                customers: const [],
                initialProducts: const [],
                categories: const [],
                warehouses: const [],
                costCenters: const [],
                systemTaxRate: 0.16,
                editQuotation: quotation,
                isConvert: true,
                exemptProductIds: fx.exempt,
                pricesIncludeTax: inclusive,
                onSaveQuotation: ({
                  required dialogContext,
                  required existingId,
                  required existingNumber,
                  required customerId,
                  required notes,
                  required invoiceItems,
                  required subtotal,
                  required discount,
                  required tax,
                  required total,
                }) async {},
                onSaveInvoice: ({
                  required dialogContext,
                  required customerId,
                  required paymentMethod,
                  required notes,
                  required invoiceItems,
                  required subtotal,
                  required discount,
                  required tax,
                  required total,
                  required paid,
                  required isReturnMode,
                  required printAfterSave,
                  required taxEnabled,
                  convertingQuotationId,
                  required products,
                  warehouseId,
                  costCenterId,
                }) async {
                  calls++;
                  got
                    ..total = total
                    ..discount = discount
                    ..tax = tax
                    ..subtotal = subtotal;
                },
              ),
            ),
          ),
        ));
        await tester.pump();
        await tester.pump();

        // الرقمُ المعروضُ على الشاشة.
        final row = find
            .ancestor(of: find.text('الإجمالي:'), matching: find.byType(Row))
            .first;
        final shown = double.parse(tester
            .widgetList<Text>(find.descendant(of: row, matching: find.byType(Text)))
            .last
            .data!);

        await tester.tap(find.text('حفظ الفاتورة (F12)'));
        await tester.pump();
        expect(calls, 1);
        expect(got.total, shown);

        final inv = fx.inv;
        expect(shown, closeTo(inv.total, 0.0005),
            reason: 'المعروض $shown ≠ المحفوظ ${inv.total}');
        expect(got.tax, closeTo(inv.tax, 0.0005));
        expect(got.discount, closeTo(inv.discount, 0.0005));
        expect(got.subtotal, closeTo(inv.subtotal, 0.0005));
        if (!inclusive && c.wantNet != null) {
          expect(inv.total, closeTo(c.wantNet!, 0.0005));
        }
      });
    }
  }
}
class _StubParties implements IPartiesRepository {
  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName == #getPartyById) return Future<Null>.value(null);
    throw UnsupportedError('parties: ${i.memberName}');
  }
}

class _StubTreasury implements ITreasuryRepository {
  @override
  Future<List<Map<String, dynamic>>> getSafeAccountsForReference(
          String referenceType, int referenceId) async =>
      [];
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw UnsupportedError('treasury: ${i.memberName}');
}

class _StubProducts implements IProductRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnsupportedError('products');
}

class _StubInventory implements InventoryRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnsupportedError('inventory');
}

class _StubSettings implements ISettingsRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnsupportedError('settings');
}

class _StubAudit implements IAuditRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnsupportedError('audit');
}