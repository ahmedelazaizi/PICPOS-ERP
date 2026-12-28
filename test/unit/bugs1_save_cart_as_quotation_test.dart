// BUGS-1: «حفظ كعرض سعر» from the quick sale stores what the cart shows and
// what the main recomputes, whatever the shop's tax mode.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/checkout_controller.dart';
import 'package:picpos_erp/services/api/server_document_totals.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late ProviderContainer container;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    await db.setSetting('pos_default_tax_rate', '0.16');
    container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)]);
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<ProductEntity> product(String code, double price, double rate,
      {bool exempt = false}) async {
    final id = await db.insertProduct(ProductsCompanion.insert(
        code: code,
        name: code,
        salePrice: Value(price),
        taxRate: Value(rate),
        trackInventory: const Value(false)));
    if (exempt) await db.setProductTaxExempt(id, true);
    return ProductEntity(
        id: id,
        code: code,
        name: code,
        salePrice: price,
        costPrice: 0,
        currentStock: 0,
        minStock: 0,
        taxRate: rate,
        taxExempt: exempt,
        trackInventory: false);
  }

  /// Saves the cart and returns the stored quotation after the main's check.
  Future<QuotationData> save({required bool inclusive}) async {
    await db.setSetting('prices_include_tax', '$inclusive');
    final ok = await container
        .read(checkoutControllerProvider.notifier)
        .saveAsQuotation();
    final state = container.read(checkoutControllerProvider);
    expect(ok, isTrue, reason: state.error);
    final q = await (db.select(db.quotations)
          ..where((x) => x.id.equals(state.lastInvoiceId!)))
        .getSingle();
    final lines = await (db.select(db.quotationItems)
          ..where((x) => x.quotationId.equals(q.id)))
        .get();
    expect(lines.fold<double>(0, (s, l) => s + l.total), closeTo(q.total, 1e-6),
        reason: 'the lines add up to the quotation');
    expect(
        lines.fold<double>(0, (s, l) => s + l.taxAmount), closeTo(q.tax, 1e-6),
        reason: 'the line taxes add up to its tax');
    final refusal = await enforceServerQuotationTotals(db, {
      'subtotal': q.subtotal,
      'discount': q.discount,
      'tax': q.tax,
      'total': q.total,
      'items': [
        for (final l in lines)
          <String, dynamic>{
            'productId': l.productId,
            'quantity': l.quantity,
            'unitPrice': l.unitPrice,
            'discount': l.discount,
            'taxRate': l.taxRate,
            'taxAmount': l.taxAmount,
            'total': l.total,
          }
      ],
    }, (line) async => line['productId'] as int);
    expect(refusal, isNull, reason: await refusal?.readAsString());
    return q;
  }

  for (final inclusive in [true, false]) {
    test('tax ${inclusive ? 'inside' : 'on top of'} the prices', () async {
      final cart = container.read(cartControllerProvider.notifier);
      cart.addItem(await product('Q-1', 100, 16), quantity: 1);
      cart.toggleTax(true);
      final q = await save(inclusive: inclusive);
      expect((q.total, q.tax), inclusive ? (100.0, 13.793) : (116.0, 16.0));
    });

    test('several rates, an exempt line and both discounts, tax '
        '${inclusive ? 'inside' : 'on top'}', () async {
      final cart = container.read(cartControllerProvider.notifier);
      cart.addItem(await product('Q-A', 7.35, 16), quantity: 3);
      cart.addItem(await product('Q-B', 12.5, 8), quantity: 2);
      cart.addItem(await product('Q-C', 4.2, 16, exempt: true), quantity: 1);
      cart.toggleTax(true);
      cart.setItemDiscount(0, 10);
      cart.updatePrice(1, 11.25);
      cart.setDiscount(5);
      await db.setSetting('prices_include_tax', '$inclusive');
      await cart.refreshPricesIncludeTax();
      final state = container.read(cartControllerProvider);
      final shown = state.totals;
      final q = await save(inclusive: inclusive);
      expect((q.subtotal, q.discount, q.tax, q.total),
          (state.netSubtotal, shown.totalDiscount, shown.taxAmount, shown.total));
    });

    test('tax switched off in the cart stays off (${inclusive ? 'in' : 'ex'})',
        () async {
      final cart = container.read(cartControllerProvider.notifier);
      cart.addItem(await product('Q-0', 50, 16), quantity: 2);
      cart.toggleTax(false);
      final q = await save(inclusive: inclusive);
      expect((q.total, q.tax), (100.0, 0.0));
    });
  }
}