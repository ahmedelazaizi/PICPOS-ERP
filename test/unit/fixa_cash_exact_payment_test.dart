// FIX-A (ح-1 · م-6): ما تعرضه السلّةُ هو ما يُحفَظ وما يُقبَل بالفلس، ودفعٌ
// نقديٌّ مضبوطٌ لا يُقرَأ تقريباً. المسارُ الحقيقيّ: `CartState.total` ثم
// `CompleteSaleUseCase` بمزوّدات التطبيق على SQLite.
import 'dart:math';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/services/api/server_invoice_math.dart';
import 'package:picpos_erp/services/quotations/quotation_conversion_service.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late int productId;
  late int warehouseId;

  setUp(() async {
    DiagnosticLogger.enableTestMode();
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    await db.ensureSystemCashParties();
    warehouseId = (await db.getDefaultWarehouse())!.id;
    for (final type in const ['cash', 'bank']) {
      await db.into(db.safes).insert(SafesCompanion.insert(
          name: 'FIXA $type',
          safeType: Value(type),
          isDefault: const Value(true)));
    }
    await db.into(db.shifts).insert(ShiftsCompanion.insert(
        startTime: DateTime.now(), userId: 1, status: 'open'));
    productId = await db.insertProduct(ProductsCompanion.insert(
        code: 'FIXA-W',
        name: 'موزون',
        salePrice: const Value(0.9),
        trackInventory: const Value(false)));
    container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)]);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  CartItemEntity line(double qty, double price,
          {double discount = 0, double taxRate = 0}) =>
      CartItemEntity(
        productId: productId,
        productName: 'موزون',
        productCode: 'FIXA-W',
        quantity: qty,
        unitPrice: price,
        discountPercent: discount,
        taxRate: taxRate,
        isSoldByWeight: true,
      );

  /// يبيع [cart] بلا عميلٍ بدفعٍ مضبوط (كما يبني `CheckoutController` طلبَه).
  Future<SaleResult> sell(CartState cart,
      {String method = 'cash', double? paid, String saleType = 'default'}) {
    final amount = paid ?? cart.total;
    return container.read(completeSaleUseCaseProvider).execute(SaleRequest(
          items: cart.items,
          warehouseId: warehouseId,
          userId: 1,
          paymentMethod: method,
          paidAmount: amount,
          bankAmount: method == 'card' ? amount : null,
          discountPercent: cart.discountPercent,
          taxPercent: cart.taxRate * 100,
          taxEnabled: cart.taxEnabled,
          pricesIncludeTax: cart.pricesIncludeTax,
          saleType: saleType,
        ));
  }

  Future<SalesInvoiceData> saved(SaleResult result) =>
      (db.select(db.salesInvoices)
            ..where((s) => s.id.equals(result.invoiceId!)))
          .getSingle();

  group('ح-1 — 0.494 كغ × 0.900 بخصم 10%', () {
    for (final onInvoice in [false, true]) {
      for (final method in ['cash', 'card']) {
        final where = onInvoice ? 'الفاتورة' : 'الصنف';
        test('خصم على $where · $method: السلة 0.400 تُقبل وتُحفَظ 0.400',
            () async {
          final cart = CartState(
              items: [line(0.494, 0.9, discount: onInvoice ? 0 : 10)],
              discountPercent: onInvoice ? 10 : 0);
          expect(cart.total, 0.4);
          final result = await sell(cart, method: method);
          expect(result.errorMessage, isNull);
          final row = await saved(result);
          expect(row.total, 0.4);
          expect(row.discount, 0.045);
          expect(row.paid, 0.4);
          expect(row.status, 'completed');
        });
      }
    }
  });

  test('خاصية: السلة = المحفوظ = المقبول = حسابُ الخادم (أوزان/أسعار/خصوم)',
      () async {
    final random = Random(20261227);
    double weight() => (random.nextInt(2999) + 1) / 1000;
    double price() => (random.nextInt(4000) + 100) / 1000;
    final broken = <String>[];
    var cases = 0;

    Future<void> check(CartState cart) async {
      cases++;
      String describe() => '${[
            for (final i in cart.items)
              '${i.quantity}×${i.unitPrice} -${i.discountPercent}%'
          ]} inv-${cart.discountPercent}% tax=${cart.taxEnabled} '
          'incl=${cart.pricesIncludeTax}';
      final result = await sell(cart);
      if (!result.isSuccess) {
        broken.add('${describe()}: رُفض ${cart.total}');
        return;
      }
      final row = await saved(result);
      if (row.total != cart.totals.total || row.paid != row.total) {
        broken.add(
            '${describe()}: السلة ${cart.totals.total} المحفوظ ${row.total}');
      }
      // الخادمُ يعيد الحسابَ من حمولة الجهاز: سطورُها و`discount` المحفوظ.
      await db.setSetting(
          'prices_include_tax', cart.pricesIncludeTax ? 'true' : 'false');
      final math = await computeServerInvoiceMath(db, [
        for (final i in cart.items)
          (
            productId: i.productId,
            data: <String, dynamic>{
              'quantity': i.quantity,
              'unitPrice': i.unitPrice,
              'discount': i.discountPercent,
              'taxRate': cart.taxEnabled ? i.taxRate : 0,
            }
          ),
      ], row.discount);
      if (math.totals.total != row.total) {
        broken.add(
            '${describe()}: الخادم ${math.totals.total} المحفوظ ${row.total}');
      }
    }

    for (final percent in [10.0, 25.0, 50.0]) {
      for (var i = 0; i < 90; i++) {
        await check(
            CartState(items: [line(weight(), price(), discount: percent)]));
        await check(CartState(
            items: [line(weight(), price())], discountPercent: percent));
      }
      // سلالٌ متعدّدةُ السطور بخصمَين معاً، بلا ضريبة وبضريبةٍ شاملةٍ وغير شاملة.
      for (var i = 0; i < 60; i++) {
        final taxed = i % 3 != 0;
        await check(CartState(
          items: [
            line(weight(), price(), discount: percent, taxRate: 16),
            line(weight(), price(), taxRate: 16),
            line(weight(), price(), discount: percent, taxRate: 16),
          ],
          discountPercent: i.isEven ? percent : 0,
          taxEnabled: taxed,
          pricesIncludeTax: i % 3 == 2,
        ));
      }
    }
    expect(cases, 720);
    expect(broken, isEmpty,
        reason: '${broken.length} من $cases:\n${broken.take(8).join('\n')}');
  }, timeout: const Timeout(Duration(minutes: 8)));

  test('تحويلُ عرضِ سعرٍ (0.494 × 0.900 −10%) يُحفَظ 0.400 كما عُرض', () async {
    final cart = CartState(items: [line(0.494, 0.9, discount: 10)]);
    final quotationId =
        await container.read(quotationsRepositoryProvider).saveQuotation(
              items: cart.items,
              customerId: null,
              userId: 1,
              subtotal: cart.totals.subtotal,
              discount: cart.totals.totalDiscount,
              tax: cart.totals.taxAmount,
              total: cart.totals.total,
            );
    final converted = await QuotationConversionService(
            db, container.read(completeSaleUseCaseProvider).execute)
        .convertDirect(
            quotationId: quotationId, userId: 1, warehouseId: warehouseId);
    final row = await (db.select(db.salesInvoices)
          ..where((s) => s.id.equals(converted.invoiceId)))
        .getSingle();
    expect(row.total, 0.4);
    expect(row.paid, 0.4);
    expect(row.discount, 0.045);
  });

  group('م-6 — تقريبُ الإجماليّ 0.05 على 14.045', () {
    setUp(() => db.setSetting('pos_total_rounding', '1'));

    for (final saleType in ['default', 'table']) {
      test('نقدٌ مضبوطٌ 14.045 ($saleType) يُقبل بلا فرق تقريب', () async {
        final cart = CartState(items: [line(1, 14.045)]);
        final result = await sell(cart, saleType: saleType);
        expect(result.errorMessage, isNull);
        final row = await saved(result);
        expect(row.total, 14.045);
        expect(row.paid, 14.045);
        expect(row.roundingAdjustment, 0);
        expect(row.status, 'completed');
      });
    }

    test('المقبوضُ المقرَّب 14.050 يبقى تقريباً (−0.005)', () async {
      final result = await sell(CartState(items: [line(1, 14.045)]),
          paid: 14.05);
      expect(result.errorMessage, isNull);
      final row = await saved(result);
      expect(row.total, 14.045);
      expect(row.paid, 14.05);
      expect(row.roundingAdjustment, -0.005);
    });

    test('فلسٌ دون المقرَّب لا يُعدّ تقريباً: 14.049 لا يُسجَّل له فرق',
        () async {
      final result = await sell(CartState(items: [line(1, 14.045)]),
          paid: 14.049);
      expect(result.errorMessage, isNull);
      expect((await saved(result)).roundingAdjustment, 0);
    });
  });
}
