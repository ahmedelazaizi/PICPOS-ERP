// نموذجُ فاتورة المشتريات **القديم** (`PurchaseInvoiceForm`): الإجماليُّ المعروضُ
// = المحفوظُ — شبكةُ حالات، وإعادةُ الحفظ لا تغيّر شيئاً.
//
// ═══ العيبُ ═══
// النموذجُ القديم كان يعرض `مجموع + ضريبةُ الإجماليّ − الخصم` (100 بخصم 10 وضريبة
// 16% ⇒ 106) بينما يحفظ المحرّكُ الخصمَ قبل الضريبة (104.4) — قرارُ المالك
// 2026-11-20. وفي **التحرير** كان يملأ حقولَه من المخزَّن حرفاً: تكلفةٌ صافيةٌ بعد
// الخصم + `lineTotal` شاملٌ للضريبة (فتُحسَب ثانيةً) + حقلُ خصمٍ هو المجموعُ كلُّه
// (فيُوزَّع ثانيةً) — فيعرض رقماً غيرَ المحفوظ ويخفّض التكلفةَ مع كلّ حفظ.
//
// ═══ كيف يقيس ═══
// كلُّ حالةٍ **تحفظ فعلاً** بـ`createPurchaseInvoice` على قاعدة اختبار، ثمّ تفتح
// النموذجَ القديمَ على تلك الفاتورة (مستودعٌ مزيَّفٌ يعيد أسطرَها المخزَّنة)
// وتقرأ رقمَ «الصافي النهائى» **من الشاشة**، وتقارنه بالمحفوظ وبرقمٍ مكتوبٍ باليد.
// ثمّ تنقر «حفظ الفاتورة» وتمرّر ما يسلّمه النموذجُ إلى `updatePurchaseInvoice`
// فتتحقّق أنّ الصافيَ والتكلفةَ لم يتغيّرا.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart' as db;
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/accounting_repository.dart';
import 'package:picpos_erp/domain/repositories/branch_repository.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/presentation/screens/purchase_invoices/widgets/purchase_invoice_form.dart';

class _L {
  const _L(this.qty, this.cost,
      {this.rate = 0, this.taxOff = false, this.discount = 0});
  final double qty;
  final double cost;
  final double rate;

  /// خاضعٌ أُطفئت حبّتُه على السطر ⇒ يُحفَظ معفىً (taxAmount = 0).
  final bool taxOff;

  /// خصمُ سطرٍ صريحٌ (مبلغٌ على السطر).
  final double discount;
}

class _Case {
  const _Case(this.name, this.lines,
      {this.header = 0, this.headerPct, this.wantNet});
  final String name;
  final List<_L> lines;

  /// خصمُ ترويسةٍ **مبلغاً**.
  final double header;

  /// أو **نسبةً** من مجموع السطور بعد خصومها — تُحوَّل إلى مبلغٍ كما يفعل المستخدم.
  final double? headerPct;

  /// الصافي المتوقَّع مكتوباً باليد حين يُعرف.
  final double? wantNet;
}

const _cases = <_Case>[
  _Case('بلا خصم ولا ضريبة', [_L(2, 50)], wantNet: 100),
  _Case('بلا خصم، ضريبة 16%', [_L(2, 50, rate: 16)], wantNet: 116),
  _Case('خصم قيمة، بلا ضريبة', [_L(2, 50)], header: 10, wantNet: 90),
  _Case('خصم قيمة + ضريبة 16% (104.4 لا 106)', [_L(1, 100, rate: 16)],
      header: 10, wantNet: 104.4),
  _Case('خصم نسبة 10% + ضريبة 16%', [_L(1, 100, rate: 16)],
      headerPct: 10, wantNet: 104.4),
  _Case('خصم قيمة + ضريبة 14% (102.6)', [_L(2, 50, rate: 14)],
      header: 10, wantNet: 102.6),
  _Case('خصم + ضريبة 0% (معفى)', [_L(2, 50)], header: 10, wantNet: 90),
  _Case('سطر خاضع وسطر معفى + خصم 15',
      [_L(1, 100, rate: 16), _L(1, 50)],
      header: 15, wantNet: 149.4),
  _Case('سطر خاضع وسطر معفى + خصم نسبة 15%',
      [_L(1, 100, rate: 16), _L(1, 50)],
      headerPct: 15),
  _Case('سطر خاضع مُطفأ الحبّة بجوار مفعَّل + خصم 15',
      [_L(1, 100, rate: 16), _L(1, 50, rate: 16, taxOff: true)],
      header: 15, wantNet: 149.4),
  _Case('خصم سطر فقط + ضريبة 16%', [_L(10, 10, rate: 16, discount: 50)],
      wantNet: 58),
  _Case('خصم سطر + خصم ترويسة + ضريبة على بعض الأسطر',
      [_L(10, 10, rate: 16, discount: 50), _L(10, 90)],
      header: 20, wantNet: 937.832),
  _Case('تقريب JOD ثلاث خانات: خصم 0.001 وضريبة 16%',
      [_L(3, 3.333, rate: 16)],
      header: 0.001),
  _Case('كمّيةٌ كسريّة وخصمُ سطرٍ وترويسة',
      [_L(2.5, 7.777, rate: 16, discount: 0.333), _L(3, 3.333, rate: 16)],
      header: 0.7),
  _Case('ثلاثة أسطر بنسبتين + خصم يترك باقي توزيع',
      [_L(3, 3.333, rate: 16), _L(1, 7.777, rate: 16), _L(2, 1.111, rate: 14)],
      header: 1.111),
];

db.Warehouse _warehouse(int id) => db.Warehouse(
    id: id,
    name: 'مخزن',
    type: 'main',
    isDefault: true,
    isActive: true,
    isSystemDefault: false,
    rowVersion: 1);

class _StubProductRepo implements IProductRepository {
  @override
  Future<List<db.Category>> getCategories() async => const [];
  @override
  Future<List<db.Party>> getSuppliers() async => const [];
  @override
  Future<List<db.Product>> getAllProducts() async => const [];
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _StubBranchRepo implements IBranchRepository {
  _StubBranchRepo(this.warehouseId);
  final int warehouseId;
  @override
  Future<List<db.Warehouse>> getScopedWarehouses() async =>
      [_warehouse(warehouseId)];
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _StubAccountingRepo implements IAccountingRepository {
  @override
  Future<List<db.CostCenter>> getActiveCostCenters() async => const [];
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _StubPurchasesRepo implements PurchasesRepository {
  _StubPurchasesRepo(this.rows);
  final List<db.PurchaseInvoiceItemWithProduct> rows;
  @override
  Future<List<PurchaseInvoiceItemWithProduct>> getInvoiceItemsWithProduct(
          int invoiceId) async =>
      rows;
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

/// ما سلّمه النموذجُ لـ`onSave` عند النقر.
class _Saved {
  late double discount;
  late double netAmount;
  late List<Map<String, dynamic>> items;
  late int warehouseId;
}

void main() {
  for (final c in _cases) {
    testWidgets('المعروضُ = المحفوظُ وإعادةُ الحفظ ثابتة — ${c.name}',
        (tester) async {
      late db.AppDatabase database;
      late int invoiceId;
      late db.PurchaseInvoiceData inv;
      late List<db.PurchaseInvoiceItemWithProduct> rows;
      late int supplierId;
      late int warehouseId;
      late int adminId;
      late List<double> costsBefore;
      var seq = 0;

      await tester.runAsync(() async {
        database = db.AppDatabase.forTesting();
        await database.syncDefaultAccounts();
        warehouseId = (await database.getDefaultWarehouse())!.id;
        supplierId = await database.into(database.parties).insert(
            db.PartiesCompanion.insert(
                name: 'مورد', isSupplier: const Value(true)));
        adminId = (await database
                .customSelect(
                    "SELECT id FROM users WHERE username = 'admin' LIMIT 1")
                .getSingle())
            .read<int>('id');

        // خصمُ الترويسة بالنسبة ⇒ مبلغٌ من مجموع السطور بعد خصومها.
        var header = c.header;
        if (c.headerPct != null) {
          final base = c.lines
              .fold<double>(0, (s, l) => s + l.qty * l.cost - l.discount);
          header = double.parse((base * c.headerPct! / 100).toStringAsFixed(3));
        }
        final lineDiscount = c.lines.fold<double>(0, (s, l) => s + l.discount);

        final items = <db.PurchaseInvoiceItemsCompanion>[];
        for (final l in c.lines) {
          final p = await database.insertProduct(db.ProductsCompanion.insert(
            code: 'LP-${seq++}',
            name: 'صنف $seq',
            salePrice: const Value(1),
            costPrice: const Value(1),
            currentStock: const Value(0),
            trackInventory: const Value(true),
            taxRate: Value(l.rate),
          ));
          // حبّةُ الضريبة كما يضعها النموذج: مبلغٌ على الإجماليّ، أو 0 إن أُطفئت.
          final taxOnGross = l.rate > 0 && !l.taxOff
              ? double.parse((l.qty * l.cost * l.rate / 100).toStringAsFixed(3))
              : 0.0;
          items.add(db.PurchaseInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: p,
            quantity: l.qty,
            unitCost: l.cost,
            taxRate: Value(l.rate),
            taxAmount: Value(taxOnGross),
            discount: Value(l.discount),
            total: l.qty * l.cost,
          ));
        }
        invoiceId = await database.createPurchaseInvoice(
          supplierId: supplierId,
          warehouseId: warehouseId,
          paid: 0,
          paymentMethod: 'credit',
          // المحرّكُ يستقبل **مجموعَ** الخصم (ترويسة + سطور).
          discount: header + lineDiscount,
          items: items,
        );
        inv = (await database.getPurchaseInvoiceById(invoiceId))!;
        final stored = await (database.select(database.purchaseInvoiceItems)
              ..where((i) => i.invoiceId.equals(invoiceId))
              ..orderBy([(i) => OrderingTerm.asc(i.id)]))
            .get();
        rows = [
          for (final s in stored)
            db.PurchaseInvoiceItemWithProduct(
                item: s, product: (await database.getProductById(s.productId))!),
        ];
        costsBefore = [for (final s in stored) s.unitCost];
      });

      tester.view.physicalSize = const Size(3200, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final saved = _Saved();
      var onSaveCalls = 0;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          productRepositoryProvider.overrideWithValue(_StubProductRepo()),
          branchRepositoryProvider
              .overrideWithValue(_StubBranchRepo(warehouseId)),
          accountingRepositoryProvider.overrideWithValue(_StubAccountingRepo()),
          purchasesRepositoryProvider
              .overrideWithValue(_StubPurchasesRepo(rows)),
          assignableWarehousesProvider(null)
              .overrideWith((ref) async => [_warehouse(warehouseId)]),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(ctx).push(MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    body: SizedBox(
                      width: 3000,
                      height: 1600,
                      child: PurchaseInvoiceForm(
                        editInvoice: inv,
                        onSave: ({
                          required partyId,
                          required invoiceNumber,
                          required supplierInvoiceNumber,
                          required date,
                          required total,
                          required discount,
                          required tax,
                          required netAmount,
                          required paidAmount,
                          required notes,
                          required items,
                          required warehouseId,
                          required costCenterId,
                          required isDraft,
                          required paymentMethod,
                          safeId,
                          printAfterSave = false,
                        }) async {
                          onSaveCalls++;
                          saved
                            ..discount = discount
                            ..netAmount = netAmount
                            ..items = items
                            ..warehouseId = warehouseId!;
                        },
                      ),
                    ),
                  ),
                )),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 50))); // تحميلُ الأسطر غيرُ المتزامن.
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // ── الرقمُ المعروضُ على الشاشة ──
      final labelRow = find
          .ancestor(
              of: find.text('الصافي النهائى'), matching: find.byType(Row))
          .first;
      final texts = tester
          .widgetList<Text>(
              find.descendant(of: labelRow, matching: find.byType(Text)))
          .map((t) => t.data ?? '')
          .toList();
      final shown = double.parse(texts.last.split(' ').first);

      expect(shown, closeTo(inv.total, 0.0005),
          reason: 'الإجماليُّ المعروض $shown ≠ المحفوظ ${inv.total}');
      if (c.wantNet != null) {
        expect(inv.total, closeTo(c.wantNet!, 0.0005),
            reason: 'المحفوظ ${inv.total} ≠ المتوقَّع باليد ${c.wantNet}');
      }

      // ── إعادةُ الحفظ بلا تغيير: لا انجرافَ في الصافي ولا في التكلفة ──
      await tester.tap(find.text('حفظ الفاتورة'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(onSaveCalls, 1, reason: 'النموذجُ لم يستدعِ الحفظ');
      expect(saved.netAmount, closeTo(inv.total, 0.0005));

      await tester.runAsync(() async {
        await database.updatePurchaseInvoice(
          invoiceId: invoiceId,
          supplierId: supplierId,
          warehouseId: saved.warehouseId,
          paid: 0,
          paymentMethod: 'credit',
          discount: saved.discount,
          userId: adminId,
          items: [
            for (final m in saved.items)
              db.PurchaseInvoiceItemsCompanion.insert(
                invoiceId: 0,
                productId: m['productId'] as int,
                quantity: (m['quantity'] as num).toDouble(),
                unitCost: (m['unitCost'] as num).toDouble(),
                taxRate: Value((m['taxRate'] as num).toDouble()),
                taxAmount: Value((m['taxAmount'] as num).toDouble()),
                discount: Value((m['discount'] as num?)?.toDouble() ?? 0),
                total: (m['lineTotal'] as num).toDouble(),
              ),
          ],
        );
        final after = (await database.getPurchaseInvoiceById(invoiceId))!;
        expect(after.total, closeTo(inv.total, 0.0005),
            reason: 'إعادةُ الحفظ بلا تغيير غيّرت الصافي');
        expect(after.discount, closeTo(inv.discount, 0.0005));
        expect(after.tax, closeTo(inv.tax, 0.0005));
        final stored = await (database.select(database.purchaseInvoiceItems)
              ..where((i) => i.invoiceId.equals(invoiceId))
              ..orderBy([(i) => OrderingTerm.asc(i.id)]))
            .get();
        expect(stored.length, costsBefore.length);
        for (var i = 0; i < stored.length; i++) {
          expect(stored[i].unitCost, closeTo(costsBefore[i], 0.0015),
              reason: 'التكلفةُ انجرفت بإعادة الحفظ (السطر $i)');
        }
        await database.close();
      });
    });
  }
}
